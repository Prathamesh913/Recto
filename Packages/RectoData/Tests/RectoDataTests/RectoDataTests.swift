import Foundation
import Testing
@testable import RectoCore
@testable import RectoData

private func makeTestDatabase() throws -> (AppDatabase, URL) {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("recto-db-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let database = try AppDatabase(path: directory.appendingPathComponent("recto.sqlite").path)
    return (database, directory)
}

private func testBook(
    hash: String,
    title: String,
    authors: String = "Author",
    series: String? = nil,
    seriesIndex: Double? = nil,
    status: BookStatus = .unread,
    addedAt: Int64 = nowMs(),
    lastOpened: Int64? = nil
) -> Book {
    Book(
        contentHash: hash,
        sha256: "sha-\(hash)",
        filePath: "Books/\(hash)/book.epub",
        fileSizeBytes: 123_456,
        title: title,
        authors: authors,
        seriesName: series,
        seriesIndex: seriesIndex,
        status: status,
        addedAtMs: addedAt,
        lastOpenedAtMs: lastOpened,
        updatedAtMs: addedAt
    )
}

private func testAnnotation(
    id: String = UUID().uuidString,
    bookId: String,
    quote: String,
    note: String? = nil,
    chapter: String? = "Chapter 1",
    progression: Double = 0.25,
    color: HighlightColorKey = .ochre,
    style: AnnotationStyle = .highlight,
    created: Int64 = nowMs(),
    updated: Int64? = nil
) -> Annotation {
    Annotation(
        id: id,
        bookId: bookId,
        locatorJson: "{\"href\":\"ch1.xhtml\"}",
        totalProgression: progression,
        chapterTitle: chapter,
        quoteExact: quote,
        quotePrefix: "before",
        quoteSuffix: "after",
        noteBody: note,
        colorKey: color,
        style: style,
        deviceId: "device-test",
        createdAtMs: created,
        updatedAtMs: updated ?? created
    )
}

@Suite("RectoData library storage")
struct AppDatabaseTests {
    @Test("Migrations create tables and FTS5 search works with prefix queries")
    func migrationsAndSearch() async throws {
        let (database, directory) = try makeTestDatabase()
        defer {
            try? database.close()
            try? FileManager.default.removeItem(at: directory)
        }
        let books = BookRepository(db: database)
        let annotations = AnnotationRepository(db: database)

        let dune = testBook(hash: "h1", title: "Dune", authors: "Frank Herbert", series: "Dune", seriesIndex: 1, addedAt: 100)
        let hobbit = testBook(hash: "h2", title: "The Hobbit", authors: "J. R. R. Tolkien", addedAt: 200)
        let ddia = testBook(hash: "h3", title: "Designing Data-Intensive Applications", authors: "Martin Kleppmann", addedAt: 300)
        try await books.saveBook(dune)
        try await books.saveBook(hobbit)
        try await books.saveBook(ddia)

        #expect(try await books.countBooks() == 3)
        #expect(try await books.library(filter: .all, collectionID: nil, search: "dun", sort: .title, ascending: true).map(\.id) == [dune.id])
        #expect(try await books.library(filter: .all, collectionID: nil, search: "tolkien", sort: .title, ascending: true).map(\.id) == [hobbit.id])
        #expect(try await books.library(filter: .all, collectionID: nil, search: "data-intensive", sort: .title, ascending: true).map(\.id) == [ddia.id])
        #expect(try await books.library(filter: .all, collectionID: nil, search: "dune\"*", sort: .title, ascending: true).map(\.id) == [dune.id])

        // Tags and collections also participate in search.
        _ = try await books.createCollection(name: "Essays")
        let essayCollections = try await books.collections()
        let collection = try #require(essayCollections.first)
        try await books.addBook(ddia.id, toCollection: collection.id)
        _ = try await books.setTags(bookID: hobbit.id, names: ["Favorites", "comfort"])
        #expect(try await books.library(filter: .all, collectionID: nil, search: "essays", sort: .title, ascending: true).map(\.id) == [ddia.id])
        #expect(try await books.library(filter: .all, collectionID: nil, search: "comfort", sort: .title, ascending: true).map(\.id) == [hobbit.id])

        // Re-saving a book refreshes the FTS row rather than duplicating it.
        var retitled = ddia
        retitled.title = "DDIA"
        retitled.sortTitle = "DDIA"
        try await books.saveBook(retitled)
        #expect(try await books.library(filter: .all, collectionID: nil, search: "ddia", sort: .title, ascending: true).map(\.id) == [ddia.id])
        #expect(try await books.library(filter: .all, collectionID: nil, search: "designing", sort: .title, ascending: true).isEmpty)

        try await annotations.save(testAnnotation(bookId: dune.id, quote: "Fear is the mind-killer.", note: "Bene Gesserit litany"))
        try await annotations.save(testAnnotation(bookId: hobbit.id, quote: "In a hole in the ground there lived a hobbit.", note: nil))
        let global = try await annotations.globalAnnotations(search: "mind")
        #expect(global.count == 1)
        #expect(global.first?.bookTitle == "Dune")
        #expect(global.first?.annotation.noteBody == "Bene Gesserit litany")
        #expect(try await annotations.globalAnnotations(search: "ground").first?.bookTitle == "The Hobbit")
        #expect(try await annotations.globalAnnotations(search: "litany").count == 1)
    }

    @Test("Status filters, unassigned filter and sorting")
    func filtersAndSorting() async throws {
        let (database, directory) = try makeTestDatabase()
        defer {
            try? database.close()
            try? FileManager.default.removeItem(at: directory)
        }
        let books = BookRepository(db: database)
        let a = testBook(hash: "ha", title: "Zebra", authors: "Alice Adams", status: .unread, addedAt: 100)
        let b = testBook(hash: "hb", title: "The Apple", authors: "Bob Brown", status: .reading, addedAt: 200, lastOpened: 500)
        let c = testBook(hash: "hc", title: "Mango", authors: "Carol Clark", status: .finished, addedAt: 300, lastOpened: 400)
        for book in [a, b, c] { try await books.saveBook(book) }

        let collection = try await books.createCollection(name: "Fruit")
        try await books.addBook(b.id, toCollection: collection.id)

        #expect(try await books.library(filter: .reading, collectionID: nil, search: "", sort: .title, ascending: true).map(\.id) == [b.id])
        #expect(try await books.library(filter: .unread, collectionID: nil, search: "", sort: .title, ascending: true).map(\.id) == [a.id])
        #expect(try await books.library(filter: .finished, collectionID: nil, search: "", sort: .title, ascending: true).map(\.id) == [c.id])
        #expect(Set(try await books.library(filter: .unassigned, collectionID: nil, search: "", sort: .title, ascending: true).map(\.id)) == [a.id, c.id])
        #expect(try await books.library(filter: .all, collectionID: collection.id, search: "", sort: .title, ascending: true).map(\.id) == [b.id])

        // Title sort strips leading articles: Apple < Mango < Zebra.
        #expect(try await books.library(filter: .all, collectionID: nil, search: "", sort: .title, ascending: true).map(\.id) == [b.id, c.id, a.id])
        #expect(try await books.library(filter: .all, collectionID: nil, search: "", sort: .title, ascending: false).map(\.id) == [a.id, c.id, b.id])
        // Recently read: b last (500), c (400), never-opened a last in descending.
        #expect(try await books.library(filter: .all, collectionID: nil, search: "", sort: .recentlyRead, ascending: false).map(\.id) == [b.id, c.id, a.id])
        // Author
        #expect(try await books.library(filter: .all, collectionID: nil, search: "", sort: .author, ascending: true).map(\.id) == [a.id, b.id, c.id])

        try await books.saveProgress(ReadingProgress(bookId: a.id, locatorJson: "{}", totalProgression: 0.9, deviceId: "d", updatedAtMs: 1))
        try await books.saveProgress(ReadingProgress(bookId: c.id, locatorJson: "{}", totalProgression: 0.3, deviceId: "d", updatedAtMs: 1))
        #expect(try await books.library(filter: .all, collectionID: nil, search: "", sort: .progress, ascending: false).map(\.id) == [a.id, c.id, b.id])
        let progressMap = try await books.progressMap()
        #expect(progressMap[a.id] == 0.9)
        #expect(progressMap[b.id] == nil)

        // markOpened promotes unread to reading and updates last opened.
        #expect(try await books.markOpened(bookID: a.id))
        #expect(try await books.book(id: a.id)?.status == .reading)
        #expect(try await books.lastOpenedBook()?.id == a.id)
        try await books.setStatus(bookID: a.id, status: .finished)
        #expect(try await books.book(id: a.id)?.status == .finished)
    }

    @Test("Collections and tags enforce case-insensitive uniqueness and cascade")
    func organization() async throws {
        let (database, directory) = try makeTestDatabase()
        defer {
            try? database.close()
            try? FileManager.default.removeItem(at: directory)
        }
        let books = BookRepository(db: database)
        let book = testBook(hash: "h", title: "Book")
        try await books.saveBook(book)

        let fiction = try await books.createCollection(name: "Fiction")
        await #expect(throws: RepositoryError.duplicateName("Fiction")) {
            _ = try await books.createCollection(name: "fiction")
        }
        await #expect(throws: RepositoryError.emptyName) {
            _ = try await books.createCollection(name: "   ")
        }
        try await books.renameCollection(id: fiction.id, name: "Literary Fiction")
        #expect(try await books.collections().map(\.name) == ["Literary Fiction"])
        try await books.addBook(book.id, toCollection: fiction.id)
        #expect(try await books.collections(forBookID: book.id).map(\.id) == [fiction.id])
        #expect(try await books.collectionIDsByBook()[book.id] == Set([fiction.id]))

        let tags = try await books.setTags(bookID: book.id, names: ["  Sci-Fi ", "sci-fi", "", "Classic"])
        #expect(tags.map(\.name) == ["Classic", "Sci-Fi"])
        #expect(try await books.tags(forBookID: book.id).map(\.name) == ["Classic", "Sci-Fi"])
        let tagsAgain = try await books.setTags(bookID: book.id, names: ["classic"])
        #expect(tagsAgain.count == 1)
        #expect(try await books.tagUsageCounts().values.reduce(0, +) == 1)
        let createdTag = try await books.createTag(name: "Reference")
        await #expect(throws: RepositoryError.duplicateName("Reference")) {
            _ = try await books.createTag(name: "reference")
        }
        try await books.renameTag(id: createdTag.id, name: "Reference Works")
        #expect(try await books.tags().map(\.name) == ["Classic", "Reference Works", "Sci-Fi"])
        try await books.deleteTag(id: createdTag.id)
        #expect(try await books.tags().map(\.name) == ["Classic", "Sci-Fi"])

        var override = BookTypographyOverrides(bookId: book.id)
        override.themeId = .oled
        override.fontFamily = .inter
        try await books.saveTypographyOverrides(override)
        #expect(try await books.typographyOverrides(forBookID: book.id)?.themeId == .oled)
        try await books.deleteTypographyOverrides(bookID: book.id)
        #expect(try await books.typographyOverrides(forBookID: book.id) == nil)

        try await books.removeBook(book.id, fromCollection: fiction.id)
        #expect(try await books.collections(forBookID: book.id).isEmpty)
        try await books.addBook(book.id, toCollection: fiction.id)
        try await books.deleteCollection(id: fiction.id)
        #expect(try await books.collectionIDsByBook().isEmpty)

        // Delete book removes dependent rows.
        let annotations = AnnotationRepository(db: database)
        try await annotations.save(testAnnotation(bookId: book.id, quote: "A quote"))
        try await books.saveProgress(ReadingProgress(bookId: book.id, locatorJson: "{}", totalProgression: 0.4, deviceId: "d", updatedAtMs: 1))
        #expect(try await books.deleteBook(id: book.id))
        #expect(try await books.book(id: book.id) == nil)
        #expect(try await annotations.annotations(forBookID: book.id).isEmpty)
        #expect(try await books.progress(forBookID: book.id) == nil)
        #expect(try await books.tags(forBookID: book.id).isEmpty)
    }

    @Test("Global notes filters by color, book and date, and deletes stay in sync")
    func annotationsAndBookmarks() async throws {
        let (database, directory) = try makeTestDatabase()
        defer {
            try? database.close()
            try? FileManager.default.removeItem(at: directory)
        }
        let books = BookRepository(db: database)
        let annotations = AnnotationRepository(db: database)
        let bookA = testBook(hash: "ha", title: "Alpha", authors: "Author A")
        let bookB = testBook(hash: "hb", title: "Beta", authors: "Author B")
        try await books.saveBook(bookA)
        try await books.saveBook(bookB)

        let now = nowMs()
        let a1 = testAnnotation(bookId: bookA.id, quote: "First passage about memory", note: "Note one", progression: 0.2, color: .ochre, created: now - 10 * 86_400_000)
        let a2 = testAnnotation(bookId: bookA.id, quote: "Second passage about storage", note: nil, progression: 0.8, color: .sage, style: .underline, created: now - 2 * 86_400_000)
        let b1 = testAnnotation(bookId: bookB.id, quote: "Third passage about memory", note: "Note two", progression: 0.1, color: .sage, created: now)
        for item in [a1, a2, b1] { try await annotations.save(item) }

        #expect(try await annotations.annotations(forBookID: bookA.id).map(\.id) == [a1.id, a2.id])
        #expect(try await annotations.globalAnnotations(search: "memory").count == 2)
        #expect(try await annotations.globalAnnotations(colorKey: .sage).count == 2)
        #expect(try await annotations.globalAnnotations(colorKey: .sage, dateFilter: .week).count == 2)
        #expect(try await annotations.globalAnnotations(bookID: bookA.id).count == 2)
        #expect(try await annotations.globalAnnotations(search: "storage", bookID: bookA.id).count == 1)
        #expect(try await annotations.globalAnnotations(search: "memory", dateFilter: .month).count == 2)
        #expect(try await annotations.globalAnnotations(search: "memory", dateFilter: .week).count == 1)
        #expect(try await annotations.globalAnnotations(search: "!!!").isEmpty)
        #expect(try await annotations.bookTitlesWithAnnotations().map(\.title) == ["Alpha", "Beta"])

        // Editing a note reindexes FTS.
        var edited = a2
        edited.noteBody = "A brand new insight"
        edited.updatedAtMs = now + 1
        try await annotations.save(edited)
        #expect(try await annotations.globalAnnotations(search: "insight").first?.id == a2.id)

        // All annotations feed the Library Reel's latest-highlight lookup.
        let all = try await annotations.allAnnotations()
        #expect(all.count == 3)
        #expect(all.first?.id == a2.id)

        // Bookmarks CRUD.
        let bookmark = Bookmark(bookId: bookA.id, locatorJson: "{}", totalProgression: 0.5, chapterTitle: "Ch 2", excerpt: "Marked", deviceId: "d")
        try await annotations.saveBookmark(bookmark)
        #expect(try await annotations.bookmarks(forBookID: bookA.id).map(\.id) == [bookmark.id])
        #expect(try await annotations.deleteBookmark(id: bookmark.id))
        #expect(try await annotations.bookmarks(forBookID: bookA.id).isEmpty)

        // Deleting an annotation removes its FTS entry.
        #expect(try await annotations.delete(annotationID: a2.id))
        #expect(try await annotations.globalAnnotations(search: "insight").isEmpty)
        #expect(try await annotations.countAnnotations() == 2)
    }
}

