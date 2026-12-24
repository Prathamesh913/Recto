import Foundation

// MARK: - Enums

public enum BookStatus: String, Codable, CaseIterable, Hashable, Sendable {
    case unread
    case reading
    case finished

    public var label: String {
        switch self {
        case .unread: return "Unread"
        case .reading: return "Reading"
        case .finished: return "Finished"
        }
    }
}

public enum ReadingThemeID: String, Codable, CaseIterable, Hashable, Sendable, Identifiable {
    case paper
    case sepia
    case slate
    case oled
    case eink

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .paper: return "Paper"
        case .sepia: return "Sepia"
        case .slate: return "Slate"
        case .oled: return "OLED"
        case .eink: return "E-Ink"
        }
    }

    public var isDark: Bool {
        self == .slate || self == .oled
    }
}

public enum FontFamilyKey: String, Codable, CaseIterable, Hashable, Sendable, Identifiable {
    case literata
    case charter
    case inter
    case atkinson
    case newYork
    case systemSans
    case publisher

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .literata: return "Literata"
        case .charter: return "Charter"
        case .inter: return "Inter"
        case .atkinson: return "Atkinson Hyperlegible"
        case .newYork: return "New York"
        case .systemSans: return "SF Pro"
        case .publisher: return "Publisher"
        }
    }
}

public enum MarginPreset: String, Codable, CaseIterable, Hashable, Sendable, Identifiable {
    case compact
    case standard
    case generous

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .compact: return "Compact"
        case .standard: return "Standard"
        case .generous: return "Generous"
        }
    }

    public var factor: Double {
        switch self {
        case .compact: return 0.75
        case .standard: return 1.0
        case .generous: return 1.35
        }
    }
}

public enum TextAlignmentKey: String, Codable, CaseIterable, Hashable, Sendable, Identifiable {
    case left
    case justified

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .left: return "Left"
        case .justified: return "Justified"
        }
    }
}

public enum FlowMode: String, Codable, CaseIterable, Hashable, Sendable, Identifiable {
    case paginated
    case scroll

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .paginated: return "Paginated"
        case .scroll: return "Continuous Scroll"
        }
    }
}

public enum CSSMode: String, Codable, CaseIterable, Hashable, Sendable, Identifiable {
    case publisher
    case balanced
    case strict

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .publisher: return "Publisher"
        case .balanced: return "Balanced"
        case .strict: return "Strict Plain"
        }
    }
}

public enum HighlightColorKey: String, Codable, CaseIterable, Hashable, Sendable, Identifiable {
    case ochre
    case sage
    case cobalt
    case terracotta

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .ochre: return "Ochre"
        case .sage: return "Sage"
        case .cobalt: return "Cobalt"
        case .terracotta: return "Terracotta"
        }
    }

    public var semanticLabel: String {
        switch self {
        case .ochre: return "Key Idea"
        case .sage: return "Evidence"
        case .cobalt: return "Question"
        case .terracotta: return "Quote"
        }
    }
}

public enum AnnotationStyle: String, Codable, CaseIterable, Hashable, Sendable {
    case highlight
    case underline

    public var label: String {
        switch self {
        case .highlight: return "Highlight"
        case .underline: return "Underline"
        }
    }
}

public enum TapZoneMode: String, Codable, CaseIterable, Hashable, Sendable, Identifiable {
    case standard
    case oneHandedForward
    case swipeOnly

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .standard: return "Standard"
        case .oneHandedForward: return "One-Handed Forward"
        case .swipeOnly: return "Swipe Only"
        }
    }

    public var detail: String {
        switch self {
        case .standard: return "Left 25% previous, center 50% controls, right 25% next"
        case .oneHandedForward: return "Left and right edges advance; swipe right to go back"
        case .swipeOnly: return "Taps only toggle the controls; swipe to turn pages"
        }
    }
}

public enum LaunchDestination: String, Codable, CaseIterable, Hashable, Sendable, Identifiable {
    case resumeLast
    case openToLibrary

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .resumeLast: return "Resume Last Book"
        case .openToLibrary: return "Open to Library"
        }
    }
}

public enum LibraryFilter: String, Codable, CaseIterable, Hashable, Sendable, Identifiable {
    case all
    case reading
    case unread
    case finished
    case unassigned

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .all: return "All"
        case .reading: return "Reading"
        case .unread: return "Unread"
        case .finished: return "Finished"
        case .unassigned: return "Unassigned"
        }
    }
}

