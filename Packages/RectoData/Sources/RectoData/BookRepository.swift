import Foundation
import GRDB
import RectoCore

public struct BookRepository: Sendable {
    public let db: AppDatabase

    public init(db: AppDatabase) {
        self.db = db
    }

    // MARK: Reads

    /// Imported EPUB library books. Metadata-only want-to-read placeholders
    /// are excluded unless explicitly requested via `includePlaceholders`.
    public func allBooks(includePlaceholders: Bool = false) async throws -> [Book] {
        let placeholderFilter = includePlaceholders ? "" : "WHERE COALESCE(is_placeholder, 0) = 0 "
        return try await db.pool.read { database in
            try Book.fetchAll(
                database,
                sql: "SELECT * FROM books \(placeholderFilter)ORDER BY (last_opened_at_ms IS NULL) ASC, last_opened_at_ms DESC, added_at_ms DESC, id ASC"
            )
        }
    }

    /// Includes metadata-only Goodreads want-to-read placeholders. Used by
    /// Goodreads sync/backup paths only; the Library/Reel/Index never should.
    public func allBooksIncludingPlaceholders() async throws -> [Book] {
        try await allBooks(includePlaceholders: true)
    }

    public func placeholderBooks() async throws -> [Book] {
        try await db.pool.read { database in
            try Book.fetchAll(
                database,
                sql: "SELECT * FROM books WHERE is_placeholder = 1 ORDER BY sort_title COLLATE NOCASE ASC, id ASC"
            )
        }
    }

    public func countPlaceholderBooks() async throws -> Int {
        try await db.pool.read { database in
            try Int.fetchOne(
                database,
                sql: "SELECT COUNT(*) FROM books WHERE is_placeholder = 1"
            ) ?? 0
        }
    }

    public func book(id: String) async throws -> Book? {
        try await db.pool.read { database in
            try Book.fetchOne(database, key: id)
        }
    }

    public func book(contentHash: String) async throws -> Book? {
        try await db.pool.read { database in
            try Book.fetchOne(database, sql: "SELECT * FROM books WHERE content_hash = ? LIMIT 1", arguments: [contentHash])
        }
    }

    public func lastOpenedBook() async throws -> Book? {
        try await db.pool.read { database in
            try Book.fetchOne(
                database,
                sql: "SELECT * FROM books WHERE last_opened_at_ms IS NOT NULL ORDER BY last_opened_at_ms DESC LIMIT 1"
            )
        }
    }

    public func countBooks() async throws -> Int {
        try await db.pool.read { database in
            try Int.fetchOne(
                database,
                sql: "SELECT COUNT(*) FROM books WHERE COALESCE(is_placeholder, 0) = 0"
            ) ?? 0
        }
    }

    // MARK: Unified library query

