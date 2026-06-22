import Foundation

/// Runtime feature flags backed by `UserDefaults.standard`, so a SwiftUI
/// `@AppStorage` Settings toggle and non-View code (services, data sources) read
/// the same value. Every flag defaults OFF → unchanged production behavior.
enum FeatureFlags {
    /// Cold-start cache: persist the camera list + thumbnails to disk and render
    /// the Cameras grid from that cache on launch (instead of a spinner + blank
    /// tiles), then refresh in place. OFF → today's live-loading behavior exactly.
    static let coldStartCacheKey = "coldStartCacheEnabled"
    static var coldStartCache: Bool { UserDefaults.standard.bool(forKey: coldStartCacheKey) }
}
