import SwiftUI

/// Everything that is looked up rather than watched.
struct MoreView: View {
    var body: some View {
        List {
            Section("Sentinel") {
                NavigationLink(value: Route.grants) { Label("Grants", systemImage: "key") }
                NavigationLink(value: Route.history) { Label("History", systemImage: "clock.arrow.circlepath") }
            }
            Section("House") {
                NavigationLink(value: Route.people) { Label("People", systemImage: "person.2") }
                NavigationLink(value: Route.records) { Label("Records", systemImage: "archivebox") }
            }
            Section("Machinery") {
                NavigationLink(value: Route.usage(UsageQuery())) { Label("Usage", systemImage: "chart.bar") }
                NavigationLink(value: Route.forge) { Label("Forge", systemImage: "hammer") }
            }
            Section {
                NavigationLink(value: Route.settings) { Label("Settings", systemImage: "gearshape") }
            }
        }
        .navigationTitle("More")
    }
}
