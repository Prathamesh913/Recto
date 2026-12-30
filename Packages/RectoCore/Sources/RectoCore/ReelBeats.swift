import Foundation

/// Ordered content block extracted from an EPUB chapter XHTML document.
public enum ReelContentBlock: Equatable, Sendable {
    case text(String)
    case sceneBreak
    case image(src: String, alt: String?)
    case svg(markup: String, alt: String?)
}

/// A single readable page or media card inside Reel Reading Mode.
public struct ReelBeat: Equatable, Identifiable, Sendable {
    public enum Kind: Equatable, Sendable {
        case text
        case image(src: String, alt: String?)
        case svg(markup: String, alt: String?)
    }

    public let id: String
    public let index: Int
    public let text: String
    public let isShort: Bool
    public let chapterProgression: Double
    public let washVariant: Int
    public let kind: Kind
    /// Optional wide heading banner image (e.g. a chapter header graphic)
    /// embedded right above the text on this card instead of on its own page.
    public let leadingBannerSrc: String?
    public let leadingBannerAlt: String?
    public let leadingBannerAspectRatio: Double?

    public var isMedia: Bool {
        if case .text = kind { return false }
        return true
    }

    public init(
        id: String,
        index: Int,
        text: String,
        isShort: Bool,
        chapterProgression: Double,
        washVariant: Int,
        kind: Kind = .text,
        leadingBannerSrc: String? = nil,
        leadingBannerAlt: String? = nil,
        leadingBannerAspectRatio: Double? = nil
    ) {
        self.id = id
        self.index = index
        self.text = text
        self.isShort = isShort
        self.chapterProgression = chapterProgression
        self.washVariant = washVariant
        self.kind = kind
        self.leadingBannerSrc = leadingBannerSrc
        self.leadingBannerAlt = leadingBannerAlt
        self.leadingBannerAspectRatio = leadingBannerAspectRatio
    }
}

/// Pure, Foundation-only extractor that turns EPUB chapter HTML into
/// ordered content blocks or deterministic reading cards for Reel Reading Mode.
public enum ReelBeatExtractor {
    private static let blockSentinel = "\u{0001}"
    private static let sceneBreakSentinel = "\u{0002}"
    private static let tokenPrefix = "\u{0003}MEDIA"
    private static let tokenSuffix = "\u{0004}"

    /// Counts readable words inside an EPUB chapter XHTML document using the
    /// same markup stripping and entity decoding as beat extraction.
    public static func wordCount(inHTML html: String) -> Int {
        let blocks = extractBlocks(fromHTML: html)
        return blocks.reduce(0) { total, block in
            guard case let .text(text) = block else { return total }
            return total + text.split(whereSeparator: { $0.isWhitespace }).count
        }
    }