@Suite("RectoData backup merge")
struct BackupMergeTests {
    @Test("Restore into an empty library recovers everything when EPUBs are available")
    func restoreEmpty() async throws {
        let (source, sourceDir) = try makeTestDatabase()
        let (target, targetDir) = try makeTestDatabase()
        defer {
            try? source.close()
            try? target.close()
            try? FileManager.default.removeItem(at: sourceDir)
            try? FileManager.default.removeItem(at: targetDir)
        }
        let sourceBooks = BookRepository(db: source)
        let sourceAnnotations = AnnotationRepository(db: source)
        let book = testBook(hash: "lcp1", title: "Collected Essays", authors: "Jane Writer")
        try await sourceBooks.saveBook(book)
        let collection = try await sourceBooks.createCollection(name: "Essays")
        try await sourceBooks.addBook(book.id, toCollection: collection.id)
        _ = try await sourceBooks.setTags(bookID: book.id, names: ["philosophy"])
        try await sourceBooks.saveProgress(ReadingProgress(bookId: book.id, locatorJson: "{\"loc\":1}", totalProgression: 0.42, chapterTitle: "Essay 2", chapterProgression: 0.5, deviceId: "d1", updatedAtMs: 1000))
        var override = BookTypographyOverrides(bookId: book.id)
        override.themeId = .sepia
        try await sourceBooks.saveTypographyOverrides(override)
        let annotation = testAnnotation(id: "ann-1", bookId: book.id, quote: "A passage worth keeping.", note: "My note", progression: 0.4)
        try await sourceAnnotations.save(annotation)
        let bookmark = Bookmark(bookId: book.id, locatorJson: "{}", totalProgression: 0.6, chapterTitle: "Essay 3", excerpt: "Mark", deviceId: "d1")
        try await sourceAnnotations.saveBookmark(bookmark)

        let data = try await sourceBooks.exportBackupData()
        let manifest = BackupManifest(exportedAt: BackupFormatter.exportTimestamp(), deviceId: "d1", includesEpubFiles: true, data: data)
        let encoded = try manifest.encoded()
        let decoded = try BackupManifest.decode(from: encoded)

        let result = try await BackupMerger(db: target).merge(manifest: decoded, availableBookHashes: ["lcp1"])
        #expect(result.booksAdded == 1)
        #expect(result.booksSkippedMissingFile == 0)
        #expect(result.annotationsAdded == 1)
        #expect(result.bookmarksAdded == 1)
        #expect(result.collectionsAdded == 1)
        #expect(result.tagsAdded == 1)
        #expect(result.progressAdopted == 1)
        #expect(result.progressConflicts == 0)

        let targetBooks = BookRepository(db: target)
        let targetAnnotations = AnnotationRepository(db: target)
        let restored = try #require(try await targetBooks.book(contentHash: "lcp1"))
        #expect(restored.title == "Collected Essays")
        #expect(restored.id == book.id)
        #expect(try await targetBooks.progress(forBookID: restored.id)?.totalProgression == 0.42)
        #expect(try await targetBooks.typographyOverrides(forBookID: restored.id)?.themeId == .sepia)
        #expect(try await targetAnnotations.annotations(forBookID: restored.id).map(\.id) == ["ann-1"])
        #expect(try await targetAnnotations.bookmarks(forBookID: restored.id).count == 1)
        #expect(try await targetBooks.collections(forBookID: restored.id).map(\.name) == ["Essays"])
        #expect(try await targetBooks.tags(forBookID: restored.id).map(\.name) == ["philosophy"])
        // FTS is rebuilt for restored records.
        #expect(try await targetAnnotations.globalAnnotations(search: "passage").first?.id == "ann-1")
        #expect(try await targetBooks.library(filter: .all, collectionID: nil, search: "essays", sort: .title, ascending: true).count == 1)
    }

