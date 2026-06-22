import Testing
import Foundation
import os
import UserNotifications
@testable import Refrigate

@MainActor
@Suite struct PushManagerTests {
    // MARK: - Test doubles

    /// In-memory `PushSettingsStore` — no App Group / Keychain. `persistCount`
    /// lets tests assert the manager flushed its flag changes.
    @MainActor
    final class StubSettings: PushSettingsStore {
        var notificationsEnabled: Bool
        var registrationSecret: String
        var notifierURLString: String
        private(set) var persistCount = 0

        init(
            notificationsEnabled: Bool = false,
            registrationSecret: String = "s3cret",
            notifierURLString: String = "https://frig.example.com/notifier"
        ) {
            self.notificationsEnabled = notificationsEnabled
            self.registrationSecret = registrationSecret
            self.notifierURLString = notifierURLString
        }

        var notifierURL: URL? {
            let trimmed = notifierURLString.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, let url = URL(string: trimmed), url.scheme != nil else {
                return nil
            }
            return url
        }

        func persist() { persistCount += 1 }
    }

    /// Records register/deregister calls and replays a scripted result.
    /// `Sendable` via a lock, mirroring `MockHTTPSession`.
    final class StubRegistrar: DeviceRegistering, @unchecked Sendable {
        struct Call: Sendable, Equatable {
            let kind: String
            let token: String
            let environment: String?
            let url: URL
            let secret: String
        }

        private struct State {
            var calls: [Call] = []
        }

        private let state = OSAllocatedUnfairLock(initialState: State())
        private let registerError: Error?
        private let deregisterError: Error?

        init(registerError: Error? = nil, deregisterError: Error? = nil) {
            self.registerError = registerError
            self.deregisterError = deregisterError
        }

        var calls: [Call] { state.withLock { $0.calls } }

        func register(token: String, environment: String, notifierURL: URL, secret: String) async throws {
            state.withLock {
                $0.calls.append(Call(kind: "register", token: token, environment: environment, url: notifierURL, secret: secret))
            }
            if let registerError { throw registerError }
        }

        func deregister(token: String, notifierURL: URL, secret: String) async throws {
            state.withLock {
                $0.calls.append(Call(kind: "deregister", token: token, environment: nil, url: notifierURL, secret: secret))
            }
            if let deregisterError { throw deregisterError }
        }
    }

    @MainActor
    final class StubAuthority: NotificationAuthorityProviding {
        private(set) var requestCount = 0
        var grantResult: Bool
        var requestError: Error?
        var status: UNAuthorizationStatus

        init(grantResult: Bool = true, requestError: Error? = nil, status: UNAuthorizationStatus = .authorized) {
            self.grantResult = grantResult
            self.requestError = requestError
            self.status = status
        }

        func requestAuthorization(options: UNAuthorizationOptions) async throws -> Bool {
            requestCount += 1
            if let requestError { throw requestError }
            return grantResult
        }

        func currentAuthorizationStatus() async -> UNAuthorizationStatus { status }
    }

    @MainActor
    final class StubRemoteRegistrar: RemoteNotificationRegistrar {
        private(set) var registerCount = 0
        func registerForRemoteNotifications() { registerCount += 1 }
    }

    private struct AuthError: Error {}

    private func makeManager(
        settings: StubSettings,
        client: StubRegistrar = StubRegistrar(),
        authority: StubAuthority = StubAuthority(),
        registrar: StubRemoteRegistrar = StubRemoteRegistrar()
    ) -> PushManager {
        PushManager(settings: settings, client: client, authority: authority, registrar: registrar)
    }

    // MARK: - enableNotifications

    @Test func enableNotificationsGrantedPersistsAndRegisters() async {
        let settings = StubSettings(notificationsEnabled: false)
        let authority = StubAuthority(grantResult: true)
        let registrar = StubRemoteRegistrar()
        let pm = makeManager(settings: settings, authority: authority, registrar: registrar)

        await pm.enableNotifications()

        #expect(authority.requestCount == 1)
        #expect(settings.notificationsEnabled)
        #expect(settings.persistCount == 1)
        #expect(registrar.registerCount == 1)
        #expect(pm.status == .requesting)
    }