public enum LibraryRatingFilter: String, CaseIterable, Hashable, Sendable, Identifiable {
    case any
    case rated
    case unrated
    case fourPlus
    case five

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .any: return "Any Rating"
        case .rated: return "Rated"
        case .unrated: return "Unrated"
        case .fourPlus: return "4★ & Up"
        case .five: return "5★"
        }
    }
}

public enum LibraryCompletionFilter: String, CaseIterable, Hashable, Sendable, Identifiable {
    case any
    case completed
    case thisMonth
    case thisYear
    case lastYear
    case missing

    public var id: String { rawValue }

    public var label: String {
        let calendar = Calendar.current
        let year = calendar.component(.year, from: Date())
        switch self {
        case .any: return "Any Date"
        case .completed: return "Completed"
        case .thisMonth: return "Finished This Month"
        case .thisYear: return "Finished in \(year)"
        case .lastYear: return "Finished in \(year - 1)"
        case .missing: return "No Completion Date"
        }
    }
}

public enum LibraryReviewFilter: String, CaseIterable, Hashable, Sendable, Identifiable {
    case any
    case hasReview
    case noReview

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .any: return "Any Review"
        case .hasReview: return "Has Review"
        case .noReview: return "No Review"
        }
    }
}

public enum ReaderImageFilter: String, Codable, CaseIterable, Hashable, Sendable, Identifiable {
    case none
    case darken
    case invert

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .none: return "Original"
        case .darken: return "Darken"
        case .invert: return "Invert"
        }
    }
}

public enum LibrarySort: String, Codable, CaseIterable, Hashable, Sendable, Identifiable {
    case recentlyRead
    case dateAdded
    case title
    case author
    case progress
    case seriesOrder
    case rating
    case dateCompleted

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .recentlyRead: return "Recently Read"
        case .dateAdded: return "Date Added"
        case .title: return "Title"
        case .author: return "Author"
        case .progress: return "Progress"
        case .seriesOrder: return "Series Order"
        case .rating: return "Rating"
        case .dateCompleted: return "Date Completed"
        }
    }
}

public enum ExportFormat: String, CaseIterable, Hashable, Sendable, Identifiable {
    case markdown
    case json
    case csv

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .markdown: return "Markdown"
        case .json: return "JSON"
        case .csv: return "CSV"
        }
    }

    public var fileExtension: String {
        switch self {
        case .markdown: return "md"
        case .json: return "json"
        case .csv: return "csv"
        }
    }
}

public enum NotesDateFilter: String, CaseIterable, Hashable, Sendable, Identifiable {
    case any
    case today
    case week
    case month

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .any: return "Any Date"
        case .today: return "Today"
        case .week: return "Last 7 Days"
        case .month: return "Last 30 Days"
        }
    }
}

// MARK: - Stored Models

