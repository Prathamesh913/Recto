import Foundation

/// Portable `.recto-backup.zip` metadata manifest. EPUB files are optional and
/// live under `Books/<content_hash>/` inside the same archive.
public struct BackupManifest: Codable, Equatable, Sendable {
    public static let currentVersion = 2

    public var schemaVersion: Int
    public var exportedAt: String
    public var deviceId: String
    public var includesEpubFiles: Bool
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
        schemaVersion: Int = BackupManifest.currentVersion,
        exportedAt: String,
        deviceId: String,
        includesEpubFiles: Bool,
        data: LibraryBackupData
    ) {
        self.schemaVersion = schemaVersion
        self.exportedAt = exportedAt
        self.deviceId = deviceId
        self.includesEpubFiles = includesEpubFiles
        books = data.books
        collections = data.collections
        tags = data.tags
        bookCollections = data.bookCollections
        bookTags = data.bookTags
        readingProgress = data.readingProgress
        typographyOverrides = data.typographyOverrides
        annotations = data.annotations
        bookmarks = data.bookmarks
        readingSessions = data.readingSessions
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion = "schema_version"
        case exportedAt = "exported_at"
        case deviceId = "device_id"
        case includesEpubFiles = "includes_epub_files"
        case books, collections, tags
        case bookCollections = "book_collections"
        case bookTags = "book_tags"
        case readingProgress = "reading_progress"
        case typographyOverrides = "typography_overrides"
        case annotations, bookmarks
        case readingSessions = "reading_sessions"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try container.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? 1
        exportedAt = try container.decode(String.self, forKey: .exportedAt)
        deviceId = try container.decode(String.self, forKey: .deviceId)
        includesEpubFiles = try container.decode(Bool.self, forKey: .includesEpubFiles)
        books = try container.decode([Book].self, forKey: .books)
        collections = try container.decode([Collection].self, forKey: .collections)
        tags = try container.decode([Tag].self, forKey: .tags)
        bookCollections = try container.decode([BookCollection].self, forKey: .bookCollections)
        bookTags = try container.decode([BookTag].self, forKey: .bookTags)
        readingProgress = try container.decode([ReadingProgress].self, forKey: .readingProgress)
        typographyOverrides = try container.decode([BookTypographyOverrides].self, forKey: .typographyOverrides)
        annotations = try container.decode([Annotation].self, forKey: .annotations)
        bookmarks = try container.decode([Bookmark].self, forKey: .bookmarks)
        readingSessions = try container.decodeIfPresent([ReadingSession].self, forKey: .readingSessions) ?? []
    }

    public var totalHighlights: Int { annotations.count }

    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(self)
    }

    public static func decode(from data: Data) throws -> BackupManifest {
        try JSONDecoder().decode(BackupManifest.self, from: data)
    }
}

public enum BackupFormatter {
    public static let metadataFilename = "recto-metadata.json"

    public static func exportTimestamp(_ date: Date = Date()) -> String {
        iso8601(date)
    }
}

public struct BackupMergeResult: Equatable, Sendable {
    public var booksAdded: Int
    public var booksUpdated: Int
    public var booksSkippedMissingFile: Int
    public var annotationsAdded: Int
    public var annotationsUpdated: Int
    public var bookmarksAdded: Int
    public var collectionsAdded: Int
    public var tagsAdded: Int
    public var progressAdopted: Int
    public var progressConflicts: Int
    public var readingSessionsAdded: Int

    public init(
        booksAdded: Int = 0,
        booksUpdated: Int = 0,
        booksSkippedMissingFile: Int = 0,
        annotationsAdded: Int = 0,
        annotationsUpdated: Int = 0,
        bookmarksAdded: Int = 0,
        collectionsAdded: Int = 0,
        tagsAdded: Int = 0,
        progressAdopted: Int = 0,
        progressConflicts: Int = 0,
        readingSessionsAdded: Int = 0
    ) {
        self.booksAdded = booksAdded
        self.booksUpdated = booksUpdated
        self.booksSkippedMissingFile = booksSkippedMissingFile
        self.annotationsAdded = annotationsAdded
        self.annotationsUpdated = annotationsUpdated
        self.bookmarksAdded = bookmarksAdded
        self.collectionsAdded = collectionsAdded
        self.tagsAdded = tagsAdded
        self.progressAdopted = progressAdopted
        self.progressConflicts = progressConflicts
        self.readingSessionsAdded = readingSessionsAdded
    }
}
