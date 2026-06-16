import Foundation

/// Translates a thrown `FrigateError` into copy users can act on, so every
/// screen producing the "we couldn't reach Frigate" outcome says it the same
/// way. Used by the timeline / cameras containers (and mirrored by the
/// connection / credential view models).
func friendlyMessage(for error: Error) -> String {
    if let frigate = error as? FrigateError {
        switch frigate {
        case .invalidURL: return "Invalid server URL — fix it in Settings."
        case .transport: return "Couldn't reach Frigate. Check your network and the server URL in Settings."
        case .http(let status, _): return "Frigate returned HTTP \(status)."
        case .unauthorized: return "Frigate rejected the saved credentials. Update them in Settings."
        case .notFound: return "Frigate didn't recognize the request."
        case .decoding: return "Frigate returned an unexpected response."
        }
    }
    return error.localizedDescription
}
