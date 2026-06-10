import SwiftUI

enum CameraBrowserLayout: String, CaseIterable, Identifiable {
    case list
    case compactGrid
    case largeGrid

    var id: Self { self }

    var title: String {
        switch self {
        case .list: "List"
        case .compactGrid: "Grid"
        case .largeGrid: "Large"
        }
    }

    var systemImage: String {
        switch self {
        case .list: "list.bullet"
        case .compactGrid: "square.grid.2x2"
        case .largeGrid: "rectangle.grid.1x2"
        }
    }

    var isGrid: Bool {
        self != .list
    }

    static func storedValue(_ rawValue: String) -> CameraBrowserLayout {
        CameraBrowserLayout(rawValue: rawValue) ?? .list
    }

    func gridColumnCount(horizontalSizeClass: UserInterfaceSizeClass?) -> Int {
        gridColumnCount(horizontalSizeClass: horizontalSizeClass, availableWidth: nil)
    }

    func gridColumnCount(horizontalSizeClass: UserInterfaceSizeClass?, availableWidth: CGFloat?) -> Int {
        switch self {
        case .list, .largeGrid:
            return 1
        case .compactGrid:
            guard horizontalSizeClass == .regular else { return 2 }
            guard let availableWidth else { return 3 }
            return availableWidth >= 900 ? 4 : 3
        }
    }
}