    /// Extracts ordered text, scene-break, image, and standalone SVG blocks
    /// from an EPUB chapter XHTML document.
    public static func extractBlocks(fromHTML html: String) -> [ReelContentBlock] {
        guard !html.isEmpty else { return [] }

        var text = html
        var mediaTable: [ReelContentBlock] = []

        func registerMedia(_ block: ReelContentBlock) -> String {
            let id = mediaTable.count
            mediaTable.append(block)
            return "\(blockSentinel)\(tokenPrefix)\(id)\(tokenSuffix)\(blockSentinel)"
        }

        // Strip comments, <head> metadata, scripts, and styles before touching
        // markup so <head><title> never leaks onto reading cards (while
        // preserving <title> inside <svg> illustrations).
        text = regexReplace("<!--.*?-->", in: text, with: blockSentinel, options: [.dotMatchesLineSeparators])
        for tag in ["head", "script", "style"] {
            text = regexReplace(
                "<\(tag)\\b[^>]*>.*?</\(tag)\\s*>",
                in: text,
                with: blockSentinel,
                options: [.caseInsensitive, .dotMatchesLineSeparators]
            )
        }

        // Inspect <svg>...</svg> BEFORE stripping: modern EPUBs frequently wrap
        // full-page illustrations/diagrams inside <svg><image xlink:href="..."/></svg>.
        text = replaceMatches(
            pattern: "<svg\\b[^>]*>.*?</svg\\s*>",
            in: text,
            options: [.caseInsensitive, .dotMatchesLineSeparators]
        ) { svgMarkup in
            if let imageSrc = extractSVGImageHref(from: svgMarkup) {
                let alt = extractSVGAlt(from: svgMarkup)
                return registerMedia(.image(src: imageSrc, alt: alt))
            }
            if isSubstantialInlineSVG(svgMarkup) {
                let alt = extractSVGAlt(from: svgMarkup)
                return registerMedia(.svg(markup: svgMarkup, alt: alt))
            }
            return blockSentinel
        }

        // Extract standard <img ... src="..." alt="..." /> tags in document order.
        text = replaceMatches(
            pattern: "<img\\b[^>]*>",
            in: text,
            options: [.caseInsensitive, .dotMatchesLineSeparators]
        ) { imgTag in
            guard let rawSrc = extractAttribute("src", from: imgTag) else {
                return ""
            }
            let src = decodeEntities(in: rawSrc).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !src.isEmpty else { return "" }
            let rawAlt = extractAttribute("alt", from: imgTag)
            let alt = cleanedAltText(rawAlt)
            return registerMedia(.image(src: src, alt: alt))
        }

        // Convert horizontal rules into explicit scene-break boundaries.
        text = regexReplace(
            "<hr\\b[^>]*>",
            in: text,
            with: blockSentinel + sceneBreakSentinel + blockSentinel,
            options: [.caseInsensitive]
        )

        // Convert block boundaries into paragraph separators.
        let blockPatterns = [
            "</p\\s*>",
            "</div\\s*>",
            "</h[1-6]\\s*>",
            "</li\\s*>",
            "</blockquote\\s*>",
            "</figure\\s*>",
            "</figcaption\\s*>",
            "<br\\s*/?\\s*>",
        ]
        for pattern in blockPatterns {
            text = regexReplace(pattern, in: text, with: blockSentinel, options: [.caseInsensitive])
        }

        // Remove remaining tags and decode entities.
        text = regexReplace("<[^>]+>", in: text, with: "", options: [.dotMatchesLineSeparators])
        text = decodeEntities(in: text)

        // Collapse whitespace while preserving control sentinels.
        text = regexReplace("[ \t\r\n\u{00A0}]+", in: text, with: " ", options: [])

        var blocks: [ReelContentBlock] = []
        for raw in text.components(separatedBy: blockSentinel) {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            if trimmed == sceneBreakSentinel {
                if blocks.last != .sceneBreak && !blocks.isEmpty {
                    blocks.append(.sceneBreak)
                }
                continue
            }
            if trimmed.hasPrefix(tokenPrefix) && trimmed.hasSuffix(tokenSuffix) {
                let start = trimmed.index(trimmed.startIndex, offsetBy: tokenPrefix.count)
                let end = trimmed.index(trimmed.endIndex, offsetBy: -tokenSuffix.count)
                if let index = Int(trimmed[start..<end]), mediaTable.indices.contains(index) {
                    blocks.append(mediaTable[index])
                }
                continue
            }
            if isVisualSceneBreak(trimmed) {
                if blocks.last != .sceneBreak && !blocks.isEmpty {
                    blocks.append(.sceneBreak)
                }
                continue
            }
            guard trimmed.count >= 4 else { continue }
            blocks.append(.text(trimmed))
        }

        // Trim trailing scene break if nothing follows it.
        while blocks.last == .sceneBreak {
            blocks.removeLast()
        }
        return blocks
    }

    public static func extract(
        fromHTML html: String,
        chapterTitle: String = "",
        chapterIndex: Int = 0,
        maxBeatCharacters: Int = 620,
        packParagraphs: Bool = true
    ) -> [ReelBeat] {
        _ = chapterTitle

        let limit = max(maxBeatCharacters, 1)
        let blocks = extractBlocks(fromHTML: html)

        enum RawItem {
            case text(String)
            case media(ReelContentBlock)
        }

        var items: [RawItem] = []
        var pendingText = ""

        func flushText() {
            let trimmed = pendingText.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                items.append(.text(trimmed))
            }
            pendingText = ""
        }

