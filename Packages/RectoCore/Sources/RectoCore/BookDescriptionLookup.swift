import Foundation

/// A work returned by an Open Library title search.
public struct BookDescriptionCandidate: Equatable, Sendable {
    public let key: String
    public let title: String
    public let authors: [String]
    public let firstPublishYear: Int?
    public let coverID: Int?

    public init(
        key: String,
        title: String,
        authors: [String] = [],
        firstPublishYear: Int? = nil,
        coverID: Int? = nil
    ) {
        self.key = key
        self.title = title
        self.authors = authors
        self.firstPublishYear = firstPublishYear
        self.coverID = coverID
    }
}

/// Small local memory of books for which Open Library had no description, so
/// automatic lookups do not repeat on every launch or focus change. A manual
/// "Try again" bypasses this memory; a successful lookup clears it.
public struct BookDescriptionLookupMemory: @unchecked Sendable {
    private let defaults: UserDefaults
    private let storageKey: String

    public init(
        defaults: UserDefaults = .standard,
        storageKey: String = "recto.descriptionLookup.notFound.v1"
    ) {
        self.defaults = defaults
        self.storageKey = storageKey
    }

    public func wasNotFound(for contentHash: String) -> Bool {
        let hashes = defaults.stringArray(forKey: storageKey) ?? []
        return hashes.contains(contentHash)
    }

    public func markNotFound(for contentHash: String) {
        var hashes = defaults.stringArray(forKey: storageKey) ?? []
        guard !hashes.contains(contentHash) else { return }
        hashes.append(contentHash)
        defaults.set(hashes, forKey: storageKey)
    }

    public func clearNotFound(for contentHash: String) {
        var hashes = defaults.stringArray(forKey: storageKey) ?? []
        guard hashes.contains(contentHash) else { return }
        hashes.removeAll { $0 == contentHash }
        defaults.set(hashes, forKey: storageKey)
    }
}

/// Pure request, parsing and matching helpers for the optional Open Library
/// description lookup. Networking and persistence live in the app target;
/// keeping these functions Foundation-only makes the matching rules testable
/// on the Linux build host.
public enum BookDescriptionLookup {
    public static let defaultLimit = 8

    /// Builds an Open Library title search URL. Only the title is sent; author
    /// metadata is matched locally against the returned candidates.
    public static func searchURL(title: String, limit: Int = defaultLimit) -> URL? {
        let cleaned = title
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return nil }
        let lookupTitle = BookTitleMatching.rawForms(cleaned).last ?? cleaned

