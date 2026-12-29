import Foundation
import Testing
@testable import RectoCore

private func sampleBook() -> Book {
    Book(
        id: "book-1",
        contentHash: "a94f3c2e1b8d7f04",
        filePath: "Books/a94f3c2e1b8d7f04/book.epub",
        fileSizeBytes: 2_400_000,
        title: "Designing Data-Intensive Applications",
        authors: "Martin Kleppmann",
        seriesName: "Dune",
        seriesIndex: 1,
        status: .reading,
        addedAtMs: 1_700_000_000_000,
        lastOpenedAtMs: 1_700_100_000_000,
        updatedAtMs: 1_700_100_000_000
    )
}

private func sampleAnnotation(
    id: String = "ann-1",
    progression: Double = 0.24,
    chapter: String? = "Chapter 3: Storage and Retrieval",
    quote: String = "Log-structured storage engines divide the database into variable-size segments, typically several megabytes or more in size, and always write a segment sequentially.",
    note: String? = "Compare this directly with B-tree random write amplification in SQLite.",
    color: HighlightColorKey = .ochre,
    style: AnnotationStyle = .highlight,
    created: Int64 = 1_700_000_000_000
) -> Annotation {
    Annotation(
        id: id,
        bookId: "book-1",
        locatorJson: "{}",
        totalProgression: progression,
        chapterTitle: chapter,
        quoteExact: quote,
        quotePrefix: "prefix",
        quoteSuffix: "suffix",
        noteBody: note,
        colorKey: color,
        style: style,
        deviceId: "device-1",
        createdAtMs: created,
        updatedAtMs: created
    )
}

@Suite("Portable exports")
struct ExportTests {
    @Test("Markdown frontmatter, quote, note and deep link follow the contract")
    func markdownSingleBook() {
        let book = sampleBook()
        let annotation = sampleAnnotation()
        let markdown = MarkdownExporter.markdown(
            for: ExportBookInput(book: book, annotations: [annotation]),
            generatedAt: Date(timeIntervalSince1970: 1_796_000_000)
        )
        #expect(markdown.hasPrefix("---\ntitle: \"Designing Data-Intensive Applications\""))
        #expect(markdown.contains("author: \"Martin Kleppmann\""))
        #expect(markdown.contains("book_hash: \"a94f3c2e1b8d7f04\""))
        #expect(markdown.contains("highlights_count: 1"))
        #expect(markdown.contains("# Designing Data-Intensive Applications\n*Martin Kleppmann*"))
        #expect(markdown.contains("## Chapter 3: Storage and Retrieval"))
        #expect(markdown.contains("> Log-structured storage engines divide the database"))
        #expect(markdown.contains("> **Note:** Compare this directly with B-tree random write amplification in SQLite."))
        #expect(markdown.contains("> — *Ochre · 24% · [Open in Recto](recto://open?hash=a94f3c2e1b8d7f04&annotation=ann-1&pos=0.2400)*"))
    }

    @Test("Markdown never truncates tens of thousands of characters")
    func markdownNoTruncation() {
        let longQuote = String(repeating: "The quick brown fox jumps over the lazy dog. ", count: 400)
        let longNote = String(repeating: "A long reader note with no cap whatsoever. ", count: 150)
        let annotations = (0..<30).map { index in
            sampleAnnotation(
                id: "ann-\(index)",
                progression: Double(index) / 30.0,
                chapter: index < 15 ? "Chapter One" : "Chapter Two",
                quote: index == 0 ? longQuote : "Quote \(index)",
                note: index == 0 ? longNote : "Note \(index)",
                color: HighlightColorKey.allCases[index % HighlightColorKey.allCases.count],
                created: 1_700_000_000_000 + Int64(index)
            )
        }
        let markdown = MarkdownExporter.markdown(for: ExportBookInput(book: sampleBook(), annotations: annotations))
        #expect(markdown.contains("highlights_count: 30"))
        #expect(markdown.contains(longQuote))
        #expect(markdown.contains(longNote))
        #expect(markdown.components(separatedBy: "## Chapter One").count == 2)
        #expect(markdown.components(separatedBy: "## Chapter Two").count == 2)
        #expect(markdown.contains("Ochre · 0%"))
    }

    @Test("Markdown uses a plain fallback for an annotation without a chapter")
    func markdownMissingChapterFallback() {
        let annotation = sampleAnnotation(chapter: nil, note: nil)
        let markdown = MarkdownExporter.markdown(for: ExportBookInput(book: sampleBook(), annotations: [annotation]))
        #expect(markdown.contains("## No chapter"))
        #expect(!markdown.contains("Uncategorized"))
    }

