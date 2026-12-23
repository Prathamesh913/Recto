import Foundation

// MARK: - Goodreads library export model

/// One row from a Goodreads "Export Library" CSV. Only reading-history fields
/// that Recto can apply to a local EPUB are retained.
public struct GoodreadsBookRecord: Equatable, Sendable {
    public let title: String
    public let author: String
    public let rating: Int?
    public let dateRead: String?
    public let shelves: [String]
    public let exclusiveShelf: String?
    public let review: String?
    public let isbn: String?

    public init(
        title: String,
        author: String,
        rating: Int? = nil,
        dateRead: String? = nil,
        shelves: [String] = [],
        exclusiveShelf: String? = nil,
        review: String? = nil,
        isbn: String? = nil
    ) {
        self.title = title
        self.author = author
        self.rating = rating
        self.dateRead = dateRead
        self.shelves = shelves
        self.exclusiveShelf = exclusiveShelf
        self.review = review
        self.isbn = isbn
    }

    /// Maps Goodreads' Exclusive Shelf to Recto's reading status.
    public var status: BookStatus? {
        switch exclusiveShelf?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "read":
            return .finished
        case "currently-reading":
            return .reading
        case "to-read":
            return .unread
        default:
            return nil
        }
    }
}

public enum GoodreadsPlaceholder {
    /// Deterministic, non-file content hash for a metadata-only want-to-read
    /// entry derived from a Goodreads title + author.
    public static func contentHash(title: String, author: String) -> String {
        let key = "\(normalized(title))|\(normalized(author))"
        let digest = ContentHasher.sha256(data: Data(key.utf8))
        return "goodreads-\(digest.prefix(16))"
    }

    public static func contentHash(for record: GoodreadsBookRecord) -> String {
        contentHash(title: record.title, author: record.author)
    }

    /// Builds or refreshes a want-to-read placeholder for an unmatched
    /// Goodreads `to-read` row. Existing placeholder identity and added date
    /// are preserved while imported fields/shelves are refreshed.
    public static func makeBook(
        for record: GoodreadsBookRecord,
        existing: Book? = nil,
        nowMs: Int64 = nowMs()
    ) -> Book? {
        guard record.status == .unread else { return nil }
        let title = record.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return nil }
        let author = {
            let trimmed = record.author.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? "Unknown" : trimmed
        }()
        let hash = contentHash(for: record)
        let existingPlaceholder = existing?.isPlaceholderEntry == true ? existing : nil

        var book = Book(
            id: existingPlaceholder?.id ?? UUID().uuidString,
            contentHash: hash,
            filePath: "",
            fileSizeBytes: 0,
            title: title,
            authors: author,
            coverPath: existingPlaceholder?.coverPath,
            fallbackHueIndex: 0,
            status: .unread,
            wordCount: nil,
            addedAtMs: existingPlaceholder?.addedAtMs ?? nowMs,
            lastOpenedAtMs: nil,
            updatedAtMs: nowMs,
            rating: record.rating ?? existingPlaceholder?.rating,
            dateRead: record.dateRead ?? existingPlaceholder?.dateRead,
            review: record.review ?? existingPlaceholder?.review,
            isPlaceholder: true,
            isbn: record.isbn ?? existingPlaceholder?.isbn
        )
        book.fallbackHueIndex = RectoFormatting.fallbackHueIndex(forHash: hash)
        return book
    }

    private static func normalized(_ value: String) -> String {
        value
            .folding(
                options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
                locale: Locale(identifier: "en_US_POSIX")
            )
            .lowercased()
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .joined(separator: " ")
    }
}

public enum GoodreadsHistoryParseError: Error, Equatable, LocalizedError, Sendable {
    case emptyFile
    case notGoodreadsExport

    public var errorDescription: String? {
        switch self {
        case .emptyFile:
            return "The file is empty."
        case .notGoodreadsExport:
            return "This isn’t a Goodreads library export. In Goodreads, open My Books → Import and export → Export Library, then choose the CSV."
        }
    }
}