    @Test("Merge is non-destructive with newer local data and missing EPUBs")
    func nonDestructiveMerge() async throws {
        let (local, localDir) = try makeTestDatabase()
        let (remote, remoteDir) = try makeTestDatabase()
        defer {
            try? local.close()
            try? remote.close()
            try? FileManager.default.removeItem(at: localDir)
            try? FileManager.default.removeItem(at: remoteDir)
        }
        let localBooks = BookRepository(db: local)
        let localAnnotations = AnnotationRepository(db: local)
        let remoteBooks = BookRepository(db: remote)
        let remoteAnnotations = AnnotationRepository(db: remote)

        // Shared book, local metadata is newer.
        var localBook = testBook(hash: "shared", title: "Local Title", authors: "Author", addedAt: 100)
        localBook.updatedAtMs = 500
        try await localBooks.saveBook(localBook)
        let collectionLocal = try await localBooks.createCollection(name: "Essays")
        try await localBooks.addBook(localBook.id, toCollection: collectionLocal.id)
        try await localBooks.saveProgress(ReadingProgress(bookId: localBook.id, locatorJson: "local", totalProgression: 0.62, chapterTitle: "Ch 7", deviceId: "local-device", updatedAtMs: 400))
        let localAnnotation = testAnnotation(id: "shared-ann", bookId: localBook.id, quote: "Local quote", note: "Local newer note", created: 100, updated: 600)
        try await localAnnotations.save(localAnnotation)
        let localAnnotation2 = testAnnotation(id: "remote-older-ann", bookId: localBook.id, quote: "Local original", note: "Keep me", created: 100, updated: 700)
        try await localAnnotations.save(localAnnotation2)

        // Remote book has older updated_at_ms, older shared annotation update, newer
        // second annotation, and a conflicting progress jump.
        var remoteBook = localBook
        remoteBook.title = "Remote Older Title"
        remoteBook.sortTitle = "Remote Older Title"
        remoteBook.updatedAtMs = 300
        try await remoteBooks.saveBook(remoteBook)
        try await remoteBooks.createCollection(name: "essays") // same name, different case
        let remoteCollection = try #require(try await remoteBooks.collections().first)
        try await remoteBooks.addBook(remoteBook.id, toCollection: remoteCollection.id)
        try await remoteBooks.saveProgress(ReadingProgress(bookId: localBook.id, locatorJson: "remote", totalProgression: 0.10, chapterTitle: "Ch 1", deviceId: "remote-device", updatedAtMs: 999))
        let remoteOlderAnnotation = testAnnotation(id: "shared-ann", bookId: remoteBook.id, quote: "Remote stale quote", note: "Stale note", created: 100, updated: 500)
        try await remoteAnnotations.save(remoteOlderAnnotation)
        let remoteNewerAnnotation = testAnnotation(id: "remote-older-ann", bookId: remoteBook.id, quote: "Remote updated quote", note: "Remote newer note", created: 100, updated: 800)
        try await remoteAnnotations.save(remoteNewerAnnotation)
        let remoteNewAnnotation = testAnnotation(id: "brand-new-ann", bookId: remoteBook.id, quote: "Fresh remote highlight", note: nil, created: 900, updated: 900)
        try await remoteAnnotations.save(remoteNewAnnotation)
        // Missing EPUB book is skipped.
        let missingBook = testBook(hash: "missing", title: "No File")
        try await remoteBooks.saveBook(missingBook)
        try await remoteAnnotations.save(testAnnotation(id: "orphan-ann", bookId: missingBook.id, quote: "Should not import"))
        // New book with file available.
        let newBook = testBook(hash: "new-book", title: "Newly Restored", authors: "New Author")
        try await remoteBooks.saveBook(newBook)
        try await remoteAnnotations.save(testAnnotation(id: "new-book-ann", bookId: newBook.id, quote: "Restored highlight", note: "restored"))

        let manifestData = try await remoteBooks.exportBackupData()
        let manifest = BackupManifest(exportedAt: BackupFormatter.exportTimestamp(), deviceId: "remote-device", includesEpubFiles: true, data: manifestData)

        let result = try await BackupMerger(db: local).merge(manifest: manifest, availableBookHashes: ["shared", "new-book"])
        #expect(result.booksAdded == 1)
        #expect(result.booksSkippedMissingFile == 1)
        #expect(result.booksUpdated == 0) // remote book metadata is older
        #expect(result.progressConflicts == 1)
        #expect(result.progressAdopted == 0)
        #expect(result.annotationsAdded == 2) // brand-new-ann + new-book-ann
        #expect(result.annotationsUpdated == 1) // remote-older-ann (newer remote wins)
        #expect(result.collectionsAdded == 0)
        #expect(result.tagsAdded == 0)

        // Local metadata preserved.
        let shared = try #require(try await localBooks.book(contentHash: "shared"))
        #expect(shared.title == "Local Title")
        // Position conflict kept local (never roll backward silently).
        let progress = try #require(try await localBooks.progress(forBookID: localBook.id))
        #expect(progress.totalProgression == 0.62)
        #expect(progress.locatorJson == "local")
        // Shared annotation: remote older update ignored.
        #expect(try await localAnnotations.annotation(id: "shared-ann")?.noteBody == "Local newer note")
        // Second annotation: remote newer update adopted.
        #expect(try await localAnnotations.annotation(id: "remote-older-ann")?.noteBody == "Remote newer note")
        #expect(try await localAnnotations.annotation(id: "brand-new-ann")?.noteBody == nil)
        // Missing EPUB book and its annotation were skipped.
        #expect(try await localBooks.book(contentHash: "missing") == nil)
        #expect(try await localAnnotations.annotation(id: "orphan-ann") == nil)
        // New book and its annotation are searchable via FTS.
        let restored = try #require(try await localBooks.book(contentHash: "new-book"))
        #expect(restored.filePath == "Books/new-book/book.epub")
        #expect(try await localAnnotations.globalAnnotations(search: "restored").map(\.id) == ["new-book-ann"])
        #expect(try await localBooks.library(filter: .all, collectionID: nil, search: "restored", sort: .title, ascending: true).count == 1)
        // Collection junction for new book did not create duplicate "essays".
        #expect(try await localBooks.collections().map(\.name) == ["Essays"])
    }

