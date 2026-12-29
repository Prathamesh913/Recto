import Foundation

public enum TypographyScope: String, Hashable, Sendable {
    case all
    case book
}

public enum DiceRollAnimationStyle: String, Codable, CaseIterable, Identifiable, Sendable {
    case dieDrivesReel
    case throwAndReveal
    case reelSpin

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .dieDrivesReel: return "Die Drives Reel"
        case .throwAndReveal: return "Throw & Reveal"
        case .reelSpin: return "Reel Spin"
        }
    }
}

public struct ResolvedTypography: Codable, Equatable, Sendable {
    public var themeId: ReadingThemeID
    public var fontFamily: FontFamilyKey
    public var fontSizeScale: Double
    public var lineHeight: Double
    public var marginPreset: MarginPreset
    public var textAlignment: TextAlignmentKey
    public var hyphenation: Bool
    public var flowMode: FlowMode
    public var cssMode: CSSMode

    public init(
        themeId: ReadingThemeID = .paper,
        fontFamily: FontFamilyKey = .literata,
        fontSizeScale: Double = 1.0,
        lineHeight: Double = 1.5,
        marginPreset: MarginPreset = .standard,
        textAlignment: TextAlignmentKey = .left,
        hyphenation: Bool = false,
        flowMode: FlowMode = .paginated,
        cssMode: CSSMode = .balanced
    ) {
        self.themeId = themeId
        self.fontFamily = fontFamily
        self.fontSizeScale = fontSizeScale
        self.lineHeight = lineHeight
        self.marginPreset = marginPreset
        self.textAlignment = textAlignment
        self.hyphenation = hyphenation
        self.flowMode = flowMode
        self.cssMode = cssMode
    }

    public static let `default` = ResolvedTypography()

    public func clamped() -> ResolvedTypography {
        var copy = self
        copy.fontSizeScale = min(max(fontSizeScale, 0.75), 2.20).roundedToHundredths()
        copy.lineHeight = min(max(lineHeight, 1.1), 2.0).roundedToHundredths()
        return copy
    }

    public var theme: ReadingThemeSpec {
        RectoThemeSpecs.spec(for: themeId)
    }

    public var isDark: Bool {
        themeId.isDark
    }
}

public struct ReadingDefaults: Codable, Equatable, Sendable {
    public var typography: ResolvedTypography
    public var tapZoneMode: TapZoneMode
    public var launchDestination: LaunchDestination
    public var brightnessEdgeEnabled: Bool
    public var hapticsEnabled: Bool
    public var twoPageSpreadEnabled: Bool
    public var einkGrayscaleEnabled: Bool
    public var highContrastText: Bool
    public var volumeButtonsPageTurn: Bool
    public var keepScreenAwake: Bool
    public var imageFilter: ReaderImageFilter
    public var dailyReadingGoal: DailyReadingGoal
    public var appTheme: RectoAppTheme
    /// Whether imported CBZ comics are shrunk before they are stored.
    public var shrinkComicsOnImport: Bool
    public var diceRollAnimation: DiceRollAnimationStyle
    public var reelReadingEnabled: Bool

    public init(
        typography: ResolvedTypography = .default,
        tapZoneMode: TapZoneMode = .standard,
        launchDestination: LaunchDestination = .resumeLast,
        brightnessEdgeEnabled: Bool = false,
        hapticsEnabled: Bool = true,
        twoPageSpreadEnabled: Bool = false,
        einkGrayscaleEnabled: Bool = true,
        highContrastText: Bool = false,
        volumeButtonsPageTurn: Bool = false,
        keepScreenAwake: Bool = false,
        imageFilter: ReaderImageFilter = .none,
        dailyReadingGoal: DailyReadingGoal = .off,
        appTheme: RectoAppTheme = .terracotta,
        shrinkComicsOnImport: Bool = true,
        diceRollAnimation: DiceRollAnimationStyle = .dieDrivesReel,
        reelReadingEnabled: Bool = false
    ) {
        self.typography = typography
        self.tapZoneMode = tapZoneMode
        self.launchDestination = launchDestination
        self.brightnessEdgeEnabled = brightnessEdgeEnabled
        self.hapticsEnabled = hapticsEnabled
        self.twoPageSpreadEnabled = twoPageSpreadEnabled
        self.einkGrayscaleEnabled = einkGrayscaleEnabled
        self.highContrastText = highContrastText
        self.volumeButtonsPageTurn = volumeButtonsPageTurn
        self.keepScreenAwake = keepScreenAwake
        self.imageFilter = imageFilter
        self.dailyReadingGoal = dailyReadingGoal
        self.appTheme = appTheme
        self.shrinkComicsOnImport = shrinkComicsOnImport
        self.diceRollAnimation = diceRollAnimation
        self.reelReadingEnabled = reelReadingEnabled
    }

