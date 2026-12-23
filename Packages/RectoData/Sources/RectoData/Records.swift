import Foundation
import GRDB
import RectoCore

// Persistent record conformances. The models declare explicit snake_case
// CodingKeys in RectoCore, so GRDB's Codable record support maps them directly
// to the SQL columns created by the migrations.

extension Book: @retroactive FetchableRecord, @retroactive PersistableRecord {
    public static let databaseTableName = "books"
}

extension Collection: @retroactive FetchableRecord, @retroactive PersistableRecord {
    public static let databaseTableName = "collections"
}

extension Tag: @retroactive FetchableRecord, @retroactive PersistableRecord {
    public static let databaseTableName = "tags"
}

extension ReadingProgress: @retroactive FetchableRecord, @retroactive PersistableRecord {
    public static let databaseTableName = "reading_progress"
}

extension BookTypographyOverrides: @retroactive FetchableRecord, @retroactive PersistableRecord {
    public static let databaseTableName = "book_typography_overrides"
}

extension Annotation: @retroactive FetchableRecord, @retroactive PersistableRecord {
    public static let databaseTableName = "annotations"
}

extension Bookmark: @retroactive FetchableRecord, @retroactive PersistableRecord {
    public static let databaseTableName = "bookmarks"
}

extension ReadingSession: @retroactive FetchableRecord, @retroactive PersistableRecord {
    public static let databaseTableName = "reading_sessions"
}

public enum RepositoryError: Error, LocalizedError, Equatable {
    case duplicateName(String)
    case emptyName
    case bookNotFound(String)
    case annotationNotFound(String)

    public var errorDescription: String? {
        switch self {
        case let .duplicateName(name):
            return "A collection or tag named \"\(name)\" already exists."
        case .emptyName:
            return "Name cannot be empty."
        case let .bookNotFound(id):
            return "Book not found: \(id)."
        case let .annotationNotFound(id):
            return "Annotation not found: \(id)."
        }
    }
}

enum FTSTokenizer {
    /// Turns arbitrary reader input into a conservative FTS5 prefix query.
    /// Tokens are stripped to letters/numbers, so no FTS5 operator can leak in.
    static func matchExpression(for query: String) -> String? {
        let tokens = query
            .lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
        guard !tokens.isEmpty else { return nil }
        return tokens.map { "\($0)*" }.joined(separator: " ")
    }
}
