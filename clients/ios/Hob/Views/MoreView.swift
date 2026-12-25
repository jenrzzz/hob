import SwiftUI

/// Everything that is looked up rather than watched.
struct MoreView: View {
    var body: some View {
        List {
            Section("Sentinel") {
                NavigationLink(value: Route.grants) { Label("Grants", systemImage: "key") }
                NavigationLink(value: Route.history) { Label("History", systemImage: "clock.arrow.circlepath") }
            }
            Section {
                NavigationLink(value: Route.settings) { Label("Settings", systemImage: "gearshape") }
            }
        }
        .navigationTitle("More")
    }
}
