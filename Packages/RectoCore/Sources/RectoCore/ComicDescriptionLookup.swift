import Foundation

/// Free, keyless public metadata sources used to fill missing descriptions
/// for CBZ comics, manga, and manhwa. EPUB books continue to use Open Library
/// via `BookDescriptionLookup`.
public enum ComicDescriptionSource: String, CaseIterable, Hashable, Sendable {
    case aniList
    case marvelFandom
    case dcFandom
    case imageFandom
    case wikipedia

    public var label: String {
        switch self {
        case .aniList: return "AniList"
        case .marvelFandom: return "Marvel Database"
        case .dcFandom: return "DC Database"
        case .imageFandom: return "Image Comics Database"
        case .wikipedia: return "Wikipedia"
        }
    }

    /// Host name for MediaWiki Fandom sources.
    public var fandomHost: String? {
        switch self {
        case .marvelFandom: return "marvel.fandom.com"
        case .dcFandom: return "dc.fandom.com"
        case .imageFandom: return "imagecomics.fandom.com"
        case .aniList, .wikipedia: return nil
        }
    }
}

/// A manga/manhwa/manhua work returned by AniList's keyless GraphQL API.
public struct AniListMangaCandidate: Equatable, Sendable {
    public let titles: [String]
    public let description: String?
    public let countryOfOrigin: String?
    public let format: String?

    public init(
        titles: [String],
        description: String?,
        countryOfOrigin: String? = nil,
        format: String? = nil
    ) {
        self.titles = titles
        self.description = description
        self.countryOfOrigin = countryOfOrigin
        self.format = format
    }
}

/// Pure request builders, parsers, and conservative matchers for CBZ comic,
/// manga, and manhwa description lookups. Keeping these Foundation-only makes
/// every rule testable on the Linux build host.
public enum ComicDescriptionLookup {
    public static let defaultLimit = 5
    private static let minimumDescriptionLength = 25

    // MARK: - Source ordering