    @Test("Restore preserves a CBZ comic's durable file path")
    func restoreComicFormat() async throws {
        let (database, directory) = try makeTestDatabase()
        defer {
            try? database.close()
            try? FileManager.default.removeItem(at: directory)
        }
        let books = BookRepository(db: database)
        let comic = Book(
            contentHash: "comic-hash",
            sha256: "sha-comic",
            filePath: "Books/comic-hash/book.cbz",
            fileSizeBytes: 456_789,
            title: "One Piece Vol. 1",
            authors: "Eiichiro Oda",
            wordCount: nil
        )
        try await books.saveBook(comic)
        let data = try await books.exportBackupData()
        let manifest = BackupManifest(
            exportedAt: BackupFormatter.exportTimestamp(),
            deviceId: "d1",
            includesEpubFiles: true,
            data: data
        )

        let (target, targetDir) = try makeTestDatabase()
        defer {
            try? target.close()
            try? FileManager.default.removeItem(at: targetDir)
        }
        let result = try await BackupMerger(db: target).merge(
            manifest: manifest,
            availableBookHashes: ["comic-hash"]
        )
        #expect(result.booksAdded == 1)
        let restored = try #require(try await BookRepository(db: target).book(contentHash: "comic-hash"))
        #expect(restored.filePath == "Books/comic-hash/book.cbz")
        #expect(restored.format == .cbz)
        #expect(restored.wordCount == nil)
    }

