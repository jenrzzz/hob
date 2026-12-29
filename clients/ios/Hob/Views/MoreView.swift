import AppIntents
import SwiftUI

/// Everything that is looked up rather than watched.
struct MoreView: View {
    var body: some View {
        List {
            Section("Sentinel") {
                NavigationLink(value: Route.grants) { Label("Grants", systemImage: "key") }
                NavigationLink(value: Route.displays) { Label("Displays", systemImage: "rectangle.on.rectangle") }
                NavigationLink(value: Route.history) { Label("History", systemImage: "clock.arrow.circlepath") }
            }
            Section("House") {
                NavigationLink(value: Route.people) { Label("People", systemImage: "person.2") }
                NavigationLink(value: Route.records) { Label("Records", systemImage: "archivebox") }
                if HealthSync.available {
                    NavigationLink(value: Route.health) { Label("Health", systemImage: "heart.text.square") }
                }
                NavigationLink(value: Route.location) { Label("Location", systemImage: "location") }
                NavigationLink(value: Route.daybook) { Label("My day", systemImage: "calendar.day.timeline.left") }
            }
            Section("Keys") {
                NavigationLink(value: Route.principals) { Label("Principals and keys", systemImage: "person.badge.key") }
                NavigationLink(value: Route.goferKeys) { Label("Gofer keys", systemImage: "globe") }
                NavigationLink(value: Route.heraldKeys) { Label("Herald keys", systemImage: "message") }
            }
            Section("Machinery") {
                NavigationLink(value: Route.usage(UsageQuery())) { Label("Usage", systemImage: "chart.bar") }
                NavigationLink(value: Route.forge) { Label("Forge", systemImage: "hammer") }
            }
            Section {
                ShortcutsLink()
            } footer: {
                Text("Capture a todo, ask an agent, record a number or hear what is waiting, from Siri, Shortcuts or the Action Button.")
            }
            Section {
                NavigationLink(value: Route.settings) { Label("Settings", systemImage: "gearshape") }
            }
        }
        .navigationTitle("More")
    }
}
