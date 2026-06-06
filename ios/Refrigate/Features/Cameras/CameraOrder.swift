import Foundation

struct CameraOrder: Equatable, Sendable {
    static let empty = CameraOrder(names: [])

    let names: [String]

    init(names: [String]) {
        self.names = Self.unique(names)
    }

    static func storedValue(_ rawValue: String) -> CameraOrder {
        guard let data = rawValue.data(using: .utf8),
              let names = try? JSONDecoder().decode([String].self, from: data)
        else { return .empty }

        return CameraOrder(names: names)
    }

    var rawValue: String {
        guard let data = try? JSONEncoder().encode(names),
              let rawValue = String(data: data, encoding: .utf8)
        else { return "[]" }

        return rawValue
    }

    func ordered(_ cameras: [Camera]) -> [Camera] {
        let camerasByName = cameras.reduce(into: [String: Camera]()) { result, camera in
            result[camera.name] = result[camera.name] ?? camera
        }

        var used = Set<String>()
        var orderedCameras = names.compactMap { name -> Camera? in
            guard let camera = camerasByName[name], used.insert(name).inserted else { return nil }
            return camera
        }

        orderedCameras.append(contentsOf: cameras.filter { used.insert($0.name).inserted })
        return orderedCameras
    }

    func moving(_ cameras: [Camera], fromOffsets source: IndexSet, toOffset destination: Int) -> CameraOrder {
        var currentNames = ordered(cameras).map(\.name)
        let sourceIndexes = source.filter { currentNames.indices.contains($0) }.sorted()
        guard !sourceIndexes.isEmpty else { return CameraOrder(names: currentNames) }

        let movedNames = sourceIndexes.map { currentNames[$0] }
        for index in sourceIndexes.reversed() {
            currentNames.remove(at: index)
        }

        let removedBeforeDestination = sourceIndexes.filter { $0 < destination }.count
        let insertionIndex = min(max(destination - removedBeforeDestination, 0), currentNames.count)
        currentNames.insert(contentsOf: movedNames, at: insertionIndex)
        return CameraOrder(names: currentNames)
    }

    private static func unique(_ names: [String]) -> [String] {
        var used = Set<String>()
        return names.filter { used.insert($0).inserted }
    }
}