public enum GoodreadsHistoryParser {
    /// Parses a Goodreads library export CSV into records, preserving quoted
    /// commas, escaped quotes and multi-line reviews.
    public static func parse(csv: String) throws -> [GoodreadsBookRecord] {
        let rows = parseCSVRows(csv)
            .filter { row in row.contains { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } }
        guard let headerRow = rows.first else {
            throw GoodreadsHistoryParseError.emptyFile
        }

        var headerIndex: [String: Int] = [:]
        for (index, rawName) in headerRow.enumerated() {
            let name = rawName
                .replacingOccurrences(of: "\u{FEFF}", with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased()
            if !name.isEmpty {
                headerIndex[name] = index
            }
        }

        let required = ["title", "author", "exclusive shelf"]
        guard required.allSatisfy({ headerIndex[$0] != nil }) else {
            throw GoodreadsHistoryParseError.notGoodreadsExport
        }

        func value(_ column: String, in row: [String]) -> String {
            guard let index = headerIndex[column], index < row.count else { return "" }
            return row[index].trimmingCharacters(in: .whitespacesAndNewlines)
        }

        let ignoredShelves: Set<String> = ["read", "currently-reading", "to-read"]
        var records: [GoodreadsBookRecord] = []
        records.reserveCapacity(max(0, rows.count - 1))

        for row in rows.dropFirst() {
            let title = value("title", in: row)
            let author = value("author", in: row)
            guard !title.isEmpty else { continue }

            let ratingValue = Double(value("my rating", in: row)) ?? 0
            let roundedRating = Int(ratingValue.rounded())
            let rating = (1...5).contains(roundedRating) ? roundedRating : nil
            let dateRead = normalizeDate(value("date read", in: row))

            let shelvesValue = value("bookshelves", in: row)
            var shelves: [String] = []
            var seenShelves = Set<String>()
            for rawShelf in shelvesValue.split(separator: ",") {
                let shelf = rawShelf.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !shelf.isEmpty else { continue }
                let key = shelf.lowercased()
                guard !ignoredShelves.contains(key), seenShelves.insert(key).inserted else { continue }
                shelves.append(shelf)
            }

            let exclusiveShelf = value("exclusive shelf", in: row).lowercased()
            let review = BookDescriptionLookup.cleanDescription(value("my review", in: row))
                ?? BookDescriptionLookup.cleanDescription(value("private notes", in: row))
            let rawISBN13 = value("isbn13", in: row)
            let rawISBN = value("isbn", in: row)
            let isbn = Self.normalizedISBN(rawISBN13.isEmpty ? rawISBN : rawISBN13)

            records.append(
                GoodreadsBookRecord(
                    title: title,
                    author: author,
                    rating: rating,
                    dateRead: dateRead,
                    shelves: shelves,
                    exclusiveShelf: exclusiveShelf.isEmpty ? nil : exclusiveShelf,
                    review: review,
                    isbn: isbn
                )
            )
        }
        return records
    }

    /// Strips Goodreads spreadsheet wrappers such as `="978..."` and accepts
    /// only plausible ISBN-10 or ISBN-13 identifiers.
    public static func normalizedISBN(_ raw: String) -> String? {
        let cleaned = raw
            .uppercased()
            .filter { $0.isNumber || $0 == "X" }
        guard cleaned.count == 10 || cleaned.count == 13 else { return nil }
        return cleaned
    }

    /// Goodreads writes dates as `yyyy/MM/dd`; recto stores ISO `yyyy-MM-dd`.
    /// Returns nil for blank or impossible dates.
    public static func normalizeDate(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let parts = trimmed
            .split(whereSeparator: { $0 == "/" || $0 == "-" })
            .map(String.init)
        guard parts.count == 3,
              let year = Int(parts[0]),
              let month = Int(parts[1]),
              let day = Int(parts[2]),
              (1...12).contains(month),
              (1...31).contains(day)
        else { return nil }

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        let components = DateComponents(year: year, month: month, day: day)
        guard let date = calendar.date(from: components) else { return nil }
        let roundTrip = calendar.dateComponents([.year, .month, .day], from: date)
        guard roundTrip.year == year, roundTrip.month == month, roundTrip.day == day else {
            return nil
        }
        return String(format: "%04d-%02d-%02d", year, month, day)
    }

    // MARK: - CSV reader

    private static func parseCSVRows(_ text: String) -> [[String]] {
        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var inQuotes = false
        var index = text.startIndex

        func finishRow() {
            row.append(field)
            field = ""
            if row.contains(where: { !$0.isEmpty }) {
                rows.append(row)
            }
            row = []
        }

        while index < text.endIndex {
            let character = text[index]
            let nextIndex = text.index(after: index)

            if inQuotes {
                if character == "\"" {
                    if nextIndex < text.endIndex, text[nextIndex] == "\"" {
                        field.append("\"")
                        index = text.index(after: nextIndex)
                        continue
                    }
                    inQuotes = false
                } else {
                    field.append(character)
                }
            } else {
                switch character {
                case "\"":
                    if field.isEmpty {
                        inQuotes = true
                    } else {
                        field.append(character)
                    }
                case ",":
                    row.append(field)
                    field = ""
                case "\r":
                    if nextIndex < text.endIndex, text[nextIndex] == "\n" {
                        index = nextIndex
                    }
                    finishRow()
                case "\n":
                    finishRow()
                default:
                    field.append(character)
                }
            }
            index = text.index(after: index)
        }

        if !field.isEmpty || !row.isEmpty {
            finishRow()
        }
        return rows
    }
}

// MARK: - Matching and update plan

public struct GoodreadsBookUpdate: Equatable, Sendable {
    public let bookID: String
    public var status: BookStatus?
    public var rating: Int?
    public var dateRead: String?
    public var review: String?
    public var shelves: [String]
    public var isbn: String?