    public static let standard = ReadingDefaults()

    private enum CodingKeys: String, CodingKey {
        case typography
        case tapZoneMode = "tap_zone_mode"
        case launchDestination = "launch_destination"
        case brightnessEdgeEnabled = "brightness_edge_enabled"
        case hapticsEnabled = "haptics_enabled"
        case twoPageSpreadEnabled = "two_page_spread_enabled"
        case einkGrayscaleEnabled = "eink_grayscale_enabled"
        case highContrastText = "high_contrast_text"
        case volumeButtonsPageTurn = "volume_buttons_page_turn"
        case keepScreenAwake = "keep_screen_awake"
        case imageFilter = "image_filter"
        case dailyReadingGoal = "daily_reading_goal"
        case appTheme = "app_theme"
        case shrinkComicsOnImport = "shrink_comics_on_import"
        case diceRollAnimation = "dice_roll_animation"
        case reelReadingEnabled = "reel_reading_enabled"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let fallback = ReadingDefaults()
        typography = try container.decodeIfPresent(ResolvedTypography.self, forKey: .typography) ?? fallback.typography
        tapZoneMode = try container.decodeIfPresent(TapZoneMode.self, forKey: .tapZoneMode) ?? fallback.tapZoneMode
        launchDestination = try container.decodeIfPresent(LaunchDestination.self, forKey: .launchDestination) ?? fallback.launchDestination
        brightnessEdgeEnabled = try container.decodeIfPresent(Bool.self, forKey: .brightnessEdgeEnabled) ?? fallback.brightnessEdgeEnabled
        hapticsEnabled = try container.decodeIfPresent(Bool.self, forKey: .hapticsEnabled) ?? fallback.hapticsEnabled
        twoPageSpreadEnabled = try container.decodeIfPresent(Bool.self, forKey: .twoPageSpreadEnabled) ?? fallback.twoPageSpreadEnabled
        einkGrayscaleEnabled = try container.decodeIfPresent(Bool.self, forKey: .einkGrayscaleEnabled) ?? fallback.einkGrayscaleEnabled
        highContrastText = try container.decodeIfPresent(Bool.self, forKey: .highContrastText) ?? fallback.highContrastText
        volumeButtonsPageTurn = try container.decodeIfPresent(Bool.self, forKey: .volumeButtonsPageTurn) ?? fallback.volumeButtonsPageTurn
        keepScreenAwake = try container.decodeIfPresent(Bool.self, forKey: .keepScreenAwake) ?? fallback.keepScreenAwake
        imageFilter = try container.decodeIfPresent(ReaderImageFilter.self, forKey: .imageFilter) ?? fallback.imageFilter
        dailyReadingGoal = try container.decodeIfPresent(DailyReadingGoal.self, forKey: .dailyReadingGoal) ?? fallback.dailyReadingGoal
        appTheme = try container.decodeIfPresent(RectoAppTheme.self, forKey: .appTheme) ?? fallback.appTheme
        shrinkComicsOnImport = try container.decodeIfPresent(Bool.self, forKey: .shrinkComicsOnImport) ?? fallback.shrinkComicsOnImport
        diceRollAnimation = try container.decodeIfPresent(DiceRollAnimationStyle.self, forKey: .diceRollAnimation) ?? fallback.diceRollAnimation
        reelReadingEnabled = try container.decodeIfPresent(Bool.self, forKey: .reelReadingEnabled) ?? fallback.reelReadingEnabled
    }

    public func resolved(overrides: BookTypographyOverrides?) -> ResolvedTypography {
        guard let overrides else { return typography.clamped() }
        return overrides.resolved(over: self).clamped()
    }
}

/// Persists global reading defaults in UserDefaults. The global defaults apply
/// to every book without a per-book override for the given setting.
public final class ReadingDefaultsStore {
    public static let storageKey = "recto.readingDefaults.v1"

    private let defaults: UserDefaults
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        encoder = JSONEncoder()
        decoder = JSONDecoder()
    }

    public var current: ReadingDefaults {
        get {
            guard
                let data = defaults.data(forKey: Self.storageKey),
                let decoded = try? decoder.decode(ReadingDefaults.self, from: data)
            else {
                return .standard
            }
            return decoded
        }
        set {
            if let data = try? encoder.encode(newValue) {
                defaults.set(data, forKey: Self.storageKey)
            }
        }
    }
}

extension Double {
    public func roundedToHundredths() -> Double {
        (self * 100).rounded() / 100
    }

    public func roundedToTenths() -> Double {
        (self * 10).rounded() / 10
    }
}