    public func library(
        filter: LibraryFilter,
        collectionID: String?,
        search: String,
        sort: LibrarySort,
        ascending: Bool,
        ratingFilter: LibraryRatingFilter = .any,
        completionFilter: LibraryCompletionFilter = .any,
        reviewFilter: LibraryReviewFilter = .any
    ) async throws -> [Book] {
        let trimmedSearch = search.trimmingCharacters(in: .whitespacesAndNewlines)
        var clauses: [String] = ["COALESCE(b.is_placeholder, 0) = 0"]
        var args: [(any DatabaseValueConvertible)?] = []

        switch filter {
        case .all:
            break
        case .reading:
            clauses.append("b.status = ?")
            args.append(BookStatus.reading.rawValue)
        case .unread:
            clauses.append("b.status = ?")
            args.append(BookStatus.unread.rawValue)
        case .finished:
            clauses.append("b.status = ?")
            args.append(BookStatus.finished.rawValue)
        case .unassigned:
            clauses.append("NOT EXISTS (SELECT 1 FROM book_collections bc WHERE bc.book_id = b.id)")
        }

        switch ratingFilter {
        case .any:
            break
        case .rated:
            clauses.append("b.rating IS NOT NULL")
        case .unrated:
            clauses.append("b.rating IS NULL")
        case .fourPlus:
            clauses.append("b.rating >= 4")
        case .five:
            clauses.append("b.rating = 5")
        }

        let now = Date()
        let calendar = Calendar.current
        let currentYear = calendar.component(.year, from: now)
        let currentMonth = calendar.component(.month, from: now)
        switch completionFilter {
        case .any:
            break
        case .completed:
            clauses.append("b.date_read IS NOT NULL AND b.date_read <> ''")
        case .thisMonth:
            clauses.append("substr(b.date_read, 1, 7) = ?")
            args.append(String(format: "%04d-%02d", currentYear, currentMonth))
        case .thisYear:
            clauses.append("substr(b.date_read, 1, 4) = ?")
            args.append(String(currentYear))
        case .lastYear:
            clauses.append("substr(b.date_read, 1, 4) = ?")
            args.append(String(currentYear - 1))
        case .missing:
            clauses.append("(b.date_read IS NULL OR b.date_read = '')")
        }

        switch reviewFilter {
        case .any:
            break
        case .hasReview:
            clauses.append("b.review IS NOT NULL AND trim(b.review) <> ''")
        case .noReview:
            clauses.append("(b.review IS NULL OR trim(b.review) = '')")
        }

        if let collectionID, !collectionID.isEmpty {
            clauses.append("EXISTS (SELECT 1 FROM book_collections bc WHERE bc.book_id = b.id AND bc.collection_id = ?)")
            args.append(collectionID)
        }

        if !trimmedSearch.isEmpty {
            let lowered = trimmedSearch.lowercased()
            var searchClauses: [String] = []
            if let expression = FTSTokenizer.matchExpression(for: trimmedSearch) {
                searchClauses.append("b.id IN (SELECT book_id FROM books_fts WHERE books_fts MATCH ?)")
                args.append(expression)
            }
            searchClauses.append("EXISTS (SELECT 1 FROM book_tags bt JOIN tags t ON t.id = bt.tag_id WHERE bt.book_id = b.id AND instr(lower(t.name), ?) > 0)")
            args.append(lowered)
            searchClauses.append("EXISTS (SELECT 1 FROM book_collections bc JOIN collections c ON c.id = bc.collection_id WHERE bc.book_id = b.id AND instr(lower(c.name), ?) > 0)")
            args.append(lowered)
            clauses.append("(" + searchClauses.joined(separator: " OR ") + ")")
        }

        let order: String
        switch sort {
        case .recentlyRead:
            if ascending {
                order = "COALESCE(b.last_opened_at_ms, 0) ASC, b.added_at_ms ASC"
            } else {
                order = "COALESCE(b.last_opened_at_ms, 0) DESC, b.added_at_ms DESC"
            }
        case .dateAdded:
            order = "b.added_at_ms \(ascending ? "ASC" : "DESC")"
        case .title:
            order = "b.sort_title COLLATE NOCASE \(ascending ? "ASC" : "DESC")"
        case .author:
            order = "b.sort_author COLLATE NOCASE \(ascending ? "ASC" : "DESC")"
        case .progress:
            order = "COALESCE(p.total_progression, 0) \(ascending ? "ASC" : "DESC")"
        case .seriesOrder:
            if ascending {
                order = "(b.series_name IS NULL) ASC, b.series_name COLLATE NOCASE ASC, COALESCE(b.series_index, 1e9) ASC, b.sort_title COLLATE NOCASE ASC"
            } else {
                order = "(b.series_name IS NULL) ASC, b.series_name COLLATE NOCASE DESC, COALESCE(b.series_index, 1e9) DESC, b.sort_title COLLATE NOCASE DESC"
            }
        case .rating:
            order = "(b.rating IS NULL) ASC, b.rating \(ascending ? "ASC" : "DESC")"
        case .dateCompleted:
            order = "(b.date_read IS NULL OR b.date_read = '') ASC, b.date_read \(ascending ? "ASC" : "DESC")"
        }

        let whereClause = clauses.isEmpty ? "" : "WHERE " + clauses.joined(separator: " AND ")
        let sql = """
            SELECT b.* FROM books b
            LEFT JOIN reading_progress p ON p.book_id = b.id
            \(whereClause)
            ORDER BY \(order), b.sort_title COLLATE NOCASE ASC, b.id ASC
            """
        let statementArguments = StatementArguments(args)
        return try await db.pool.read { database in
            try Book.fetchAll(database, sql: sql, arguments: statementArguments)
        }
    }