    public init(
        bookID: String,
        status: BookStatus? = nil,
        rating: Int? = nil,
        dateRead: String? = nil,
        review: String? = nil,
        shelves: [String] = [],
        isbn: String? = nil
    ) {
        self.bookID = bookID
        self.status = status
        self.rating = rating
        self.dateRead = dateRead
        self.review = review
        self.shelves = shelves
        self.isbn = isbn
    }

    /// True when applying the imported values would change a stored field.
    public func hasChanges(comparedTo book: Book) -> Bool {
        if let status, book.status != status { return true }
        if let rating, book.rating != rating { return true }
        if let dateRead, book.dateRead != dateRead { return true }
        if let review, book.review != review { return true }
        if let isbn, book.isbn != isbn { return true }
        return false
    }

    /// Applies only fields present in the Goodreads export, leaving locally
    /// entered values intact when Goodreads left that field blank.
    public func applying(to book: Book, updatedAtMs: Int64) -> Book {
        var updated = book
        if let status { updated.status = status }
        if let rating { updated.rating = rating }
        if let dateRead { updated.dateRead = dateRead }
        if let review { updated.review = review }
        if let isbn { updated.isbn = isbn }
        updated.updatedAtMs = updatedAtMs
        return updated
    }
}

public struct GoodreadsAmbiguousRecord: Equatable, Sendable {
    public let record: GoodreadsBookRecord
    public let candidateBookIDs: [String]
    public let candidateTitles: [String]

    public init(record: GoodreadsBookRecord, candidates: [Book]) {
        self.record = record
        candidateBookIDs = candidates.map(\.id)
        candidateTitles = candidates.map(\.title)
    }
}

public struct GoodreadsHistoryPlan: Equatable, Sendable {
    public var updates: [GoodreadsBookUpdate]
    public var unmatched: [GoodreadsBookRecord]
    public var ambiguous: [GoodreadsAmbiguousRecord]
    /// Placeholder hashes corresponding to rows that matched a real library
    /// book (so a stale want-to-read placeholder can be removed).
    public var matchedPlaceholderHashes: [String]

