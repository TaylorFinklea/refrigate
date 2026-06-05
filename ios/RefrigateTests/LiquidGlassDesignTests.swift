import SwiftUI
import Testing
@testable import Refrigate

@MainActor
@Suite struct LiquidGlassDesignTests {
    @Test func sharedGlassModifiersBuild() {
        let card = Text("Status")
            .padding()
            .refGlassCard(cornerRadius: 12)
        let chip = Text("person")
            .padding()
            .refGlassCapsule(tint: .refAccent)
        let overlay = Text("Live Stream Unavailable")
            .padding()
            .refGlassOverlay(cornerRadius: 8)
        let primaryButton = Button("Retry") {}
            .refPrimaryActionButtonStyle()
        let secondaryButton = Button("Show Snapshot") {}
            .refSecondaryActionButtonStyle()

        #expect(String(describing: type(of: card)).isEmpty == false)
        #expect(String(describing: type(of: chip)).isEmpty == false)
        #expect(String(describing: type(of: overlay)).isEmpty == false)
        #expect(String(describing: type(of: primaryButton)).isEmpty == false)
        #expect(String(describing: type(of: secondaryButton)).isEmpty == false)
    }

    @Test func glassGroupBuilds() {
        let group = RefGlassGroup {
            HStack {
                RefChip(text: "person")
                RefChip(text: "dog")
            }
        }

        #expect(String(describing: type(of: group)).isEmpty == false)
    }
}
