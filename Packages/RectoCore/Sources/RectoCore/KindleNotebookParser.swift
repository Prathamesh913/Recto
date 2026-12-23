import Foundation

// MARK: - Models

/// Parsed Kindle "Notebook Export" HTML. Kindle's export is a sequence of
/// `sectionHeading`, `noteHeading`, and `noteText` blocks with a book title and
/// author header. Recto keeps the original quote text, chapter, page/location,
/// ink mapping, attached notes, and bookmarks.
public struct KindleNotebook: Equatable, Sendable {
    public let title: String?
    public let authors: String?
    public let citation: String?
    public let highlights: [KindleHighlight]
    public let bookmarks: [KindleBookmark]

    public init(
        title: String?,
        authors: String?,
        citation: String?,
        highlights: [KindleHighlight],
        bookmarks: [KindleBookmark]
    ) {
        self.title = title
        self.authors = authors
        self.citation = citation
        self.highlights = highlights
        self.bookmarks = bookmarks
    }

    public var isEmpty: Bool {
        highlights.isEmpty && bookmarks.isEmpty
    }
}

public struct KindleHighlight: Equatable, Sendable {
    public let quote: String
    public let note: String?
    public let chapterTitle: String?
    public let page: Int?
    public let location: Int?
    public let colorKey: HighlightColorKey

    public init(
        quote: String,
        note: String? = nil,
        chapterTitle: String? = nil,
        page: Int? = nil,
        location: Int? = nil,
        colorKey: HighlightColorKey = .ochre
    ) {
        self.quote = quote
        self.note = note
        self.chapterTitle = chapterTitle
        self.page = page
        self.location = location
        self.colorKey = colorKey
    }
}

public struct KindleBookmark: Equatable, Sendable {
    public let chapterTitle: String?
    public let page: Int?
    public let location: Int?
    public let excerpt: String?

    public init(
        chapterTitle: String? = nil,
        page: Int? = nil,
        location: Int? = nil,
        excerpt: String? = nil
    ) {
        self.chapterTitle = chapterTitle
        self.page = page
        self.location = location
        self.excerpt = excerpt
    }
}

// MARK: - Parser

public enum KindleNotebookParser {
    private static let recognizedClasses: Set<String> = [
        "bookTitle",
        "authors",
        "citation",
        "sectionHeading",
        "noteHeading",
        "noteText",
    ]

    private struct RawEvent {
        let kind: String
        let rawHTML: String
        let text: String
    }

    private enum HeadingKind {
        case highlight
        case note
        case bookmark
    }

    private struct ParsedHeading {
        let kind: HeadingKind
        let colorKey: HighlightColorKey
        let page: Int?
        let location: Int?
    }

    public static func parse(html: String) -> KindleNotebook {
        let events = extractEvents(from: html)
        var title: String?
        var authors: String?
        var citation: String?
        var currentChapter: String?
        var highlights: [KindleHighlight] = []
        var bookmarks: [KindleBookmark] = []
        var pendingHeading: ParsedHeading?
        var attachableHighlightIndex: Int?
        var pendingBookmarkIndex: Int?

        for event in events {
            switch event.kind {
            case "bookTitle":
                if title == nil, !event.text.isEmpty {
                    title = event.text
                }
            case "authors":
                if authors == nil, !event.text.isEmpty {
                    authors = event.text
                }
            case "citation":
                if citation == nil, !event.text.isEmpty {
                    citation = event.text
                }
            case "sectionHeading":
                if !event.text.isEmpty {
                    currentChapter = event.text
                }
                pendingHeading = nil
                attachableHighlightIndex = nil
                pendingBookmarkIndex = nil
            case "noteHeading":
                guard let parsed = parseHeading(text: event.text, rawHTML: event.rawHTML) else {
                    pendingHeading = nil
                    pendingBookmarkIndex = nil
                    continue
                }
                pendingHeading = parsed
                pendingBookmarkIndex = nil
                switch parsed.kind {
                case .bookmark:
                    bookmarks.append(
                        KindleBookmark(
                            chapterTitle: currentChapter,
                            page: parsed.page,
                            location: parsed.location,
                            excerpt: nil
                        )
                    )
                    pendingBookmarkIndex = bookmarks.indices.last
                    attachableHighlightIndex = nil
                    pendingHeading = nil
                case .highlight, .note:
                    break
                }
            case "noteText":
                guard !event.text.isEmpty else { continue }
                if let bookmarkIndex = pendingBookmarkIndex {
                    let existing = bookmarks[bookmarkIndex]
                    bookmarks[bookmarkIndex] = KindleBookmark(
                        chapterTitle: existing.chapterTitle,
                        page: existing.page,
                        location: existing.location,
                        excerpt: event.text
                    )
                    pendingBookmarkIndex = nil
                    continue
                }
                guard let heading = pendingHeading else { continue }
                pendingHeading = nil
                switch heading.kind {
                case .highlight:
                    highlights.append(
                        KindleHighlight(
                            quote: event.text,
                            note: nil,
                            chapterTitle: currentChapter,
                            page: heading.page,
                            location: heading.location,
                            colorKey: heading.colorKey
                        )
                    )
                    attachableHighlightIndex = highlights.indices.last
                case .note:
                    if let index = attachableHighlightIndex,
                       highlights.indices.contains(index),
                       highlights[index].note == nil
                    {
                        let existing = highlights[index]
                        highlights[index] = KindleHighlight(
                            quote: existing.quote,
                            note: event.text,
                            chapterTitle: existing.chapterTitle,
                            page: existing.page,
                            location: existing.location,
                            colorKey: existing.colorKey
                        )
                        attachableHighlightIndex = nil
                    } else {
                        // Preserve a standalone Kindle note as an annotation
                        // rather than dropping it; Recto's annotation model is
                        // anchored to a passage.
                        highlights.append(
                            KindleHighlight(
                                quote: event.text,
                                note: nil,
                                chapterTitle: currentChapter,
                                page: heading.page,
                                location: heading.location,
                                colorKey: .ochre
                            )
                        )
                        attachableHighlightIndex = nil
                    }
                case .bookmark:
                    break
                }
            default:
                break
            }
        }

        return KindleNotebook(
            title: title,
            authors: authors,
            citation: citation,
            highlights: highlights,
            bookmarks: bookmarks
        )
    }