    public init(
        updates: [GoodreadsBookUpdate] = [],
        unmatched: [GoodreadsBookRecord] = [],
        ambiguous: [GoodreadsAmbiguousRecord] = [],
        matchedPlaceholderHashes: [String] = []
    ) {
        self.updates = updates
        self.unmatched = unmatched
        self.ambiguous = ambiguous
        self.matchedPlaceholderHashes = matchedPlaceholderHashes
    }
}

public enum GoodreadsHistoryPlanner {
    private enum Match {
        case match(Book)
        case ambiguous([Book])
        case none
    }

    /// Matches Goodreads rows to local books and merges duplicate rows for the
    /// same book. Title matching reuses the Kindle title variants; author
    /// tokens must also agree when both sides carry a usable author name so a
    /// same-title book by another writer is never overwritten.
    public static func plan(records: [GoodreadsBookRecord], books: [Book]) -> GoodreadsHistoryPlan {
        var updatesByBookID: [String: GoodreadsBookUpdate] = [:]
        var order: [String] = []
        var unmatched: [GoodreadsBookRecord] = []
        var ambiguous: [GoodreadsAmbiguousRecord] = []
        var matchedPlaceholderHashes: [String] = []
        var matchedPlaceholderSet = Set<String>()
        let matchableBooks = books.filter { !$0.isPlaceholderEntry }

        for record in records {
            switch match(record: record, in: matchableBooks) {
            case let .match(book):
                let placeholderHash = GoodreadsPlaceholder.contentHash(for: record)
                if matchedPlaceholderSet.insert(placeholderHash).inserted {
                    matchedPlaceholderHashes.append(placeholderHash)
                }
                var update = updatesByBookID[book.id] ?? GoodreadsBookUpdate(bookID: book.id)
                if updatesByBookID[book.id] == nil {
                    order.append(book.id)
                }
                if let status = record.status { update.status = status }
                if let rating = record.rating { update.rating = rating }
                if let dateRead = record.dateRead { update.dateRead = dateRead }
                if let review = record.review { update.review = review }
                if let isbn = record.isbn { update.isbn = isbn }
                for shelf in record.shelves
                where !update.shelves.contains(where: { $0.caseInsensitiveCompare(shelf) == .orderedSame }) {
                    update.shelves.append(shelf)
                }
                updatesByBookID[book.id] = update
            case let .ambiguous(candidates):
                ambiguous.append(
                    GoodreadsAmbiguousRecord(
                        record: record,
                        candidates: candidates.sorted { $0.sortTitle.localizedCaseInsensitiveCompare($1.sortTitle) == .orderedAscending }
                    )
                )
            case .none:
                unmatched.append(record)
            }
        }

        return GoodreadsHistoryPlan(
            updates: order.compactMap { updatesByBookID[$0] },
            unmatched: unmatched,
            ambiguous: ambiguous,
            matchedPlaceholderHashes: matchedPlaceholderHashes
        )
    }

    private static func match(record: GoodreadsBookRecord, in books: [Book]) -> Match {
        switch KindleBookMatcher.bestMatch(title: record.title, authors: record.author, in: books) {
        case let .match(book):
            guard authorsAreCompatible(record.author, book.authors) else { return .none }
            return .match(book)
        case let .ambiguous(candidates):
            let compatible = candidates.filter { authorsAreCompatible(record.author, $0.authors) }
            if compatible.count == 1, let only = compatible.first {
                return .match(only)
            }
            if compatible.count > 1 {
                return .ambiguous(compatible)
            }
            return .none
        case .none:
            return .none
        }
    }

    private static func authorsAreCompatible(_ recordAuthor: String, _ bookAuthors: String) -> Bool {
        let recordTokens = authorTokens(recordAuthor)
        let bookTokens = authorTokens(bookAuthors)
        if recordTokens.isEmpty || bookTokens.isEmpty {
            return true
        }
        let required = min(2, min(recordTokens.count, bookTokens.count))
        return recordTokens.intersection(bookTokens).count >= required
    }