    @Test func enableNotificationsDeniedDisablesAndDoesNotRegister() async {
        let settings = StubSettings(notificationsEnabled: false)
        let authority = StubAuthority(grantResult: false)
        let registrar = StubRemoteRegistrar()
        let pm = makeManager(settings: settings, authority: authority, registrar: registrar)

        await pm.enableNotifications()

        #expect(!settings.notificationsEnabled)
        #expect(settings.persistCount == 1)
        #expect(registrar.registerCount == 0)
        #expect(pm.status == .denied)
    }

    @Test func enableNotificationsThrowsSurfacesFailureAndStaysDenied() async {
        let settings = StubSettings(notificationsEnabled: false)
        let authority = StubAuthority(requestError: AuthError())
        let registrar = StubRemoteRegistrar()
        let pm = makeManager(settings: settings, authority: authority, registrar: registrar)

        await pm.enableNotifications()

        // requestAuthorization() returns false on throw, so enable treats it as denied.
        #expect(!settings.notificationsEnabled)
        #expect(registrar.registerCount == 0)
        // The thrown error sets .failed first; the denial branch then overwrites to .denied.
        #expect(pm.status == .denied)
    }

    // MARK: - syncIfEnabled

    @Test func syncIfEnabledWhenDisabledSetsDisabled() async {
        let settings = StubSettings(notificationsEnabled: false)
        let registrar = StubRemoteRegistrar()
        let pm = makeManager(settings: settings, registrar: registrar)

        await pm.syncIfEnabled()

        #expect(pm.status == .disabled)
        #expect(registrar.registerCount == 0)
    }

    @Test func syncIfEnabledAuthorizedReRegisters() async {
        let settings = StubSettings(notificationsEnabled: true)
        let authority = StubAuthority(status: .authorized)
        let registrar = StubRemoteRegistrar()
        let pm = makeManager(settings: settings, authority: authority, registrar: registrar)

        await pm.syncIfEnabled()

        #expect(pm.status == .requesting)
        #expect(registrar.registerCount == 1)
        #expect(settings.notificationsEnabled)
    }

    @Test func syncIfEnabledRevokedOutOfBandCorrectsPersistedFlag() async {
        let settings = StubSettings(notificationsEnabled: true)
        let authority = StubAuthority(status: .denied)
        let registrar = StubRemoteRegistrar()
        let pm = makeManager(settings: settings, authority: authority, registrar: registrar)

        await pm.syncIfEnabled()

        #expect(!settings.notificationsEnabled)
        #expect(settings.persistCount == 1)
        #expect(pm.status == .denied)
        #expect(registrar.registerCount == 0)
    }

    // MARK: - handleDeviceToken

    @Test func handleDeviceTokenHexEncodesAndRegisters() async {
        let settings = StubSettings(notificationsEnabled: true, registrationSecret: "s3cret")
        let client = StubRegistrar()
        let pm = makeManager(settings: settings, client: client)

        pm.handleDeviceToken(Data([0x00, 0x0f, 0xab, 0xff]))
        await pm.registrationTask?.value

        #expect(pm.deviceToken == "000fabff")
        let call = client.calls.first
        #expect(call?.kind == "register")
        #expect(call?.token == "000fabff")
        #expect(call?.secret == "s3cret")
        #expect(pm.status == .registered)
    }

    @Test func handleDeviceTokenWithEmptySecretDoesNotPost() async {
        let settings = StubSettings(notificationsEnabled: true, registrationSecret: "")
        let client = StubRegistrar()
        let pm = makeManager(settings: settings, client: client)

        pm.handleDeviceToken(Data([0x01, 0x02]))
        await pm.registrationTask?.value

        #expect(pm.deviceToken == "0102")
        #expect(client.calls.isEmpty)
    }

    @Test func handleDeviceTokenSurfacesUnauthorized() async {
        let settings = StubSettings(notificationsEnabled: true)
        let client = StubRegistrar(registerError: PushRegistrationError.unauthorized)
        let pm = makeManager(settings: settings, client: client)

        pm.handleDeviceToken(Data([0xab]))
        await pm.registrationTask?.value

        #expect(pm.status == .failed("The notifier rejected the registration secret."))
    }

    // MARK: - retryIfPending