    // MARK: Writes

    public func saveBook(_ book: Book) async throws {
        try await db.pool.write { database in
            try book.save(database)
            try Self.reindexBook(book, in: database)
        }
    }

    public func deleteBook(id: String) async throws -> Bool {
        try await db.pool.write { database in
            try database.execute(
                sql: "DELETE FROM annotations_fts WHERE annotation_id IN (SELECT id FROM annotations WHERE book_id = ?)",
                arguments: [id]
            )
            try database.execute(sql: "DELETE FROM books_fts WHERE book_id = ?", arguments: [id])
            try database.execute(sql: "DELETE FROM books WHERE id = ?", arguments: [id])
            return database.changesCount > 0
        }
    }

    @discardableResult
    public func setStatus(bookID: String, status: BookStatus) async throws -> Bool {
        try await db.pool.write { database in
            try database.execute(
                sql: "UPDATE books SET status = ?, updated_at_ms = ? WHERE id = ?",
                arguments: [status.rawValue, nowMs(), bookID]
            )
            return database.changesCount > 0
        }
    }

    /// Records an open for the smart-launch "Resume Last Book" and promotes a
    /// never-opened book to Reading.
    @discardableResult
    public func markOpened(bookID: String) async throws -> Bool {
        let timestamp = nowMs()
        return try await db.pool.write { database in
            try database.execute(
                sql: """
                    UPDATE books
                    SET last_opened_at_ms = ?,
                        status = CASE WHEN status = 'unread' THEN 'reading' ELSE status END,
                        updated_at_ms = ?
                    WHERE id = ?
                    """,
                arguments: [timestamp, timestamp, bookID]
            )
            return database.changesCount > 0
        }
    }

    // MARK: Reading progress

    public func progress(forBookID bookID: String) async throws -> ReadingProgress? {
        try await db.pool.read { database in
            try ReadingProgress.fetchOne(database, key: bookID)
        }
    }

    public func allProgress() async throws -> [ReadingProgress] {
        try await db.pool.read { database in
            try ReadingProgress.fetchAll(database, sql: "SELECT * FROM reading_progress")
        }
    }

    public func progressMap() async throws -> [String: Double] {
        let rows = try await allProgress()
        return Dictionary(rows.map { ($0.bookId, $0.totalProgression) }, uniquingKeysWith: { _, last in last })
    }

    public func saveProgress(_ progress: ReadingProgress) async throws {
        try await db.pool.write { database in
            try database.execute(
                sql: """
                    INSERT INTO reading_progress
                        (book_id, locator_json, total_progression, chapter_title, chapter_progression, device_id, updated_at_ms)
                    VALUES (?, ?, ?, ?, ?, ?, ?)
                    ON CONFLICT(book_id) DO UPDATE SET
                        locator_json = excluded.locator_json,
                        total_progression = excluded.total_progression,
                        chapter_title = excluded.chapter_title,
                        chapter_progression = excluded.chapter_progression,
                        device_id = excluded.device_id,
                        updated_at_ms = excluded.updated_at_ms
                    """,
                arguments: [
                    progress.bookId,
                    progress.locatorJson,
                    progress.totalProgression,
                    progress.chapterTitle,
                    progress.chapterProgression,
                    progress.deviceId,
                    progress.updatedAtMs,
                ]
            )
        }
    }

    // MARK: Reading activity

    public func saveReadingSession(_ session: ReadingSession) async throws {
        try await db.pool.write { database in
            try session.save(database)
        }
    }

