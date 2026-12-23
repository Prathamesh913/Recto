import Foundation
import Testing
@testable import RectoCore

@Suite("Goodreads reading history import")
struct GoodreadsHistoryTests {
    private func book(
        id: String,
        title: String,
        authors: String,
        status: BookStatus = .unread
    ) -> Book {
        Book(
            id: id,
            contentHash: "hash-\(id)",
            filePath: "Books/\(id)/book.epub",
            fileSizeBytes: 100_000,
            title: title,
            authors: authors,
            status: status
        )
    }

    @Test("Parses Goodreads CSV columns, quoted fields, dates, shelves and reviews")
    func parseExport() throws {
        let csv = """
        \u{FEFF}Book Id,Title,Author,Additional Authors,ISBN,ISBN13,My Rating,Average Rating,Publisher,Binding,Number of Pages,Year Published,Original Publication Year,Date Read,Date Added,Bookshelves,Bookshelves with positions,Exclusive Shelf,My Review,Spoiler,Private Notes,Read Count,Owned Copies
        1,Flowers for Algernon,"Keyes, Daniel",,,9780156012195,5,4.2,Mariner Books,Paperback,311,1966,1966,2024/03/07,2020/01/01,"favorites, sci-fi, read","favorites (#1), sci-fi (#2)",read,"A ""quiet"" book<br/>with a comma, and a line",, ,1,1
        2,"The Setting Sun","Dazai, Osamu",,,,4.0,3.9,New Directions,Paperback,189,1956,1947,2024/02/30,2021/05/10,to-read,to-read,to-read,,,"Private note only",0,0
        3,Dune,Herbert Frank,,,9780441172719,0,4.3,Ace,Paperback,688,1965,1965,,2022/01/02,"currently-reading, owned,sci-fi",,currently-reading,,, ,0,0
        """
        let records = try GoodreadsHistoryParser.parse(csv: csv)
        #expect(records.count == 3)

        let flowers = records[0]
        #expect(flowers.title == "Flowers for Algernon")
        #expect(flowers.author == "Keyes, Daniel")
        #expect(flowers.rating == 5)
        #expect(flowers.dateRead == "2024-03-07")
        #expect(flowers.isbn == "9780156012195")
        #expect(flowers.shelves == ["favorites", "sci-fi"])
        #expect(flowers.exclusiveShelf == "read")
        #expect(flowers.status == .finished)
        #expect(flowers.review == "A \"quiet\" book with a comma, and a line")

        let settingSun = records[1]
        #expect(settingSun.rating == 4)
        #expect(settingSun.dateRead == nil)
        #expect(settingSun.shelves.isEmpty)
        #expect(settingSun.status == .unread)
        #expect(settingSun.review == "Private note only")

        let dune = records[2]
        #expect(dune.rating == nil)
        #expect(dune.dateRead == nil)
        #expect(dune.shelves == ["owned", "sci-fi"])
        #expect(dune.status == .reading)
        #expect(dune.review == nil)
    }

    @Test("Parses quoted multi-line reviews and ignores blank rows")
    func parseMultilineReview() throws {
        let csv = """
        Title,Author,Exclusive Shelf,My Review,Bookshelves,My Rating,Date Read
        "Good Material",Dolly Alderton,read,"First paragraph.

        Second paragraph, still quoted.",favorites,3,2024-04-09

        """
        let records = try GoodreadsHistoryParser.parse(csv: csv)
        #expect(records.count == 1)
        #expect(records[0].review == "First paragraph. Second paragraph, still quoted.")
        #expect(records[0].rating == 3)
        #expect(records[0].dateRead == "2024-04-09")
    }