    /// Chooses the most relevant free, keyless sources from the comic's local
    /// metadata so Marvel/DC/Image issues and manga/manhwa hit their primary
    /// catalog first without extra requests.
    public static func orderedSources(
        publisher: String? = nil,
        language: String? = nil
    ) -> [ComicDescriptionSource] {
        let pub = (publisher ?? "").folding(
            options: [.caseInsensitive, .diacriticInsensitive],
            locale: Locale(identifier: "en_US_POSIX")
        )
        let lang = (language ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        if pub.contains("marvel") {
            return [.marvelFandom, .wikipedia, .aniList]
        }
        if matchesAny(pub, tokens: ["dc comics", "vertigo", "black label", "wildstorm", "milestone"])
            || pub == "dc" || pub.hasPrefix("dc ") || pub.hasSuffix(" dc") {
            return [.dcFandom, .wikipedia, .aniList]
        }
        if pub.contains("image comics") || pub == "image" || pub.hasPrefix("image ") {
            return [.imageFandom, .wikipedia, .aniList]
        }

        let easternLang = lang.hasPrefix("ja") || lang.hasPrefix("ko") || lang.hasPrefix("zh")
        let easternPublisher = matchesAny(pub, tokens: [
            "viz", "shueisha", "kodansha", "shogakukan", "yen press", "seven seas",
            "webtoon", "tapas", "lezhin", "j-novel", "square enix", "tokyopop",
            "hakusensha", "kadokawa", "akita shoten", "vertical",
        ])
        if easternLang || easternPublisher {
            return [.aniList, .wikipedia]
        }

        return [.aniList, .marvelFandom, .dcFandom, .imageFandom, .wikipedia]
    }

    // MARK: - Query shaping

    /// Builds a clean search title for comic wikis and AniList.
    public static func baseTitle(from title: String, seriesName: String?) -> String {
        let candidate: String
        if let series = seriesName?.trimmingCharacters(in: .whitespacesAndNewlines), !series.isEmpty {
            candidate = series
        } else {
            candidate = title
        }
        return strippingIssueMarkers(candidate)
    }

    /// Extracts an issue number from `seriesIndex` or from the end of `title`
    /// (such as `"What If...? Secret Wars #1"`, `"Saga 001 (2024) (Digital)"`).
    public static func issueNumber(title: String, seriesIndex: Double?) -> Int? {
        if let seriesIndex, seriesIndex > 0, seriesIndex.rounded() == seriesIndex {
            return Int(seriesIndex)
        }
        let cleaned = strippingTrailingTags(collapseWhitespace(title))
        let pattern = #"(?:#|\bissue\s+|\bno\.?\s*|\bch(?:apter)?\.?\s*)(\d{1,4})\b"#
        if let match = firstCapture(pattern: pattern, in: cleaned) {
            return Int(match)
        }
        let trailingPattern = #"(?:^|\s)(\d{1,4})$"#
        if let match = firstCapture(pattern: trailingPattern, in: cleaned) {
            return Int(match)
        }
        return nil
    }

    /// Query string tailored to Fandom MediaWiki issue search.
    public static func fandomQuery(title: String, seriesName: String?, seriesIndex: Double?) -> String? {
        let base = baseTitle(from: title, seriesName: seriesName)
        guard !base.isEmpty else { return nil }
        if let issue = issueNumber(title: title, seriesIndex: seriesIndex) {
            return "\(base) \(issue)"
        }
        return base
    }

    // MARK: - Fandom MediaWiki API

    public static func fandomSearchURL(
        source: ComicDescriptionSource,
        query: String,
        limit: Int = defaultLimit
    ) -> URL? {
        guard let host = source.fandomHost else { return nil }
        let cleaned = collapseWhitespace(query)
        guard !cleaned.isEmpty else { return nil }

        var components = URLComponents()
        components.scheme = "https"
        components.host = host
        components.path = "/api.php"
        components.queryItems = [
            URLQueryItem(name: "action", value: "query"),
            URLQueryItem(name: "list", value: "search"),
            URLQueryItem(name: "srsearch", value: cleaned),
            URLQueryItem(name: "srlimit", value: String(min(max(limit, 1), 10))),
            URLQueryItem(name: "format", value: "json"),
        ]
        return components.url
    }

    public static func fandomPageURL(source: ComicDescriptionSource, title: String) -> URL? {
        guard let host = source.fandomHost else { return nil }
        let cleaned = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return nil }

        var components = URLComponents()
        components.scheme = "https"
        components.host = host
        components.path = "/api.php"
        components.queryItems = [
            URLQueryItem(name: "action", value: "query"),
            URLQueryItem(name: "prop", value: "revisions"),
            URLQueryItem(name: "rvprop", value: "content"),
            URLQueryItem(name: "rvslots", value: "main"),
            URLQueryItem(name: "redirects", value: "1"),
            URLQueryItem(name: "titles", value: cleaned),
            URLQueryItem(name: "format", value: "json"),
        ]
        return components.url
    }

