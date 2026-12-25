import CoreLocation
import UIKit

/// Records where this phone goes, precisely, to hob (LOCATIONS.md). Off until
/// a person turns it on.
///
/// Moving, GPS runs and a fix is kept every few metres. Still for a few
/// minutes, GPS stops and iOS is asked to say when the phone leaves (a region
/// around it, and significant changes), which it does even if the app has
/// been closed: it is launched again, and `start()` picks up from there.
@MainActor
@Observable
final class LocationTracker: NSObject, @preconcurrency CLLocationManagerDelegate {
    static let shared = LocationTracker()

    private(set) var enabled: Bool
    private(set) var authorization: CLAuthorizationStatus
    private(set) var precise: Bool
    /// GPS is on, as opposed to waiting for the phone to leave.
    private(set) var moving = false
    private(set) var waiting: Int
    private(set) var lastSent: Date?
    private(set) var error: String?

    /// Whose trail this is. Another person's key does not get it.
    @ObservationIgnored private var owner: String?
    @ObservationIgnored private var queue = LocationQueue()
    @ObservationIgnored private let manager = CLLocationManager()
    /// The last fix kept, the last place seen, and where the phone was when it last really moved.
    @ObservationIgnored private var last: CLLocation?
    @ObservationIgnored private var seen: CLLocation?
    @ObservationIgnored private var anchor: CLLocation?
    @ObservationIgnored private var watch: Task<Void, Never>?
    @ObservationIgnored private var sending: Task<Void, Never>?
    @ObservationIgnored private var lastTried = Date.distantPast

    private static let defaults = UserDefaults.standard
    private static let region = "still"
    /// Worse than this says little about where the phone is.
    private static let worstAccuracy: CLLocationDistance = 100
    private static let step: CLLocationDistance = 10
    /// Within this for this long is still.
    private static let stillRadius: CLLocationDistance = 40
    private static let stillAfter: TimeInterval = 4 * 60
    private static let regionRadius: CLLocationDistance = 100
    private static let sendEvery: TimeInterval = 2 * 60

    private override init() {
        enabled = Self.defaults.bool(forKey: "locationOn")
        owner = Self.defaults.string(forKey: "locationOwner")
        lastSent = Self.defaults.object(forKey: "locationSent") as? Date
        authorization = manager.authorizationStatus
        precise = manager.accuracyAuthorization == .fullAccuracy
        waiting = 0
        super.init()
        waiting = queue.fixes.count
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.distanceFilter = kCLDistanceFilterNone
        manager.activityType = .other
        // iOS's own pause does not reliably end: `settle` does this instead.
        manager.pausesLocationUpdatesAutomatically = false
    }

    // MARK: On and off

    /// At every launch, before it finishes: iOS may have launched the app
    /// only to say that the phone has moved.
    func start() {
        guard enabled, allowed else { return }
        manager.allowsBackgroundLocationUpdates = true
        manager.startMonitoringSignificantLocationChanges()
        move()
    }

    /// Ask iOS for leave, and begin once it is given.
    func enable() async throws {
        let trail = try await Session.shared.reading { try await $0.locations(from: Date(), to: Date().addingTimeInterval(1)) }
        if owner != trail.person { forget() }
        owner = trail.person
        enabled = true
        error = nil
        save()
        ask()
        start()
    }

    /// Stop recording. What was recorded still goes; what hob has, it keeps.
    func disable() {
        halt()
        enabled = false
        save()
        Task { await send() }
    }

    /// The key is gone, or is someone else's: nothing more is recorded, and
    /// what was not sent never is.
    func stop() {
        halt()
        enabled = false
        forget()
        save()
    }

    private func halt() {
        manager.stopUpdatingLocation()
        manager.stopMonitoringSignificantLocationChanges()
        manager.monitoredRegions.forEach(manager.stopMonitoring)
        watch?.cancel()
        moving = false
        last = nil
        anchor = nil
    }

    private func forget() {
        queue.clear()
        waiting = 0
        owner = nil
        lastSent = nil
        error = nil
    }

    private func save() {
        Self.defaults.set(enabled, forKey: "locationOn")
        Self.defaults.set(owner, forKey: "locationOwner")
        Self.defaults.set(lastSent, forKey: "locationSent")
    }

    // MARK: Leave

    var allowed: Bool { authorization == .authorizedAlways || authorization == .authorizedWhenInUse }

