import Foundation

// MARK: - Deep links

public enum RectoDeepLink: Equatable, Sendable {
    case open(hash: String, annotationID: String?, progression: Double?)
}

public enum RectoDeepLinkParser {
    public static let scheme = "recto"

    public static func parse(_ url: URL) -> RectoDeepLink? {
        guard url.scheme?.lowercased() == scheme else { return nil }
        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let host = (components?.host ?? url.host ?? "").lowercased()
        guard host == "open" else { return nil }
        let items = components?.queryItems ?? []
        func value(_ name: String) -> String? {
            items.first(where: { $0.name == name })?.value?.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard let hash = value("hash"), !hash.isEmpty else { return nil }
        let annotation = value("annotation").flatMap { $0.isEmpty ? nil : $0 }
        let progression = value("pos").flatMap { Double($0) }.map { min(max($0, 0), 1) }
        return .open(hash: hash, annotationID: annotation, progression: progression)
    }

    public static func url(hash: String, annotationID: String? = nil, progression: Double? = nil) -> URL? {
        var components = URLComponents()
        components.scheme = scheme
        components.host = "open"
        var items = [URLQueryItem(name: "hash", value: hash)]
        if let annotationID, !annotationID.isEmpty {
            items.append(URLQueryItem(name: "annotation", value: annotationID))
        }
        if let progression {
            let clamped = min(max(progression, 0), 1)
            items.append(URLQueryItem(name: "pos", value: String(format: "%.4f", locale: Locale(identifier: "en_US_POSIX"), clamped)))
        }
        components.queryItems = items
        return components.url
    }

    public static func urlString(hash: String, annotationID: String? = nil, progression: Double? = nil) -> String {
        url(hash: hash, annotationID: annotationID, progression: progression)?.absoluteString ?? "recto://open?hash=\(hash)"
    }
}

// MARK: - Inputs

public struct ExportBookInput: Sendable {
    public let book: Book
    public let annotations: [Annotation]
    public let bookmarks: [Bookmark]

    public init(book: Book, annotations: [Annotation], bookmarks: [Bookmark] = []) {
        self.book = book
        self.annotations = annotations
        self.bookmarks = bookmarks
    }
}

// MARK: - Markdown

public enum MarkdownExporter {
    public static func markdown(for input: ExportBookInput, generatedAt: Date = Date()) -> String {
        markdown(for: [input], generatedAt: generatedAt)
    }

    /// Produces Obsidian / Logseq / Notion ready Markdown. Single-book exports
    /// carry the book's YAML frontmatter; multi-book exports carry one library
    /// frontmatter block and one section per book. No annotation is truncated.
    public static func markdown(for inputs: [ExportBookInput], generatedAt: Date = Date()) -> String {
        let timestamp = iso8601(generatedAt)
        if inputs.count == 1 {
            let input = inputs[0]
            let annotations = sortedAnnotations(input.annotations)
            let frontmatter = [
                "---",
                "title: \"\(yamlEscaped(input.book.title))\"",
                "author: \"\(yamlEscaped(input.book.authors))\"",
                "book_hash: \"\(yamlEscaped(input.book.contentHash))\"",
                "exported_at: \"\(timestamp)\"",
                "highlights_count: \(annotations.count)",
                "---",
                "",
            ].joined(separator: "\n")

            var body = bookSection(for: input, annotations: annotations, headingLevel: 1)
            if !input.bookmarks.isEmpty {
                body += "\n" + bookmarksSection(for: input)
            }
            return frontmatter + body + (body.hasSuffix("\n") ? "" : "\n")
        }

        let totalHighlights = inputs.reduce(0) { $0 + $1.annotations.count }
        var lines: [String] = [
            "---",
            "recto_export: \"library\"",
            "exported_at: \"\(timestamp)\"",
            "books_count: \(inputs.count)",
            "highlights_count: \(totalHighlights)",
            "---",
            "",
        ]
        for (index, input) in inputs.enumerated() {
            let annotations = sortedAnnotations(input.annotations)
            var body = bookSection(for: input, annotations: annotations, headingLevel: 1)
            if !input.bookmarks.isEmpty {
                body += "\n" + bookmarksSection(for: input)
            }
            lines.append(body.trimmingCharacters(in: .newlines))
            if index < inputs.count - 1 {
                lines.append("")
            }
        }
        return lines.joined(separator: "\n") + "\n"
    }