    public static func parseFandomSearchTitles(_ data: Data) -> [String] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let query = root["query"] as? [String: Any],
              let results = query["search"] as? [[String: Any]]
        else { return [] }
        return results.compactMap { row in
            guard let title = row["title"] as? String else { return nil }
            let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }
    }

    /// Picks the closest Fandom wiki page title, skipping movie/TV/collected
    /// variants unless the local comic title explicitly requests them, and
    /// matching issue numbers when present.
    public static func bestFandomTitle(
        title: String,
        seriesName: String?,
        seriesIndex: Double?,
        candidates: [String]
    ) -> String? {
        rankedFandomTitles(
            title: title,
            seriesName: seriesName,
            seriesIndex: seriesIndex,
            candidates: candidates
        ).first
    }

    /// Returns matching Fandom wiki page titles ranked best-first so callers
    /// can fall through to an issue page (e.g. `Vol 1 1`) when a volume stub
    /// (e.g. `Vol 1`) has no description fields.
    public static func rankedFandomTitles(
        title: String,
        seriesName: String?,
        seriesIndex: Double?,
        candidates: [String]
    ) -> [String] {
        let base = baseTitle(from: title, seriesName: seriesName)
        let targetTokens = tokens(base)
        guard !targetTokens.isEmpty else { return [] }

        let targetIssue = issueNumber(title: title, seriesIndex: seriesIndex)
        let rawLower = title.lowercased()
        let wantsCollected = matchesAny(rawLower, tokens: ["tpb", "omnibus", "collected", "hc", "hardcover", "trade"])

        var scored: [(title: String, score: Int)] = []
        for candidate in candidates {
            let lower = candidate.lowercased()
            if matchesAny(lower, tokens: ["(movie)", "(tv", "(film)", "(video game)", "(disambiguation)", " wiki"]) {
                continue
            }
            if !wantsCollected && matchesAny(lower, tokens: ["(collected)", " tpb ", "omnibus", "hardcover"]) {
                continue
            }

            let strippedCandidate = strippingFandomVolumeSuffix(candidate)
            let candidateTokens = tokens(strippedCandidate)
            guard !candidateTokens.isEmpty else { continue }

            let overlap = targetTokens.intersection(candidateTokens).count
            let coverage = Double(overlap) / Double(targetTokens.count)
            let precision = Double(overlap) / Double(candidateTokens.count)
            guard coverage >= 0.8 && precision >= 0.55 else { continue }

            var score = Int((coverage * 60 + precision * 30).rounded())
            if normalized(strippedCandidate) == normalized(base) {
                score += 40
            }
            if strippingFandomVolumeSuffix(candidate)
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased() == base.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
                score += 2
            }

            if let targetIssue {
                if let candidateIssue = fandomIssueNumber(in: candidate) {
                    if candidateIssue == targetIssue {
                        score += 50
                    } else {
                        // Wrong issue number of the same series.
                        continue
                    }
                } else {
                    // Prefer the exact issue page over the series landing page.
                    score -= 20
                }
            } else if let candidateIssue = fandomIssueNumber(in: candidate) {
                // Keep issue #1 competitive with volume landing pages because
                // one-shot volume pages on Fandom are often empty stubs.
                score += (candidateIssue == 1) ? 5 : -10
            }

            scored.append((candidate, score))
        }
        return scored
            .sorted { lhs, rhs in
                if lhs.score != rhs.score { return lhs.score > rhs.score }
                return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
            }
            .map(\.title)
    }

    /// Extracts the cleanest description from a Fandom MediaWiki revisions JSON
    /// payload. Prefers spoiler-free `Solicit` copy, then `Overview`, then
    /// `Summary`/`Description`, and falls back to `Synopsis1`.
    public static func parseFandomDescription(_ data: Data) -> String? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let query = root["query"] as? [String: Any],
              let pages = query["pages"] as? [String: Any]
        else { return nil }

        for value in pages.values {
            guard let page = value as? [String: Any],
                  let revisions = page["revisions"] as? [[String: Any]],
                  let firstRevision = revisions.first,
                  let slots = firstRevision["slots"] as? [String: Any],
                  let main = slots["main"] as? [String: Any],
                  let wikitext = main["*"] as? String
            else { continue }

            let preferredFields = ["Solicit", "Overview", "Summary", "Description", "Synopsis1", "Synopsis"]
            for field in preferredFields {
                guard let raw = extractWikitextField(named: field, from: wikitext),
                      let cleaned = cleanWikitext(raw),
                      cleaned.count >= minimumDescriptionLength
                else { continue }
                return cleaned
            }
        }
        return nil
    }

    // MARK: - AniList GraphQL API (manga / manhwa / manhua)

    public static let aniListEndpoint = URL(string: "https://graphql.anilist.co")!

    public static func aniListRequestBody(query: String, limit: Int = defaultLimit) -> Data? {
        let cleaned = collapseWhitespace(query)
        guard !cleaned.isEmpty else { return nil }
        let graphQL = """
        query ($search: String, $perPage: Int) {
          Page(perPage: $perPage) {
            media(type: MANGA, search: $search) {
              title { romaji english native }
              synonyms
              description(asHtml: false)
              countryOfOrigin
              format
            }
          }
        }
        """
        let payload: [String: Any] = [
            "query": graphQL,
            "variables": [
                "search": cleaned,
                "perPage": min(max(limit, 1), 10),
            ],
        ]
        return try? JSONSerialization.data(withJSONObject: payload)
    }

    public static func parseAniListResponse(_ data: Data) -> [AniListMangaCandidate] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let dataObj = root["data"] as? [String: Any],
              let page = dataObj["Page"] as? [String: Any],
              let media = page["media"] as? [[String: Any]]
        else { return [] }

        return media.map { item in
            var titles: [String] = []
            if let titleObj = item["title"] as? [String: Any] {
                for key in ["english", "romaji", "native"] {
                    if let t = titleObj[key] as? String, !t.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        titles.append(t)
                    }
                }
            }
            if let synonyms = item["synonyms"] as? [String] {
                titles.append(contentsOf: synonyms)
            }
            return AniListMangaCandidate(
                titles: titles,
                description: item["description"] as? String,
                countryOfOrigin: item["countryOfOrigin"] as? String,
                format: item["format"] as? String
            )
        }
    }

    public static func bestAniListCandidate(
        title: String,
        seriesName: String?,
        candidates: [AniListMangaCandidate]
    ) -> String? {
        let base = baseTitle(from: title, seriesName: seriesName)
        let queryNorm = normalized(base)
        let queryCanonical = droppingLeadingArticle(queryNorm)
        let queryTokens = tokens(base)
        guard !queryCanonical.isEmpty, !queryTokens.isEmpty else { return nil }

        var best: (description: String, score: Int)?
        for candidate in candidates {
            guard let cleaned = cleanWikitext(candidate.description),
                  cleaned.count >= minimumDescriptionLength
            else { continue }

            var bestTitleScore = 0
            for candidateTitle in candidate.titles {
                let candNorm = normalized(candidateTitle)
                let candCanonical = droppingLeadingArticle(candNorm)
                guard !candCanonical.isEmpty else { continue }
                if candNorm == queryNorm {
                    bestTitleScore = max(bestTitleScore, 100)
                } else if candCanonical == queryCanonical {
                    bestTitleScore = max(bestTitleScore, 95)
                } else {
                    let candTokens = tokens(candidateTitle)
                    guard !candTokens.isEmpty else { continue }
                    let overlap = queryTokens.intersection(candTokens).count
                    let coverage = Double(overlap) / Double(queryTokens.count)
                    let precision = Double(overlap) / Double(candTokens.count)
                    if coverage >= 0.85 && precision >= 0.85 {
                        bestTitleScore = max(bestTitleScore, 80)
                    }
                }
            }
            guard bestTitleScore > 0 else { continue }
            if best == nil || bestTitleScore > best!.score {
                best = (cleaned, bestTitleScore)
            }
        }
        return best?.description
    }

    // MARK: - Wikipedia API (graphic novels, classic runs, fallback)

    public static func wikipediaSearchURL(query: String, limit: Int = defaultLimit) -> URL? {
        let cleaned = collapseWhitespace(query)
        guard !cleaned.isEmpty else { return nil }
        var components = URLComponents()
        components.scheme = "https"
        components.host = "en.wikipedia.org"
        components.path = "/w/api.php"
        components.queryItems = [
            URLQueryItem(name: "action", value: "query"),
            URLQueryItem(name: "list", value: "search"),
            URLQueryItem(name: "srsearch", value: "\(cleaned) comic"),
            URLQueryItem(name: "srlimit", value: String(min(max(limit, 1), 10))),
            URLQueryItem(name: "format", value: "json"),
        ]
        return components.url
    }

    public static func wikipediaSummaryURL(title: String) -> URL? {
        let cleaned = title
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: " ", with: "_")
        guard !cleaned.isEmpty else { return nil }
        var components = URLComponents()
        components.scheme = "https"
        components.host = "en.wikipedia.org"
        components.path = "/api/rest_v1/page/summary/\(cleaned)"
        return components.url
    }

    public static func bestWikipediaTitle(
        title: String,
        seriesName: String?,
        candidates: [String]
    ) -> String? {
        let base = baseTitle(from: title, seriesName: seriesName)
        let targetTokens = tokens(base)
        guard !targetTokens.isEmpty else { return nil }

        var best: (title: String, score: Int)?
        for candidate in candidates {
            let lower = candidate.lowercased()
            if matchesAny(lower, tokens: ["(film)", "(movie)", "(tv", "(video game)", "(album)", "(song)", "(disambiguation)"]) {
                continue
            }
            let stripped = candidate.replacingOccurrences(
                of: #"\s*\([^)]*\)\s*$"#,
                with: "",
                options: .regularExpression
            )
            let candTokens = tokens(stripped)
            guard !candTokens.isEmpty else { continue }
            let overlap = targetTokens.intersection(candTokens).count
            let coverage = Double(overlap) / Double(targetTokens.count)
            let precision = Double(overlap) / Double(candTokens.count)
            guard coverage >= 0.8 && precision >= 0.7 else { continue }

            var score = Int((coverage * 60 + precision * 30).rounded())
            if matchesAny(lower, tokens: ["comic", "graphic novel", "manga", "manhwa", "vertigo", "marvel", "dc"]) {
                score += 20
            }
            if best == nil || score > best!.score {
                best = (candidate, score)
            }
        }
        return best?.title
    }

    /// Extracts a comic/manga/manhwa summary from Wikipedia's REST summary JSON.
    /// Non-comic articles are rejected so an unrelated subject never replaces
    /// the missing-description state.
    public static func parseWikipediaSummary(_ data: Data) -> String? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        if let type = root["type"] as? String, type != "standard" {
            return nil
        }
        guard let rawExtract = root["extract"] as? String,
              let cleaned = BookDescriptionLookup.cleanDescription(rawExtract),
              cleaned.count >= minimumDescriptionLength
        else { return nil }

        let lower = cleaned.lowercased()
        let comicSignals = [
            "comic", "graphic novel", "manga", "manhwa", "manhua", "webtoon",
            "superhero", "limited series", "miniseries", "maxiseries",
            "marvel", "dc comics", "image comics", "dark horse", "vertigo",
            "shonen", "seinen", "shojo", "josei", "serialized", "issue",
        ]
        guard matchesAny(lower, tokens: comicSignals) else { return nil }
        return cleaned
    }

    // MARK: - Wikitext parsing & cleanup

    static func extractWikitextField(named name: String, from wikitext: String) -> String? {
        let pattern = #"(?m)^\|\s*"# + NSRegularExpression.escapedPattern(for: name) + #"\s*=\s*"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return nil
        }
        let ns = wikitext as NSString
        guard let match = regex.firstMatch(in: wikitext, range: NSRange(location: 0, length: ns.length)) else {
            return nil
        }
        let start = match.range.location + match.range.length
        let rest = ns.substring(from: start)

        var lines: [String] = []
        var braceDepth = 0
        for line in rest.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if !lines.isEmpty && braceDepth == 0 && (trimmed.hasPrefix("|") || trimmed.hasPrefix("}}") || trimmed.hasPrefix("==")) {
                break
            }
            lines.append(line)
            braceDepth += countOccurrences(of: "{{", in: line) - countOccurrences(of: "}}", in: line)
            if braceDepth < 0 {
                // Closing brace for the enclosing infobox/template.
                if let closeRange = line.range(of: "}}") {
                    lines[lines.count - 1] = String(line[..<closeRange.lowerBound])
                }
                break
            }
        }

        let joined = lines.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        return joined.isEmpty ? nil : joined
    }

    /// Strips MediaWiki links, formatting marks, references, templates, and
    /// HTML markup so comic descriptions read like clean publisher blurbs.
    public static func cleanWikitext(_ raw: String?) -> String? {
        guard var text = raw, !text.isEmpty else { return nil }

        // Remove <ref>...</ref> and self-closing <ref .../> blocks.
        text = text.replacingOccurrences(
            of: #"(?is)<ref\b[^>]*>.*?</ref>"#,
            with: "",
            options: .regularExpression
        )
        text = text.replacingOccurrences(
            of: #"(?i)<ref\b[^/>]*/>"#,
            with: "",
            options: .regularExpression
        )

        // Remove HTML comments.
        text = text.replacingOccurrences(
            of: #"(?s)<!--.*?-->"#,
            with: "",
            options: .regularExpression
        )

        // Unwrap [[Target|Display]] -> Display, [[Target]] -> Target.
        text = text.replacingOccurrences(
            of: #"\[\[[^|\]]*\|([^\]]+)\]\]"#,
            with: "$1",
            options: .regularExpression
        )
        text = text.replacingOccurrences(
            of: #"\[\[([^\]]+)\]\]"#,
            with: "$1",
            options: .regularExpression
        )

        // Remove simple MediaWiki templates {{...}} (iteratively for nesting).
        for _ in 0..<4 {
            let replaced = text.replacingOccurrences(
                of: #"\{\{[^{}]*\}\}"#,
                with: "",
                options: .regularExpression
            )
            if replaced == text { break }
            text = replaced
        }

        // Remove MediaWiki bold/italic quotes.
        text = text.replacingOccurrences(of: "'''", with: "")
        text = text.replacingOccurrences(of: "''", with: "")

        // Remove trailing source notes AniList sometimes appends (e.g. "(Source: ...)").
        text = text.replacingOccurrences(
            of: #"\s*\(Source:[^)]*\)\s*$"#,
            with: "",
            options: [.regularExpression, .caseInsensitive]
        )

        // Final HTML tag & entity cleanup shared with Open Library.
        return BookDescriptionLookup.cleanDescription(text)
    }

    // MARK: - Helpers

    private static func strippingTrailingTags(_ value: String) -> String {
        var result = collapseWhitespace(value)
        // Strip all trailing parenthetical/bracketed release tags such as
        // "(2026) (Digital) (Zone-Empire)" or "(of 005) [c2c]".
        for _ in 0..<8 {
            let updated = result.replacingOccurrences(
                of: #"\s*(?:\([^)]*\)|\[[^\]]*\])\s*$"#,
                with: "",
                options: .regularExpression
            )
            if updated == result { break }
            result = collapseWhitespace(updated)
        }
        return result
    }

    private static func strippingIssueMarkers(_ value: String) -> String {
        var result = strippingTrailingTags(value)
        // Strip trailing issue numbers such as "#1", "Vol. 1 #2", "Issue 3", "001".
        result = result.replacingOccurrences(
            of: #"\s*(?:vol(?:ume)?\.?\s*\d+\s*)?(?:#|\bissue\s+|\bno\.?\s*|\bch(?:apter)?\.?\s*)\d+(?:\s*[-–].*)?$"#,
            with: "",
            options: [.regularExpression, .caseInsensitive]
        )
        result = result.replacingOccurrences(
            of: #"\s+\d{1,4}$"#,
            with: "",
            options: .regularExpression
        )
        // Run one more pass for tags that sat before the issue number, e.g.
        // "What If...? Secret Wars (2026) #001".
        result = strippingTrailingTags(result)
        return collapseWhitespace(result)
    }

    private static func strippingFandomVolumeSuffix(_ title: String) -> String {
        title.replacingOccurrences(
            of: #"\s+\bvol\.?\s*\d+(?:\s+\d+(?:\.\d+)?)?\s*$"#,
            with: "",
            options: [.regularExpression, .caseInsensitive]
        )
    }

    private static func fandomIssueNumber(in title: String) -> Int? {
        if let match = firstCapture(pattern: #"\bvol\.?\s*\d+\s+(\d{1,4})\b"#, in: title) {
            return Int(match)
        }
        return nil
    }

    private static func firstCapture(pattern: String, in text: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return nil
        }
        let ns = text as NSString
        guard let match = regex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)),
              match.numberOfRanges > 1
        else { return nil }
        return ns.substring(with: match.range(at: 1))
    }

    private static func countOccurrences(of needle: String, in haystack: String) -> Int {
        haystack.components(separatedBy: needle).count - 1
    }

    private static func matchesAny(_ text: String, tokens: [String]) -> Bool {
        tokens.contains { text.contains($0) }
    }

    private static func droppingLeadingArticle(_ normalizedTitle: String) -> String {
        for article in ["the ", "a ", "an "] where normalizedTitle.hasPrefix(article) {
            return String(normalizedTitle.dropFirst(article.count))
        }
        return normalizedTitle
    }

    private static func tokens(_ value: String) -> Set<String> {
        Set(normalized(value).split(separator: " ").map(String.init))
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

    private static func collapseWhitespace(_ value: String) -> String {
        value
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