    public func allReadingSessions() async throws -> [ReadingSession] {
        try await db.pool.read { database in
            try ReadingSession.fetchAll(
                database,
                sql: "SELECT * FROM reading_sessions ORDER BY started_at_ms ASC, id ASC"
            )
        }
    }

    public func readingSessions(forBookID bookID: String) async throws -> [ReadingSession] {
        try await db.pool.read { database in
            try ReadingSession.fetchAll(
                database,
                sql: "SELECT * FROM reading_sessions WHERE book_id = ? ORDER BY started_at_ms ASC, id ASC",
                arguments: [bookID]
            )
        }
    }

    public func readingSecondsByBook() async throws -> [String: Int] {
        try await db.pool.read { database in
            let rows = try Row.fetchAll(
                database,
                sql: "SELECT book_id, SUM(active_seconds) AS total FROM reading_sessions GROUP BY book_id"
            )
            var totals: [String: Int] = [:]
            for row in rows {
                let bookID: String = row["book_id"]
                let total: Int = row["total"]
                totals[bookID] = total
            }
            return totals
        }
    }

    // MARK: Typography overrides

    public func typographyOverrides(forBookID bookID: String) async throws -> BookTypographyOverrides? {
        try await db.pool.read { database in
            try BookTypographyOverrides.fetchOne(database, key: bookID)
        }
    }

    public func saveTypographyOverrides(_ overrides: BookTypographyOverrides) async throws {
        try await db.pool.write { database in
            if overrides.hasAnyOverride {
                try overrides.save(database)
            } else {
                try database.execute(
                    sql: "DELETE FROM book_typography_overrides WHERE book_id = ?",
                    arguments: [overrides.bookId]
                )
            }
        }
    }

    public func deleteTypographyOverrides(bookID: String) async throws {
        try await db.pool.write { database in
            try database.execute(sql: "DELETE FROM book_typography_overrides WHERE book_id = ?", arguments: [bookID])
        }
    }

    // MARK: Collections

    public func collections() async throws -> [Collection] {
        try await db.pool.read { database in
            try Collection.fetchAll(database, sql: "SELECT * FROM collections ORDER BY sort_order ASC, name COLLATE NOCASE ASC")
        }
    }

    public func collections(forBookID bookID: String) async throws -> [Collection] {
        try await db.pool.read { database in
            try Collection.fetchAll(
                database,
                sql: """
                    SELECT c.* FROM collections c
                    JOIN book_collections bc ON bc.collection_id = c.id
                    WHERE bc.book_id = ?
                    ORDER BY c.sort_order ASC, c.name COLLATE NOCASE ASC
                    """,
                arguments: [bookID]
            )
        }
    }

    public func collectionIDsByBook() async throws -> [String: Set<String>] {
        try await db.pool.read { database in
            let rows = try Row.fetchAll(database, sql: "SELECT book_id, collection_id FROM book_collections")
            var map: [String: Set<String>] = [:]
            for row in rows {
                let bookID: String = row["book_id"]
                let collectionID: String = row["collection_id"]
                map[bookID, default: []].insert(collectionID)
            }
            return map
        }
    }

