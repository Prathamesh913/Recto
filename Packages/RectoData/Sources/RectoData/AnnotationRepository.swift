import Foundation
import GRDB
import RectoCore

public struct AnnotationRepository: Sendable {
    public let db: AppDatabase

    public init(db: AppDatabase) {
        self.db = db
    }

    // MARK: Annotations

    public func annotations(forBookID bookID: String) async throws -> [Annotation] {
        try await db.pool.read { database in
            try Annotation.fetchAll(
                database,
                sql: "SELECT * FROM annotations WHERE book_id = ? ORDER BY total_progression ASC, created_at_ms ASC, id ASC",
                arguments: [bookID]
            )
        }
    }

    public func annotation(id: String) async throws -> Annotation? {
        try await db.pool.read { database in
            try Annotation.fetchOne(database, key: id)
        }
    }

    public func save(_ annotation: Annotation) async throws {
        try await db.pool.write { database in
            try annotation.save(database)
            try Self.reindex(annotation, in: database)
        }
    }

    @discardableResult
    public func delete(annotationID: String) async throws -> Bool {
        try await db.pool.write { database in
            try database.execute(sql: "DELETE FROM annotations_fts WHERE annotation_id = ?", arguments: [annotationID])
            try database.execute(sql: "DELETE FROM annotations WHERE id = ?", arguments: [annotationID])
            return database.changesCount > 0
        }
    }

    /// All annotations across the library, newest-updated first. Used to
    /// surface the latest highlight for each book in the Library Reel.
    public func allAnnotations() async throws -> [Annotation] {
        try await db.pool.read { database in
            try Annotation.fetchAll(
                database,
                sql: "SELECT * FROM annotations ORDER BY updated_at_ms DESC, created_at_ms DESC, id DESC"
            )
        }
    }

    public func countAnnotations() async throws -> Int {
        try await db.pool.read { database in
            try Int.fetchOne(database, sql: "SELECT COUNT(*) FROM annotations") ?? 0
        }
    }

    public func bookTitlesWithAnnotations() async throws -> [(id: String, title: String)] {
        try await db.pool.read { database in
            let rows = try Row.fetchAll(
                database,
                sql: """
                    SELECT b.id AS book_id, b.title AS book_title
                    FROM books b
                    WHERE EXISTS (SELECT 1 FROM annotations a WHERE a.book_id = b.id)
                    ORDER BY b.sort_title COLLATE NOCASE ASC
                    """
            )
            return rows.map { row in
                (id: row["book_id"] as String, title: row["book_title"] as String)
            }
        }
    }

    /// Cross-library feed for the Notes tab. Full-text search runs through
    /// `annotations_fts` (FTS5), combined with color, book and date filters.
    public func globalAnnotations(
        search: String = "",
        colorKey: HighlightColorKey? = nil,
        bookID: String? = nil,
        dateFilter: NotesDateFilter = .any,
        referenceMs: Int64 = nowMs()
    ) async throws -> [AnnotationWithBook] {
        let trimmed = search.trimmingCharacters(in: .whitespacesAndNewlines)
        var clauses: [String] = []
        var args: [(any DatabaseValueConvertible)?] = []

        if !trimmed.isEmpty {
            guard let expression = FTSTokenizer.matchExpression(for: trimmed) else {
                return []
            }
            clauses.append("a.id IN (SELECT annotation_id FROM annotations_fts WHERE annotations_fts MATCH ?)")
            args.append(expression)
        }
        if let colorKey {
            clauses.append("a.color_key = ?")
            args.append(colorKey.rawValue)
        }
        if let bookID, !bookID.isEmpty {
            clauses.append("a.book_id = ?")
            args.append(bookID)
        }
        if let cutoff = Self.cutoffMs(for: dateFilter, referenceMs: referenceMs) {
            clauses.append("a.created_at_ms >= ?")
            args.append(cutoff)
        }

        let whereClause = clauses.isEmpty ? "" : "WHERE " + clauses.joined(separator: " AND ")
        let sql = """
            SELECT a.*, b.title AS recto_book_title, b.authors AS recto_book_authors
            FROM annotations a
            JOIN books b ON b.id = a.book_id
            \(whereClause)
            ORDER BY a.created_at_ms DESC, a.id DESC
            """
        let statementArguments = StatementArguments(args)
        return try await db.pool.read { database in
            let rows = try Row.fetchAll(database, sql: sql, arguments: statementArguments)
            return try rows.map { row in
                let annotation = try Annotation(row: row)
                let title = try row.decode(String.self, forColumn: "recto_book_title")
                let authors = try row.decode(String.self, forColumn: "recto_book_authors")
                return AnnotationWithBook(annotation: annotation, bookTitle: title, bookAuthors: authors)
            }
        }
    }

    // MARK: Bookmarks

    public func bookmarks(forBookID bookID: String) async throws -> [Bookmark] {
        try await db.pool.read { database in
            try Bookmark.fetchAll(
                database,
                sql: "SELECT * FROM bookmarks WHERE book_id = ? ORDER BY total_progression ASC, created_at_ms ASC",
                arguments: [bookID]
            )
        }
    }

    public func saveBookmark(_ bookmark: Bookmark) async throws {
        try await db.pool.write { database in
            try bookmark.save(database)
        }
    }

    @discardableResult
    public func deleteBookmark(id: String) async throws -> Bool {
        try await db.pool.write { database in
            try database.execute(sql: "DELETE FROM bookmarks WHERE id = ?", arguments: [id])
            return database.changesCount > 0
        }
    }

    public func countBookmarks() async throws -> Int {
        try await db.pool.read { database in
            try Int.fetchOne(database, sql: "SELECT COUNT(*) FROM bookmarks") ?? 0
        }
    }

    // MARK: Helpers

    static func reindex(_ annotation: Annotation, in database: Database) throws {
        try database.execute(sql: "DELETE FROM annotations_fts WHERE annotation_id = ?", arguments: [annotation.id])
        try database.execute(
            sql: "INSERT INTO annotations_fts (annotation_id, book_id, quote_exact, note_body, chapter_title) VALUES (?, ?, ?, ?, ?)",
            arguments: [
                annotation.id,
                annotation.bookId,
                annotation.quoteExact,
                annotation.noteBody ?? "",
                annotation.chapterTitle ?? "",
            ]
        )
    }

    static func cutoffMs(for filter: NotesDateFilter, referenceMs: Int64) -> Int64? {
        switch filter {
        case .any:
            return nil
        case .today:
            let date = Date(timeIntervalSince1970: Double(referenceMs) / 1000)
            let start = Calendar.current.startOfDay(for: date)
            return Int64(start.timeIntervalSince1970 * 1000)
        case .week:
            return referenceMs - 7 * 24 * 60 * 60 * 1000
        case .month:
            return referenceMs - 30 * 24 * 60 * 60 * 1000
        }
    }
}