    private static func authorTokens(_ raw: String) -> Set<String> {
        let folded = raw
            .folding(
                options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
                locale: Locale(identifier: "en_US_POSIX")
            )
            .lowercased()
        let tokens = folded
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .map(String.init)
            .filter { !["unknown", "and", "with", "by"].contains($0) }
        return Set(tokens)
    }
}

// MARK: - Goodreads/StoryGraph CSV export

public struct GoodreadsExportEntry: Equatable, Sendable {
    public let book: Book
    public let shelves: [String]

    public init(book: Book, shelves: [String] = []) {
        self.book = book
        self.shelves = shelves
    }
}

public enum GoodreadsHistoryExporter {
    public static let header: [String] = [
        "Book Id", "Title", "Author", "Author l-f", "Additional Authors",
        "ISBN", "ISBN13", "My Rating", "Average Rating", "Publisher", "Binding",
        "Number of Pages", "Year Published", "Original Publication Year",
        "Date Read", "Date Added", "Bookshelves", "Bookshelves with positions",
        "Exclusive Shelf", "My Review", "Spoiler", "Private Notes", "Read Count",
        "Owned Copies",
    ]

    public static func csv(for entries: [GoodreadsExportEntry]) -> String {
        var rows: [[String]] = [header]
        rows.append(contentsOf: entries.map { row(for: $0) })
        return rows
            .map { $0.map(csvField).joined(separator: ",") }
            .joined(separator: "\n") + "\n"
    }

    public static func csv(for books: [Book], shelvesByBookID: [String: [String]] = [:]) -> String {
        csv(
            for: books
                .sorted { $0.sortTitle.localizedCaseInsensitiveCompare($1.sortTitle) == .orderedAscending }
                .map { GoodreadsExportEntry(book: $0, shelves: shelvesByBookID[$0.id] ?? []) }
        )
    }

    public static func row(for entry: GoodreadsExportEntry) -> [String] {
        let book = entry.book
        let exclusiveShelf: String
        switch book.status {
        case .finished: exclusiveShelf = "read"
        case .reading: exclusiveShelf = "currently-reading"
        case .unread: exclusiveShelf = "to-read"
        }
        let year = publishedYear(from: book.published)
        let shelvesPositioned = entry.shelves.enumerated()
            .map { "\($0.element) (#\($0.offset + 1))" }
            .joined(separator: ", ")
        return [
            "",
            book.title,
            book.authors,
            BookSorting.sortAuthor(for: book.authors),
            "",
            isbnColumn(book.isbn, length: 10),
            isbnColumn(book.isbn, length: 13),
            String(book.rating ?? 0),
            "",
            book.publisher ?? "",
            "ebook",
            "",
            year,
            year,
            exportDate(fromISO: book.dateRead) ?? "",
            exportedDate(fromMs: book.addedAtMs),
            entry.shelves.joined(separator: ", "),
            shelvesPositioned,
            exclusiveShelf,
            book.review ?? "",
            "",
            "",
            book.status == .finished ? "1" : "0",
            "",
        ]
    }

    /// Converts stored ISO `yyyy-MM-dd` to Goodreads' `yyyy/MM/dd`.
    public static func exportDate(fromISO value: String?) -> String? {
        guard let value else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let normalized = GoodreadsHistoryParser.normalizeDate(trimmed) else { return nil }
        return normalized.replacingOccurrences(of: "-", with: "/")
    }

    private static func exportedDate(fromMs ms: Int64) -> String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current
        formatter.dateFormat = "yyyy/MM/dd"
        return formatter.string(from: Date(timeIntervalSince1970: Double(ms) / 1000))
    }

    private static func publishedYear(from published: String?) -> String {
        guard let published else { return "" }
        let digits = published.prefix(4)
        return digits.count == 4 && digits.allSatisfy(\.isNumber) ? String(digits) : ""
    }

    private static func isbnColumn(_ isbn: String?, length: Int) -> String {
        guard let isbn, isbn.count == length else { return "" }
        return isbn
    }

    private static func csvField(_ value: String) -> String {
        if value.contains(",") || value.contains("\"") || value.contains("\n") || value.contains("\r") {
            return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        return value
    }
}
