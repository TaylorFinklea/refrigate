import Foundation
import Observation

struct ServerProfile: Codable, Equatable, Sendable {
    var serverURL: URL
    var displayName: String
    var authMode: String

    var id: String { serverURL.absoluteString }
}

@Observable
@MainActor
final class ServerProfileStore {
    private let defaults: UserDefaults
    private let key = "dev.finklea.refrigate.activeServer"

    private(set) var active: ServerProfile?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: key),
           let profile = try? JSONDecoder().decode(ServerProfile.self, from: data) {
            self.active = profile
        }
    }

    func setActive(_ profile: ServerProfile) {
        active = profile
        if let data = try? JSONEncoder().encode(profile) {
            defaults.set(data, forKey: key)
        }
    }

    func clear() {
        active = nil
        defaults.removeObject(forKey: key)
    }
}