    @Test("Smart rating/completion/review filters, sorts and placeholder backup round-trip")
    func smartFiltersAndPlaceholders() async throws {
        let (database, directory) = try makeTestDatabase()
        defer {
            try? database.close()
            try? FileManager.default.removeItem(at: directory)
        }
        let books = BookRepository(db: database)
        let calendar = Calendar.current
        let year = calendar.component(.year, from: Date())
        let month = calendar.component(.month, from: Date())

        var five = testBook(hash: "five", title: "Five Star", status: .finished)
        five.rating = 5
        five.dateRead = String(format: "%04d-%02d-05", year, month)
        five.review = "A favorite."
        var four = testBook(hash: "four", title: "Four Star", status: .finished)
        four.rating = 4
        four.dateRead = String(format: "%04d-01-10", year)
        var old = testBook(hash: "old", title: "Last Year", status: .finished)
        old.rating = 3
        old.dateRead = String(format: "%04d-06-01", year - 1)
        var unrated = testBook(hash: "unrated", title: "Unrated", status: .unread)
        unrated.dateRead = nil
        unrated.review = "  "
        for book in [five, four, old, unrated] {
            try await books.saveBook(book)
        }

        #expect(try await books.library(filter: .all, collectionID: nil, search: "", sort: .rating, ascending: false, ratingFilter: .fourPlus).map(\.id) == [five.id, four.id])
        #expect(try await books.library(filter: .all, collectionID: nil, search: "", sort: .title, ascending: true, ratingFilter: .unrated).map(\.id) == [unrated.id])
        #expect(try await books.library(filter: .all, collectionID: nil, search: "", sort: .title, ascending: true, completionFilter: .thisMonth).map(\.id) == [five.id])
        #expect(try await books.library(filter: .all, collectionID: nil, search: "", sort: .title, ascending: true, completionFilter: .thisYear).map(\.id) == [five.id, four.id])
        #expect(try await books.library(filter: .all, collectionID: nil, search: "", sort: .title, ascending: true, completionFilter: .lastYear).map(\.id) == [old.id])
        #expect(try await books.library(filter: .all, collectionID: nil, search: "", sort: .title, ascending: true, completionFilter: .missing).map(\.id) == [unrated.id])
        #expect(try await books.library(filter: .all, collectionID: nil, search: "", sort: .title, ascending: true, reviewFilter: .hasReview).map(\.id) == [five.id])
        #expect(try await books.library(filter: .all, collectionID: nil, search: "", sort: .dateCompleted, ascending: false).map(\.id) == [five.id, four.id, old.id, unrated.id])
        #expect(try await books.library(filter: .all, collectionID: nil, search: "", sort: .rating, ascending: true).map(\.id) == [old.id, four.id, five.id, unrated.id])

        // Placeholder books persist without EPUB files and survive backup merge.
        let placeholder = Book(
            contentHash: GoodreadsPlaceholder.contentHash(title: "Wanted", author: "Writer"),
            filePath: "",
            fileSizeBytes: 0,
            title: "Wanted",
            authors: "Writer",
            status: .unread,
            isPlaceholder: true
        )
        try await books.saveBook(placeholder)
        let loadedPlaceholder = try #require(try await books.book(id: placeholder.id))
        #expect(loadedPlaceholder.isPlaceholderEntry)
        #expect(try await books.placeholderBooks().map(\.id) == [placeholder.id])
        #expect(try await books.countPlaceholderBooks() == 1)
        #expect(try await books.allBooks().allSatisfy { !$0.isPlaceholderEntry })
        #expect(try await books.library(filter: .all, collectionID: nil, search: "", sort: .title, ascending: true).allSatisfy { !$0.isPlaceholderEntry })

        let (remoteDatabase, remoteDirectory) = try makeTestDatabase()
        defer {
            try? remoteDatabase.close()
            try? FileManager.default.removeItem(at: remoteDirectory)
        }
        let remoteBooks = BookRepository(db: remoteDatabase)
        try await remoteBooks.saveBook(placeholder)
        let remoteData = try await remoteBooks.exportBackupData()
        let manifest = BackupManifest(
            exportedAt: BackupFormatter.exportTimestamp(),
            deviceId: "remote",
            includesEpubFiles: false,
            data: remoteData
        )
        let (localDatabase, localDirectory) = try makeTestDatabase()
        defer {
            try? localDatabase.close()
            try? FileManager.default.removeItem(at: localDirectory)
        }
        let result = try await BackupMerger(db: localDatabase).merge(manifest: manifest, availableBookHashes: [])
        #expect(result.booksAdded == 1)
        let restored = try #require(try await BookRepository(db: localDatabase).book(contentHash: placeholder.contentHash))
        #expect(restored.isPlaceholderEntry)
        #expect(restored.filePath.isEmpty)
    }

