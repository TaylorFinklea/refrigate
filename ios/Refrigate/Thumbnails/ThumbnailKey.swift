import Foundation

/// Identifies a thumbnail target. Currently just the camera name, but expressed
/// as a struct so we can grow it later (size variants, etc.) without breaking
/// the ThumbnailService surface.
struct ThumbnailKey: Hashable, Sendable {
    let camera: String
}
