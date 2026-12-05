import Foundation

// Only run in the disposable CI environment; never modify a user's profile preferences.
guard ProcessInfo.processInfo.environment["CI"] == "true" else {
    fatalError("Run this check only in CI.")
}
let defaults = UserDefaults.standard
let savedProfiles = defaults.object(forKey: "ankiProfiles")
let savedActive = defaults.object(forKey: "activeAnkiProfile")
defer {
    defaults.set(savedProfiles, forKey: "ankiProfiles")
    defaults.set(savedActive, forKey: "activeAnkiProfile")
}
defaults.removeObject(forKey: "ankiProfiles")
defaults.removeObject(forKey: "activeAnkiProfile")
let legacy = ProfileStore.active
precondition(legacy.id == "default")
precondition(ProfileStore.directory(for: legacy).lastPathComponent == "AnkiCollection")
precondition(ProfileStore.credentialAccount("ankiweb-host-key") == "ankiweb-host-key")
let second = try ProfileStore.create(name: "Second")
let third = try ProfileStore.create(name: "Third")
precondition(second.id != third.id)
ProfileStore.select(second)
let secondAccount = ProfileStore.credentialAccount("ankiweb-host-key")
precondition(ProfileStore.active == second)
precondition(ProfileStore.directory(for: second) != ProfileStore.directory(for: legacy))
ProfileStore.select(third)
precondition(ProfileStore.credentialAccount("ankiweb-host-key") != secondAccount)
precondition(ProfileStore.profiles.count == 3)
ProfileStore.select(legacy)
precondition(ProfileStore.credentialAccount("ankiweb-host-key") == "ankiweb-host-key")
print("Legacy profile paths, profile persistence and credential isolation passed.")
