import Testing
import Foundation
@testable import Refrigate

@MainActor
@Suite struct SignOutCookieTests {
    private func cookie(domain: String) throws -> HTTPCookie {
        try #require(HTTPCookie(properties: [
            .domain: domain, .path: "/", .name: "frigate_token", .value: "jwt-xyz",
        ]))
    }

    // The host-matching is the non-trivial part of the sign-out cookie clear
    // (clearCookies itself just iterates HTTPCookieStorage and deletes matches).
    // Tested directly so it's deterministic, not dependent on the process-shared
    // cookie store the test bundle doesn't reliably populate.

    @Test func matchesExactHost() throws {
        let c = try cookie(domain: "frig.finklea.ninja")
        #expect(RootView.cookie(c, matchesHost: "frig.finklea.ninja"))
    }

    @Test func doesNotMatchUnrelatedHost() throws {
        let c = try cookie(domain: "frig.finklea.ninja")
        #expect(!RootView.cookie(c, matchesHost: "other.example.com"))
    }

    @Test func matchesLeadingDotParentDomainForSubdomain() throws {
        let c = try cookie(domain: ".finklea.ninja")
        #expect(RootView.cookie(c, matchesHost: "frig.finklea.ninja"))
        #expect(RootView.cookie(c, matchesHost: "finklea.ninja"))
    }

    @Test func leadingDotParentDoesNotMatchLookalikeHost() throws {
        // ".finklea.ninja" must not match "notfinklea.ninja".
        let c = try cookie(domain: ".finklea.ninja")
        #expect(!RootView.cookie(c, matchesHost: "notfinklea.ninja"))
    }

    @Test func matchesIPLiteralHost() throws {
        let c = try cookie(domain: "192.168.1.42")
        #expect(RootView.cookie(c, matchesHost: "192.168.1.42"))
        #expect(!RootView.cookie(c, matchesHost: "192.168.1.43"))
    }
}
