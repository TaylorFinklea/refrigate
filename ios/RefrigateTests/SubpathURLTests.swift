import Foundation
import Testing
@testable import Refrigate

/// `resolveFrigateURL` must preserve a reverse-proxy base path while staying
/// byte-identical to the old `URL(string:relativeTo:)` for non-subpath bases.
@Suite struct SubpathURLTests {
    @Test func noSubpathIsByteIdentical() {
        let base = URL(string: "https://host")!
        #expect(resolveFrigateURL("/api/config", against: base)?.absoluteString == "https://host/api/config")
    }

    @Test func trailingSlashBaseIsByteIdentical() {
        let base = URL(string: "https://host/")!
        #expect(resolveFrigateURL("/api/config", against: base)?.absoluteString == "https://host/api/config")
    }

    @Test func subpathBasePreservesPrefix() {
        let base = URL(string: "https://host/frigate")!
        #expect(resolveFrigateURL("/api/config", against: base)?.absoluteString == "https://host/frigate/api/config")
    }

    @Test func subpathWithTrailingSlashPreservesPrefix() {
        let base = URL(string: "https://host/frigate/")!
        #expect(resolveFrigateURL("/api/config", against: base)?.absoluteString == "https://host/frigate/api/config")
    }

    @Test func subpathPreservesQuery() {
        let base = URL(string: "https://host/frigate")!
        let url = resolveFrigateURL("/api/front/recordings?after=1&before=2", against: base)
        #expect(url?.absoluteString == "https://host/frigate/api/front/recordings?after=1&before=2")
    }

    @Test func queryByteIdenticalWithoutSubpath() {
        let base = URL(string: "https://host")!
        let url = resolveFrigateURL("/api/front/recordings?after=1&before=2", against: base)
        #expect(url?.absoluteString == "https://host/api/front/recordings?after=1&before=2")
    }

    @Test func vodPathPreservesSubpath() {
        let base = URL(string: "https://host/frigate")!
        let url = resolveFrigateURL("/vod/front/start/100/end/200/index.m3u8", against: base)
        #expect(url?.absoluteString == "https://host/frigate/vod/front/start/100/end/200/index.m3u8")
    }
}