public struct Book: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var contentHash: String
    public var sha256: String?
    public var filePath: String
    public var fileSizeBytes: Int
    public var title: String
    public var sortTitle: String
    public var subtitle: String?
    public var authors: String
    public var sortAuthor: String
    public var seriesName: String?
    public var seriesIndex: Double?
    public var language: String?
    public var publisher: String?
    public var published: String?
    public var synopsis: String?
    public var coverPath: String?
    public var fallbackHueIndex: Int
    public var status: BookStatus
    public var wordCount: Int?
    public var rating: Int?
    public var dateRead: String?
    public var review: String?
    /// True for metadata-only Goodreads "want to read" entries that do not yet
    /// have an EPUB attached. Optional for backward-compatible decoding.
    public var isPlaceholder: Bool?
    public var isbn: String?
    public var addedAtMs: Int64
    public var lastOpenedAtMs: Int64?
    public var updatedAtMs: Int64

    public var isPlaceholderEntry: Bool { isPlaceholder == true }
    public var format: BookFormat { BookFormat.detect(fromPath: filePath) }

    public init(
        id: String = UUID().uuidString,
        contentHash: String,
        sha256: String? = nil,
        filePath: String,
        fileSizeBytes: Int,
        title: String,
        sortTitle: String? = nil,
        subtitle: String? = nil,
        authors: String = "Unknown",
        sortAuthor: String? = nil,
        seriesName: String? = nil,
        seriesIndex: Double? = nil,
        language: String? = nil,
        publisher: String? = nil,
        published: String? = nil,
        synopsis: String? = nil,
        coverPath: String? = nil,
        fallbackHueIndex: Int = 0,
        status: BookStatus = .unread,
        wordCount: Int? = nil,
        addedAtMs: Int64 = nowMs(),
        lastOpenedAtMs: Int64? = nil,
        updatedAtMs: Int64 = nowMs(),
        rating: Int? = nil,
        dateRead: String? = nil,
        review: String? = nil,
        isPlaceholder: Bool? = nil,
        isbn: String? = nil
    ) {
        self.id = id
        self.contentHash = contentHash
        self.sha256 = sha256
        self.filePath = filePath
        self.fileSizeBytes = fileSizeBytes
        self.title = title
        self.sortTitle = sortTitle ?? BookSorting.sortTitle(for: title)
        self.subtitle = subtitle
        self.authors = authors
        self.sortAuthor = sortAuthor ?? BookSorting.sortAuthor(for: authors)
        self.seriesName = seriesName
        self.seriesIndex = seriesIndex
        self.language = language
        self.publisher = publisher
        self.published = published
        self.synopsis = synopsis
        self.coverPath = coverPath
        self.fallbackHueIndex = fallbackHueIndex
        self.status = status
        self.wordCount = wordCount
        self.rating = rating
        self.dateRead = dateRead
        self.review = review
        self.isPlaceholder = isPlaceholder
        self.isbn = isbn
        self.addedAtMs = addedAtMs
        self.lastOpenedAtMs = lastOpenedAtMs
        self.updatedAtMs = updatedAtMs
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case contentHash = "content_hash"
        case sha256
        case filePath = "file_path"
        case fileSizeBytes = "file_size_bytes"
        case title
        case sortTitle = "sort_title"
        case subtitle
        case authors
        case sortAuthor = "sort_author"
        case seriesName = "series_name"
        case seriesIndex = "series_index"
        case language
        case publisher
        case published
        case synopsis = "description"
        case coverPath = "cover_path"
        case fallbackHueIndex = "fallback_hue_index"
        case status
        case wordCount = "word_count"
        case rating
        case dateRead = "date_read"
        case review
        case isPlaceholder = "is_placeholder"
        case isbn
        case addedAtMs = "added_at_ms"
        case lastOpenedAtMs = "last_opened_at_ms"
        case updatedAtMs = "updated_at_ms"
    }
}

public struct Collection: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var sortOrder: Int
    public var createdAtMs: Int64
    public var updatedAtMs: Int64

    public init(
        id: String = UUID().uuidString,
        name: String,
        sortOrder: Int = 0,
        createdAtMs: Int64 = nowMs(),
        updatedAtMs: Int64 = nowMs()
    ) {
        self.id = id
        self.name = name
        self.sortOrder = sortOrder
        self.createdAtMs = createdAtMs
        self.updatedAtMs = updatedAtMs
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case name
        case sortOrder = "sort_order"
        case createdAtMs = "created_at_ms"
        case updatedAtMs = "updated_at_ms"
    }
}

public struct Tag: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var name: String

    public init(id: String = UUID().uuidString, name: String) {
        self.id = id
        self.name = name
    }
}

public struct BookCollection: Codable, Hashable, Sendable {
    public var bookId: String
    public var collectionId: String
    public var addedAtMs: Int64

    public init(bookId: String, collectionId: String, addedAtMs: Int64 = nowMs()) {
        self.bookId = bookId
        self.collectionId = collectionId
        self.addedAtMs = addedAtMs
    }

    private enum CodingKeys: String, CodingKey {
        case bookId = "book_id"
        case collectionId = "collection_id"
        case addedAtMs = "added_at_ms"
    }
}

public struct BookTag: Codable, Hashable, Sendable {
    public var bookId: String
    public var tagId: String

    public init(bookId: String, tagId: String) {
        self.bookId = bookId
        self.tagId = tagId
    }

    private enum CodingKeys: String, CodingKey {
        case bookId = "book_id"
        case tagId = "tag_id"
    }
}

public struct ReadingProgress: Codable, Hashable, Sendable {
    public var bookId: String
    public var locatorJson: String
    public var totalProgression: Double
    public var chapterTitle: String?
    public var chapterProgression: Double?
    public var deviceId: String
    public var updatedAtMs: Int64

    public init(
        bookId: String,
        locatorJson: String,
        totalProgression: Double,
        chapterTitle: String? = nil,
        chapterProgression: Double? = nil,
        deviceId: String,
        updatedAtMs: Int64 = nowMs()
    ) {
        self.bookId = bookId
        self.locatorJson = locatorJson
        self.totalProgression = totalProgression
        self.chapterTitle = chapterTitle
        self.chapterProgression = chapterProgression
        self.deviceId = deviceId
        self.updatedAtMs = updatedAtMs
    }

