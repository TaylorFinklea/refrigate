import SwiftUI
import UIKit

// MARK: - Signal palette
//
// The "Signal × Track" redesign palette (HANDOFF.md). Dark is primary; light is
// the secondary theme. These are additive to the existing `ref*` tokens — the
// redesign surfaces use `signal*` so the two systems can coexist during
// migration. Footage/snapshot imagery stays dark in both themes (it's real
// video), so the gradient stand-ins are intentionally dark-only.

// Defined on the ShapeStyle/Color constrained extension so the leading-dot
// shorthand works in `.foregroundStyle(.signalFg)` / `.fill(.signalAccent)`
// AND as explicit `Color.signalFg` values (DetectionClass.color, .background)
// — one definition, no ambiguity.
extension ShapeStyle where Self == Color {
    static var signalBg: Color { Color(signalLight: 0xEFEFF2, dark: 0x0E0E11) }
    static var signalCard: Color { Color(signalLight: 0xFFFFFF, dark: 0x17171C) }
    static var signalElevated: Color { Color(signalLight: 0xFFFFFF, dark: 0x1F1F26) }
    static var signalFg: Color { Color(signalLight: 0x16161A, dark: 0xF4F4F6) }
    static var signalMuted: Color { Color(signalLight: 0x6E6E78, dark: 0x94949E) }
    /// Dimmer muted used for gap dashes, hour labels, secondary captions.
    static var signalMutedDim: Color { Color(signalLight: 0x8A8A92, dark: 0x7A7A82) }
    static var signalAccent: Color { Color(signalLight: 0x2F7BE0, dark: 0x5BA8FF) }
    static var signalDanger: Color { Color(signalLight: 0xDA3B3B, dark: 0xFF5C5C) }

    /// ~.09 dark / ~.08 light; close enough for a hairline.
    static var signalHairline: Color { Color(signalLight: 0x000000, dark: 0xFFFFFF).opacity(0.085) }

    /// Accent fill behind pills/selected chips.
    static var signalAccentBg: Color { Color.signalAccent.opacity(0.16) }

    // Detection-label colors (semantic, by class).
    static var signalPerson: Color { Color(signalLight: 0x2F7BE0, dark: 0x5BA8FF) }
    static var signalVehicle: Color { Color(signalLight: 0x8E5BD0, dark: 0xC792EA) }
    static var signalAnimal: Color { Color(signalLight: 0x1E9D57, dark: 0x46DD86) }

    // Status colors.
    static var signalLive: Color { Color(signalLight: 0x1E9D57, dark: 0x46DD86) }
    static var signalRecording: Color { Color(signalLight: 0xB07D08, dark: 0xF6C76B) }
}

private extension Color {
    /// Builds a dynamic color from two 0xRRGGBB hex values. Distinct label from
    /// the `ref` tokens' own initializer so the two files don't collide.
    init(signalLight light: UInt32, dark: UInt32) {
        self.init(UIColor { traits in
            traits.userInterfaceStyle == .dark ? UIColor(hex: dark) : UIColor(hex: light)
        })
    }
}

private extension UIColor {
    convenience init(hex: UInt32) {
        self.init(
            red: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1
        )
    }
}

// MARK: - Signal typography
//
// The mockups are pixel-specified (8–30pt) with SF Pro and SF Mono. The sizes
// match the design at the default text size, then scale with Dynamic Type via
// `UIFontMetrics` (relative to `.body`) with a cap so the pixel-tight layouts
// don't overflow at the largest accessibility sizes (most text is lineLimit(1)
// + truncating, so it degrades gracefully).

extension Font {
    /// Dynamic-Type-scaled SF Pro for the redesign's pixel-specified type.
    static func signal(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        scaled(.systemFont(ofSize: size, weight: weight.uiKit), base: size)
    }

    /// Dynamic-Type-scaled SF Mono for timestamps, scores, IDs.
    static func signalMono(_ size: CGFloat, _ weight: Font.Weight = .semibold) -> Font {
        scaled(.monospacedSystemFont(ofSize: size, weight: weight.uiKit), base: size)
    }

    /// Scales a fixed-size UIFont with Dynamic Type, capped at 1.6× the spec
    /// size so dense layouts stay intact.
    private static func scaled(_ font: UIFont, base: CGFloat) -> Font {
        Font(UIFontMetrics(forTextStyle: .body).scaledFont(for: font, maximumPointSize: base * 1.6))
    }
}

private extension Font.Weight {
    /// Bridges `Font.Weight` (not an enum) to `UIFont.Weight` for UIFontMetrics.
    var uiKit: UIFont.Weight {
        switch self {
        case .black: .black
        case .heavy: .heavy
        case .bold: .bold
        case .semibold: .semibold
        case .medium: .medium
        case .light: .light
        case .thin: .thin
        case .ultraLight: .ultraLight
        default: .regular
        }
    }
}
