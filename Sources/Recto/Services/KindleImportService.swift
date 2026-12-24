import Foundation
import ReadiumShared
import RectoCore
import RectoData

struct KindleImportOutcome: Sendable {
    let book: Book
    let importedHighlights: Int
    let importedNotes: Int
    let importedBookmarks: Int
    let skippedDuplicates: Int

    var totalImported: Int {
        importedHighlights + importedBookmarks
    }
}

enum KindleImportError: Error, LocalizedError {
    case unreadableFile(String)
    case notKindleNotebook
    case noEntries
    case bookNotFound(title: String, authors: String?)
    case ambiguousBooks(title: String, candidates: [String])
    case saveFailed(String)

    var errorDescription: String? {
        switch self {
        case let .unreadableFile(name):
            return "Couldn't read \(name). Make sure the file is downloaded and try again."
        case .notKindleNotebook:
            return "This file isn't a Kindle Notebook HTML export. In Kindle, use Export Notebook as HTML."
        case .noEntries:
            return "This Kindle notebook has no highlights or bookmarks to import."
        case let .bookNotFound(title, authors):
            if let authors, !authors.isEmpty {
                return "No book in your library matches “\(title)” by \(authors). Import the book first, then try again."
            }
            return "No book in your library matches “\(title)”. Import the book first, then try again."
        case let .ambiguousBooks(title, candidates):
            if candidates.isEmpty {
                return "More than one book in your library matches “\(title)”. Remove the duplicate and try again."
            }
            return "More than one book in your library matches “\(title)”. Use Edit Details to disambiguate the titles, then try again."
        case let .saveFailed(title):
            return "Could not save the imported highlights for “\(title)”."
        }
    }
}

/// Imports a Kindle "Notebook Export" HTML file into a matching local book.
///
/// Matching is by normalized title + author. Highlights and notes become
/// annotations on the book; Kindle Bookmarks become Recto bookmarks. Quotes
/// are located in the EPUB with Readium search when possible so they jump to
/// and render on the right page, with a chapter-locator fallback if the Kindle
/// and EPUB editions differ slightly.
@MainActor
final class KindleImportService {
    private let container: AppContainer

    init(container: AppContainer) {
        self.container = container
    }

    func importNotebook(
        from url: URL,
        onProgress: @escaping @MainActor (String) -> Void = { _ in }
    ) async throws -> KindleImportOutcome {
        let scoped = url.startAccessingSecurityScopedResource()
        defer {
            if scoped {
                url.stopAccessingSecurityScopedResource()
            }
        }

        onProgress("Reading Kindle notebook…")
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            throw KindleImportError.unreadableFile(url.lastPathComponent)
        }
        guard let html = decodeHTML(data) else {
            throw KindleImportError.unreadableFile(url.lastPathComponent)
        }