    private enum CodingKeys: String, CodingKey {
        case bookId = "book_id"
        case locatorJson = "locator_json"
        case totalProgression = "total_progression"
        case chapterTitle = "chapter_title"
        case chapterProgression = "chapter_progression"
        case deviceId = "device_id"
        case updatedAtMs = "updated_at_ms"
    }
}

public struct BookTypographyOverrides: Codable, Equatable, Sendable {
    public var bookId: String
    public var themeId: ReadingThemeID?
    public var fontFamily: FontFamilyKey?
    public var fontSizeScale: Double?
    public var lineHeight: Double?
    public var marginPreset: MarginPreset?
    public var textAlignment: TextAlignmentKey?
    public var hyphenation: Bool?
    public var flowMode: FlowMode?
    public var cssMode: CSSMode?
    public var updatedAtMs: Int64

    public init(
        bookId: String,
        themeId: ReadingThemeID? = nil,
        fontFamily: FontFamilyKey? = nil,
        fontSizeScale: Double? = nil,
        lineHeight: Double? = nil,
        marginPreset: MarginPreset? = nil,
        textAlignment: TextAlignmentKey? = nil,
        hyphenation: Bool? = nil,
        flowMode: FlowMode? = nil,
        cssMode: CSSMode? = nil,
        updatedAtMs: Int64 = nowMs()
    ) {
        self.bookId = bookId
        self.themeId = themeId
        self.fontFamily = fontFamily
        self.fontSizeScale = fontSizeScale
        self.lineHeight = lineHeight
        self.marginPreset = marginPreset
        self.textAlignment = textAlignment
        self.hyphenation = hyphenation
        self.flowMode = flowMode
        self.cssMode = cssMode
        self.updatedAtMs = updatedAtMs
    }

    public var hasAnyOverride: Bool {
        themeId != nil || fontFamily != nil || fontSizeScale != nil || lineHeight != nil
            || marginPreset != nil || textAlignment != nil || hyphenation != nil
            || flowMode != nil || cssMode != nil
    }

    public func resolved(over defaults: ReadingDefaults) -> ResolvedTypography {
        let base = defaults.typography
        return ResolvedTypography(
            themeId: themeId ?? base.themeId,
            fontFamily: fontFamily ?? base.fontFamily,
            fontSizeScale: fontSizeScale ?? base.fontSizeScale,
            lineHeight: lineHeight ?? base.lineHeight,
            marginPreset: marginPreset ?? base.marginPreset,
            textAlignment: textAlignment ?? base.textAlignment,
            hyphenation: hyphenation ?? base.hyphenation,
            flowMode: flowMode ?? base.flowMode,
            cssMode: cssMode ?? base.cssMode
        )
    }

    /// Stores only the values that differ from the global defaults, so
    /// untouched settings keep inheriting from future global changes.
    public mutating func store(_ resolved: ResolvedTypography, defaults: ReadingDefaults) {
        let d = defaults.typography
        let r = resolved.clamped()
        themeId = r.themeId == d.themeId ? nil : r.themeId
        fontFamily = r.fontFamily == d.fontFamily ? nil : r.fontFamily
        fontSizeScale = r.fontSizeScale == d.fontSizeScale ? nil : r.fontSizeScale
        lineHeight = r.lineHeight == d.lineHeight ? nil : r.lineHeight
        marginPreset = r.marginPreset == d.marginPreset ? nil : r.marginPreset
        textAlignment = r.textAlignment == d.textAlignment ? nil : r.textAlignment
        hyphenation = r.hyphenation == d.hyphenation ? nil : r.hyphenation
        flowMode = r.flowMode == d.flowMode ? nil : r.flowMode
        cssMode = r.cssMode == d.cssMode ? nil : r.cssMode
    }

    private enum CodingKeys: String, CodingKey {
        case bookId = "book_id"
        case themeId = "theme_id"
        case fontFamily = "font_family"
        case fontSizeScale = "font_size_scale"
        case lineHeight = "line_height"
        case marginPreset = "margin_preset"
        case textAlignment = "text_alignment"
        case hyphenation
        case flowMode = "flow_mode"
        case cssMode = "css_mode"
        case updatedAtMs = "updated_at_ms"
    }
}

