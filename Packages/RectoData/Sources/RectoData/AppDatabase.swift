import Foundation
import GRDB
import RectoCore

/// SQLite database (WAL pool) with strict versioned migrations and FTS5
/// indexes for library and annotation search.
public final class AppDatabase: @unchecked Sendable {
    public let pool: DatabasePool
    public let path: String

    public init(path: String) throws {
        self.path = path
        var configuration = Configuration()
        configuration.foreignKeysEnabled = true
        let pool = try DatabasePool(path: path, configuration: configuration)
        try Self.migrate(pool)
        self.pool = pool
    }

    public func close() throws {
        try pool.close()
    }

    private static func migrate(_ writer: any DatabaseWriter) throws {
        var migrator = DatabaseMigrator()

        migrator.registerMigration("v1_initial") { db in
            try db.execute(sql: Self.schemaV1)
        }

        migrator.registerMigration("v2_rebuild_fts") { db in
            try db.execute(sql: "DELETE FROM books_fts;")
            try db.execute(sql: "DELETE FROM annotations_fts;")
            try db.execute(sql: """
                INSERT INTO books_fts (book_id, title, authors, series_name)
                SELECT id, title, authors, COALESCE(series_name, '') FROM books;
                INSERT INTO annotations_fts (annotation_id, book_id, quote_exact, note_body, chapter_title)
                SELECT id, book_id, quote_exact, COALESCE(note_body, ''), COALESCE(chapter_title, '') FROM annotations;
                """)
        }

        migrator.registerMigration("v3_reading_history") { db in
            try db.alter(table: "books") { table in
                table.add(column: "rating", .integer)
                table.add(column: "date_read", .text)
                table.add(column: "review", .text)
            }
        }

        migrator.registerMigration("v4_placeholders") { db in
            try db.alter(table: "books") { table in
                table.add(column: "is_placeholder", .boolean)
            }
        }

        migrator.registerMigration("v5_isbn") { db in
            try db.alter(table: "books") { table in
                table.add(column: "isbn", .text)
            }
        }

        migrator.registerMigration("v6_reading_activity") { db in
            try db.execute(sql: Self.schemaV6ReadingActivity)
        }

        try migrator.migrate(writer)
    }

    private static let schemaV6ReadingActivity = """
    CREATE TABLE reading_sessions (
        id TEXT PRIMARY KEY NOT NULL,
        book_id TEXT NOT NULL REFERENCES books(id) ON DELETE CASCADE,
        started_at_ms INTEGER NOT NULL,
        ended_at_ms INTEGER NOT NULL,
        active_seconds INTEGER NOT NULL,
        progression_read REAL NOT NULL,
        start_progression REAL NOT NULL,
        end_progression REAL NOT NULL,
        device_id TEXT NOT NULL,
        created_at_ms INTEGER NOT NULL
    );
    CREATE INDEX idx_reading_sessions_started ON reading_sessions(started_at_ms);
    CREATE INDEX idx_reading_sessions_book ON reading_sessions(book_id, started_at_ms);
    """

