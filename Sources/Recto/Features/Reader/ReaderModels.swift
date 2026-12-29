import Foundation
import ReadiumShared
import RectoCore
import RectoData

enum FooterMode: Int, CaseIterable {
    case chapterAndBook
    case bookLocation
    case hidden

    var next: FooterMode {
        switch self {
        case .chapterAndBook: return .bookLocation
        case .bookLocation: return .hidden
        case .hidden: return .chapterAndBook
        }
    }
}

struct SelectionDraft: Identifiable {
    let id = UUID()
    let locator: Locator
    let frame: CGRect
    let text: String
    let prefix: String?
    let suffix: String?
    let totalProgression: Double
    let chapterTitle: String?
}

struct JumpPoint: Identifiable, Hashable {
    let id = UUID()
    let locator: Locator
    let chapterTitle: String
    let progression: Double
}

struct LightboxPayload: Identifiable {
    let id = UUID()
    let imageData: Data?
    let svg: String?
    let caption: String?
    let title: String?
}

struct FootnotePayload: Identifiable {
    let id = UUID()
    let content: String
    let referrer: String?
    let link: Link
    let chapterTitle: String
}

struct TOCEntry: Identifiable, Hashable {
    let id = UUID()
    let title: String
    let link: Link?
    let children: [TOCEntry]

    static func == (lhs: TOCEntry, rhs: TOCEntry) -> Bool {
        lhs.id == rhs.id
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}

// MARK: - Comic reader preferences

enum ComicReadingMode: String, Codable, CaseIterable, Hashable, Identifiable, Sendable {
    case page
    case webtoon

    var id: String { rawValue }

    var label: String {
        switch self {
        case .page: return "Page"
        case .webtoon: return "Webtoon"
        }
    }
}

enum ComicBackgroundStyle: String, Codable, CaseIterable, Hashable, Identifiable, Sendable {
    case black
    case theme
    case white

    var id: String { rawValue }

    var label: String {
        switch self {
        case .black: return "Black"
        case .theme: return "Theme"
        case .white: return "White"
        }
    }
}

/// Per-book comic reading preferences persisted in `UserDefaults` as JSON so
/// no library database migration is required.
struct ComicReaderSettings: Codable, Equatable, Sendable {
    var mode: ComicReadingMode
    /// `nil` follows the publication's `readingProgression` (ComicInfo.xml).
    var isRTLOverride: Bool?
    var doublePageInLandscape: Bool
    var offsetSpreadsByOne: Bool
    var background: ComicBackgroundStyle
    var trimMargins: Bool

    init(
        mode: ComicReadingMode = .page,
        isRTLOverride: Bool? = nil,
        doublePageInLandscape: Bool = true,
        offsetSpreadsByOne: Bool = false,
        background: ComicBackgroundStyle = .black,
        trimMargins: Bool = false
    ) {
        self.mode = mode
        self.isRTLOverride = isRTLOverride
        self.doublePageInLandscape = doublePageInLandscape
        self.offsetSpreadsByOne = offsetSpreadsByOne
        self.background = background
        self.trimMargins = trimMargins
    }

    private enum CodingKeys: String, CodingKey {
        case mode
        case isRTLOverride
        case doublePageInLandscape
        case offsetSpreadsByOne
        case background
        case trimMargins
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        mode = try container.decodeIfPresent(ComicReadingMode.self, forKey: .mode) ?? .page
        isRTLOverride = try container.decodeIfPresent(Bool.self, forKey: .isRTLOverride)
        doublePageInLandscape = try container.decodeIfPresent(Bool.self, forKey: .doublePageInLandscape) ?? true
        offsetSpreadsByOne = try container.decodeIfPresent(Bool.self, forKey: .offsetSpreadsByOne) ?? false
        background = try container.decodeIfPresent(ComicBackgroundStyle.self, forKey: .background) ?? .black
        trimMargins = try container.decodeIfPresent(Bool.self, forKey: .trimMargins) ?? false
    }

    static func storageKey(for bookID: String) -> String {
        "recto.comicSettings.v1.\(bookID)"
    }

    static func load(bookID: String, defaults: UserDefaults = .standard) -> ComicReaderSettings {
        guard
            let data = defaults.data(forKey: storageKey(for: bookID)),
            let decoded = try? JSONDecoder().decode(ComicReaderSettings.self, from: data)
        else {
            return ComicReaderSettings()
        }
        return decoded
    }

    func save(bookID: String, defaults: UserDefaults = .standard) {
        guard let data = try? JSONEncoder().encode(self) else { return }
        defaults.set(data, forKey: Self.storageKey(for: bookID))
    }

    static func save(_ settings: ComicReaderSettings, bookID: String, defaults: UserDefaults = .standard) {
        settings.save(bookID: bookID, defaults: defaults)
    }
}

enum ReaderSheet: Identifiable {
    case search
    case inBook
    case typography
    case comicSettings
    case note(Annotation)
    case footnote(FootnotePayload)

    var id: String {
        switch self {
        case .search: return "search"
        case .inBook: return "in-book"
        case .typography: return "typography"
        case .comicSettings: return "comic-settings"
        case let .note(annotation): return "note-\(annotation.id)"
        case let .footnote(payload): return "footnote-\(payload.id.uuidString)"
        }
    }
}
