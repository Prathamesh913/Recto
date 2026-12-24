import Foundation
import GRDB
import RectoCore

/// Non-destructive backup restore. Records are matched by content hash (books),
/// annotation id, collection/tag name (case-insensitive) and never overwrite a
/// newer local edit. Position conflicts larger than 0.5% are kept locally and
/// counted so the UI can report them.
public struct BackupMerger: Sendable {
    public let db: AppDatabase

    public init(db: AppDatabase) {
        self.db = db
    }

    public func merge(manifest: BackupManifest, availableBookHashes: Set<String>) async throws -> BackupMergeResult {
        try await db.pool.write { database in
            try Self.merge(manifest: manifest, availableBookHashes: availableBookHashes, database: database)
        }
    }

    static func merge(manifest: BackupManifest, availableBookHashes: Set<String>, database: Database) throws -> BackupMergeResult {
        var result = BackupMergeResult()

        // MARK: Books
        let existingBooks = try Book.fetchAll(database)
        var localByHash: [String: Book] = Dictionary(uniqueKeysWithValues: existingBooks.map { ($0.contentHash, $0) })
        var existingIDs = Set(existingBooks.map(\.id))
        var mappedBookIDs: [String: String] = [:]

        for remote in manifest.books {
            if let local = localByHash[remote.contentHash] {
                mappedBookIDs[remote.id] = local.id
                if remote.updatedAtMs > local.updatedAtMs {
                    var merged = remote
                    merged.id = local.id
                    merged.filePath = local.filePath
                    merged.coverPath = local.coverPath ?? remote.coverPath
                    merged.fallbackHueIndex = local.fallbackHueIndex
                    merged.sortTitle = BookSorting.sortTitle(for: merged.title)
                    merged.sortAuthor = BookSorting.sortAuthor(for: merged.authors)
                    try merged.save(database)
                    localByHash[remote.contentHash] = merged
                    result.booksUpdated += 1
                }
            } else if availableBookHashes.contains(remote.contentHash) || remote.isPlaceholderEntry {
                var inserted = remote
                if existingIDs.contains(inserted.id) {
                    inserted.id = UUID().uuidString
                }
                inserted.filePath = inserted.isPlaceholderEntry
                    ? ""
                    : "Books/\(remote.contentHash)/\(remote.format.standardBookFileName)"
                inserted.sortTitle = BookSorting.sortTitle(for: inserted.title)
                inserted.sortAuthor = BookSorting.sortAuthor(for: inserted.authors)
                try inserted.insert(database)
                existingIDs.insert(inserted.id)
                localByHash[remote.contentHash] = inserted
                mappedBookIDs[remote.id] = inserted.id
                result.booksAdded += 1
            } else {
                result.booksSkippedMissingFile += 1
            }
        }

        // MARK: Collections
        let existingCollections = try Collection.fetchAll(database)
        var collectionsByName: [String: Collection] = Dictionary(
            existingCollections.map { ($0.name.lowercased(), $0) },
            uniquingKeysWith: { first, _ in first }
        )
        var usedCollectionIDs = Set(existingCollections.map(\.id))
        var mappedCollectionIDs: [String: String] = [:]

        for remote in manifest.collections {
            let key = remote.name.lowercased()
            if let existing = collectionsByName[key] {
                mappedCollectionIDs[remote.id] = existing.id
                continue
            }
            var toInsert = remote
            if usedCollectionIDs.contains(toInsert.id) {
                toInsert.id = UUID().uuidString
            }
            try toInsert.insert(database)
            usedCollectionIDs.insert(toInsert.id)
            collectionsByName[key] = toInsert
            mappedCollectionIDs[remote.id] = toInsert.id
            result.collectionsAdded += 1
        }

        // MARK: Tags
        let existingTags = try Tag.fetchAll(database)
        var tagsByName: [String: Tag] = Dictionary(
            existingTags.map { ($0.name.lowercased(), $0) },
            uniquingKeysWith: { first, _ in first }
        )
        var usedTagIDs = Set(existingTags.map(\.id))
        var mappedTagIDs: [String: String] = [:]

        for remote in manifest.tags {
            let key = remote.name.lowercased()
            if let existing = tagsByName[key] {
                mappedTagIDs[remote.id] = existing.id
                continue
            }
            var toInsert = remote
            if usedTagIDs.contains(toInsert.id) {
                toInsert.id = UUID().uuidString
            }
            try toInsert.insert(database)
            usedTagIDs.insert(toInsert.id)
            tagsByName[key] = toInsert
            mappedTagIDs[remote.id] = toInsert.id
            result.tagsAdded += 1
        }

        // MARK: Collection and tag junctions
        for junction in manifest.bookCollections {
            guard
                let bookID = mappedBookIDs[junction.bookId],
                let collectionID = mappedCollectionIDs[junction.collectionId]
            else { continue }
            try database.execute(
                sql: "INSERT OR IGNORE INTO book_collections (book_id, collection_id, added_at_ms) VALUES (?, ?, ?)",
                arguments: [bookID, collectionID, junction.addedAtMs]
            )
        }
        for junction in manifest.bookTags {
            guard
                let bookID = mappedBookIDs[junction.bookId],
                let tagID = mappedTagIDs[junction.tagId]
            else { continue }
            try database.execute(
                sql: "INSERT OR IGNORE INTO book_tags (book_id, tag_id) VALUES (?, ?)",
                arguments: [bookID, tagID]
            )
        }

        // MARK: Reading progress (non-destructive)
        for remote in manifest.readingProgress {
            guard let bookID = mappedBookIDs[remote.bookId] else { continue }
            var incoming = remote
            incoming.bookId = bookID
            if let local = try ReadingProgress.fetchOne(database, key: bookID) {
                switch ProgressSyncRule.resolve(local: local, remote: incoming) {
                case .keepLocal:
                    continue
                case .adoptRemote:
                    try incoming.save(database)
                    result.progressAdopted += 1
                case .conflict:
                    result.progressConflicts += 1
                }
            } else {
                try incoming.save(database)
                result.progressAdopted += 1
            }
        }

        // MARK: Typography overrides
        for remote in manifest.typographyOverrides {
            guard let bookID = mappedBookIDs[remote.bookId] else { continue }
            var incoming = remote
            incoming.bookId = bookID
            if let local = try BookTypographyOverrides.fetchOne(database, key: bookID) {
                if incoming.updatedAtMs > local.updatedAtMs {
                    try incoming.save(database)
                }
            } else {
                try incoming.save(database)
            }
        }

        // MARK: Annotations (match by annotation id)
        for remote in manifest.annotations {
            guard let bookID = mappedBookIDs[remote.bookId] else { continue }
            var incoming = remote
            incoming.bookId = bookID
            if let local = try Annotation.fetchOne(database, key: incoming.id) {
                if incoming.updatedAtMs > local.updatedAtMs {
                    try incoming.save(database)
                    result.annotationsUpdated += 1
                }
            } else {
                try incoming.insert(database)
                result.annotationsAdded += 1
            }
        }

        // MARK: Bookmarks (match by bookmark id; keep local on collision)
        for remote in manifest.bookmarks {
            guard let bookID = mappedBookIDs[remote.bookId] else { continue }
            var incoming = remote
            incoming.bookId = bookID
            if try Bookmark.fetchOne(database, key: incoming.id) == nil {
                try incoming.insert(database)
                result.bookmarksAdded += 1
            }
        }

        // MARK: Reading activity (immutable events; duplicate ids are no-ops)
        for remote in manifest.readingSessions {
            guard let bookID = mappedBookIDs[remote.bookId] else { continue }
            var incoming = remote
            incoming.bookId = bookID
            if try ReadingSession.fetchOne(database, key: incoming.id) == nil {
                try incoming.insert(database)
                result.readingSessionsAdded += 1
            }
        }

        try BookRepository.rebuildAllFTS(in: database)
        return result
    }
}
