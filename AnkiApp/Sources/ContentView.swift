import SwiftUI
import AnkiSync

struct ContentView: View {
    @State private var showSync = false
    @State private var showAppearance = false
    @State private var showProfiles = false
    @State private var refreshID = UUID()

    var body: some View {
        TabView {
            Tab("Decks", systemImage: "rectangle.stack") {
                NavigationStack {
                    DeckListView()
                        .toolbar {
                            ToolbarItem(placement: .topBarLeading) {
                                Button { showProfiles = true } label: {
                                    Label("Profiles", systemImage: "person.crop.circle")
                                }
                            }
                            ToolbarItem(placement: .topBarLeading) {
                                Button {
                                    showAppearance = true
                                } label: {
                                    Label("Appearance", systemImage: "paintpalette")
                                }
                            }
                            ToolbarItem(placement: .topBarTrailing) {
                                Button {
                                    showSync = true
                                } label: {
                                    Image(systemName: "arrow.triangle.2.circlepath")
                                }
                            }
                        }
                }
            }
            Tab(role: .search) {
                NavigationStack {
                    BrowseView()
                }
            }
            Tab("Stats", systemImage: "chart.bar") {
                NavigationStack {
                    StatsDashboardView()
                }
            }
        }
        // Recreate navigation stacks as well as their roots after a profile switch,
        // so an old deck destination cannot remain open against a new collection.
        .id(refreshID)
        .sheet(isPresented: $showSync) {
            refreshID = UUID()
        } content: {
            SyncSheet(isPresented: $showSync)
        }
        .sheet(isPresented: $showAppearance) {
            AppearanceSettingsView()
        }
        .sheet(isPresented: $showProfiles) {
            ProfilesView { refreshID = UUID() }
        }
    }
}