    @Test("Rejects empty and non-Goodreads CSV files")
    func parseErrors() {
        #expect(throws: GoodreadsHistoryParseError.emptyFile) {
            _ = try GoodreadsHistoryParser.parse(csv: " \n\n")
        }
        #expect(throws: GoodreadsHistoryParseError.notGoodreadsExport) {
            _ = try GoodreadsHistoryParser.parse(csv: "Title,Author\nDune,Frank Herbert\n")
        }
    }

    @Test("Date normalization validates calendar dates")
    func dateNormalization() {
        #expect(GoodreadsHistoryParser.normalizeDate("2024/3/7") == "2024-03-07")
        #expect(GoodreadsHistoryParser.normalizeDate("2024-03-07") == "2024-03-07")
        #expect(GoodreadsHistoryParser.normalizeDate("2024/02/29") == "2024-02-29")
        #expect(GoodreadsHistoryParser.normalizeDate("2023/02/29") == nil)
        #expect(GoodreadsHistoryParser.normalizeDate("2024/13/01") == nil)
        #expect(GoodreadsHistoryParser.normalizeDate("") == nil)
        #expect(GoodreadsHistoryParser.normalizeDate("not a date") == nil)
    }

    @Test("Planner matches existing books conservatively and merges duplicate rows")
    func plannerMatchesAndMerges() {
        let blue = book(id: "blue", title: "Blue Sisters", authors: "Coco Mellors")
        let flowers = book(id: "flowers", title: "Flowers for Algernon", authors: "Daniel Keyes")
        let good = book(id: "good", title: "Good Material", authors: "Dolly Alderton")
        let wrongSettingSun = book(id: "sun", title: "The Setting Sun", authors: "Edith Wharton")
        let duneA = book(id: "dune-a", title: "Dune", authors: "Frank Herbert")
        let duneB = book(id: "dune-b", title: "Dune", authors: "Frank Herbert")

        let records = [
            GoodreadsBookRecord(
                title: "Flowers for Algernon",
                author: "Keyes, Daniel",
                rating: 4,
                dateRead: "2024-03-07",
                shelves: ["favorites"],
                exclusiveShelf: "read",
                review: "Loved it"
            ),
            GoodreadsBookRecord(
                title: "Flowers for Algernon",
                author: "Daniel Keyes",
                rating: 5,
                shelves: ["sci-fi", "Favorites"],
                exclusiveShelf: "read"
            ),
            GoodreadsBookRecord(
                title: "Dune",
                author: "Herbert, Frank",
                rating: 4,
                shelves: ["owned"],
                exclusiveShelf: "currently-reading"
            ),
            GoodreadsBookRecord(
                title: "Good Material",
                author: "Dolly Alderton",
                shelves: ["owned", "owned"],
                exclusiveShelf: "to-read"
            ),
            GoodreadsBookRecord(
                title: "The Setting Sun",
                author: "Osamu Dazai",
                exclusiveShelf: "read"
            ),
            GoodreadsBookRecord(
                title: "Blue Sisters: A Novel",
                author: "Coco Mellors",
                exclusiveShelf: "read"
            ),
            GoodreadsBookRecord(
                title: "Invisible Cities",
                author: "Italo Calvino",
                exclusiveShelf: "read"
            ),
        ]

        let plan = GoodreadsHistoryPlanner.plan(
            records: records,
            books: [blue, flowers, good, wrongSettingSun, duneA, duneB]
        )

        // Matched updates: Flowers (merged), Blue Sisters (subtitle), Good Material.
        #expect(plan.updates.map(\.bookID) == ["flowers", "good", "blue"])
        #expect(plan.unmatched.count == 2)
        #expect(plan.unmatched.map(\.title) == ["The Setting Sun", "Invisible Cities"])
        #expect(plan.ambiguous.count == 1)
        #expect(Set(plan.ambiguous[0].candidateBookIDs) == ["dune-a", "dune-b"])

        let merged = plan.updates[0]
        #expect(merged.status == .finished)
        #expect(merged.rating == 5)
        #expect(merged.dateRead == "2024-03-07")
        #expect(merged.review == "Loved it")
        #expect(merged.shelves == ["favorites", "sci-fi"])

        let goodUpdate = plan.updates[1]
        #expect(goodUpdate.status == .unread)
        #expect(goodUpdate.rating == nil)
        #expect(goodUpdate.dateRead == nil)
        #expect(goodUpdate.shelves == ["owned"])

        let blueUpdate = plan.updates[2]
        #expect(blueUpdate.status == .finished)
        #expect(blueUpdate.rating == nil)
    }

    @Test("Matcher strips trailing series and edition parentheses without cross-matching sequels")
    func matchesSeriesParentheticalTitles() {
        let housemaid = book(id: "housemaid", title: "The Housemaid", authors: "Freida McFadden")
        let secret = book(id: "secret", title: "The Housemaid's Secret", authors: "Freida McFadden")
        let dune = book(id: "dune", title: "Dune (Dune Chronicles, #1)", authors: "Frank Herbert")

        let records = [
            GoodreadsBookRecord(
                title: "The Housemaid (The Housemaid, #1)",
                author: "Freida McFadden",
                rating: 4,
                dateRead: "2026-01-07",
                exclusiveShelf: "read"
            ),
            GoodreadsBookRecord(
                title: "The Housemaid's Secret (The Housemaid, #2)",
                author: "Freida McFadden",
                rating: 5,
                exclusiveShelf: "read"
            ),
            GoodreadsBookRecord(
                title: "Dune (Dune Chronicles, #1)",
                author: "Herbert, Frank",
                rating: 5,
                exclusiveShelf: "read"
            ),
        ]

        let plan = GoodreadsHistoryPlanner.plan(records: records, books: [housemaid, secret, dune])

        #expect(plan.updates.map(\.bookID) == ["housemaid", "secret", "dune"])
        #expect(plan.updates.first?.status == .finished)
        #expect(plan.updates.first?.rating == 4)
        #expect(plan.updates.first?.dateRead == "2026-01-07")
        #expect(plan.updates[1].rating == 5)
        #expect(plan.unmatched.isEmpty)
        #expect(plan.ambiguous.isEmpty)

        // A standalone Goodreads title also matches a library title that
        // carries its own series suffix.
        let plainPlan = GoodreadsHistoryPlanner.plan(
            records: [GoodreadsBookRecord(title: "Dune", author: "Frank Herbert", exclusiveShelf: "read")],
            books: [dune]
        )
        #expect(plainPlan.updates.map(\.bookID) == ["dune"])
    }

    @Test("Exporter emits a Goodreads-compatible CSV that round-trips through the parser")
    func exportRoundTrip() throws {
        let book = Book(
            id: "book-1",
            contentHash: "hash-1",
            filePath: "Books/hash-1/book.epub",
            fileSizeBytes: 10,
            title: "Good \"Material\", A Novel",
            authors: "Dolly Alderton",
            publisher: "Knopf",
            published: "2024-04-09",
            status: .finished,
            addedAtMs: 1_715_000_000_000,
            updatedAtMs: 1_715_000_000_000,
            rating: 4,
            dateRead: "2024-05-01",
            review: "Line one\nLine two, with a comma",
            isbn: "9780593135204"
        )
        let placeholder = Book(
            id: "placeholder-1",
            contentHash: GoodreadsPlaceholder.contentHash(title: "Heart Lamp", author: "Banu Mushtaq"),
            filePath: "",
            fileSizeBytes: 0,
            title: "Heart Lamp",
            authors: "Banu Mushtaq",
            status: .unread,
            isPlaceholder: true
        )
        let csv = GoodreadsHistoryExporter.csv(
            for: [book, placeholder],
            shelvesByBookID: [book.id: ["favorites", "sci-fi"]]
        )
        #expect(csv.hasPrefix("Book Id,Title,Author,Author l-f"))
        let records = try GoodreadsHistoryParser.parse(csv: csv)
        #expect(records.count == 2)

        let good = try #require(records.first { $0.title == "Good \"Material\", A Novel" })
        #expect(good.author == "Dolly Alderton")
        #expect(good.rating == 4)
        #expect(good.dateRead == "2024-05-01")
        #expect(good.isbn == "9780593135204")
        #expect(good.status == .finished)
        #expect(good.shelves == ["favorites", "sci-fi"])
        #expect(good.review == "Line one Line two, with a comma")

        let want = try #require(records.first { $0.title == "Heart Lamp" })
        #expect(want.status == .unread)
        #expect(want.rating == nil)
    }

    @Test("Placeholders are deterministic, only created for to-read rows, and excluded from real matching")
    func placeholders() throws {
        let record = GoodreadsBookRecord(
            title: "Heart Lamp",
            author: "Banu Mushtaq",
            shelves: ["owned"],
            exclusiveShelf: "to-read"
        )
        let hash = GoodreadsPlaceholder.contentHash(for: record)
        #expect(hash.hasPrefix("goodreads-"))
        #expect(hash == GoodreadsPlaceholder.contentHash(title: " heart  lamp ", author: "BANU MUSHTAQ"))

        let placeholder = try #require(
            GoodreadsPlaceholder.makeBook(for: record, existing: nil, nowMs: 500)
        )
        #expect(placeholder.isPlaceholderEntry)
        #expect(placeholder.status == .unread)
        #expect(placeholder.filePath.isEmpty)
        #expect(placeholder.contentHash == hash)

        var existing = placeholder
        existing.coverPath = "Books/placeholder/cover.jpg"
        existing.rating = 3
        let refreshed = try #require(
            GoodreadsPlaceholder.makeBook(for: record, existing: existing, nowMs: 600)
        )
        #expect(refreshed.id == placeholder.id)
        #expect(refreshed.coverPath == existing.coverPath)
        #expect(refreshed.rating == 3)
        #expect(refreshed.addedAtMs == placeholder.addedAtMs)

        let readRecord = GoodreadsBookRecord(
            title: "Read Book",
            author: "Author",
            exclusiveShelf: "read"
        )
        #expect(GoodreadsPlaceholder.makeBook(for: readRecord) == nil)

        let real = book(id: "real", title: "Heart Lamp", authors: "Banu Mushtaq")
        let plan = GoodreadsHistoryPlanner.plan(records: [record], books: [real, placeholder])
        #expect(plan.updates.map(\.bookID) == ["real"])
        #expect(plan.unmatched.isEmpty)
        #expect(plan.matchedPlaceholderHashes == [hash])
    }

    @Test("Applying updates preserves local fields Goodreads left blank")
    func applyingPreservesLocalFields() {
        let original = Book(
            id: "b",
            contentHash: "h",
            filePath: "Books/h/book.epub",
            fileSizeBytes: 10,
            title: "Book",
            status: .finished,
            updatedAtMs: 100,
            rating: 3,
            dateRead: "2020-01-01",
            review: "Local review"
        )
        let update = GoodreadsBookUpdate(
            bookID: "b",
            status: .reading,
            rating: nil,
            dateRead: nil,
            review: nil,
            shelves: ["owned"]
        )
        #expect(update.hasChanges(comparedTo: original))
        let applied = update.applying(to: original, updatedAtMs: 200)
        #expect(applied.status == .reading)
        #expect(applied.rating == 3)
        #expect(applied.dateRead == "2020-01-01")
        #expect(applied.review == "Local review")
        #expect(applied.updatedAtMs == 200)

        let unchanged = GoodreadsBookUpdate(
            bookID: "b",
            status: .finished,
            rating: 3,
            dateRead: "2020-01-01",
            review: "Local review"
        )
        #expect(!unchanged.hasChanges(comparedTo: original))
    }
}
