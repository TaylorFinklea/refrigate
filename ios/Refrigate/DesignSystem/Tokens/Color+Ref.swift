import SwiftUI

extension Color {
    static let refSurface = Color(light: .white, dark: Color(red: 0.07, green: 0.07, blue: 0.08))
    static let refSurfaceElevated = Color(light: Color(white: 0.97), dark: Color(red: 0.12, green: 0.12, blue: 0.14))
    static let refForeground = Color(light: .black, dark: .white)
    static let refForegroundMuted = Color(light: Color(white: 0.45), dark: Color(white: 0.65))
    static let refAccent = Color(light: Color(red: 0.0, green: 0.48, blue: 1.0), dark: Color(red: 0.39, green: 0.71, blue: 1.0))
    static let refDanger = Color(light: Color(red: 0.85, green: 0.16, blue: 0.18), dark: Color(red: 1.0, green: 0.4, blue: 0.4))
    static let refSuccess = Color(light: Color(red: 0.13, green: 0.55, blue: 0.13), dark: Color(red: 0.43, green: 0.82, blue: 0.43))
}

private extension Color {
    init(light: Color, dark: Color) {
        self.init(UIColor { traits in
            traits.userInterfaceStyle == .dark ? UIColor(dark) : UIColor(light)
        })
    }
}
