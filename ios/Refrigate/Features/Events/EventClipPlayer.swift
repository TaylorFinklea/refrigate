import AVFoundation
import Foundation

/// Builds an AVPlayer for an event clip MP4. AVPlayer doesn't share
/// HTTPCookieStorage.shared, so the frigate_token cookie is forwarded
/// explicitly via the asset's HTTP headers (same technique as HLSPlayer).
enum EventClipPlayer {
    static func make(clipURL: URL) -> AVPlayer {
        let cookieHeader = HTTPCookieStorage.shared.cookies(for: clipURL)?
            .map { "\($0.name)=\($0.value)" }
            .joined(separator: "; ")
        var headers: [String: String] = [:]
        if let cookieHeader, !cookieHeader.isEmpty {
            headers["Cookie"] = cookieHeader
        }
        let asset = AVURLAsset(
            url: clipURL,
            options: ["AVURLAssetHTTPHeaderFieldsKey": headers]
        )
        let item = AVPlayerItem(asset: asset)
        return AVPlayer(playerItem: item)
    }
}
