import Foundation
import SwiftUI
import UIKit
import RectoCore

/// Active app chrome palette. Dynamic UIKit colors resolve through this value
/// so light/dark variants stay correct for every theme. Locking keeps reads
/// from dynamic color providers safe while Settings changes the selection.
enum RectoThemeRuntime {
    private static let lock = NSLock()
    private nonisolated(unsafe) static var theme: RectoAppTheme = .terracotta

    static var current: RectoAppTheme {
        lock.lock()
        defer { lock.unlock() }
        return theme
    }

    static func set(_ newTheme: RectoAppTheme) {
        lock.lock()
        theme = newTheme
        lock.unlock()
    }
}

extension RectoChromePalette {
    static func resolved(for traits: UITraitCollection) -> RectoChromePalette {
        RectoAppThemeSpecs.spec(for: RectoThemeRuntime.current)
            .palette(isDark: traits.userInterfaceStyle == .dark)
    }
}

// MARK: - Hex colors

extension UIColor {
    convenience init(hex: String, alpha: CGFloat = 1) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var value: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&value)
        let r, g, b: CGFloat
        if cleaned.count == 8 {
            r = CGFloat((value >> 24) & 0xFF) / 255
            g = CGFloat((value >> 16) & 0xFF) / 255
            b = CGFloat((value >> 8) & 0xFF) / 255
        } else {
            r = CGFloat((value >> 16) & 0xFF) / 255
            g = CGFloat((value >> 8) & 0xFF) / 255
            b = CGFloat(value & 0xFF) / 255
        }
        self.init(red: r, green: g, blue: b, alpha: alpha)
    }
}

extension Color {
    init(hex: String, alpha: Double = 1) {
        self.init(uiColor: UIColor(hex: hex, alpha: CGFloat(alpha)))
    }

    static func dynamic(light: UIColor, dark: UIColor) -> Color {
        Color(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark ? dark : light
        })
    }
}

enum RectoColors {
    private static func chromeColor(_ keyPath: KeyPath<RectoChromePalette, String>) -> Color {
        Color(uiColor: chromeUIColor(keyPath))
    }

    private static func chromeUIColor(_ keyPath: KeyPath<RectoChromePalette, String>) -> UIColor {
        UIColor { traits in
            let palette = RectoChromePalette.resolved(for: traits)
            return UIColor(hex: palette[keyPath: keyPath])
        }
    }

    static let bgPrimary = chromeColor(\.bgPrimaryHex)
    static let bgElevated = chromeColor(\.bgElevatedHex)
    static let bgSubtle = chromeColor(\.bgSubtleHex)
    static let textPrimary = chromeColor(\.textPrimaryHex)
    static let textSecondary = chromeColor(\.textSecondaryHex)
    static let hairline = Color(uiColor: UIColor { traits in
        let palette = RectoChromePalette.resolved(for: traits)
        return UIColor(hex: palette.textPrimaryHex)
            .withAlphaComponent(traits.userInterfaceStyle == .dark ? 0.10 : 0.08)
    })
    static let accent = chromeColor(\.accentHex)
    static let destructive = chromeColor(\.destructiveHex)

    // Reading status markers used by the Reel, status tabs and scrubber.
    // These are shape/marker colors and meet the 3:1 non-text contrast bar.
    static let statusReading = accent
    static let statusUnread = Color.dynamic(
        light: UIColor(hex: "#B07F25"),
        dark: UIColor(hex: "#D7B25E")
    )
    static let statusFinished = Color.dynamic(
        light: UIColor(hex: "#748C66"),
        dark: UIColor(hex: "#96AF84")
    )

    // Text-safe status colors (>=4.5:1 on light and dark chrome surfaces).
    static let statusInkReading = accent
    static let statusInkUnread = Color.dynamic(
        light: UIColor(hex: "#8A6415"),
        dark: UIColor(hex: "#D7B25E")
    )
    static let statusInkFinished = Color.dynamic(
        light: UIColor(hex: "#526A47"),
        dark: UIColor(hex: "#96AF84")
    )

    /// Foreground placed on a solid `textPrimary` fill.
    static let invertedText = bgPrimary

    /// Foreground placed on a solid `accent` fill (e.g. the primary button).
    static let onAccent = chromeColor(\.onAccentHex)

    static var accentUIColor: UIColor { chromeUIColor(\.accentHex) }
}

// MARK: - Reading theme helpers

extension ReadingThemeSpec {
    var backgroundColor: Color { Color(hex: backgroundHex) }
    var bodyInkColor: Color { Color(hex: bodyInkHex) }
    var mutedInkColor: Color { Color(hex: mutedInkHex) }
    var linkColor: Color { Color(hex: linkHex) }
    var hairlineColor: Color { bodyInkColor.opacity(0.12) }

    var backgroundColorUI: UIColor { UIColor(hex: backgroundHex) }
    var bodyInkUI: UIColor { UIColor(hex: bodyInkHex) }
    var mutedInkUI: UIColor { UIColor(hex: mutedInkHex) }
    var linkUI: UIColor { UIColor(hex: linkHex) }
}

extension HighlightInkSpec {
    func fillColor(for theme: ReadingThemeID) -> Color {
        Color(hex: fillHex(for: theme), alpha: fillAlpha(for: theme))
    }