    @Test("YAML escaping protects titles with quotes and newlines")
    func yamlEscaping() {
        #expect(MarkdownExporter.yamlEscaped("He said \"hi\"\nline") == "He said \\\"hi\\\"\\nline")
        var book = sampleBook()
        book.title = "A \"quoted\" title"
        let markdown = MarkdownExporter.markdown(for: ExportBookInput(book: book, annotations: []))
        #expect(markdown.contains("title: \"A \\\"quoted\\\" title\""))
        #expect(markdown.contains("# A \"quoted\" title"))
    }

    @Test("JSON export is valid, sorted and complete")
    func jsonExport() throws {
        let annotations = (0..<25).map { index in
            sampleAnnotation(id: "ann-\(index)", progression: Double(index) / 25.0, quote: "Quote \(index)", note: "Note \"\(index)\"")
        }
        let input = ExportBookInput(book: sampleBook(), annotations: annotations, bookmarks: [
            Bookmark(id: "bm-1", bookId: "book-1", locatorJson: "{}", totalProgression: 0.5, chapterTitle: "Ch. 5", excerpt: "A bookmark", deviceId: "device-1"),
        ])
        let data = JSONExporter.data(for: [input], generatedAt: Date(timeIntervalSince1970: 1_700_000_000))
        let payload = try JSONDecoder().decode(BookExportPayload.self, from: data)
        #expect(payload.highlightsCount == 25)
        #expect(payload.annotations.count == 25)
        #expect(payload.bookmarksCount == 1)
        #expect(payload.contentHash == "a94f3c2e1b8d7f04")
        #expect(payload.annotations.first?.rectoUrl.contains("recto://open?hash=a94f3c2e1b8d7f04") == true)
        #expect(payload.annotations[3].noteBody == "Note \"3\"")

        let libraryData = JSONExporter.data(for: [input, input])
        let array = try JSONDecoder().decode([BookExportPayload].self, from: libraryData)
        #expect(array.count == 2)
    }

    @Test("CSV is RFC 4180 escaped and includes every annotation")
    func csvExport() {
        let tricky = sampleAnnotation(
            id: "ann,csv",
            quote: "He said \"hello, world\"\nSecond line",
            note: "Note with, comma and \"quotes\""
        )
        let other = sampleAnnotation(id: "ann-2", progression: 0.9, quote: "Another", note: nil, color: .sage, style: .underline)
        let csv = CSVExporter.string(for: [ExportBookInput(book: sampleBook(), annotations: [other, tricky])])
        let lines = csv.components(separatedBy: "\r\n").filter { !$0.isEmpty }
        #expect(lines.count == 3)
        #expect(lines[0].hasPrefix("book_title,book_authors,book_hash"))
        #expect(csv.contains("\"He said \"\"hello, world\"\"\nSecond line\""))
        #expect(csv.contains("\"Note with, comma and \"\"quotes\"\"\""))
        #expect(lines[2].contains("\"Sage\""))
    }

    @Test("Readwise CSV uses the documented header and escapes every field")
    func readwiseHeaderAndEscaping() {
        let tricky = sampleAnnotation(
            id: "ann-csv",
            progression: 0.42,
            quote: "He said \"hello, world\"\nSecond line",
            note: "Note with, comma and \"quotes\""
        )
        let csv = ReadwiseExporter.csv(for: ExportBookInput(book: sampleBook(), annotations: [tricky]))
        #expect(csv.hasPrefix("Highlight,Title,Author,URL,Note,Location,Location Type,Highlighted at\r\n"))
        #expect(csv.contains("\"He said \"\"hello, world\"\"\nSecond line\""))
        #expect(csv.contains("\"Note with, comma and \"\"quotes\"\"\""))
        #expect(csv.contains("\"42\",\"location\","))
        #expect(csv.contains("recto://open?hash=a94f3c2e1b8d7f04&annotation=ann-csv&pos=0.4200"))
    }

    @Test("Readwise CSV clamps location and emits a valid Recto deep link")
    func readwiseLocationClamped() throws {
        let high = sampleAnnotation(id: "ann-high", progression: 1.5, note: nil)
        let low = sampleAnnotation(id: "ann-low", progression: -0.2, note: nil, created: 1_700_000_001_000)
        let csv = ReadwiseExporter.csv(for: [
            ExportBookInput(book: sampleBook(), annotations: [low, high]),
        ])
        #expect(csv.contains("\"100\",\"location\","))
        #expect(csv.contains("\"0\",\"location\","))
        let links = csv.components(separatedBy: "\r\n").dropFirst().filter { !$0.isEmpty }.compactMap { row -> URL? in
            guard let range = row.range(of: "recto://") else { return nil }
            let rest = row[range.lowerBound...]
            let end = rest.firstIndex(of: "\"") ?? rest.endIndex
            return URL(string: String(rest[..<end]))
        }
        #expect(links.count == 2)
        #expect(links.allSatisfy { $0.scheme == "recto" })
        let parsed = links.compactMap(RectoDeepLinkParser.parse)
        #expect(parsed.contains(.open(hash: "a94f3c2e1b8d7f04", annotationID: "ann-high", progression: 1)))
        #expect(parsed.contains(.open(hash: "a94f3c2e1b8d7f04", annotationID: "ann-low", progression: 0)))
    }

