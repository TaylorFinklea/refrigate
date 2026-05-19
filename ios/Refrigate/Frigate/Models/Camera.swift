import Foundation

struct Camera: Equatable, Identifiable, Sendable {
    var id: String { name }
    let name: String
    let enabled: Bool
    let trackedObjects: [String]
    let hasAudio: Bool
}
