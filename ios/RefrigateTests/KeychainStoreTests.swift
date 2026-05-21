import Testing
import Foundation
@testable import Refrigate

@Suite(.serialized) struct KeychainStoreTests {

    private func uniqueStore() -> KeychainStore {
        KeychainStore(service: "dev.finklea.refrigate.tests.\(UUID().uuidString)")
    }

    @Test func roundtripsBearerToken() throws {
        let store = uniqueStore()
        let serverID = "https://frigate.example.com"

        try store.save(.bearer("token-abc"), for: serverID)
        let loaded = try store.load(for: serverID)

        #expect(loaded == .bearer("token-abc"))

        try store.clear(for: serverID)
        #expect(try store.load(for: serverID) == nil)
    }

    @Test func roundtripsBasicCredentials() throws {
        let store = uniqueStore()
        let serverID = "https://frigate.lan"

        try store.save(.basic(username: "admin", password: "p@ss"), for: serverID)
        let loaded = try store.load(for: serverID)

        #expect(loaded == .basic(username: "admin", password: "p@ss"))
    }

    @Test func returnsNilForUnknownServer() throws {
        let store = uniqueStore()
        #expect(try store.load(for: "https://unknown") == nil)
    }
}