    @Test("Readwise CSV preserves multi-book ordering and never truncates")
    func readwiseMultiBookNoTruncation() {
        let longQuote = String(repeating: "The quick brown fox jumps over the lazy dog. ", count: 400)
        let longNote = String(repeating: "A long reader note with no cap whatsoever. ", count: 150)
        var second = sampleBook()
        second.id = "book-2"
        second.title = "Second Book"
        second.contentHash = "bbbb"
        let firstInput = ExportBookInput(book: sampleBook(), annotations: [
            sampleAnnotation(id: "ann-late", progression: 0.9, quote: "Late quote", note: nil, created: 1_700_000_002_000),
            sampleAnnotation(id: "ann-early", progression: 0.1, quote: longQuote, note: longNote, created: 1_700_000_001_000),
        ])
        let secondInput = ExportBookInput(book: second, annotations: [
            sampleAnnotation(id: "ann-second", progression: 0.5, quote: "Second book quote", note: nil),
        ])
        let csv = ReadwiseExporter.csv(for: [firstInput, secondInput])
        #expect(csv.contains(longQuote))
        #expect(csv.contains(longNote))
        let quoteOrder = ["The quick brown fox", "Late quote", "Second book quote"]
        var searchStart = csv.startIndex
        for fragment in quoteOrder {
            guard let range = csv.range(of: fragment, range: searchStart..<csv.endIndex) else {
                Issue.record("Missing or out-of-order fragment: \(fragment)")
                return
            }
            searchStart = range.upperBound
        }
        #expect(csv.components(separatedBy: "Highlight,Title,Author,URL,Note,Location,Location Type,Highlighted at").count == 2)
    }

    @Test("Library markdown export combines books under one frontmatter")
    func libraryMarkdown() {
        var second = sampleBook()
        second.id = "book-2"
        second.title = "Second Book"
        second.contentHash = "bbbb"
        let markdown = MarkdownExporter.markdown(for: [
            ExportBookInput(book: sampleBook(), annotations: [sampleAnnotation()]),
            ExportBookInput(book: second, annotations: [sampleAnnotation(id: "ann-2", chapter: "Intro", quote: "Hello", note: nil)]),
        ])
        #expect(markdown.contains("recto_export: \"library\""))
        #expect(markdown.contains("books_count: 2"))
        #expect(markdown.contains("highlights_count: 2"))
        #expect(markdown.contains("# Designing Data-Intensive Applications"))
        #expect(markdown.contains("# Second Book"))
    }

    @Test("Recto deep links build and parse")
    func deepLinks() throws {
        let url = try #require(RectoDeepLinkParser.url(hash: "abc123", annotationID: "ann-1", progression: 0.24))
        #expect(RectoDeepLinkParser.parse(url) == .open(hash: "abc123", annotationID: "ann-1", progression: 0.24))
        let posURL = try #require(RectoDeepLinkParser.url(hash: "abc123", progression: 0.24123))
        #expect(RectoDeepLinkParser.parse(posURL) == .open(hash: "abc123", annotationID: nil, progression: 0.2412))
        #expect(RectoDeepLinkParser.parse(try #require(URL(string: "https://example.com"))) == nil)
        #expect(RectoDeepLinkParser.parse(try #require(URL(string: "recto://open?hash="))) == nil)
    }

    @Test("Export composer selects format and filename")
    func composer() {
        let input = ExportBookInput(book: sampleBook(), annotations: [sampleAnnotation()])
        #expect(ExportComposer.suggestedFilename(format: .markdown, inputs: [input]) == "Designing Data-Intensive Applications - Annotations.md")
        #expect(ExportComposer.suggestedFilename(format: .json, inputs: [input, input]) == "Recto Annotations.json")
        let md = ExportComposer.string(format: .markdown, inputs: [input])
        #expect(md.contains("# Designing Data-Intensive Applications"))
        #expect(ExportComposer.data(format: .json, inputs: [input]).isEmpty == false)
    }
}