    @Test("Reading history fields persist and round-trip through backup metadata")
    func readingHistoryFields() async throws {
        let (database, directory) = try makeTestDatabase()
        defer {
            try? database.close()
            try? FileManager.default.removeItem(at: directory)
        }
        let books = BookRepository(db: database)
        var book = testBook(hash: "history", title: "History Book")
        book.rating = 4
        book.dateRead = "2024-03-07"
        book.review = "A quiet, memorable read."
        book.isbn = "9780593135204"
        try await books.saveBook(book)

        let loaded = try #require(try await books.book(id: book.id))
        #expect(loaded.rating == 4)
        #expect(loaded.dateRead == "2024-03-07")
        #expect(loaded.review == "A quiet, memorable read.")
        #expect(loaded.isbn == "9780593135204")

        let exported = try await books.exportBackupData()
        let decoded = try JSONDecoder().decode(Book.self, from: JSONEncoder().encode(loaded))
        #expect(decoded == loaded)
        #expect(exported.books.first?.rating == 4)
        #expect(exported.books.first?.dateRead == "2024-03-07")
        #expect(exported.books.first?.review == "A quiet, memorable read.")

        var cleared = loaded
        cleared.rating = nil
        cleared.dateRead = nil
        cleared.review = nil
        cleared.isbn = nil
        try await books.saveBook(cleared)
        let reloaded = try #require(try await books.book(id: book.id))
        #expect(reloaded.rating == nil)
        #expect(reloaded.dateRead == nil)
        #expect(reloaded.review == nil)
        #expect(reloaded.isbn == nil)
    }