    private static func bookSection(for input: ExportBookInput, annotations: [Annotation], headingLevel: Int) -> String {
        let hashes = String(repeating: "#", count: headingLevel)
        var lines: [String] = []
        let title = input.book.title.replacingOccurrences(of: "\n", with: " ")
        lines.append("\(hashes) \(title)")
        lines.append("*\(input.book.authors)*")
        lines.append("")

        var currentChapter: String?
        for annotation in annotations {
            let chapter = chapterLabel(annotation.chapterTitle)
            if chapter != currentChapter {
                if currentChapter != nil {
                    lines.append("")
                }
                lines.append("## \(chapter)")
                lines.append("")
                currentChapter = chapter
            }
            lines.append(contentsOf: annotationBlock(for: annotation, book: input.book))
            lines.append("")
        }
        return lines.joined(separator: "\n")
    }

    private static func annotationBlock(for annotation: Annotation, book: Book) -> [String] {
        var lines: [String] = []
        let quote = annotation.quoteExact
        if quote.isEmpty {
            lines.append(">")
        } else {
            let quoteLines = quote.components(separatedBy: "\n")
            for line in quoteLines {
                lines.append(line.isEmpty ? ">" : "> \(line)")
            }
        }
        lines.append(">")
        if let note = annotation.noteBody, !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let noteLines = note.components(separatedBy: "\n")
            for (index, line) in noteLines.enumerated() {
                if index == 0 {
                    lines.append(line.isEmpty ? "> **Note:**" : "> **Note:** \(line)")
                } else {
                    lines.append(line.isEmpty ? ">" : "> \(line)")
                }
            }
            lines.append(">")
        }
        let link = RectoDeepLinkParser.urlString(
            hash: book.contentHash,
            annotationID: annotation.id,
            progression: annotation.totalProgression
        )
        let meta = "> — *\(annotation.colorKey.label) · \(RectoFormatting.percent(annotation.totalProgression)) · [Open in Recto](\(link))*"
        lines.append(meta)
        return lines
    }

    private static func bookmarksSection(for input: ExportBookInput) -> String {
        var lines: [String] = ["### Bookmarks", ""]
        let bookmarks = input.bookmarks.sorted { $0.totalProgression < $1.totalProgression }
        for bookmark in bookmarks {
            let link = RectoDeepLinkParser.urlString(hash: input.book.contentHash, progression: bookmark.totalProgression)
            let excerpt = (bookmark.excerpt ?? "").replacingOccurrences(of: "\n", with: " ")
            let chapter = chapterLabel(bookmark.chapterTitle)
            if excerpt.isEmpty {
                lines.append("- *\(chapter) · \(RectoFormatting.percent(bookmark.totalProgression))* — [Open in Recto](\(link))")
            } else {
                lines.append("- *\(chapter) · \(RectoFormatting.percent(bookmark.totalProgression))* — \(excerpt) [Open in Recto](\(link))")
            }
        }
        return lines.joined(separator: "\n") + "\n"
    }

    static func sortedAnnotations(_ annotations: [Annotation]) -> [Annotation] {
        annotations.sorted {
            if $0.totalProgression != $1.totalProgression {
                return $0.totalProgression < $1.totalProgression
            }
            if $0.createdAtMs != $1.createdAtMs {
                return $0.createdAtMs < $1.createdAtMs
            }
            return $0.id < $1.id
        }
    }

    private static func chapterLabel(_ title: String?) -> String {
        guard let trimmed = title?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return "No chapter"
        }
        return trimmed.replacingOccurrences(of: "\n", with: " ")
    }

    static func yamlEscaped(_ value: String) -> String {
        value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\r", with: "\\r")
            .replacingOccurrences(of: "\n", with: "\\n")
    }
}

// MARK: - JSON