    // MARK: Event extraction

    private static func extractEvents(from html: String) -> [RawEvent] {
        let cleaned = removingScriptsAndStyles(from: html)
        let ns = cleaned as NSString
        let fullRange = NSRange(location: 0, length: ns.length)
        guard let tagRegex = try? NSRegularExpression(
            pattern: #"<([a-zA-Z][a-zA-Z0-9]*)\b([^>]*)>"#,
            options: []
        ), let closingRegex = try? NSRegularExpression(
            pattern: #"</(?:div|h[1-6]|p)\s*>"#,
            options: [.caseInsensitive]
        ) else {
            return []
        }

        var events: [RawEvent] = []
        var scanLocation = 0

        while scanLocation < ns.length {
            let searchRange = NSRange(location: scanLocation, length: ns.length - scanLocation)
            guard let openMatch = tagRegex.firstMatch(in: cleaned, options: [], range: searchRange) else {
                break
            }
            let attrsRange = openMatch.range(at: 2)
            let attrs = attrsRange.location == NSNotFound ? "" : ns.substring(with: attrsRange)
            let classNames = classes(in: attrs)
            guard let kind = classNames.first(where: { recognizedClasses.contains($0) }) else {
                scanLocation = openMatch.range.upperBound
                continue
            }

            let contentStart = openMatch.range.upperBound
            let nextOpening = nextRecognizedOpeningLocation(
                in: cleaned,
                ns: ns,
                tagRegex: tagRegex,
                after: contentStart,
                fullRange: fullRange
            )
            let searchCloseRange = NSRange(location: contentStart, length: ns.length - contentStart)
            let nextClosing = closingRegex.firstMatch(in: cleaned, options: [], range: searchCloseRange)?.range.location
            let contentEnd = [nextOpening, nextClosing].compactMap { $0 }.min() ?? ns.length

            if contentEnd > contentStart {
                let raw = ns.substring(with: NSRange(location: contentStart, length: contentEnd - contentStart))
                let text = cleanText(raw)
                events.append(RawEvent(kind: kind, rawHTML: raw, text: text))
                scanLocation = contentEnd
            } else {
                scanLocation = openMatch.range.upperBound
            }
        }
        return events
    }

    private static func nextRecognizedOpeningLocation(
        in html: String,
        ns: NSString,
        tagRegex: NSRegularExpression,
        after location: Int,
        fullRange: NSRange
    ) -> Int? {
        var cursor = location
        while cursor < fullRange.length {
            let range = NSRange(location: cursor, length: fullRange.length - cursor)
            guard let match = tagRegex.firstMatch(in: html, options: [], range: range) else {
                return nil
            }
            let attrsRange = match.range(at: 2)
            let attrs = attrsRange.location == NSNotFound ? "" : ns.substring(with: attrsRange)
            if classes(in: attrs).contains(where: { recognizedClasses.contains($0) }) {
                return match.range.location
            }
            cursor = match.range.upperBound
        }
        return nil
    }

