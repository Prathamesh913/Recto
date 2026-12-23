import Foundation

// MARK: - Reading themes

public struct ReadingThemeSpec: Equatable, Hashable, Sendable {
    public let id: ReadingThemeID
    public let label: String
    public let isDark: Bool
    public let backgroundHex: String
    public let bodyInkHex: String
    public let mutedInkHex: String
    public let linkHex: String

    public init(
        id: ReadingThemeID,
        label: String,
        isDark: Bool,
        backgroundHex: String,
        bodyInkHex: String,
        mutedInkHex: String,
        linkHex: String
    ) {
        self.id = id
        self.label = label
        self.isDark = isDark
        self.backgroundHex = backgroundHex
        self.bodyInkHex = bodyInkHex
        self.mutedInkHex = mutedInkHex
        self.linkHex = linkHex
    }
}

public enum RectoThemeSpecs {
    public static let paper = ReadingThemeSpec(
        id: .paper, label: "Paper", isDark: false,
        backgroundHex: "#FBF9F5", bodyInkHex: "#1C1B18",
        mutedInkHex: "#7A766D", linkHex: "#B54028"
    )
    public static let sepia = ReadingThemeSpec(
        id: .sepia, label: "Sepia", isDark: false,
        backgroundHex: "#F3EBD8", bodyInkHex: "#2E261B",
        mutedInkHex: "#7C6E58", linkHex: "#9E3C22"
    )
    public static let slate = ReadingThemeSpec(
        id: .slate, label: "Slate", isDark: true,
        backgroundHex: "#1F2022", bodyInkHex: "#D8D5CE",
        mutedInkHex: "#86847E", linkHex: "#E0735A"
    )
    public static let oled = ReadingThemeSpec(
        id: .oled, label: "OLED", isDark: true,
        backgroundHex: "#000000", bodyInkHex: "#C8C5BE",
        mutedInkHex: "#6E6C67", linkHex: "#E0735A"
    )
    public static let eink = ReadingThemeSpec(
        id: .eink, label: "E-Ink", isDark: false,
        backgroundHex: "#FFFFFF", bodyInkHex: "#000000",
        mutedInkHex: "#3A3A3A", linkHex: "#000000"
    )

    public static let all: [ReadingThemeSpec] = [paper, sepia, slate, oled, eink]

    public static func spec(for id: ReadingThemeID) -> ReadingThemeSpec {
        switch id {
        case .paper: return paper
        case .sepia: return sepia
        case .slate: return slate
        case .oled: return oled
        case .eink: return eink
        }
    }
}

// MARK: - Highlight inks

public struct HighlightInkSpec: Equatable, Hashable, Sendable {
    public let key: HighlightColorKey
    public let label: String
    public let semanticLabel: String
    public let lightHex: String
    public let lightAlpha: Double
    public let darkHex: String
    public let darkAlpha: Double

    public var swatchHex: String {
        // The opaque swatch used in menus is the light tint's base hue, which
        // stays close in hue to the dark tint while remaining legible on bone.
        lightHex
    }

    public func fillHex(for theme: ReadingThemeID) -> String {
        theme.isDark ? darkHex : lightHex
    }

    public func fillAlpha(for theme: ReadingThemeID) -> Double {
        theme.isDark ? darkAlpha : lightAlpha
    }
}

public enum RectoHighlightSpecs {
    public static let ochre = HighlightInkSpec(
        key: .ochre, label: "Ochre", semanticLabel: "Key Idea",
        lightHex: "#F4C430", lightAlpha: 0.32,
        darkHex: "#E5B526", darkAlpha: 0.28
    )
    public static let sage = HighlightInkSpec(
        key: .sage, label: "Sage", semanticLabel: "Evidence",
        lightHex: "#4CAF73", lightAlpha: 0.26,
        darkHex: "#56C27F", darkAlpha: 0.24
    )
    public static let cobalt = HighlightInkSpec(
        key: .cobalt, label: "Cobalt", semanticLabel: "Question",
        lightHex: "#4A8FE7", lightAlpha: 0.24,
        darkHex: "#5C9FF2", darkAlpha: 0.26
    )
    public static let terracotta = HighlightInkSpec(
        key: .terracotta, label: "Terracotta", semanticLabel: "Quote",
        lightHex: "#D9604C", lightAlpha: 0.26,
        darkHex: "#E6715E", darkAlpha: 0.26
    )