    @Test("Reading sessions persist, aggregate by book and cascade when a book is deleted")
    func readingSessionsPersistence() async throws {
        let (database, directory) = try makeTestDatabase()
        defer {
            try? database.close()
            try? FileManager.default.removeItem(at: directory)
        }
        let books = BookRepository(db: database)
        let first = testBook(hash: "h-session-1", title: "First")
        let second = testBook(hash: "h-session-2", title: "Second")
        try await books.saveBook(first)
        try await books.saveBook(second)

        let firstSession = ReadingSession(
            id: "s1",
            bookId: first.id,
            startedAtMs: 1_000,
            endedAtMs: 501_000,
            activeSeconds: 500,
            progressionRead: 0.2,
            startProgression: 0.1,
            endProgression: 0.3,
            deviceId: "device-a",
            createdAtMs: 501_000
        )
        let secondSession = ReadingSession(
            id: "s2",
            bookId: first.id,
            startedAtMs: 2_000,
            endedAtMs: 202_000,
            activeSeconds: 200,
            progressionRead: 0.1,
            startProgression: 0.3,
            endProgression: 0.4,
            deviceId: "device-a",
            createdAtMs: 202_000
        )
        let otherSession = ReadingSession(
            id: "s3",
            bookId: second.id,
            startedAtMs: 3_000,
            endedAtMs: 303_000,
            activeSeconds: 300,
            progressionRead: 0.5,
            startProgression: 0,
            endProgression: 0.5,
            deviceId: "device-b",
            createdAtMs: 303_000
        )
        try await books.saveReadingSession(firstSession)
        try await books.saveReadingSession(secondSession)
        try await books.saveReadingSession(otherSession)

        #expect(try await books.allReadingSessions().map(\.id) == ["s1", "s2", "s3"])
        #expect(try await books.readingSessions(forBookID: first.id).map(\.id) == ["s1", "s2"])
        #expect(try await books.readingSecondsByBook() == [first.id: 700, second.id: 300])

        let exported = try await books.exportBackupData()
        #expect(exported.readingSessions.map(\.id) == ["s1", "s2", "s3"])

        _ = try await books.deleteBook(id: first.id)
        #expect(try await books.allReadingSessions().map(\.id) == ["s3"])
        #expect(try await books.readingSecondsByBook() == [second.id: 300])
    }