    @discardableResult
    public func createCollection(name: String) async throws -> Collection {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw RepositoryError.emptyName }
        return try await db.pool.write { database in
            if let existing = try Collection.fetchOne(database, sql: "SELECT * FROM collections WHERE name = ? COLLATE NOCASE", arguments: [trimmed]) {
                throw RepositoryError.duplicateName(existing.name)
            }
            let nextOrder = try Int.fetchOne(database, sql: "SELECT COALESCE(MAX(sort_order), -1) + 1 FROM collections") ?? 0
            let collection = Collection(name: trimmed, sortOrder: nextOrder)
            try collection.insert(database)
            return collection
        }
    }

    public func renameCollection(id: String, name: String) async throws {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw RepositoryError.emptyName }
        try await db.pool.write { database in
            if let existing = try Collection.fetchOne(database, sql: "SELECT * FROM collections WHERE name = ? COLLATE NOCASE AND id <> ?", arguments: [trimmed, id]) {
                throw RepositoryError.duplicateName(existing.name)
            }
            try database.execute(
                sql: "UPDATE collections SET name = ?, updated_at_ms = ? WHERE id = ?",
                arguments: [trimmed, nowMs(), id]
            )
        }
    }

    public func deleteCollection(id: String) async throws {
        try await db.pool.write { database in
            try database.execute(sql: "DELETE FROM collections WHERE id = ?", arguments: [id])
        }
    }

    public func addBook(_ bookID: String, toCollection collectionID: String) async throws {
        try await db.pool.write { database in
            try database.execute(
                sql: "INSERT OR IGNORE INTO book_collections (book_id, collection_id, added_at_ms) VALUES (?, ?, ?)",
                arguments: [bookID, collectionID, nowMs()]
            )
        }
    }

    public func removeBook(_ bookID: String, fromCollection collectionID: String) async throws {
        try await db.pool.write { database in
            try database.execute(
                sql: "DELETE FROM book_collections WHERE book_id = ? AND collection_id = ?",
                arguments: [bookID, collectionID]
            )
        }
    }

    public func setCollections(bookID: String, collectionIDs: Set<String>) async throws {
        try await db.pool.write { database in
            try database.execute(sql: "DELETE FROM book_collections WHERE book_id = ?", arguments: [bookID])
            let timestamp = nowMs()
            for collectionID in collectionIDs {
                try database.execute(
                    sql: "INSERT OR IGNORE INTO book_collections (book_id, collection_id, added_at_ms) VALUES (?, ?, ?)",
                    arguments: [bookID, collectionID, timestamp]
                )
            }
        }
    }

    // MARK: Tags

    public func tags() async throws -> [Tag] {
        try await db.pool.read { database in
            try Tag.fetchAll(database, sql: "SELECT * FROM tags ORDER BY name COLLATE NOCASE ASC")
        }
    }

    public func tags(forBookID bookID: String) async throws -> [Tag] {
        try await db.pool.read { database in
            try Tag.fetchAll(
                database,
                sql: """
                    SELECT t.* FROM tags t
                    JOIN book_tags bt ON bt.tag_id = t.id
                    WHERE bt.book_id = ?
                    ORDER BY t.name COLLATE NOCASE ASC
                    """,
                arguments: [bookID]
            )
        }
    }

    public func setTags(bookID: String, names: [String]) async throws -> [Tag] {
        let cleaned: [String] = {
            var seen = Set<String>()
            var result: [String] = []
            for raw in names {
                let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { continue }
                let key = trimmed.lowercased()
                if seen.insert(key).inserted {
                    result.append(trimmed)
                }
            }
            return result
        }()

        return try await db.pool.write { database in
            var resolved: [Tag] = []
            for name in cleaned {
                if let existing = try Tag.fetchOne(database, sql: "SELECT * FROM tags WHERE name = ? COLLATE NOCASE", arguments: [name]) {
                    resolved.append(existing)
                } else {
                    let tag = Tag(name: name)
                    try tag.insert(database)
                    resolved.append(tag)
                }
            }
            try database.execute(sql: "DELETE FROM book_tags WHERE book_id = ?", arguments: [bookID])
            for tag in resolved {
                try database.execute(
                    sql: "INSERT OR IGNORE INTO book_tags (book_id, tag_id) VALUES (?, ?)",
                    arguments: [bookID, tag.id]
                )
            }
            return resolved.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        }
    }

    @discardableResult
    public func createTag(name: String) async throws -> Tag {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw RepositoryError.emptyName }
        return try await db.pool.write { database in
            if let existing = try Tag.fetchOne(database, sql: "SELECT * FROM tags WHERE name = ? COLLATE NOCASE", arguments: [trimmed]) {
                throw RepositoryError.duplicateName(existing.name)
            }
            let tag = Tag(name: trimmed)
            try tag.insert(database)
            return tag
        }
    }

    public func renameTag(id: String, name: String) async throws {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw RepositoryError.emptyName }
        try await db.pool.write { database in
            if let existing = try Tag.fetchOne(database, sql: "SELECT * FROM tags WHERE name = ? COLLATE NOCASE AND id <> ?", arguments: [trimmed, id]) {
                throw RepositoryError.duplicateName(existing.name)
            }
            try database.execute(sql: "UPDATE tags SET name = ? WHERE id = ?", arguments: [trimmed, id])
        }
    }

    public func deleteTag(id: String) async throws {
        try await db.pool.write { database in
            try database.execute(sql: "DELETE FROM tags WHERE id = ?", arguments: [id])
        }
    }

    public func tagUsageCounts() async throws -> [String: Int] {
        try await db.pool.read { database in
            let rows = try Row.fetchAll(
                database,
                sql: "SELECT tag_id, COUNT(*) AS total FROM book_tags GROUP BY tag_id"
            )
            var counts: [String: Int] = [:]
            for row in rows {
                let tagID: String = row["tag_id"]
                let total: Int = row["total"]
                counts[tagID] = total
            }
            return counts
        }
    }

    // MARK: Backup snapshot

    public func exportBackupData() async throws -> LibraryBackupData {
        try await db.pool.read { database in
            LibraryBackupData(
                books: try Book.fetchAll(database, sql: "SELECT * FROM books ORDER BY added_at_ms ASC, id ASC"),
                collections: try Collection.fetchAll(database, sql: "SELECT * FROM collections ORDER BY sort_order ASC, id ASC"),
                tags: try Tag.fetchAll(database, sql: "SELECT * FROM tags ORDER BY name COLLATE NOCASE ASC, id ASC"),
                bookCollections: try Row.fetchAll(database, sql: "SELECT * FROM book_collections ORDER BY book_id ASC, collection_id ASC").map {
                    BookCollection(bookId: $0["book_id"], collectionId: $0["collection_id"], addedAtMs: $0["added_at_ms"])
                },
                bookTags: try Row.fetchAll(database, sql: "SELECT * FROM book_tags ORDER BY book_id ASC, tag_id ASC").map {
                    BookTag(bookId: $0["book_id"], tagId: $0["tag_id"])
                },
                readingProgress: try ReadingProgress.fetchAll(database, sql: "SELECT * FROM reading_progress ORDER BY book_id ASC"),
                typographyOverrides: try BookTypographyOverrides.fetchAll(database, sql: "SELECT * FROM book_typography_overrides ORDER BY book_id ASC"),
                annotations: try Annotation.fetchAll(database, sql: "SELECT * FROM annotations ORDER BY created_at_ms ASC, id ASC"),
                bookmarks: try Bookmark.fetchAll(database, sql: "SELECT * FROM bookmarks ORDER BY created_at_ms ASC, id ASC"),
                readingSessions: try ReadingSession.fetchAll(database, sql: "SELECT * FROM reading_sessions ORDER BY started_at_ms ASC, id ASC")
            )
        }
    }

    // MARK: FTS maintenance

    static func reindexBook(_ book: Book, in database: Database) throws {
        try database.execute(sql: "DELETE FROM books_fts WHERE book_id = ?", arguments: [book.id])
        try database.execute(
            sql: "INSERT INTO books_fts (book_id, title, authors, series_name) VALUES (?, ?, ?, ?)",
            arguments: [book.id, book.title, book.authors, book.seriesName ?? ""]
        )
    }

    static func rebuildAllFTS(in database: Database) throws {
        try database.execute(sql: "DELETE FROM books_fts")
        try database.execute(sql: "DELETE FROM annotations_fts")
        try database.execute(sql: """
            INSERT INTO books_fts (book_id, title, authors, series_name)
            SELECT id, title, authors, COALESCE(series_name, '') FROM books;
            """)
        try database.execute(sql: """
            INSERT INTO annotations_fts (annotation_id, book_id, quote_exact, note_body, chapter_title)
            SELECT id, book_id, quote_exact, COALESCE(note_body, ''), COALESCE(chapter_title, '') FROM annotations;
            """)
    }
}