    public static let all: [HighlightInkSpec] = [ochre, sage, cobalt, terracotta]

    public static func spec(for key: HighlightColorKey) -> HighlightInkSpec {
        switch key {
        case .ochre: return ochre
        case .sage: return sage
        case .cobalt: return cobalt
        case .terracotta: return terracotta
        }
    }
}

// MARK: - Fallback cover hues

public struct CoverPalette: Equatable, Hashable, Sendable {
    public let name: String
    public let backgroundHex: String
    public let foregroundHex: String
    public let ruleHex: String

    public init(name: String, backgroundHex: String, foregroundHex: String, ruleHex: String) {
        self.name = name
        self.backgroundHex = backgroundHex
        self.foregroundHex = foregroundHex
        self.ruleHex = ruleHex
    }
}

public enum RectoCoverPalettes {
    public static let all: [CoverPalette] = [
        CoverPalette(name: "Warm Linen", backgroundHex: "#E8DFC9", foregroundHex: "#2B261D", ruleHex: "#8C7A5B"),
        CoverPalette(name: "Sage Cloth", backgroundHex: "#AEBBA6", foregroundHex: "#1F2A20", ruleHex: "#5C6D5D"),
        CoverPalette(name: "Slate Buckram", backgroundHex: "#3F4A57", foregroundHex: "#F1EDE4", ruleHex: "#98A4B2"),
        CoverPalette(name: "Ochre Kraft", backgroundHex: "#C9A45C", foregroundHex: "#2A2014", ruleHex: "#775A2B"),
        CoverPalette(name: "Deep Navy", backgroundHex: "#1F2A44", foregroundHex: "#EDE7DA", ruleHex: "#8E9BB5"),
    ]

    public static func palette(for index: Int) -> CoverPalette {
        let count = all.count
        let normalized = ((index % count) + count) % count
        return all[normalized]
    }
}

// MARK: - Chrome tokens (hex source of truth)

public enum RectoChromeHex {
    public static let lightBgPrimary = "#FAF9F6"
    public static let darkBgPrimary = "#121211"
    public static let lightBgElevated = "#FFFFFF"
    public static let darkBgElevated = "#1C1B1A"
    public static let lightBgSubtle = "#F1EFEA"
    public static let darkBgSubtle = "#262523"
    public static let lightTextPrimary = "#181715"
    public static let darkTextPrimary = "#F2EFE9"
    public static let lightTextSecondary = "#636059"
    public static let darkTextSecondary = "#9E9A90"
    public static let lightAccent = "#BC432B"
    public static let darkAccent = "#E3674C"
    public static let lightDestructive = "#B82E2E"
    public static let darkDestructive = "#E55353"
}

public enum RectoSpacing {
    public static let xxs: Double = 4
    public static let xs: Double = 8
    public static let sm: Double = 12
    public static let md: Double = 16
    public static let lg: Double = 20
    public static let xl: Double = 24
    public static let xxl: Double = 32
}

public enum RectoRadius {
    public static let cover: Double = 6
    public static let chip: Double = 10
    public static let sheet: Double = 16
}

public enum RectoLayout {
    public static let gridHorizontalPadding: Double = 16
    public static let gridColumnGap: Double = 12
    public static let coverAspectRatio: Double = 2.0 / 3.0
    public static let minimumHitTarget: Double = 44
    public static let denseRowHeight: Double = 64
    public static let miniCoverWidth: Double = 36
    public static let miniCoverHeight: Double = 54
}