        for block in blocks {
            switch block {
            case .sceneBreak:
                flushText()
            case let .image(src, alt):
                flushText()
                items.append(.media(.image(src: src, alt: alt)))
            case let .svg(markup, alt):
                flushText()
                items.append(.media(.svg(markup: markup, alt: alt)))
            case let .text(fragment):
                let pieces: [String]
                if fragment.count <= limit {
                    pieces = [fragment]
                } else {
                    pieces = chunkSentences(splitSentences(fragment), maxBeatCharacters: limit)
                }

                if packParagraphs {
                    for piece in pieces {
                        if pendingText.isEmpty {
                            pendingText = piece
                        } else if pendingText.count + 2 + piece.count <= limit {
                            pendingText += "\n\n" + piece
                        } else {
                            flushText()
                            pendingText = piece
                        }
                    }
                } else {
                    for piece in pieces {
                        items.append(.text(piece))
                    }
                }
            }
        }
        flushText()

        let total = items.count
        return items.enumerated().map { index, item in
            let progression = min(max(Double(index) / Double(max(total - 1, 1)), 0), 1)
            switch item {
            case let .text(beatText):
                let isShort = !beatText.contains("\n\n") && beatText.count <= 135
                return ReelBeat(
                    id: "ch-\(chapterIndex)-b-\(index)",
                    index: index,
                    text: beatText,
                    isShort: isShort,
                    chapterProgression: progression,
                    washVariant: index % 3,
                    kind: .text
                )
            case let .media(.image(src, alt)):
                return ReelBeat(
                    id: "ch-\(chapterIndex)-img-\(index)",
                    index: index,
                    text: alt ?? "",
                    isShort: false,
                    chapterProgression: progression,
                    washVariant: index % 3,
                    kind: .image(src: src, alt: alt)
                )
            case let .media(.svg(markup, alt)):
                return ReelBeat(
                    id: "ch-\(chapterIndex)-svg-\(index)",
                    index: index,
                    text: alt ?? "",
                    isShort: false,
                    chapterProgression: progression,
                    washVariant: index % 3,
                    kind: .svg(markup: markup, alt: alt)
                )
            case .media:
                return ReelBeat(
                    id: "ch-\(chapterIndex)-b-\(index)",
                    index: index,
                    text: "",
                    isShort: false,
                    chapterProgression: progression,
                    washVariant: index % 3,
                    kind: .text
                )
            }
        }
    }

    /// Splits a paragraph at sentence boundaries while preserving terminal
    /// punctuation and curly/straight closing quotes.
    public static func splitSentences(_ paragraph: String) -> [String] {
        var sentences: [String] = []
        var current = ""
        let characters = Array(paragraph)
        var i = 0

        while i < characters.count {
            let character = characters[i]
            current.append(character)

            if character == "." || character == "!" || character == "?" {
                var next = i + 1
                if next < characters.count,
                   characters[next] == "\"" || characters[next] == "\u{201D}" {
                    current.append(characters[next])
                    next += 1
                }
                if next < characters.count, characters[next].isWhitespace {
                    let trimmed = current.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty {
                        sentences.append(trimmed)
                    }
                    current = ""
                    while next < characters.count, characters[next].isWhitespace {
                        next += 1
                    }
                    i = next
                    continue
                }
            }
            i += 1
        }

        let remainder = current.trimmingCharacters(in: .whitespacesAndNewlines)
        if !remainder.isEmpty {
            sentences.append(remainder)
        }
        return sentences
    }

    private static func isVisualSceneBreak(_ text: String) -> Bool {
        let stripped = text.filter { !$0.isWhitespace }
        guard !stripped.isEmpty, stripped.count <= 9 else { return false }
        let markers = CharacterSet(charactersIn: "*•·—–-_=~#~§†‡")
        return stripped.unicodeScalars.allSatisfy { markers.contains($0) }
    }

    /// Packs sentences into cards no longer than `maxBeatCharacters`. A single
    /// sentence that exceeds the limit is kept whole rather than cut mid-word.
    private static func chunkSentences(_ sentences: [String], maxBeatCharacters: Int) -> [String] {
        var chunks: [String] = []
        var current = ""

        for sentence in sentences where !sentence.isEmpty {
            if current.isEmpty {
                if sentence.count <= maxBeatCharacters {
                    current = sentence
                } else {
                    chunks.append(sentence)
                }
            } else if current.count + 1 + sentence.count <= maxBeatCharacters {
                current += " " + sentence
            } else {
                chunks.append(current)
                current = ""
                if sentence.count <= maxBeatCharacters {
                    current = sentence
                } else {
                    chunks.append(sentence)
                }
            }
        }

        if !current.isEmpty {
            chunks.append(current)
        }
        return chunks
    }

    // MARK: - Media parsing helpers

    private static func extractSVGImageHref(from svg: String) -> String? {
        guard let regex = try? NSRegularExpression(
            pattern: "<image\\b[^>]*>",
            options: [.caseInsensitive, .dotMatchesLineSeparators]
        ) else {
            return nil
        }
        let range = NSRange(svg.startIndex..<svg.endIndex, in: svg)
        guard let match = regex.firstMatch(in: svg, options: [], range: range),
              let matchRange = Range(match.range, in: svg) else {
            return nil
        }
        let tag = String(svg[matchRange])
        let raw = extractAttribute("xlink:href", from: tag) ?? extractAttribute("href", from: tag)
        guard let raw else { return nil }
        let decoded = decodeEntities(in: raw).trimmingCharacters(in: .whitespacesAndNewlines)
        return decoded.isEmpty ? nil : decoded
    }

    private static func extractSVGAlt(from svg: String) -> String? {
        if let aria = cleanedAltText(extractAttribute("aria-label", from: svg)) {
            return aria
        }
        guard let regex = try? NSRegularExpression(
            pattern: "<title\\b[^>]*>(.*?)</title\\s*>",
            options: [.caseInsensitive, .dotMatchesLineSeparators]
        ) else {
            return nil
        }
        let range = NSRange(svg.startIndex..<svg.endIndex, in: svg)
        guard let match = regex.firstMatch(in: svg, options: [], range: range),
              match.numberOfRanges >= 2,
              let innerRange = Range(match.range(at: 1), in: svg) else {
            return nil
        }
        return cleanedAltText(String(svg[innerRange]))
    }

    private static func isSubstantialInlineSVG(_ svg: String) -> Bool {
        let lower = svg.lowercased()
        let hasDrawing = lower.contains("<path")
            || lower.contains("<circle")
            || lower.contains("<rect")
            || lower.contains("<polygon")
            || lower.contains("<polyline")
            || lower.contains("<ellipse")
            || lower.contains("<line")
        guard hasDrawing else { return false }

        // Check explicit width/height first.
        if let width = parseNumericAttribute("width", from: svg),
           let height = parseNumericAttribute("height", from: svg) {
            return width >= 60 || height >= 60
        }

        // Otherwise check viewBox dimensions.
        if let viewBox = extractAttribute("viewBox", from: svg) {
            let parts = viewBox
                .split { $0.isWhitespace || $0 == "," }
                .compactMap { Double($0) }
            if parts.count == 4 {
                return parts[2] >= 60 || parts[3] >= 60
            }
        }

        // Without explicit dimensions, require substantial vector content so
        // tiny inline icons and ornamental rules stay hidden.
        return svg.count >= 256
    }

    private static func parseNumericAttribute(_ name: String, from tag: String) -> Double? {
        guard let raw = extractAttribute(name, from: tag) else { return nil }
        let trimmed = raw
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: "px", with: "")
        return Double(trimmed)
    }

    private static func extractAttribute(_ name: String, from tag: String) -> String? {
        let escaped = NSRegularExpression.escapedPattern(for: name)
        // Only inspect the opening tag itself.
        let openTag: String
        if let gt = tag.firstIndex(of: ">") {
            openTag = String(tag[...gt])
        } else {
            openTag = tag
        }
        let pattern = "(?:^|\\s)\(escaped)\\s*=\\s*(?:\"([^\"]*)\"|'([^']*)'|([^\\s\"'=<>`]+))"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return nil
        }
        let range = NSRange(openTag.startIndex..<openTag.endIndex, in: openTag)
        guard let match = regex.firstMatch(in: openTag, options: [], range: range) else {
            return nil
        }
        for group in 1...3 where group < match.numberOfRanges {
            let groupRange = match.range(at: group)
            if groupRange.location != NSNotFound, let swiftRange = Range(groupRange, in: openTag) {
                return String(openTag[swiftRange])
            }
        }
        return nil
    }

    private static func cleanedAltText(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let decoded = decodeEntities(in: raw)
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !decoded.isEmpty else { return nil }
        let lower = decoded.lowercased()
        if lower == "image" || lower == "illustration" || lower == "cover" {
            return nil
        }
        return decoded
    }

    // MARK: - HTML helpers

    private static func replaceMatches(
        pattern: String,
        in source: String,
        options: NSRegularExpression.Options,
        transform: (String) -> String
    ) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else {
            return source
        }
        let fullRange = NSRange(source.startIndex..<source.endIndex, in: source)
        let matches = regex.matches(in: source, options: [], range: fullRange)
        guard !matches.isEmpty else { return source }

        let result = NSMutableString(string: source)
        for match in matches.reversed() {
            guard let swiftRange = Range(match.range, in: source) else { continue }
            let matched = String(source[swiftRange])
            result.replaceCharacters(in: match.range, with: transform(matched))
        }
        return result as String
    }

    private static func regexReplace(
        _ pattern: String,
        in source: String,
        with replacement: String,
        options: NSRegularExpression.Options
    ) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else {
            return source
        }
        let range = NSRange(source.startIndex..<source.endIndex, in: source)
        let template = NSRegularExpression.escapedTemplate(for: replacement)
        return regex.stringByReplacingMatches(in: source, options: [], range: range, withTemplate: template)
    }

    private static func decodeEntities(in source: String) -> String {
        guard let regex = try? NSRegularExpression(
            pattern: "&(#x[0-9A-Fa-f]+|#[0-9]+|[A-Za-z][A-Za-z0-9]+);",
            options: []
        ) else {
            return source
        }

        let fullRange = NSRange(source.startIndex..<source.endIndex, in: source)
        let matches = regex.matches(in: source, options: [], range: fullRange)
        guard !matches.isEmpty else { return source }

        let result = NSMutableString(string: source)
        for match in matches.reversed() {
            guard match.numberOfRanges >= 2,
                  let bodyRange = Range(match.range(at: 1), in: source) else {
                continue
            }
            let body = String(source[bodyRange])
            guard let decoded = decodeEntityBody(body) else { continue }
            result.replaceCharacters(in: match.range, with: decoded)
        }
        return result as String
    }

    private static func decodeEntityBody(_ body: String) -> String? {
        if body.hasPrefix("#x") || body.hasPrefix("#X") {
            let hex = String(body.dropFirst(2))
            guard let value = UInt32(hex, radix: 16), let scalar = UnicodeScalar(value) else {
                return nil
            }
            return String(Character(scalar))
        }
        if body.hasPrefix("#") {
            let decimal = String(body.dropFirst())
            guard let value = UInt32(decimal, radix: 10), let scalar = UnicodeScalar(value) else {
                return nil
            }
            return String(Character(scalar))
        }

        switch body {
        case "amp": return "&"
        case "lt": return "<"
        case "gt": return ">"
        case "quot": return "\""
        case "apos": return "'"
        case "nbsp": return " "
        case "mdash": return "\u{2014}"
        case "ndash": return "\u{2013}"
        case "hellip": return "\u{2026}"
        case "lsquo": return "\u{2018}"
        case "rsquo": return "\u{2019}"
        case "ldquo": return "\u{201C}"
        case "rdquo": return "\u{201D}"
        default: return nil
        }
    }
}