    func baseColor(for theme: ReadingThemeID) -> Color {
        Color(hex: fillHex(for: theme))
    }

    func baseUIColor(for theme: ReadingThemeID) -> UIColor {
        UIColor(hex: fillHex(for: theme))
    }

    var swatchColor: Color {
        Color(hex: swatchHex)
    }

    var swatchUIColor: UIColor {
        UIColor(hex: swatchHex)
    }
}

extension CoverPalette {
    var backgroundColor: Color { Color(hex: backgroundHex) }
    var foregroundColor: Color { Color(hex: foregroundHex) }
    var ruleColor: Color { Color(hex: ruleHex) }
}

// MARK: - Typography helpers

enum RectoType {
    static func serif(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .custom("Literata", size: size).weight(weight)
    }

    static func title(_ size: CGFloat = 28) -> Font {
        .system(size: size, weight: .bold, design: .serif)
    }

    static func editorialTitle(_ size: CGFloat = 30, relativeTo style: Font.TextStyle = .title3) -> Font {
        .custom("Literata", size: size, relativeTo: style).weight(.semibold)
    }

    static func readingSerif(_ size: CGFloat, weight: Font.Weight = .regular, relativeTo style: Font.TextStyle = .body) -> Font {
        .custom("Literata", size: size, relativeTo: style).weight(weight)
    }

    static func sectionLabel() -> Font {
        .system(.footnote, design: .default, weight: .semibold)
    }

    static func tabular(_ style: Font.TextStyle = .footnote, weight: Font.Weight = .regular) -> Font {
        .system(style, design: .default, weight: weight).monospacedDigit()
    }

    // Library chrome scale
    static let listTitle = Font.system(size: 15, weight: .medium)
    static let listAuthor = Font.system(size: 12, weight: .regular)
    static let seriesTag = Font.system(size: 10.5, weight: .semibold)
    static let listProgress = Font.system(size: 12, weight: .medium).monospacedDigit()
    static let chip = Font.system(size: 13, weight: .medium)
    static let chipSelected = Font.system(size: 13, weight: .semibold)
}

enum RectoLibraryMetrics {
    static let horizontalPadding: CGFloat = 16
    static let gridHorizontalPadding: CGFloat = 6
    static let gridColumnSpacing: CGFloat = 3
    static let gridRowSpacing: CGFloat = 3
    static let gridTopPadding: CGFloat = 4
    static let gridBottomPadding: CGFloat = 24
    static let listRowMinHeight: CGFloat = 68
    static let listCoverWidth: CGFloat = 38
    static let listCoverHeight: CGFloat = 57
    static let chipHeight: CGFloat = 36
    static let chipHorizontalPadding: CGFloat = 14
    static let chipHitHeight: CGFloat = 44
}

extension View {
    func tabularDigits() -> some View {
        monospacedDigit()
    }

    /// Opaque, token-colored navigation bar background. Uses SwiftUI's
    /// toolbar background on iOS 26+ where UIKit's `backgroundColor` paints
    /// in front of SwiftUI large titles.
    @ViewBuilder
    func rectoNavigationBarBackground() -> some View {
        if #available(iOS 26.0, *) {
            toolbarBackground(RectoColors.bgPrimary, for: .navigationBar)
                .toolbarBackgroundVisibility(.visible, for: .navigationBar)
        } else {
            toolbarBackground(RectoColors.bgPrimary, for: .navigationBar)
                .toolbarBackground(.visible, for: .navigationBar)
        }
    }

    /// Shared native Liquid Glass capsule for compact header action groups.
    /// Falls back to a quiet thin-material capsule on systems before iOS 26.
    @ViewBuilder
    func rectoGlassCapsule() -> some View {
        if #available(iOS 26.0, *) {
            glassEffect(.regular, in: Capsule())
        } else {
            background(.ultraThinMaterial, in: Capsule())
                .overlay(Capsule().strokeBorder(RectoColors.hairline, lineWidth: 0.5))
        }
    }

    /// Shared interactive Liquid Glass pill for filter chips and filter
    /// dropdown labels. Selected pills carry a quiet accent tint instead of a
    /// solid inverse fill; pre-iOS 26 uses the same thin-material capsule.
    @ViewBuilder
    func rectoGlassPill(selected: Bool = false) -> some View {
        if #available(iOS 26.0, *) {
            glassEffect(
                selected
                    ? .regular.interactive().tint(RectoColors.accent.opacity(0.24))
                    : .regular.interactive(),
                in: Capsule()
            )
        } else {
            let shape = Capsule(style: .continuous)
            background {
                ZStack {
                    shape.fill(.ultraThinMaterial)
                    if selected {
                        shape.fill(RectoColors.accent.opacity(0.16))
                    }
                }
            }
            .overlay(
                shape.strokeBorder(
                    selected ? RectoColors.accent.opacity(0.44) : RectoColors.hairline,
                    lineWidth: selected ? 1 : 0.5
                )
            )
        }
    }
}

// MARK: - Haptics helpers

enum RectoHaptics {
    static func impact(_ style: UIImpactFeedbackGenerator.FeedbackStyle = .light, enabled: Bool) {
        guard enabled else { return }
        UIImpactFeedbackGenerator(style: style).impactOccurred()
    }

    static func selection(enabled: Bool) {
        guard enabled else { return }
        UISelectionFeedbackGenerator().selectionChanged()
    }
}