    private static func classes(in attributes: String) -> [String] {
        guard let regex = try? NSRegularExpression(
            pattern: #"class\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>]+))"#,
            options: [.caseInsensitive]
        ) else {
            return []
        }
        let ns = attributes as NSString
        let range = NSRange(location: 0, length: ns.length)
        guard let match = regex.firstMatch(in: attributes, options: [], range: range) else {
            return []
        }
        for index in 1...3 {
            let valueRange = match.range(at: index)
            if valueRange.location != NSNotFound {
                let value = ns.substring(with: valueRange)
                return value.split(whereSeparator: { $0.isWhitespace }).map(String.init)
            }
        }
        return []
    }

    private static func removingScriptsAndStyles(from html: String) -> String {
        var output = html
        for pattern in [
            #"(?is)<script\b[^>]*>.*?</script\s*>"#,
            #"(?is)<style\b[^>]*>.*?</style\s*>"#,
            #"(?is)<!--.*?-->"#,
        ] {
            output = output.replacingOccurrences(of: pattern, with: "", options: .regularExpression)
        }
        return output
    }

    // MARK: Heading parsing

    private static func parseHeading(text: String, rawHTML: String) -> ParsedHeading? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = trimmed.lowercased()
        let kind: HeadingKind
        if lower.hasPrefix("highlight") {
            kind = .highlight
        } else if lower.hasPrefix("note") {
            kind = .note
        } else if lower.hasPrefix("bookmark") {
            kind = .bookmark
        } else {
            return nil
        }

        let rawColorClass = firstMatch(
            pattern: #"(?:highlight|annotation)_([a-zA-Z]+)"#,
            in: rawHTML
        )?.lowercased()
        let rawColorText = firstMatch(
            pattern: #"highlight\s*\(\s*([^)]+?)\s*\)"#,
            in: trimmed,
            options: [.caseInsensitive]
        )?.lowercased()
        let rawColor = rawColorClass ?? rawColorText

        return ParsedHeading(
            kind: kind,
            colorKey: colorKey(forKindleColor: rawColor),
            page: integerValue(after: #"\bPage\s+([0-9]+)"#, in: trimmed),
            location: integerValue(after: #"\bLocation\s+([0-9]+)"#, in: trimmed)
        )
    }

    private static func colorKey(forKindleColor rawColor: String?) -> HighlightColorKey {
        guard let rawColor else { return .ochre }
        if rawColor.contains("yellow") || rawColor.contains("orange") {
            return .ochre
        }
        if rawColor.contains("green") || rawColor.contains("aqua") || rawColor.contains("teal") {
            return .sage
        }
        if rawColor.contains("blue") {
            return .cobalt
        }
        if rawColor.contains("pink") || rawColor.contains("red") || rawColor.contains("purple") {
            return .terracotta
        }
        return .ochre
    }

    private static func integerValue(after pattern: String, in text: String) -> Int? {
        guard let raw = firstMatch(pattern: pattern, in: text, options: [.caseInsensitive]) else {
            return nil
        }
        return Int(raw)
    }

    private static func firstMatch(
        pattern: String,
        in text: String,
        options: NSRegularExpression.Options = []
    ) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else {
            return nil
        }
        let ns = text as NSString
        let range = NSRange(location: 0, length: ns.length)
        guard let match = regex.firstMatch(in: text, options: [], range: range), match.numberOfRanges > 1 else {
            return nil
        }
        let valueRange = match.range(at: 1)
        guard valueRange.location != NSNotFound else { return nil }
        return ns.substring(with: valueRange)
    }

    // MARK: Text cleanup