    private static let schemaV1 = """
    -- 1. Core books
    CREATE TABLE books (
        id TEXT PRIMARY KEY NOT NULL,
        content_hash TEXT NOT NULL UNIQUE,
        sha256 TEXT,
        file_path TEXT NOT NULL,
        file_size_bytes INTEGER NOT NULL,
        title TEXT NOT NULL,
        sort_title TEXT NOT NULL,
        subtitle TEXT,
        authors TEXT NOT NULL,
        sort_author TEXT NOT NULL,
        series_name TEXT,
        series_index REAL,
        language TEXT,
        publisher TEXT,
        published TEXT,
        description TEXT,
        cover_path TEXT,
        fallback_hue_index INTEGER NOT NULL DEFAULT 0,
        status TEXT NOT NULL DEFAULT 'unread',
        word_count INTEGER,
        added_at_ms INTEGER NOT NULL,
        last_opened_at_ms INTEGER,
        updated_at_ms INTEGER NOT NULL
    );
    CREATE INDEX idx_books_status ON books(status);
    CREATE INDEX idx_books_last_opened ON books(last_opened_at_ms DESC);
    CREATE INDEX idx_books_series ON books(series_name, series_index);

    -- 2. Collections (many-to-many)
    CREATE TABLE collections (
        id TEXT PRIMARY KEY NOT NULL,
        name TEXT NOT NULL UNIQUE COLLATE NOCASE,
        sort_order INTEGER NOT NULL DEFAULT 0,
        created_at_ms INTEGER NOT NULL,
        updated_at_ms INTEGER NOT NULL
    );
    CREATE TABLE book_collections (
        book_id TEXT NOT NULL REFERENCES books(id) ON DELETE CASCADE,
        collection_id TEXT NOT NULL REFERENCES collections(id) ON DELETE CASCADE,
        added_at_ms INTEGER NOT NULL,
        PRIMARY KEY (book_id, collection_id)
    );
    CREATE INDEX idx_book_collections_collection ON book_collections(collection_id);

    -- 3. Tags (many-to-many)
    CREATE TABLE tags (
        id TEXT PRIMARY KEY NOT NULL,
        name TEXT NOT NULL UNIQUE COLLATE NOCASE
    );
    CREATE TABLE book_tags (
        book_id TEXT NOT NULL REFERENCES books(id) ON DELETE CASCADE,
        tag_id TEXT NOT NULL REFERENCES tags(id) ON DELETE CASCADE,
        PRIMARY KEY (book_id, tag_id)
    );
    CREATE INDEX idx_book_tags_tag ON book_tags(tag_id);

    -- 4. Reading progress (sync-ready)
    CREATE TABLE reading_progress (
        book_id TEXT PRIMARY KEY NOT NULL REFERENCES books(id) ON DELETE CASCADE,
        locator_json TEXT NOT NULL,
        total_progression REAL NOT NULL DEFAULT 0.0,
        chapter_title TEXT,
        chapter_progression REAL,
        device_id TEXT NOT NULL,
        updated_at_ms INTEGER NOT NULL
    );

    -- 5. Per-book typography overrides (NULL inherits global default)
    CREATE TABLE book_typography_overrides (
        book_id TEXT PRIMARY KEY NOT NULL REFERENCES books(id) ON DELETE CASCADE,
        theme_id TEXT,
        font_family TEXT,
        font_size_scale REAL,
        line_height REAL,
        margin_preset TEXT,
        text_alignment TEXT,
        hyphenation INTEGER,
        flow_mode TEXT,
        css_mode TEXT,
        updated_at_ms INTEGER NOT NULL
    );

    -- 6. Annotations (triple-anchored highlights + notes)
    CREATE TABLE annotations (
        id TEXT PRIMARY KEY NOT NULL,
        book_id TEXT NOT NULL REFERENCES books(id) ON DELETE CASCADE,
        locator_json TEXT NOT NULL,
        total_progression REAL NOT NULL,
        chapter_title TEXT,
        quote_exact TEXT NOT NULL,
        quote_prefix TEXT,
        quote_suffix TEXT,
        note_body TEXT,
        color_key TEXT NOT NULL DEFAULT 'ochre',
        style TEXT NOT NULL DEFAULT 'highlight',
        device_id TEXT NOT NULL,
        created_at_ms INTEGER NOT NULL,
        updated_at_ms INTEGER NOT NULL
    );
    CREATE INDEX idx_annotations_book_prog ON annotations(book_id, total_progression ASC);
    CREATE INDEX idx_annotations_updated ON annotations(updated_at_ms DESC);

    -- 7. Bookmarks
    CREATE TABLE bookmarks (
        id TEXT PRIMARY KEY NOT NULL,
        book_id TEXT NOT NULL REFERENCES books(id) ON DELETE CASCADE,
        locator_json TEXT NOT NULL,
        total_progression REAL NOT NULL,
        chapter_title TEXT,
        excerpt TEXT,
        device_id TEXT NOT NULL,
        created_at_ms INTEGER NOT NULL
    );
    CREATE INDEX idx_bookmarks_book_prog ON bookmarks(book_id, total_progression ASC);

    -- 8. FTS5 indexes (maintained transactionally by repositories)
    CREATE VIRTUAL TABLE books_fts USING fts5(
        book_id UNINDEXED,
        title,
        authors,
        series_name,
        tokenize = 'unicode61 remove_diacritics 2'
    );
    CREATE VIRTUAL TABLE annotations_fts USING fts5(
        annotation_id UNINDEXED,
        book_id UNINDEXED,
        quote_exact,
        note_body,
        chapter_title,
        tokenize = 'unicode61 remove_diacritics 2'
    );
    """
}
