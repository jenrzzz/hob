import CoreLocation
import MapKit
import SwiftUI

/// Whether this phone records where it goes, and what hob has of it, a day at
/// a time (LOCATIONS.md).
struct LocationView: View {
    @Environment(Session.self) private var session
    @Environment(\.openURL) private var openURL
    @State private var tracker = LocationTracker.shared
    @State private var day = Calendar.current.startOfDay(for: Date())
    @State private var trail: LocationTrail?
    @State private var turningOn = false
    @State private var exploring = false
    @State private var deletingDay = false
    @State private var deletingAll = false
    @State private var loadError: String?
    @State private var actionError: String?

    var body: some View {
        Form {
            if let loadError { Label(loadError, systemImage: "exclamationmark.triangle").foregroundStyle(.red) }
            recording
            history
            if let kept = trail?.kept, kept.count > 0 {
                Section {
                    Button("Delete everything on hob", role: .destructive) { deletingAll = true }
                        .confirmationDialog("Delete your whole trail?", isPresented: $deletingAll, titleVisibility: .visible) {
                            Button("Delete \(kept.count) places", role: .destructive) { delete(nil) }
                        } message: { Text("This can't be undone. Recording stays as it is, and so does your log, under My day.") }
                } footer: {
                    Text("hob keeps \(kept.count) places\(kept.first.map { ", since \($0.formatted(date: .abbreviated, time: .omitted))" } ?? ""), until you delete them.")
                }
            }
        }
        .navigationTitle("Location")
        .navigationBarTitleDisplayMode(.inline)
        .failure("Not done", $actionError)
        .refreshable {
            await tracker.send()
            await load()
        }
        .onChange(of: tracker.lastSent) { Task { await load() } }
        .task(id: day) {
            await tracker.send()
            await load()
        }
    }

    // MARK: Recording

    private var recording: some View {
        Section {
            Toggle("Record where I go", isOn: Binding(get: { tracker.enabled || turningOn }, set: { turn(on: $0) }))
                .disabled(turningOn || trail == nil && !tracker.enabled)
            if tracker.enabled {
                if let problem {
                    VStack(alignment: .leading, spacing: 6) {
                        Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                        Button("Open Settings") { openURL(URL(string: UIApplication.openSettingsURLString)!) }
                    }
                }
                if tracker.allowed {
                    LabeledContent("Now", value: tracker.moving ? "Recording with GPS" : "Still, waiting for you to leave")
                    LabeledContent("Sent", value: tracker.lastSent.map { $0.formatted(.relative(presentation: .named)) } ?? "Not yet")
                }
            }
            if tracker.waiting > 0 { LabeledContent("Waiting to send", value: "\(tracker.waiting)") }
            if let error = tracker.error { Text(error).font(.footnote).foregroundStyle(.red) }
        } footer: {
            Text("Every few metres while you move, all day, even with Hob closed. hob keeps it under your name: no one else's key can read it, and no agent can. What agents may know is under My day. GPS uses battery while you are moving.")
        }
    }

    /// What iOS is holding back.
    private var problem: String? {
        switch tracker.authorization {
        case .denied, .restricted: return "Hob may not use your location, so nothing is recorded."
        case .authorizedWhenInUse: return "Only while you use Hob. For the whole day, set Location to Always."
        default: return tracker.allowed && !tracker.precise ? "Precise Location is off, so almost nothing is good enough to record." : nil
        }
    }

    private func turn(on: Bool) {
        guard on else { return tracker.disable() }
        turningOn = true
        Task {
            defer { turningOn = false }
            do { try await tracker.enable() } catch { actionError = error.localizedDescription }
        }
    }

    // MARK: A day

    private var history: some View {
        Section {
            DatePicker("Day", selection: $day, in: ...Date(), displayedComponents: .date)
            if let trail, !trail.fixes.isEmpty {
                // Still, so that a drag over it scrolls the page.
                Button { exploring = true } label: {
                    Color.clear.frame(height: 320).overlay { map(trail, moves: []).allowsHitTesting(false) }.clipped().contentShape(Rectangle())
                }
                    .buttonStyle(.plain)
                    .listRowInsets(EdgeInsets())
                    .accessibilityLabel("Open map")
                    .sheet(isPresented: $exploring) { explorer }
                Button("Delete this day", role: .destructive) { deletingDay = true }
                    .confirmationDialog("Delete \(day.formatted(date: .abbreviated, time: .omitted))?", isPresented: $deletingDay, titleVisibility: .visible) {
                        Button("Delete \(trail.fixes.count)\(trail.truncated ? "+" : "") places", role: .destructive) { delete(day) }
                    } message: { Text("This can't be undone. Your log of the day, under My day, stays.") }
            } else if trail != nil {
                Text("Nothing recorded").foregroundStyle(.secondary)
            } else if loadError == nil {
                ProgressView()
            }
        } header: {
            Text("On hob")
        } footer: {
            if let trail, !trail.fixes.isEmpty {
                Text("\(trail.fixes.count) places\(trail.truncated ? ", and more than can be shown" : "").")
            }
        }
    }

    private func map(_ trail: LocationTrail, moves: MapInteractionModes) -> some View {
        let places = trail.fixes.map { CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude) }
        return Map(initialPosition: .automatic, interactionModes: moves) {
            MapPolyline(coordinates: places).stroke(.blue, lineWidth: 4)
            if let last = places.last { Marker("Last", systemImage: "iphone", coordinate: last) }
        }
        // The day's, and kept where it was moved to as the day goes on.
        .id(trail.fixes.first)
    }

    private var explorer: some View {
        NavigationStack {
            Group { if let trail { map(trail, moves: .all) } }
                .navigationTitle(day.formatted(date: .abbreviated, time: .omitted))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { exploring = false } } }
        }
    }

    private func end(of day: Date) -> Date { Calendar.current.date(byAdding: .day, value: 1, to: day) ?? day }

    private func load() async {
        let start = Calendar.current.startOfDay(for: day)
        do {
            let fresh = try await session.reading { try await $0.locations(from: start, to: end(of: start)) }
            guard !Task.isCancelled else { return }
            trail = fresh
            loadError = nil
        } catch {
            if !Task.isCancelled { loadError = error.localizedDescription }
        }
    }

    private func delete(_ day: Date?) {
        let start = day.map { Calendar.current.startOfDay(for: $0) }
        Task {
            do {
                _ = try await session.withPasskey { try await $0.deleteLocations(from: start, to: start.map(end)) }
                await load()
            } catch is CancellationError {
            } catch { actionError = error.localizedDescription }
        }
    }
}