        let notebook = KindleNotebookParser.parse(html: html)
        let hasMetadata = !(notebook.title?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
            || !(notebook.authors?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
        guard notebook.isEmpty == false || hasMetadata else {
            throw KindleImportError.notKindleNotebook
        }
        guard !notebook.isEmpty else {
            throw KindleImportError.noEntries
        }

        let fallbackTitle = url.deletingPathExtension().lastPathComponent
        let matchTitle = nonEmpty(notebook.title) ?? fallbackTitle
        let books = try await container.bookRepo.allBooks().filter { !$0.isPlaceholderEntry }
        let book: Book
        switch KindleBookMatcher.bestMatch(title: matchTitle, authors: notebook.authors, in: books) {
        case let .match(matched):
            book = matched
        case let .ambiguous(candidates):
            throw KindleImportError.ambiguousBooks(title: matchTitle, candidates: candidates.map(\.title))
        case .none:
            throw KindleImportError.bookNotFound(title: matchTitle, authors: notebook.authors)
        }

        let existingAnnotations = try await container.annotationRepo.annotations(forBookID: book.id)
        let existingBookmarks = try await container.annotationRepo.bookmarks(forBookID: book.id)
        var existingAnnotationIDs = Set(existingAnnotations.map(\.id))
        var existingQuoteKeys = Set(existingAnnotations.map { Self.normalizedForDedupe($0.quoteExact) }.filter { !$0.isEmpty })
        var existingBookmarkIDs = Set(existingBookmarks.map(\.id))

        onProgress("Opening \(book.title)…")
        let anchorer = await makeAnchorer(for: book)

        let now = nowMs()
        var importedHighlights = 0
        var importedNotes = 0
        var importedBookmarks = 0
        var skipped = 0
        var annotationOffset: Int64 = 0

        for (index, highlight) in notebook.highlights.enumerated() {
            let quote = highlight.quote.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !quote.isEmpty else {
                skipped += 1
                continue
            }
            let quoteKey = Self.normalizedForDedupe(quote)
            let id = Self.stableID(
                [
                    "kindle-annotation",
                    book.id,
                    quoteKey,
                    highlight.chapterTitle ?? "",
                    String(highlight.location ?? highlight.page ?? 0),
                ]
            )
            if existingAnnotationIDs.contains(id) || existingQuoteKeys.contains(quoteKey) {
                skipped += 1
                continue
            }

            if notebook.highlights.count > 1 {
                onProgress("Importing highlight \(index + 1) of \(notebook.highlights.count)…")
            } else {
                onProgress("Importing highlight…")
            }

            let anchored = await anchorer?.anchor(highlight: highlight) ?? (locator: nil, progression: 0)
            let progression = min(max(anchored.progression, 0), 1)
            let chapterTitle = nonEmpty(highlight.chapterTitle) ?? nonEmpty(anchored.locator?.title)
            let createdAt = now + annotationOffset
            let annotation = Annotation(
                id: id,
                bookId: book.id,
                locatorJson: anchored.locator.map(LocatorCodec.encode) ?? "{}",
                totalProgression: progression,
                chapterTitle: chapterTitle,
                quoteExact: quote,
                quotePrefix: nil,
                quoteSuffix: nil,
                noteBody: nonEmpty(highlight.note),
                colorKey: highlight.colorKey,
                style: .highlight,
                deviceId: container.deviceID,
                createdAtMs: createdAt,
                updatedAtMs: createdAt
            )

            do {
                try await container.annotationRepo.save(annotation)
            } catch {
                throw KindleImportError.saveFailed(book.title)
            }
            existingAnnotationIDs.insert(id)
            existingQuoteKeys.insert(quoteKey)
            importedHighlights += 1
            if !(highlight.note?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true) {
                importedNotes += 1
            }
            annotationOffset += 1
        }

        for bookmarkEntry in notebook.bookmarks {
            let chapterTitle = nonEmpty(bookmarkEntry.chapterTitle)
            let id = Self.stableID(
                [
                    "kindle-bookmark",
                    book.id,
                    Self.normalizedForDedupe(chapterTitle ?? ""),
                    String(bookmarkEntry.page ?? 0),
                    String(bookmarkEntry.location ?? 0),
                ]
            )
            if existingBookmarkIDs.contains(id) {
                skipped += 1
                continue
            }

            let anchored = await anchorer?.anchor(bookmark: bookmarkEntry) ?? (locator: nil, progression: 0)
            let progression = min(max(anchored.progression, 0), 1)
            let createdAt = now + annotationOffset
            let bookmark = Bookmark(
                id: id,
                bookId: book.id,
                locatorJson: anchored.locator.map(LocatorCodec.encode) ?? "{}",
                totalProgression: progression,
                chapterTitle: chapterTitle ?? nonEmpty(anchored.locator?.title),
                excerpt: nonEmpty(bookmarkEntry.excerpt) ?? Self.kindleLocationDescription(
                    page: bookmarkEntry.page,
                    location: bookmarkEntry.location
                ),
                deviceId: container.deviceID,
                createdAtMs: createdAt
            )
            do {
                try await container.annotationRepo.saveBookmark(bookmark)
            } catch {
                throw KindleImportError.saveFailed(book.title)
            }
            existingBookmarkIDs.insert(id)
            importedBookmarks += 1
            annotationOffset += 1
        }

        return KindleImportOutcome(
            book: book,
            importedHighlights: importedHighlights,
            importedNotes: importedNotes,
            importedBookmarks: importedBookmarks,
            skippedDuplicates: skipped
        )
    }

    // MARK: Helpers

    private func makeAnchorer(for book: Book) async -> KindleAnchorer? {
        let fileURL = container.fileStore.bookURL(for: book)
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return nil }
        guard case let .success(publication) = await container.readium.openPublication(at: fileURL) else {
            return nil
        }
        return await KindleAnchorer(publication: publication)
    }

