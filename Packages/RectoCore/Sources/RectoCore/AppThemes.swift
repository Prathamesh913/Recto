import Foundation

/// User-selectable app chrome palette. Reading page themes remain separate in
/// `ReadingThemeID` so typography choices stay independent from app chrome.
public enum RectoAppTheme: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case terracotta
    case lime
    case signal
    case orbital

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .terracotta: return "Terracotta"
        case .lime: return "Lime"
        case .signal: return "Signal"
        case .orbital: return "Orbital"
        }
    }
}

public struct RectoChromePalette: Equatable, Sendable {
    public let bgPrimaryHex: String
    public let bgElevatedHex: String
    public let bgSubtleHex: String
    public let textPrimaryHex: String
    public let textSecondaryHex: String
    public let accentHex: String
    public let onAccentHex: String
    public let destructiveHex: String

    public init(
        bgPrimaryHex: String,
        bgElevatedHex: String,
        bgSubtleHex: String,
        textPrimaryHex: String,
        textSecondaryHex: String,
        accentHex: String,
        onAccentHex: String,
        destructiveHex: String
    ) {
        self.bgPrimaryHex = bgPrimaryHex
        self.bgElevatedHex = bgElevatedHex
        self.bgSubtleHex = bgSubtleHex
        self.textPrimaryHex = textPrimaryHex
        self.textSecondaryHex = textSecondaryHex
        self.accentHex = accentHex
        self.onAccentHex = onAccentHex
        self.destructiveHex = destructiveHex
    }
}

public struct RectoAppThemeSpec: Equatable, Sendable {
    public let theme: RectoAppTheme
    public let label: String
    public let light: RectoChromePalette
    public let dark: RectoChromePalette
    /// Four representative palette colors shown in the Settings picker.
    public let previewHexes: [String]

    public init(
        theme: RectoAppTheme,
        label: String,
        light: RectoChromePalette,
        dark: RectoChromePalette,
        previewHexes: [String]
    ) {
        self.theme = theme
        self.label = label
        self.light = light
        self.dark = dark
        self.previewHexes = previewHexes
    }

    public func palette(isDark: Bool) -> RectoChromePalette {
        isDark ? dark : light
    }
}

public enum RectoAppThemeSpecs {
    public static let terracotta = RectoAppThemeSpec(
        theme: .terracotta,
        label: "Terracotta",
        light: RectoChromePalette(
            bgPrimaryHex: "#FAF9F6",
            bgElevatedHex: "#FFFFFF",
            bgSubtleHex: "#F1EFEA",
            textPrimaryHex: "#181715",
            textSecondaryHex: "#636059",
            accentHex: "#BC432B",
            onAccentHex: "#FFFFFF",
            destructiveHex: "#B82E2E"
        ),
        dark: RectoChromePalette(
            bgPrimaryHex: "#121211",
            bgElevatedHex: "#1C1B1A",
            bgSubtleHex: "#262523",
            textPrimaryHex: "#F2EFE9",
            textSecondaryHex: "#9E9A90",
            accentHex: "#E3674C",
            onAccentHex: "#181715",
            destructiveHex: "#F26666"
        ),
        previewHexes: ["#BC432B", "#748C66", "#B07F25", "#F1EFEA"]
    )

    public static let lime = RectoAppThemeSpec(
        theme: .lime,
        label: "Lime",
        light: RectoChromePalette(
            bgPrimaryHex: "#F4F7E6",
            bgElevatedHex: "#FCFDF7",
            bgSubtleHex: "#E3ECC5",
            textPrimaryHex: "#18221B",
            textSecondaryHex: "#596650",
            accentHex: "#1D467E",
            onAccentHex: "#FFFFFF",
            destructiveHex: "#B82E2E"
        ),
        dark: RectoChromePalette(
            bgPrimaryHex: "#0D1B20",
            bgElevatedHex: "#162A2B",
            bgSubtleHex: "#233A31",
            textPrimaryHex: "#F0F5E4",
            textSecondaryHex: "#A5B5A6",
            accentHex: "#DDF246",
            onAccentHex: "#10190F",
            destructiveHex: "#F26666"
        ),
        previewHexes: ["#E0F246", "#1D467E", "#75BD67", "#143965"]
    )

    public static let signal = RectoAppThemeSpec(
        theme: .signal,
        label: "Signal",
        light: RectoChromePalette(
            bgPrimaryHex: "#F3F5F9",
            bgElevatedHex: "#FFFFFF",
            bgSubtleHex: "#E4E8F2",
            textPrimaryHex: "#101528",
            textSecondaryHex: "#566079",
            accentHex: "#042ACD",
            onAccentHex: "#FFFFFF",
            destructiveHex: "#B82E2E"
        ),
        dark: RectoChromePalette(
            bgPrimaryHex: "#081344",
            bgElevatedHex: "#0F1D63",
            bgSubtleHex: "#192B82",
            textPrimaryHex: "#F4F6FF",
            textSecondaryHex: "#B4BFE8",
            accentHex: "#FF7750",
            onAccentHex: "#1A0A03",
            destructiveHex: "#F26666"
        ),
        previewHexes: ["#042ACD", "#F15336", "#E5E6E8", "#B7B8BA"]
    )

    public static let orbital = RectoAppThemeSpec(
        theme: .orbital,
        label: "Orbital",
        light: RectoChromePalette(
            bgPrimaryHex: "#ECF2E8",
            bgElevatedHex: "#F8FBF5",
            bgSubtleHex: "#D5E3D3",
            textPrimaryHex: "#242927",
            textSecondaryHex: "#58655C",
            accentHex: "#B03A19",
            onAccentHex: "#FFFFFF",
            destructiveHex: "#B82E2E"
        ),
        dark: RectoChromePalette(
            bgPrimaryHex: "#171A18",
            bgElevatedHex: "#202422",
            bgSubtleHex: "#2A312D",
            textPrimaryHex: "#EEF1E8",
            textSecondaryHex: "#A4B0A6",
            accentHex: "#FF7A4D",
            onAccentHex: "#1C0B05",
            destructiveHex: "#F26666"
        ),
        previewHexes: ["#FF7247", "#C2D7C4", "#292929", "#9CAD9D"]
    )

    public static let all: [RectoAppThemeSpec] = [terracotta, lime, signal, orbital]

    public static func spec(for theme: RectoAppTheme) -> RectoAppThemeSpec {
        switch theme {
        case .terracotta: return terracotta
        case .lime: return lime
        case .signal: return signal
        case .orbital: return orbital
        }
    }
}
