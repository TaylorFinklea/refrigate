import Testing
import Foundation
@testable import Refrigate

@MainActor
@Suite struct ConnectionViewModelTests {

    @Test func detectAuthAdvancesToCredentialsStepWhenJWTRequired() async {
        let session = MockHTTPSession.status(401)
        let vm = ConnectionViewModel(
            session: session,
            profileStore: ServerProfileStore(defaults: ephemeralDefaults()),
            keychain: KeychainStore(service: "test.\(UUID().uuidString)")
        )
        vm.serverURLText = "https://frigate.lan"

        await vm.probe()

        #expect(vm.step == .credentials(.jwt))
        #expect(vm.errorMessage == nil)
    }

    @Test func probeFailsOnInvalidURL() async {
        let vm = ConnectionViewModel(
            session: MockHTTPSession.ok(json: "{}"),
            profileStore: ServerProfileStore(defaults: ephemeralDefaults()),
            keychain: KeychainStore(service: "test.\(UUID().uuidString)")
        )
        vm.serverURLText = "not a url"

        await vm.probe()

        #expect(vm.step == .url)
        #expect(vm.errorMessage != nil)
    }

    @Test func detectingNoAuthSavesProfileAndCompletesImmediately() async {
        let json = #"{"version":"0.14.0","cameras":{},"auth":{"enabled":false}}"#
        let session = MockHTTPSession.ok(json: json)
        let store = ServerProfileStore(defaults: ephemeralDefaults())
        let vm = ConnectionViewModel(
            session: session,
            profileStore: store,
            keychain: KeychainStore(service: "test.\(UUID().uuidString)")
        )
        vm.serverURLText = "https://frigate.lan"

        await vm.probe()

        #expect(vm.step == .done)
        #expect(store.active?.serverURL.absoluteString == "https://frigate.lan")
        #expect(store.active?.authMode == "none")
    }

    @Test func jwtLoginCallsApiLoginAndStoresFrigateLoginCredential() async {
        // /api/config -> 401 (auth required), /api/login -> 200 with Set-Cookie.
        let session = MockHTTPSession { request in
            switch request.url?.path {
            case "/api/config":
                let response = HTTPURLResponse(
                    url: request.url!,
                    statusCode: 401,
                    httpVersion: "HTTP/2",
                    headerFields: nil
                )!
                return (Data(), response)
            case "/api/login":
                let response = HTTPURLResponse(
                    url: request.url!,
                    statusCode: 200,
                    httpVersion: "HTTP/2",
                    headerFields: ["Set-Cookie": "frigate_token=jwt-xyz; HttpOnly"]
                )!
                return (Data("{}".utf8), response)
            default:
                let response = HTTPURLResponse(url: request.url!, statusCode: 404, httpVersion: "HTTP/2", headerFields: nil)!
                return (Data(), response)
            }
        }
        let store = ServerProfileStore(defaults: ephemeralDefaults())
        let keychain = KeychainStore(service: "test.\(UUID().uuidString)")
        let vm = ConnectionViewModel(session: session, profileStore: store, keychain: keychain)
        vm.serverURLText = "https://frigate.lan"

        await vm.probe()
        #expect(vm.step == .credentials(.jwt))

        vm.username = "taylor"
        vm.password = "secret"
        await vm.submitCredentials()

        #expect(vm.step == .done)
        #expect(vm.errorMessage == nil)
        let stored = try? keychain.load(for: "https://frigate.lan")
        #expect(stored == .frigateLogin(username: "taylor", password: "secret"))
    }

    @Test func basicAuthCredentialsAreVerifiedBeforePersisting() async {
        let session = MockHTTPSession { request in
            if request.value(forHTTPHeaderField: "Authorization") == nil {
                let response = HTTPURLResponse(
                    url: request.url!,
                    statusCode: 401,
                    httpVersion: "HTTP/2",
                    headerFields: ["WWW-Authenticate": #"Basic realm="frigate""#]
                )!
                return (Data(), response)
            }
            let body = #"{"version":"0.14.0","cameras":{},"auth":{"enabled":false}}"#
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 200,
                httpVersion: "HTTP/2",
                headerFields: nil
            )!
            return (body.data(using: .utf8)!, response)
        }
        let store = ServerProfileStore(defaults: ephemeralDefaults())
        let keychain = KeychainStore(service: "test.\(UUID().uuidString)")
        let vm = ConnectionViewModel(session: session, profileStore: store, keychain: keychain)
        vm.serverURLText = "https://frigate.lan"

        await vm.probe()
        #expect(vm.step == .credentials(.basic))

        vm.username = "admin"
        vm.password = "secret"
        await vm.submitCredentials()

        #expect(vm.step == .done)
        let stored = try? keychain.load(for: "https://frigate.lan")
        #expect(stored == .basic(username: "admin", password: "secret"))
    }
}

@MainActor
private func ephemeralDefaults() -> UserDefaults {
    let name = "test.\(UUID().uuidString)"
    return UserDefaults(suiteName: name)!
}