public enum JSONExporter {
    public static func data(for inputs: [ExportBookInput], generatedAt: Date = Date()) -> Data {
        let payloads = inputs.map { payload(for: $0, generatedAt: generatedAt) }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        if payloads.count == 1, let single = payloads.first {
            return (try? encoder.encode(single)) ?? Data("{}".utf8)
        }
        return (try? encoder.encode(payloads)) ?? Data("[]".utf8)
    }

    public static func string(for inputs: [ExportBookInput], generatedAt: Date = Date()) -> String {
        String(decoding: data(for: inputs, generatedAt: generatedAt), as: UTF8.self)
    }

    public static func payload(for input: ExportBookInput, generatedAt: Date = Date()) -> BookExportPayload {
        let annotations = input.annotations.sorted {
            if $0.totalProgression != $1.totalProgression { return $0.totalProgression < $1.totalProgression }
            if $0.createdAtMs != $1.createdAtMs { return $0.createdAtMs < $1.createdAtMs }
            return $0.id < $1.id
        }.map { annotation in
            AnnotationExportPayload(
                id: annotation.id,
                bookId: annotation.bookId,
                bookTitle: input.book.title,
                bookAuthors: input.book.authors,
                bookHash: input.book.contentHash,
                chapterTitle: annotation.chapterTitle,
                quoteExact: annotation.quoteExact,
                quotePrefix: annotation.quotePrefix,
                quoteSuffix: annotation.quoteSuffix,
                noteBody: annotation.noteBody,
                colorKey: annotation.colorKey.rawValue,
                colorLabel: annotation.colorKey.label,
                style: annotation.style.rawValue,
                totalProgression: annotation.totalProgression,
                progressPercent: Int((annotation.totalProgression * 100).rounded()),
                createdAt: iso8601(Date(timeIntervalSince1970: Double(annotation.createdAtMs) / 1000)),
                updatedAt: iso8601(Date(timeIntervalSince1970: Double(annotation.updatedAtMs) / 1000)),
                rectoUrl: RectoDeepLinkParser.urlString(
                    hash: input.book.contentHash,
                    annotationID: annotation.id,
                    progression: annotation.totalProgression
                )
            )
        }
        let bookmarks = input.bookmarks.sorted { $0.totalProgression < $1.totalProgression }.map { bookmark in
            BookmarkExportPayload(
                id: bookmark.id,
                chapterTitle: bookmark.chapterTitle,
                excerpt: bookmark.excerpt,
                totalProgression: bookmark.totalProgression,
                createdAt: iso8601(Date(timeIntervalSince1970: Double(bookmark.createdAtMs) / 1000)),
                rectoUrl: RectoDeepLinkParser.urlString(hash: input.book.contentHash, progression: bookmark.totalProgression)
            )
        }
        return BookExportPayload(
            title: input.book.title,
            authors: input.book.authors,
            subtitle: input.book.subtitle,
            seriesName: input.book.seriesName,
            seriesIndex: input.book.seriesIndex,
            language: input.book.language,
            publisher: input.book.publisher,
            published: input.book.published,
            description: input.book.synopsis,
            contentHash: input.book.contentHash,
            sha256: input.book.sha256,
            status: input.book.status.rawValue,
            wordCount: input.book.wordCount,
            fileSizeBytes: input.book.fileSizeBytes,
            addedAt: iso8601(Date(timeIntervalSince1970: Double(input.book.addedAtMs) / 1000)),
            lastOpenedAt: input.book.lastOpenedAtMs.map { iso8601(Date(timeIntervalSince1970: Double($0) / 1000)) },
            exportedAt: iso8601(generatedAt),
            highlightsCount: annotations.count,
            bookmarksCount: bookmarks.count,
            annotations: annotations,
            bookmarks: bookmarks
        )
    }
}