    @Test("Backup merge restores activity under remapped books, skips orphans and stays idempotent")
    func readingSessionBackupMerge() async throws {
        let (sourceDatabase, sourceDirectory) = try makeTestDatabase()
        defer {
            try? sourceDatabase.close()
            try? FileManager.default.removeItem(at: sourceDirectory)
        }
        let sourceBooks = BookRepository(db: sourceDatabase)
        var remoteBook = testBook(hash: "h-activity", title: "Activity Book")
        remoteBook.id = "shared-book-id"
        try await sourceBooks.saveBook(remoteBook)
        let remoteSession = ReadingSession(
            id: "remote-session",
            bookId: remoteBook.id,
            startedAtMs: 10_000,
            endedAtMs: 310_000,
            activeSeconds: 300,
            progressionRead: 0.25,
            startProgression: 0.1,
            endProgression: 0.35,
            deviceId: "remote-device",
            createdAtMs: 310_000
        )
        try await sourceBooks.saveReadingSession(remoteSession)
        let sourceData = try await sourceBooks.exportBackupData()
        var manifest = BackupManifest(
            exportedAt: BackupFormatter.exportTimestamp(),
            deviceId: "remote-device",
            includesEpubFiles: true,
            data: sourceData
        )
        manifest.readingSessions.append(ReadingSession(
            id: "orphan-session",
            bookId: "missing-book",
            startedAtMs: 20_000,
            endedAtMs: 320_000,
            activeSeconds: 300,
            progressionRead: 0.1,
            startProgression: 0,
            endProgression: 0.1,
            deviceId: "remote-device",
            createdAtMs: 320_000
        ))

        let (localDatabase, localDirectory) = try makeTestDatabase()
        defer {
            try? localDatabase.close()
            try? FileManager.default.removeItem(at: localDirectory)
        }
        let localBooks = BookRepository(db: localDatabase)
        var localBook = testBook(hash: "h-local", title: "Local Book")
        localBook.id = "shared-book-id"
        try await localBooks.saveBook(localBook)

        let firstMerge = try await BackupMerger(db: localDatabase).merge(
            manifest: manifest,
            availableBookHashes: ["h-activity"]
        )
        #expect(firstMerge.booksAdded == 1)
        #expect(firstMerge.readingSessionsAdded == 1)
        let mergedBook = try #require(try await localBooks.book(contentHash: "h-activity"))
        #expect(mergedBook.id != "shared-book-id")
        let sessions = try await localBooks.allReadingSessions()
        #expect(sessions.count == 1)
        #expect(sessions.first?.id == "remote-session")
        #expect(sessions.first?.bookId == mergedBook.id)
        #expect(sessions.first?.activeSeconds == 300)

        let secondMerge = try await BackupMerger(db: localDatabase).merge(
            manifest: manifest,
            availableBookHashes: ["h-activity"]
        )
        #expect(secondMerge.booksAdded == 0)
        #expect(secondMerge.readingSessionsAdded == 0)
        #expect(try await localBooks.allReadingSessions().count == 1)
    }
}
