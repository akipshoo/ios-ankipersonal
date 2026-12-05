public import Foundation

public struct AnkiProfile: Codable, Sendable, Identifiable, Equatable {
    public let id: String
    public var name: String
    public init(id: String, name: String) { self.id = id; self.name = name }
}

public enum ProfileStore {
    public static var profiles: [AnkiProfile] {
        guard let data = UserDefaults.standard.data(forKey: "ankiProfiles"),
              let saved = try? JSONDecoder().decode([AnkiProfile].self, from: data),
              !saved.isEmpty else {
            return [AnkiProfile(id: "default", name: "Default")]
        }
        return saved
    }
    public static var active: AnkiProfile {
        let id = UserDefaults.standard.string(forKey: "activeAnkiProfile") ?? "default"
        return profiles.first(where: { $0.id == id }) ?? profiles[0]
    }
    public static func select(_ profile: AnkiProfile) {
        UserDefaults.standard.set(profile.id, forKey: "activeAnkiProfile")
    }
    public static func create(name: String) throws -> AnkiProfile {
        let profile = AnkiProfile(id: UUID().uuidString, name: name)
        var saved = profiles
        saved.append(profile)
        UserDefaults.standard.set(try JSONEncoder().encode(saved), forKey: "ankiProfiles")
        return profile
    }
    public static func directory(for profile: AnkiProfile) -> URL {
        let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("AnkiCollection", isDirectory: true)
        // Keep the existing collection and login in place for the default profile.
        if profile.id == "default" { return root }
        return root.appendingPathComponent("Profiles", isDirectory: true)
            .appendingPathComponent(profile.id, isDirectory: true)
    }
    public static func credentialAccount(_ account: String) -> String {
        active.id == "default" ? account : "\(account).\(active.id)"
    }
}