public struct BookExportPayload: Codable, Equatable, Sendable {
    public let title: String
    public let authors: String
    public let subtitle: String?
    public let seriesName: String?
    public let seriesIndex: Double?
    public let language: String?
    public let publisher: String?
    public let published: String?
    public let description: String?
    public let contentHash: String
    public let sha256: String?
    public let status: String
    public let wordCount: Int?
    public let fileSizeBytes: Int
    public let addedAt: String
    public let lastOpenedAt: String?
    public let exportedAt: String
    public let highlightsCount: Int
    public let bookmarksCount: Int
    public let annotations: [AnnotationExportPayload]
    public let bookmarks: [BookmarkExportPayload]

    private enum CodingKeys: String, CodingKey {
        case title, authors, subtitle, language, publisher, published, description, status
        case seriesName = "series_name"
        case seriesIndex = "series_index"
        case contentHash = "content_hash"
        case sha256
        case wordCount = "word_count"
        case fileSizeBytes = "file_size_bytes"
        case addedAt = "added_at"
        case lastOpenedAt = "last_opened_at"
        case exportedAt = "exported_at"
        case highlightsCount = "highlights_count"
        case bookmarksCount = "bookmarks_count"
        case annotations, bookmarks
    }
}

public struct AnnotationExportPayload: Codable, Equatable, Sendable {
    public let id: String
    public let bookId: String
    public let bookTitle: String
    public let bookAuthors: String
    public let bookHash: String
    public let chapterTitle: String?
    public let quoteExact: String
    public let quotePrefix: String?
    public let quoteSuffix: String?
    public let noteBody: String?
    public let colorKey: String
    public let colorLabel: String
    public let style: String
    public let totalProgression: Double
    public let progressPercent: Int
    public let createdAt: String
    public let updatedAt: String
    public let rectoUrl: String

    private enum CodingKeys: String, CodingKey {
        case id
        case bookId = "book_id"
        case bookTitle = "book_title"
        case bookAuthors = "book_authors"
        case bookHash = "book_hash"
        case chapterTitle = "chapter_title"
        case quoteExact = "quote_exact"
        case quotePrefix = "quote_prefix"
        case quoteSuffix = "quote_suffix"
        case noteBody = "note_body"
        case colorKey = "color_key"
        case colorLabel = "color_label"
        case style
        case totalProgression = "total_progression"
        case progressPercent = "progress_percent"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        case rectoUrl = "recto_url"
    }
}

public struct BookmarkExportPayload: Codable, Equatable, Sendable {
    public let id: String
    public let chapterTitle: String?
    public let excerpt: String?
    public let totalProgression: Double
    public let createdAt: String
    public let rectoUrl: String

    private enum CodingKeys: String, CodingKey {
        case id
        case chapterTitle = "chapter_title"
        case excerpt
        case totalProgression = "total_progression"
        case createdAt = "created_at"
        case rectoUrl = "recto_url"
    }
}

// MARK: - CSV

public enum CSVExporter {
    private static let columns = [
        "book_title", "book_authors", "book_hash", "chapter_title", "color_key", "color_label",
        "style", "total_progression", "progress_percent", "quote_exact", "quote_prefix", "quote_suffix",
        "note_body", "created_at", "updated_at", "recto_url",
    ]

    public static func string(for inputs: [ExportBookInput]) -> String {
        var rows: [String] = [columns.joined(separator: ",")]
        for input in inputs {
            let annotations = input.annotations.sorted {
                if $0.totalProgression != $1.totalProgression { return $0.totalProgression < $1.totalProgression }
                if $0.createdAtMs != $1.createdAtMs { return $0.createdAtMs < $1.createdAtMs }
                return $0.id < $1.id
            }
            for annotation in annotations {
                let created = iso8601(Date(timeIntervalSince1970: Double(annotation.createdAtMs) / 1000))
                let updated = iso8601(Date(timeIntervalSince1970: Double(annotation.updatedAtMs) / 1000))
                let link = RectoDeepLinkParser.urlString(
                    hash: input.book.contentHash,
                    annotationID: annotation.id,
                    progression: annotation.totalProgression
                )
                let fields: [String] = [
                    input.book.title,
                    input.book.authors,
                    input.book.contentHash,
                    annotation.chapterTitle ?? "",
                    annotation.colorKey.rawValue,
                    annotation.colorKey.label,
                    annotation.style.rawValue,
                    String(format: "%.6f", locale: Locale(identifier: "en_US_POSIX"), annotation.totalProgression),
                    String(Int((annotation.totalProgression * 100).rounded())),
                    annotation.quoteExact,
                    annotation.quotePrefix ?? "",
                    annotation.quoteSuffix ?? "",
                    annotation.noteBody ?? "",
                    created,
                    updated,
                    link,
                ]
                rows.append(fields.map(escape).joined(separator: ","))
            }
        }
        return rows.joined(separator: "\r\n") + "\r\n"
    }