    @Test func retryIfPendingWithoutTokenDoesNothing() async {
        let settings = StubSettings(notificationsEnabled: true)
        let client = StubRegistrar()
        let pm = makeManager(settings: settings, client: client)

        pm.retryIfPending()
        await pm.registrationTask?.value

        #expect(pm.registrationTask == nil)
        #expect(client.calls.isEmpty)
    }

    @Test func retryIfPendingEmptySecretGuardsOut() async {
        let settings = StubSettings(notificationsEnabled: true, registrationSecret: "")
        let client = StubRegistrar()
        let pm = makeManager(settings: settings, client: client)

        pm.handleDeviceToken(Data([0xab]))
        await pm.registrationTask?.value
        #expect(client.calls.isEmpty)

        pm.retryIfPending()
        await pm.registrationTask?.value
        #expect(client.calls.isEmpty)
    }

    @Test func retryIfPendingRegistersWhenConfigured() async {
        let settings = StubSettings(notificationsEnabled: true, registrationSecret: "s3cret")
        let client = StubRegistrar()
        let pm = makeManager(settings: settings, client: client)

        pm.handleDeviceToken(Data([0xab]))
        await pm.registrationTask?.value
        #expect(client.calls.count == 1)
        #expect(pm.status == .registered)

        // Already .registered → retry short-circuits and does not POST again.
        pm.retryIfPending()
        await pm.registrationTask?.value
        #expect(client.calls.count == 1)
    }

    @Test func retryIfPendingRegistersAfterPreviousFailure() async {
        let settings = StubSettings(notificationsEnabled: true, registrationSecret: "s3cret")
        let client = StubRegistrar(registerError: PushRegistrationError.unauthorized)
        let pm = makeManager(settings: settings, client: client)

        pm.handleDeviceToken(Data([0xab]))
        await pm.registrationTask?.value
        #expect(client.calls.count == 1)
        if case .failed = pm.status {} else {
            Issue.record("expected .failed status after unauthorized register")
        }

        // Status is .failed (not .registered) → retry re-drives registration.
        pm.retryIfPending()
        await pm.registrationTask?.value
        #expect(client.calls.count == 2)
    }

    // MARK: - deregister

    @Test func deregisterSuccessDisables() async {
        let settings = StubSettings(notificationsEnabled: true, registrationSecret: "s3cret")
        let client = StubRegistrar()
        let pm = makeManager(settings: settings, client: client)

        pm.handleDeviceToken(Data([0xab]))
        await pm.registrationTask?.value

        await pm.deregister()

        #expect(!settings.notificationsEnabled)
        #expect(pm.status == .disabled)
        let deregisterCall = client.calls.first { $0.kind == "deregister" }
        #expect(deregisterCall?.token == "ab")
    }

    @Test func deregisterWithoutTokenJustDisables() async {
        let settings = StubSettings(notificationsEnabled: true)
        let client = StubRegistrar()
        let pm = makeManager(settings: settings, client: client)

        await pm.deregister()

        #expect(!settings.notificationsEnabled)
        #expect(settings.persistCount >= 1)
        #expect(pm.status == .disabled)
        #expect(client.calls.isEmpty)
    }

    @Test func deregisterUnauthorizedSurfacesFailure() async {
        let settings = StubSettings(notificationsEnabled: true, registrationSecret: "s3cret")
        let client = StubRegistrar(deregisterError: PushRegistrationError.unauthorized)
        let pm = makeManager(settings: settings, client: client)

        pm.handleDeviceToken(Data([0xab]))
        await pm.registrationTask?.value

        await pm.deregister()

        #expect(pm.status == .failed("The notifier rejected the registration secret."))
    }

    @Test func deregisterTransportFailureSurfacesRetryablyFailure() async {
        let settings = StubSettings(notificationsEnabled: true, registrationSecret: "s3cret")
        let client = StubRegistrar(deregisterError: PushRegistrationError.transport)
        let pm = makeManager(settings: settings, client: client)

        pm.handleDeviceToken(Data([0xab]))
        await pm.registrationTask?.value

        await pm.deregister()

        #expect(pm.status == .failed("Couldn't tell the notifier to stop. Try again."))
    }
}