public struct Annotation: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var bookId: String
    public var locatorJson: String
    public var totalProgression: Double
    public var chapterTitle: String?
    public var quoteExact: String
    public var quotePrefix: String?
    public var quoteSuffix: String?
    public var noteBody: String?
    public var colorKey: HighlightColorKey
    public var style: AnnotationStyle
    public var deviceId: String
    public var createdAtMs: Int64
    public var updatedAtMs: Int64

    public init(
        id: String = UUID().uuidString,
        bookId: String,
        locatorJson: String,
        totalProgression: Double,
        chapterTitle: String? = nil,
        quoteExact: String,
        quotePrefix: String? = nil,
        quoteSuffix: String? = nil,
        noteBody: String? = nil,
        colorKey: HighlightColorKey = .ochre,
        style: AnnotationStyle = .highlight,
        deviceId: String,
        createdAtMs: Int64 = nowMs(),
        updatedAtMs: Int64 = nowMs()
    ) {
        self.id = id
        self.bookId = bookId
        self.locatorJson = locatorJson
        self.totalProgression = totalProgression
        self.chapterTitle = chapterTitle
        self.quoteExact = quoteExact
        self.quotePrefix = quotePrefix
        self.quoteSuffix = quoteSuffix
        self.noteBody = noteBody
        self.colorKey = colorKey
        self.style = style
        self.deviceId = deviceId
        self.createdAtMs = createdAtMs
        self.updatedAtMs = updatedAtMs
    }

    public var hasNote: Bool {
        guard let noteBody else { return false }
        return !noteBody.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case bookId = "book_id"
        case locatorJson = "locator_json"
        case totalProgression = "total_progression"
        case chapterTitle = "chapter_title"
        case quoteExact = "quote_exact"
        case quotePrefix = "quote_prefix"
        case quoteSuffix = "quote_suffix"
        case noteBody = "note_body"
        case colorKey = "color_key"
        case style
        case deviceId = "device_id"
        case createdAtMs = "created_at_ms"
        case updatedAtMs = "updated_at_ms"
    }
}

public struct Bookmark: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var bookId: String
    public var locatorJson: String
    public var totalProgression: Double
    public var chapterTitle: String?
    public var excerpt: String?
    public var deviceId: String
    public var createdAtMs: Int64

    public init(
        id: String = UUID().uuidString,
        bookId: String,
        locatorJson: String,
        totalProgression: Double,
        chapterTitle: String? = nil,
        excerpt: String? = nil,
        deviceId: String,
        createdAtMs: Int64 = nowMs()
    ) {
        self.id = id
        self.bookId = bookId
        self.locatorJson = locatorJson
        self.totalProgression = totalProgression
        self.chapterTitle = chapterTitle
        self.excerpt = excerpt
        self.deviceId = deviceId
        self.createdAtMs = createdAtMs
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case bookId = "book_id"
        case locatorJson = "locator_json"
        case totalProgression = "total_progression"
        case chapterTitle = "chapter_title"
        case excerpt
        case deviceId = "device_id"
        case createdAtMs = "created_at_ms"
    }
}

// MARK: - Derived / UI Models

public struct AnnotationWithBook: Hashable, Identifiable, Sendable {
    public var annotation: Annotation
    public var bookTitle: String
    public var bookAuthors: String

    public var id: String { annotation.id }

    public init(annotation: Annotation, bookTitle: String, bookAuthors: String) {
        self.annotation = annotation
        self.bookTitle = bookTitle
        self.bookAuthors = bookAuthors
    }
}

public struct LibraryBackupData: Sendable {
    public var books: [Book]
    public var collections: [Collection]
    public var tags: [Tag]
    public var bookCollections: [BookCollection]
    public var bookTags: [BookTag]
    public var readingProgress: [ReadingProgress]
    public var typographyOverrides: [BookTypographyOverrides]
    public var annotations: [Annotation]
    public var bookmarks: [Bookmark]
    public var readingSessions: [ReadingSession]

    public init(
        books: [Book],
        collections: [Collection],
        tags: [Tag],
        bookCollections: [BookCollection],
        bookTags: [BookTag],
        readingProgress: [ReadingProgress],
        typographyOverrides: [BookTypographyOverrides],
        annotations: [Annotation],
        bookmarks: [Bookmark],
        readingSessions: [ReadingSession] = []
    ) {
        self.books = books
        self.collections = collections
        self.tags = tags
        self.bookCollections = bookCollections
        self.bookTags = bookTags
        self.readingProgress = readingProgress
        self.typographyOverrides = typographyOverrides
        self.annotations = annotations
        self.bookmarks = bookmarks
        self.readingSessions = readingSessions
    }
}

// MARK: - Time

public func nowMs() -> Int64 {
    Int64(Date().timeIntervalSince1970 * 1000)
}