    /// RFC 4180 field escaping: always quoted, embedded quotes doubled.
    static func escape(_ value: String) -> String {
        "\"\(value.replacingOccurrences(of: "\"", with: "\"\""))\""
    }
}

// MARK: - Readwise CSV

public enum ReadwiseExporter {
    public static let header = "Highlight,Title,Author,URL,Note,Location,Location Type,Highlighted at"

    public static func csv(for input: ExportBookInput) -> String {
        csv(for: [input])
    }

    /// Produces a Readwise-compatible CSV. Each field is RFC 4180 escaped
    /// (including multiline quotes, commas and embedded double quotes) and no
    /// annotation or field is truncated.
    public static func csv(for inputs: [ExportBookInput]) -> String {
        var rows: [String] = [header]
        for input in inputs {
            let annotations = MarkdownExporter.sortedAnnotations(input.annotations)
            for annotation in annotations {
                let location = Int((min(max(annotation.totalProgression, 0), 1) * 100).rounded())
                let link = RectoDeepLinkParser.urlString(
                    hash: input.book.contentHash,
                    annotationID: annotation.id,
                    progression: annotation.totalProgression
                )
                let highlightedAt = iso8601(Date(timeIntervalSince1970: Double(annotation.createdAtMs) / 1000))
                let fields: [String] = [
                    annotation.quoteExact,
                    input.book.title,
                    input.book.authors,
                    link,
                    annotation.noteBody ?? "",
                    String(location),
                    "location",
                    highlightedAt,
                ]
                rows.append(fields.map(CSVExporter.escape).joined(separator: ","))
            }
        }
        return rows.joined(separator: "\r\n") + "\r\n"
    }
}

// MARK: - Unified helpers

public enum ExportComposer {
    public static func data(format: ExportFormat, inputs: [ExportBookInput], generatedAt: Date = Date()) -> Data {
        switch format {
        case .markdown:
            return Data(MarkdownExporter.markdown(for: inputs, generatedAt: generatedAt).utf8)
        case .json:
            return JSONExporter.data(for: inputs, generatedAt: generatedAt)
        case .csv:
            return Data(CSVExporter.string(for: inputs).utf8)
        }
    }

    public static func string(format: ExportFormat, inputs: [ExportBookInput], generatedAt: Date = Date()) -> String {
        switch format {
        case .markdown:
            return MarkdownExporter.markdown(for: inputs, generatedAt: generatedAt)
        case .json:
            return JSONExporter.string(for: inputs, generatedAt: generatedAt)
        case .csv:
            return CSVExporter.string(for: inputs)
        }
    }

    public static func suggestedFilename(format: ExportFormat, inputs: [ExportBookInput]) -> String {
        let base: String
        if inputs.count == 1, let book = inputs.first?.book {
            base = "\(book.title) - Annotations"
        } else {
            base = "Recto Annotations"
        }
        let safe = sanitizeFilename(base)
        return "\(safe.isEmpty ? "Recto Annotations" : safe).\(format.fileExtension)"
    }

    public static func sanitizeFilename(_ value: String) -> String {
        let forbidden = CharacterSet(charactersIn: "/\\:*?\"<>|\n\r\t")
        let cleaned = value.unicodeScalars.map { forbidden.contains($0) ? "-" : String($0) }.joined()
        return cleaned.trimmingCharacters(in: CharacterSet(charactersIn: " .-"))
    }
}

func iso8601(_ date: Date) -> String {
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime]
    formatter.timeZone = TimeZone(secondsFromGMT: 0)
    return formatter.string(from: date)
}
