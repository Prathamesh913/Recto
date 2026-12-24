import Foundation
import Testing
@testable import RectoCore

@Suite("App chrome themes")
struct AppThemeTests {
    private func luminance(_ hex: String) -> Double {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        guard cleaned.count == 6, let value = UInt32(cleaned, radix: 16) else { return 0 }
        let red = Double((value >> 16) & 0xFF) / 255
        let green = Double((value >> 8) & 0xFF) / 255
        let blue = Double(value & 0xFF) / 255
        func linear(_ channel: Double) -> Double {
            channel <= 0.03928 ? channel / 12.92 : pow((channel + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }

    private func contrast(_ first: String, _ second: String) -> Double {
        let a = luminance(first)
        let b = luminance(second)
        let lighter = max(a, b)
        let darker = min(a, b)
        return (lighter + 0.05) / (darker + 0.05)
    }

    @Test("Every app theme maps to a spec with balanced readable palette tokens")
    func palettesMeetContrast() {
        #expect(RectoAppThemeSpecs.all.map(\.theme) == RectoAppTheme.allCases)

        for theme in RectoAppTheme.allCases {
            let spec = RectoAppThemeSpecs.spec(for: theme)
            #expect(spec.theme == theme)
            #expect(spec.label == theme.label)
            #expect(!spec.label.isEmpty)
            #expect(spec.previewHexes.count == 4)
            #expect(spec.previewHexes.allSatisfy { $0.hasPrefix("#") && $0.count == 7 && Int($0.dropFirst(), radix: 16) != nil })

            for palette in [spec.light, spec.dark] {
                #expect(contrast(palette.textPrimaryHex, palette.bgPrimaryHex) >= 7)
                #expect(contrast(palette.textPrimaryHex, palette.bgElevatedHex) >= 7)
                #expect(contrast(palette.textSecondaryHex, palette.bgPrimaryHex) >= 4.5)
                #expect(contrast(palette.textSecondaryHex, palette.bgElevatedHex) >= 4.5)
                #expect(contrast(palette.accentHex, palette.bgPrimaryHex) >= 4.5)
                #expect(contrast(palette.accentHex, palette.bgElevatedHex) >= 4.5)
                #expect(contrast(palette.accentHex, palette.bgSubtleHex) >= 4.5)
                #expect(contrast(palette.onAccentHex, palette.accentHex) >= 4.5)
                #expect(contrast(palette.destructiveHex, palette.bgPrimaryHex) >= 4.5)
                #expect(contrast(palette.destructiveHex, palette.bgElevatedHex) >= 4.5)
            }
        }
    }
}