    private func decodeHTML(_ data: Data) -> String? {
        if let value = String(data: data, encoding: .utf8) {
            return value
        }
        if let value = String(data: data, encoding: .utf16) {
            return value
        }
        if let value = String(data: data, encoding: .isoLatin1) {
            return value
        }
        return nil
    }

    private func nonEmpty(_ value: String?) -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }

    private static func kindleLocationDescription(page: Int?, location: Int?) -> String {
        var parts = ["Kindle bookmark"]
        if let page {
            parts.append("Page \(page)")
        }
        if let location {
            parts.append("Location \(location)")
        }
        return parts.joined(separator: " · ")
    }

    static func normalizedForDedupe(_ text: String) -> String {
        let folded = text
            .folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .lowercased()
        return folded
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .map(String.init)
            .joined(separator: " ")
    }

    static func stableID(_ parts: [String]) -> String {
        let input = parts.joined(separator: "|")
        let hash = ContentHasher.sha256(data: Data(input.utf8))
        let chars = Array(hash.prefix(32))
        guard chars.count == 32 else { return UUID().uuidString }
        let segments = [
            String(chars[0..<8]),
            String(chars[8..<12]),
            String(chars[12..<16]),
            String(chars[16..<20]),
            String(chars[20..<32]),
        ]
        return segments.joined(separator: "-")
    }
}

// MARK: - Readium anchoring

@MainActor
private final class KindleAnchorer {
    private let publication: Publication
    private var tocLinks: [(title: String, link: Link)] = []
    private var firstLocator: Locator?
    private var positionsByHref: [String: Locator] = [:]

    init(publication: Publication) async {
        self.publication = publication

        switch await publication.tableOfContents() {
        case let .success(links):
            flatten(links)
        case .failure:
            break
        }

        switch await publication.positionsByReadingOrder() {
        case let .success(groups):
            for group in groups {
                guard let first = group.first else { continue }
                let key = first.href.string
                if positionsByHref[key] == nil {
                    positionsByHref[key] = first
                }
            }
            firstLocator = groups.first?.first
        case .failure:
            break
        }

        if firstLocator == nil, let link = publication.readingOrder.first {
            firstLocator = await publication.locate(link)
        }
    }

    private func flatten(_ links: [Link]) {
        for link in links {
            if let title = link.title?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty {
                tocLinks.append((title, link))
            }
            flatten(link.children)
        }
    }

    func anchor(highlight: KindleHighlight) async -> (locator: Locator?, progression: Double) {
        let trimmed = highlight.quote.trimmingCharacters(in: .whitespacesAndNewlines)
        let chapterTitle = highlight.chapterTitle

        if !trimmed.isEmpty {
            if let located = await searchLocator(query: trimmed, chapterTitle: chapterTitle) {
                var progression = located.locations.totalProgression
                if progression == nil {
                    progression = await chapterLocator(title: chapterTitle)?.locations.totalProgression
                }
                return (located, progression ?? 0)
            }
            let strippedQuery = trimmed.trimmingCharacters(in: .punctuationCharacters.union(.whitespacesAndNewlines))
            if strippedQuery.count >= 8, strippedQuery != trimmed,
               let located = await searchLocator(query: strippedQuery, chapterTitle: chapterTitle)
            {
                var progression = located.locations.totalProgression
                if progression == nil {
                    progression = await chapterLocator(title: chapterTitle)?.locations.totalProgression
                }
                return (located, progression ?? 0)
            }
        }

        if let locator = await chapterLocator(title: chapterTitle) {
            return (locator, locator.locations.totalProgression ?? 0)
        }
        return (nil, 0)
    }