    /// While using first, then always: iOS asks for the second only of an app
    /// that has the first.
    private func ask() {
        switch authorization {
        case .notDetermined: manager.requestWhenInUseAuthorization()
        case .authorizedWhenInUse: manager.requestAlwaysAuthorization()
        default: break
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let before = authorization
        authorization = manager.authorizationStatus
        precise = manager.accuracyAuthorization == .fullAccuracy
        guard enabled, authorization != before else { return }
        if before == .notDetermined { ask() }
        if allowed { start() } else { halt() }
    }

    // MARK: Moving and still

    private func move() {
        manager.monitoredRegions.forEach(manager.stopMonitoring)
        anchor = nil
        seen = nil
        moving = true
        manager.startUpdatingLocation()
        // By the clock, not by what arrives: a still phone may be told nothing.
        watch?.cancel()
        watch = Task {
            while moving {
                try? await Task.sleep(for: .seconds(30))
                guard !Task.isCancelled else { return }
                settleIfStill()
            }
        }
    }

    /// The anchor goes wherever the phone does, so an old one is a still phone.
    private func settleIfStill() {
        guard moving, let anchor, let seen, Date().timeIntervalSince(anchor.timestamp) >= Self.stillAfter else { return }
        settle(at: seen)
    }

    /// Still: keep where, turn GPS off, and wait to be told of leaving.
    private func settle(at place: CLLocation) {
        // A region says so within a hundred metres or two; a significant change
        // takes five hundred. With neither, or without leave to be woken, GPS
        // is all there is.
        let regions = CLLocationManager.isMonitoringAvailable(for: CLCircularRegion.self)
        guard authorization == .authorizedAlways, regions || CLLocationManager.significantLocationChangeMonitoringAvailable() else { return }
        // As of now, so that hob knows the silence after it is staying.
        keep(place, still: true)
        if regions {
            let region = CLCircularRegion(center: place.coordinate, radius: Self.regionRadius, identifier: Self.region)
            region.notifyOnEntry = false
            manager.startMonitoring(for: region)
        }
        manager.stopUpdatingLocation()
        watch?.cancel()
        moving = false
        Task { await send() }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard enabled else { return }
        for place in locations where place.horizontalAccuracy >= 0 && place.horizontalAccuracy <= Self.worstAccuracy { take(place) }
        // A significant change, while still: the phone has left without the region saying so.
        if !moving, let anchor, let now = locations.last, now.distance(from: anchor) > Self.regionRadius + now.horizontalAccuracy { move() }
        if Date().timeIntervalSince(lastTried) >= Self.sendEvery { Task { await send() } }
    }

    private func take(_ place: CLLocation) {
        // iOS begins with where it last knew the phone to be, which can be old.
        if let last, place.timestamp <= last.timestamp { return }
        // Farther apart at speed: every three seconds or so. And farther than the error in it.
        let step = max(Self.step, place.horizontalAccuracy / 2, max(place.speed, 0) * 3)
        if last.map({ place.distance(from: $0) >= step }) ?? true { keep(place) }

        guard moving else { return }
        seen = place
        if anchor.map({ place.distance(from: $0) > max(Self.stillRadius, place.horizontalAccuracy) }) ?? true { anchor = place }
    }

    private func keep(_ place: CLLocation, still: Bool = false) {
        last = place
        queue.append(LocationFix(
            at: Self.clock.string(from: still ? Date() : place.timestamp), latitude: place.coordinate.latitude, longitude: place.coordinate.longitude,
            accuracy: place.horizontalAccuracy, altitude: place.verticalAccuracy > 0 ? place.altitude : nil,
            speed: place.speed >= 0 ? place.speed : nil, course: place.course >= 0 ? place.course : nil, still: still ? true : nil))
        waiting = queue.fixes.count
    }

    func locationManager(_ manager: CLLocationManager, didExitRegion region: CLRegion) {
        if enabled, !moving { move() }
    }

    func locationManager(_ manager: CLLocationManager, monitoringDidFailFor region: CLRegion?, withError error: Error) {
        if enabled, !moving, !CLLocationManager.significantLocationChangeMonitoringAvailable() { move() }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        // Not known yet: iOS keeps trying. Refused comes as a change of leave.
    }

    private static let clock: ISO8601DateFormatter = {
        let clock = ISO8601DateFormatter()
        clock.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return clock
    }()

    // MARK: Sending

    /// Send what is waiting, oldest first. One pass at a time; what will not
    /// go now goes with the next.
    func send() async {
        if sending == nil {
            sending = Task {
                // Time to finish, when this is the last thing before iOS suspends the app.
                let background = UIApplication.shared.beginBackgroundTask()
                await pass()
                await DaybookSync.shared.sync()
                UIApplication.shared.endBackgroundTask(background)
                sending = nil
            }
        }
        await sending?.value
    }

    private func pass() async {
        guard !queue.fixes.isEmpty else { return }
        lastTried = Date()
        while let owner, !queue.fixes.isEmpty {
            let batch = Array(queue.fixes.prefix(LocationReport.limit))
            do {
                _ = try await Session.shared.reading { try await $0.report(LocationReport(person: owner, fixes: batch)) }
                // Forgotten while it was on its way.
                guard self.owner == owner, queue.fixes.first == batch.first else { return }
                queue.removeFirst(batch.count)
                waiting = queue.fixes.count
                lastSent = Date()
                error = nil
                save()
            } catch {
                self.error = error.localizedDescription
                return
            }
        }
    }
}