        var components = URLComponents()
        components.scheme = "https"
        components.host = "openlibrary.org"
        components.path = "/search.json"
        components.queryItems = [
            URLQueryItem(name: "title", value: lookupTitle),
            URLQueryItem(name: "limit", value: String(min(max(limit, 1), 20))),
            URLQueryItem(name: "fields", value: "key,title,author_name,first_publish_year,cover_i"),
        ]
        return components.url
    }

    /// Open Library's keyless Covers API by cover id. `default=false` returns
    /// 404 instead of a blank placeholder image when no cover exists.
    public static func coverURL(forID coverID: Int) -> URL? {
        guard coverID > 0 else { return nil }
        return coverURL(path: "/b/id/\(coverID)-L.jpg")
    }

    /// Open Library Covers API by ISBN-10 / ISBN-13 (free, keyless).
    public static func coverURL(forISBN raw: String) -> URL? {
        let isbn = raw.uppercased().filter { $0.isNumber || $0 == "X" }
        guard isbn.count == 10 || isbn.count == 13 else { return nil }
        return coverURL(path: "/b/isbn/\(isbn)-L.jpg")
    }

    private static func coverURL(path: String) -> URL? {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "covers.openlibrary.org"
        components.path = path
        components.queryItems = [URLQueryItem(name: "default", value: "false")]
        return components.url
    }

    /// Validates an Open Library work key (`/works/OL...W`) before building a
    /// work URL so malformed search data cannot direct the request elsewhere.
    public static func workURL(forKey key: String) -> URL? {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("/works/") else { return nil }
        var slug = String(trimmed.dropFirst("/works/".count))
        if slug.hasSuffix(".json") {
            slug = String(slug.dropLast(".json".count))
        }
        guard !slug.isEmpty else { return nil }
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "_-"))
        guard slug.unicodeScalars.allSatisfy({ allowed.contains($0) }) else { return nil }

        var components = URLComponents()
        components.scheme = "https"
        components.host = "openlibrary.org"
        components.path = "/works/\(slug).json"
        return components.url
    }

    /// Decodes an Open Library `search.json` response. Malformed rows are
    /// skipped so one incomplete work never hides the rest.
    public static func parseSearchResponse(_ data: Data) -> [BookDescriptionCandidate] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let docs = root["docs"] as? [[String: Any]]
        else { return [] }

        return docs.compactMap { doc in
            guard let key = doc["key"] as? String,
                  let title = doc["title"] as? String,
                  !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            else { return nil }
            let authors = (doc["author_name"] as? [String]) ?? []
            let year = (doc["first_publish_year"] as? NSNumber)?.intValue
            let coverID = (doc["cover_i"] as? NSNumber)?.intValue
            return BookDescriptionCandidate(
                key: key,
                title: title,
                authors: authors,
                firstPublishYear: year,
                coverID: coverID
            )
        }
    }

    /// Picks the most plausible work conservatively: a close title match is
    /// required, and when the EPUB carries a usable author name at least the
    /// core author tokens must overlap. This avoids attaching a same-title
    /// book by a different writer.
    public static func bestCandidate(
        title: String,
        authors: String,
        candidates: [BookDescriptionCandidate]
    ) -> BookDescriptionCandidate? {
        let queryAuthorTokens = authorTokens(from: authors)
        let hasKnownAuthor = !queryAuthorTokens.isEmpty
        let requiredAuthorMatches = min(2, queryAuthorTokens.count)

        var best: (candidate: BookDescriptionCandidate, score: Int)?
        for candidate in candidates {
            let titleMatch = titleScore(query: title, candidate: candidate.title)
            guard titleMatch > 0 else { continue }

            var score = titleMatch
            if hasKnownAuthor {
                let candidateTokens = candidate.authors.reduce(into: Set<String>()) { tokens, author in
                    tokens.formUnion(authorTokens(from: author))
                }
                let overlap = queryAuthorTokens.intersection(candidateTokens).count
                guard overlap >= requiredAuthorMatches else { continue }
                score += 40 + min(overlap, 4) * 2
            }

            if best == nil || score > best!.score {
                best = (candidate, score)
            }
        }
        return best?.candidate
    }

    /// Extracts `description` from an Open Library work JSON response. Open
    /// Library returns either a plain string or a `{ "type", "value" }` object.
    public static func parseWorkDescription(_ data: Data) -> String? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        let raw: String?
        if let string = root["description"] as? String {
            raw = string
        } else if let object = root["description"] as? [String: Any] {
            raw = object["value"] as? String
        } else {
            raw = nil
        }
        return cleanDescription(raw)
    }

    /// Removes markup and common HTML entities and collapses whitespace so
    /// an Open Library description can be stored and shown like EPUB metadata.
    public static func cleanDescription(_ raw: String?) -> String? {
        guard var text = raw, !text.isEmpty else { return nil }
        text = text.replacingOccurrences(of: "(?i)<br\\s*/?>", with: " ", options: .regularExpression)
        text = text.replacingOccurrences(
            of: "(?i)</?(?:p|div|li|ul|ol|h[1-6]|blockquote|section|article|tr)(?:\\s[^>]*)?>",
            with: " ",
            options: .regularExpression
        )
        text = text.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        text = decodeHTMLEntities(in: text)
        text = text.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
        text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }

    // MARK: - Matching

    private static func titleScore(query: String, candidate: String) -> Int {
        let queryForms = BookTitleMatching.rawForms(query)
        let candidateForms = BookTitleMatching.rawForms(candidate)
        guard let queryFull = queryForms.first, let candidateFull = candidateForms.first else { return 0 }

        var best = normalizedTitleScore(query: queryFull, candidate: candidateFull)
        for (queryIndex, queryForm) in queryForms.enumerated() {
            for (candidateIndex, candidateForm) in candidateForms.enumerated()
            where queryIndex > 0 || candidateIndex > 0 {
                let raw = normalizedTitleScore(query: queryForm, candidate: candidateForm)
                let adjusted: Int
                switch raw {
                case 100: adjusted = 90
                case 95: adjusted = 85
                default: adjusted = raw
                }
                best = max(best, adjusted)
            }
        }
        return best
    }

    private static func normalizedTitleScore(query: String, candidate: String) -> Int {
        let queryNormalized = normalized(query)
        let candidateNormalized = normalized(candidate)
        guard !queryNormalized.isEmpty, !candidateNormalized.isEmpty else { return 0 }

        if queryNormalized == candidateNormalized { return 100 }
        let queryCanonical = droppingLeadingArticle(queryNormalized)
        let candidateCanonical = droppingLeadingArticle(candidateNormalized)
        if !queryCanonical.isEmpty, queryCanonical == candidateCanonical { return 95 }
        if candidateCanonical.hasPrefix(queryCanonical + " ") {
            return 80
        }
        let queryTokens = Set(queryCanonical.split(separator: " ").map(String.init))
        let candidateTokens = Set(candidateCanonical.split(separator: " ").map(String.init))
        if queryCanonical.hasPrefix(candidateCanonical + " "),
           candidateTokens.count >= 2 {
            return 80
        }
        guard !queryTokens.isEmpty, !candidateTokens.isEmpty else { return 0 }
        let overlap = queryTokens.intersection(candidateTokens).count
        let queryCoverage = Double(overlap) / Double(queryTokens.count)
        let candidatePrecision = Double(overlap) / Double(candidateTokens.count)
        if queryCoverage >= 0.85 && candidatePrecision >= 0.85 {
            return 60
        }
        return 0
    }

    /// Drops a leading English article only for title comparison, so
    /// "The Setting Sun" and "Setting Sun" still match while unrelated
    /// partial titles stay rejected.
    private static func droppingLeadingArticle(_ normalizedTitle: String) -> String {
        for article in ["the ", "a ", "an "] where normalizedTitle.hasPrefix(article) {
            return String(normalizedTitle.dropFirst(article.count))
        }
        return normalizedTitle
    }

    private static func authorTokens(from rawAuthors: String) -> Set<String> {
        let normalizedAuthors = normalized(rawAuthors)
        guard !normalizedAuthors.isEmpty, normalizedAuthors != "unknown" else { return [] }
        return Set(normalizedAuthors.split(separator: " ").map(String.init))
    }

    private static func normalized(_ value: String) -> String {
        let folded = value.folding(
            options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
            locale: Locale(identifier: "en_US_POSIX")
        )
        return folded
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    // MARK: - HTML cleaning

    private static func decodeHTMLEntities(in text: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: "&(#x[0-9A-Fa-f]+|#[0-9]+|[A-Za-z][A-Za-z0-9]+);") else {
            return text
        }
        let source = text as NSString
        let matches = regex.matches(in: text, range: NSRange(location: 0, length: source.length))
        guard !matches.isEmpty else { return text }

        var output = ""
        var cursor = 0
        for match in matches {
            let prefixRange = NSRange(location: cursor, length: match.range.location - cursor)
            output += source.substring(with: prefixRange)
            let token = source.substring(with: match.range(at: 1))
            output += decodedEntity(token) ?? source.substring(with: match.range)
            cursor = match.range.location + match.range.length
        }
        output += source.substring(from: cursor)
        return output
    }

    private static func decodedEntity(_ token: String) -> String? {
        if token.hasPrefix("#x") || token.hasPrefix("#X") {
            guard let value = Int(token.dropFirst(2), radix: 16),
                  let scalar = UnicodeScalar(value)
            else { return nil }
            return String(scalar)
        }
        if token.hasPrefix("#") {
            guard let value = Int(token.dropFirst()),
                  let scalar = UnicodeScalar(value)
            else { return nil }
            return String(scalar)
        }
        let named: [String: String] = [
            "nbsp": " ", "amp": "&", "quot": "\"", "apos": "'",
            "lt": "<", "gt": ">", "mdash": "—", "ndash": "–",
            "hellip": "…", "rsquo": "’", "lsquo": "‘",
            "ldquo": "“", "rdquo": "”",
        ]
        return named[token.lowercased()]
    }
}