    func anchor(bookmark: KindleBookmark) async -> (locator: Locator?, progression: Double) {
        if let locator = await chapterLocator(title: bookmark.chapterTitle) {
            return (locator, locator.locations.totalProgression ?? 0)
        }
        return (nil, 0)
    }

    private func searchLocator(query: String, chapterTitle: String?) async -> Locator? {
        let result = await publication.search(query: query)
        guard case let .success(iterator) = result else { return nil }

        var fallback: Locator?
        while !Task.isCancelled {
            let next = await iterator.next()
            switch next {
            case let .success(page?):
                for locator in page.locators {
                    if let chapterTitle, let resultTitle = locator.title, chapterTitlesMatch(resultTitle, chapterTitle) {
                        return locator
                    }
                    if fallback == nil {
                        fallback = locator
                    }
                }
            case .success(nil):
                return fallback
            case .failure:
                return fallback
            }
        }
        return fallback
    }

    private func chapterLocator(title: String?) async -> Locator? {
        guard let title = title?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty else {
            return firstLocator
        }
        let target = normalizeTitle(title)
        guard !target.isEmpty else { return firstLocator }

        var bestLink: Link?
        var bestScore = 0
        for entry in tocLinks {
            let candidate = normalizeTitle(entry.title)
            guard !candidate.isEmpty else { continue }
            var score = 0
            if candidate == target {
                score = 100
            } else if target.hasSuffix(candidate) || candidate.hasSuffix(target) {
                score = 80 + min(target.count, candidate.count)
            } else {
                let targetTokens = Set(target.split(separator: " "))
                let candidateTokens = Set(candidate.split(separator: " "))
                let overlap = targetTokens.intersection(candidateTokens).count
                let denominator = max(min(targetTokens.count, candidateTokens.count), 1)
                let ratio = Double(overlap) / Double(denominator)
                if ratio >= 0.6 {
                    score = Int(ratio * 60)
                }
            }
            if score > bestScore {
                bestScore = score
                bestLink = entry.link
            }
        }

        guard let bestLink, var locator = await publication.locate(bestLink) else {
            return firstLocator
        }
        if locator.locations.totalProgression == nil,
           let position = positionsByHref[locator.href.string],
           let total = position.locations.totalProgression
        {
            let progression = locator.locations.progression
            locator = locator.copy(locations: {
                $0.totalProgression = total
                if $0.progression == nil {
                    $0.progression = progression
                }
            })
        }
        return locator
    }

    private func chapterTitlesMatch(_ lhs: String, _ rhs: String) -> Bool {
        let a = normalizeTitle(lhs)
        let b = normalizeTitle(rhs)
        guard !a.isEmpty, !b.isEmpty else { return false }
        if a == b || a.hasSuffix(b) || b.hasSuffix(a) {
            return true
        }
        let left = Set(a.split(separator: " "))
        let right = Set(b.split(separator: " "))
        guard !left.isEmpty, !right.isEmpty else { return false }
        let overlap = left.intersection(right).count
        return Double(overlap) / Double(min(left.count, right.count)) >= 0.6
    }

    private func normalizeTitle(_ value: String) -> String {
        let folded = value
            .folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .lowercased()
        let words = folded
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .map { Self.numberWords[String($0)] ?? String($0) }
        return words.joined(separator: " ")
    }

    private static let numberWords: [String: String] = [
        "one": "1", "two": "2", "three": "3", "four": "4", "five": "5",
        "six": "6", "seven": "7", "eight": "8", "nine": "9", "ten": "10",
        "eleven": "11", "twelve": "12", "thirteen": "13", "fourteen": "14",
        "fifteen": "15", "sixteen": "16", "seventeen": "17", "eighteen": "18",
        "nineteen": "19", "twenty": "20",
    ]
}
