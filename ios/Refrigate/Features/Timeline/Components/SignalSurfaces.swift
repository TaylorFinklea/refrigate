import SwiftUI

// Shared visual primitives for the redesign. Centralized so the component views
// reference one definition (no duplicate symbols, one place to tune).

// MARK: - Footage gradients (dark CCTV stand-ins)
//
// Snapshot/footage imagery is real dark video, so these stay dark in light mode
// too. Angles/stops match the design's inline gradients.

extension LinearGradient {
    /// EventRow dense thumbnail (150°, #262630 → #0f0f13).
    static let signalThumb = LinearGradient(
        colors: [Color(red: 0x26 / 255, green: 0x26 / 255, blue: 0x30 / 255),
                 Color(red: 0x0f / 255, green: 0x0f / 255, blue: 0x13 / 255)],
        startPoint: .topLeading, endPoint: .bottomTrailing)

    /// CameraTile snapshot (150°, #23232c → #0e0e12).
    static let signalTile = LinearGradient(
        colors: [Color(red: 0x23 / 255, green: 0x23 / 255, blue: 0x2c / 255),
                 Color(red: 0x0e / 255, green: 0x0e / 255, blue: 0x12 / 255)],
        startPoint: .topLeading, endPoint: .bottomTrailing)

    /// Live-glance tile (160°, #1d1d24 → #0f0f13).
    static let signalLiveTile = LinearGradient(
        colors: [Color(red: 0x1d / 255, green: 0x1d / 255, blue: 0x24 / 255),
                 Color(red: 0x0f / 255, green: 0x0f / 255, blue: 0x13 / 255)],
        startPoint: .topLeading, endPoint: .bottomTrailing)

    /// Filmstrip recorded cell, variant A (160°, #2c333f → #161a22).
    static let signalFilmA = LinearGradient(
        colors: [Color(red: 0x2c / 255, green: 0x33 / 255, blue: 0x3f / 255),
                 Color(red: 0x16 / 255, green: 0x1a / 255, blue: 0x22 / 255)],
        startPoint: .topLeading, endPoint: .bottomTrailing)

    /// Filmstrip recorded cell, variant B (160°, #30313c → #181820).
    static let signalFilmB = LinearGradient(
        colors: [Color(red: 0x30 / 255, green: 0x31 / 255, blue: 0x3c / 255),
                 Color(red: 0x18 / 255, green: 0x18 / 255, blue: 0x20 / 255)],
        startPoint: .topLeading, endPoint: .bottomTrailing)
}

extension RadialGradient {
    /// Full-bleed viewer background (radial, #232a37 → #0c0d11).
    static let signalViewer = RadialGradient(
        colors: [Color(red: 0x23 / 255, green: 0x2a / 255, blue: 0x37 / 255),
                 Color(red: 0x0c / 255, green: 0x0d / 255, blue: 0x11 / 255)],
        center: .init(x: 0.5, y: 0.28), startRadius: 0, endRadius: 360)
}

// MARK: - Glow dot

/// A status dot with an optional outer glow (live green, recording amber, etc.).
struct GlowDot: View {
    var color: Color
    var size: CGFloat = 6
    var glows: Bool = true

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: size, height: size)
            .shadow(color: glows ? color.opacity(0.9) : .clear,
                    radius: glows ? size * 0.7 : 0)
    }
}

// MARK: - 45° hatch (no-footage)

/// Diagonal hatch fill for "no footage" segments. Amber over a dark base in the
/// scrubber strip; the base/line color is caller-supplied.
struct HatchFill: View {
    var stripe: Color
    var base: Color
    var spacing: CGFloat = 6

    var body: some View {
        Canvas { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(base))
            let step = spacing
            var x = -size.height
            while x < size.width {
                var path = Path()
                path.move(to: CGPoint(x: x, y: size.height))
                path.addLine(to: CGPoint(x: x + size.height, y: 0))
                context.stroke(path, with: .color(stripe), lineWidth: step / 2)
                x += step
            }
        }
    }
}

// MARK: - Hairline

extension View {
    /// A 1px top hairline using the Signal hairline token.
    func signalTopHairline() -> some View {
        overlay(alignment: .top) {
            Rectangle().fill(Color.signalHairline).frame(height: 1)
        }
    }
}
