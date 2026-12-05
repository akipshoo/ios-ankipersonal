import SwiftUI
import AnkiSync
import AnkiBackend
import AnkiProto
import Dependencies

struct ProfilesView: View {
    let onSwitched: () -> Void
    @Dependency(\.ankiBackend) private var backend
    @Environment(\.dismiss) private var dismiss
    @State private var profiles = ProfileStore.profiles
    @State private var activeID = ProfileStore.active.id
    @State private var switching = false
    @State private var showCreate = false
    @State private var name = ""
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(profiles) { profile in
                        Button { switchProfile(profile) } label: {
                            HStack {
                                Label(profile.name, systemImage: "person.crop.circle")
                                Spacer()
                                if profile.id == activeID { Image(systemName: "checkmark") }
                            }
                        }
                        .disabled(switching || profile.id == activeID)
                    }
                    Button { name = ""; showCreate = true } label: {
                        Label("Add profile", systemImage: "person.badge.plus")
                    }
                    .disabled(switching)
                } footer: {
                    Text("Each profile has its own cards, media, pinned decks, and AnkiWeb login. Sync your current profile before switching if you want its latest reviews on other devices.")
                }
                if switching { ProgressView("Opening profile…") }
            }
            .navigationTitle("Profiles")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }.disabled(switching)
                }
            }
            .interactiveDismissDisabled(switching)
            .alert("New profile", isPresented: $showCreate) {
                TextField("Profile name", text: $name)
                Button("Create") {
                    let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !title.isEmpty else { return }
                    do {
                        let profile = try ProfileStore.create(name: title)
                        profiles = ProfileStore.profiles
                        switchProfile(profile)
                    } catch { errorMessage = error.localizedDescription }
                }
                Button("Cancel", role: .cancel) {}
            }
            .alert("Couldn't switch profile", isPresented: Binding(
                get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } }
            )) {
                Button("OK") { errorMessage = nil }
            } message: { Text(errorMessage ?? "") }
        }
    }

    private func switchProfile(_ profile: AnkiProfile) {
        guard !switching, profile.id != activeID else { return }
        switching = true
        let old = ProfileStore.active
        let backend = backend
        Task {
            do {
                try await Task.detached {
                    let status: Anki_Sync_MediaSyncStatusResponse = try backend.invoke(
                        service: AnkiBackend.Service.sync, method: AnkiBackend.SyncMethod.mediaSyncStatus)
                    guard !status.active else {
                        throw NSError(domain: "Profiles", code: 1,
                            userInfo: [NSLocalizedDescriptionKey: "Media is still syncing. Wait for sync to finish, then switch profiles."])
                    }
                    func open(_ profile: AnkiProfile) throws {
                        let directory = ProfileStore.directory(for: profile)
                        let media = directory.appendingPathComponent("media", isDirectory: true)
                        try FileManager.default.createDirectory(at: media, withIntermediateDirectories: true)
                        try backend.openCollection(
                            collectionPath: directory.appendingPathComponent("collection.anki2").path,
                            mediaFolderPath: media.path,
                            mediaDbPath: directory.appendingPathComponent("media.db").path)
                    }
                    try backend.closeCollection()
                    do { try open(profile) }
                    catch {
                        try? backend.closeCollection()
                        try open(old)
                        throw error
                    }
                }.value
                ProfileStore.select(profile)
                activeID = profile.id
                onSwitched()
                dismiss()
            } catch { errorMessage = error.localizedDescription }
            switching = false
        }
    }
}