    private static func cleanText(_ raw: String) -> String {
        var text = raw
        text = text.replacingOccurrences(of: #"(?i)<br\s*/?>"#, with: " ", options: .regularExpression)
        text = text.replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
        text = decodeHTMLEntities(text)
        text = text.replacingOccurrences(of: "\u{00A0}", with: " ")
        let words = text.split(whereSeparator: { $0.isWhitespace })
        return words.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func decodeHTMLEntities(_ text: String) -> String {
        var output = text
        let named: [(String, String)] = [
            ("&nbsp;", " "),
            ("&amp;", "&"),
            ("&lt;", "<"),
            ("&gt;", ">"),
            ("&quot;", "\""),
            ("&apos;", "'"),
            ("&#39;", "'"),
            ("&mdash;", "—"),
            ("&ndash;", "–"),
            ("&hellip;", "…"),
            ("&lsquo;", "‘"),
            ("&rsquo;", "’"),
            ("&ldquo;", "“"),
            ("&rdquo;", "”"),
            ("&middot;", "·"),
        ]
        for (entity, replacement) in named {
            output = output.replacingOccurrences(of: entity, with: replacement)
        }

        guard let regex = try? NSRegularExpression(
            pattern: #"&#(?:x([0-9A-Fa-f]+)|([0-9]+));"#,
            options: []
        ) else {
            return output
        }
        let ns = output as NSString
        let matches = regex.matches(in: output, options: [], range: NSRange(location: 0, length: ns.length))
        for match in matches.reversed() {
            let hexRange = match.range(at: 1)
            let decimalRange = match.range(at: 2)
            let value: UInt32?
            if hexRange.location != NSNotFound {
                value = UInt32(ns.substring(with: hexRange), radix: 16)
            } else if decimalRange.location != NSNotFound {
                value = UInt32(ns.substring(with: decimalRange), radix: 10)
            } else {
                value = nil
            }
            guard let value, let scalar = UnicodeScalar(value) else { continue }
            output = (output as NSString).replacingCharacters(in: match.range, with: String(scalar))
        }
        return output
    }
}

// MARK: - Library matching

public enum KindleBookMatch: Sendable {
    case match(Book)
    case ambiguous([Book])
    case none
}

public enum KindleBookMatcher {
    public static func bestMatch(title: String?, authors: String?, in books: [Book]) -> KindleBookMatch {
        guard let rawTitle = title?.trimmingCharacters(in: .whitespacesAndNewlines), !rawTitle.isEmpty else {
            return .none
        }
        let titleVariants = titleKeys(rawTitle)
        guard !titleVariants.isEmpty else { return .none }

        struct Candidate {
            let book: Book
            let titleScore: Int
            let authorScore: Int
        }

        var candidates: [Candidate] = []
        for book in books {
            let bookKeys = titleKeys(book.title)
            guard let titleScore = titleMatchScore(kindle: titleVariants, book: bookKeys, rawKindleTitle: rawTitle, rawBookTitle: book.title) else {
                continue
            }
            candidates.append(
                Candidate(
                    book: book,
                    titleScore: titleScore,
                    authorScore: authorMatchScore(kindle: authors, book: book.authors)
                )
            )
        }
        guard !candidates.isEmpty else { return .none }

        let highestTitleScore = candidates.map(\.titleScore).max() ?? 0
        let bestTitle = candidates.filter { $0.titleScore == highestTitleScore }
        if bestTitle.count == 1, let only = bestTitle.first {
            return .match(only.book)
        }

        let bestAuthorScore = bestTitle.map(\.authorScore).max() ?? 0
        if bestAuthorScore > 0 {
            let bestBoth = bestTitle.filter { $0.authorScore == bestAuthorScore }
            if bestBoth.count == 1, let only = bestBoth.first {
                return .match(only.book)
            }
            return .ambiguous(bestBoth.map(\.book))
        }

        return .ambiguous(bestTitle.map(\.book))
    }

    private static func titleMatchScore(
        kindle: Set<String>,
        book: Set<String>,
        rawKindleTitle: String,
        rawBookTitle: String
    ) -> Int? {
        let normalizedKindle = baseTitle(rawKindleTitle)
        let normalizedBook = baseTitle(rawBookTitle)
        if normalizedKindle == normalizedBook {
            return 3
        }
        if !kindle.isDisjoint(with: book) {
            return 2
        }
        return nil
    }

    private static func titleKeys(_ title: String) -> Set<String> {
        var variants: Set<String> = []
        func add(_ value: String) {
            let normalized = baseTitle(value)
            guard !normalized.isEmpty else { return }
            variants.insert(normalized)
            let words = normalized.split(separator: " ")
            if let first = words.first, ["the", "a", "an"].contains(String(first)), words.count > 1 {
                variants.insert(words.dropFirst().joined(separator: " "))
            }
        }

        add(title)
        if let colon = title.firstIndex(of: ":") {
            add(String(title[..<colon]))
        }
        for separator in [" - ", " – ", " — "] {
            if let range = title.range(of: separator) {
                add(String(title[..<range.lowerBound]))
            }
        }
        return variants
    }

    private static func baseTitle(_ value: String) -> String {
        let folded = value
            .folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .lowercased()
        let words = folded
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .map(String.init)
        return words.joined(separator: " ")
    }

    private static func authorMatchScore(kindle: String?, book: String) -> Int {
        guard let rawKindle = kindle?.trimmingCharacters(in: .whitespacesAndNewlines), !rawKindle.isEmpty else {
            return 0
        }
        let kindleTokens = authorTokens(rawKindle)
        let bookTokens = authorTokens(book)
        guard !kindleTokens.isEmpty, !bookTokens.isEmpty else { return 0 }
        let intersection = kindleTokens.intersection(bookTokens).count
        let union = kindleTokens.union(bookTokens).count
        guard union > 0 else { return 0 }
        let jaccard = Double(intersection) / Double(union)
        return jaccard >= 0.5 ? 1 : 0
    }

    private static func authorTokens(_ value: String) -> Set<String> {
        let folded = value
            .folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .lowercased()
        let tokens = folded
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .map(String.init)
            .filter { $0 != "and" && $0 != "with" && $0 != "by" }
        return Set(tokens)
    }
}
