import Foundation

/// A single readable beat extracted from a chapter's EPUB XHTML.
public struct ReelBeat: Equatable, Identifiable, Sendable {
    public let id: String
    public let index: Int
    public let text: String
    public let isShort: Bool
    public let chapterProgression: Double
    public let washVariant: Int

    public init(
        id: String,
        index: Int,
        text: String,
        isShort: Bool,
        chapterProgression: Double,
        washVariant: Int
    ) {
        self.id = id
        self.index = index
        self.text = text
        self.isShort = isShort
        self.chapterProgression = chapterProgression
        self.washVariant = washVariant
    }
}

/// Pure, Foundation-only extractor that turns EPUB chapter HTML into
/// deterministic reading cards for Reel Reading Mode.
public enum ReelBeatExtractor {
    private static let blockSentinel = "\u{0001}"
    private static let sceneBreakSentinel = "\u{0002}"

    /// Counts readable words inside an EPUB chapter XHTML document using the
    /// same markup stripping and entity decoding as beat extraction.
    public static func wordCount(inHTML html: String) -> Int {
        let plain = extractPlainFragments(fromHTML: html)
        return plain.reduce(0) { total, fragment in
            guard fragment != sceneBreakSentinel else { return total }
            return total + fragment.split(whereSeparator: { $0.isWhitespace }).count
        }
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
        let fragments = extractPlainFragments(fromHTML: html)

        // First normalize each fragment into <= limit pieces, preserving scene
        // break sentinels as hard boundaries.
        var pieces: [String] = []
        for fragment in fragments {
            if fragment == sceneBreakSentinel {
                pieces.append(sceneBreakSentinel)
                continue
            }
            if isVisualSceneBreak(fragment) {
                pieces.append(sceneBreakSentinel)
                continue
            }
            guard fragment.count >= 4 else { continue }
            if fragment.count <= limit {
                pieces.append(fragment)
            } else {
                let sentences = splitSentences(fragment)
                pieces.append(contentsOf: chunkSentences(sentences, maxBeatCharacters: limit))
            }
        }

        var rawBeats: [String] = []
        if packParagraphs {
            var current = ""
            func flush() {
                let trimmed = current.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    rawBeats.append(trimmed)
                }
                current = ""
            }

            for piece in pieces {
                if piece == sceneBreakSentinel {
                    flush()
                    continue
                }
                if current.isEmpty {
                    current = piece
                } else if current.count + 2 + piece.count <= limit {
                    current += "\n\n" + piece
                } else {
                    flush()
                    current = piece
                }
            }
            flush()
        } else {
            rawBeats = pieces.filter { $0 != sceneBreakSentinel }
        }

        let total = rawBeats.count
        return rawBeats.enumerated().map { index, beatText in
            let progression = min(max(Double(index) / Double(max(total - 1, 1)), 0), 1)
            let isShort = !beatText.contains("\n\n") && beatText.count <= 135
            return ReelBeat(
                id: "ch-\(chapterIndex)-b-\(index)",
                index: index,
                text: beatText,
                isShort: isShort,
                chapterProgression: progression,
                washVariant: index % 3
            )
        }
    }

    private static func extractPlainFragments(fromHTML html: String) -> [String] {
        var text = html

        // Strip comments and non-content elements before touching markup.
        text = regexReplace("<!--.*?-->", in: text, with: blockSentinel, options: [.dotMatchesLineSeparators])
        for tag in ["script", "style", "svg"] {
            text = regexReplace(
                "<\(tag)\\b[^>]*>.*?</\(tag)\\s*>",
                in: text,
                with: blockSentinel,
                options: [.caseInsensitive, .dotMatchesLineSeparators]
            )
        }

        // Convert horizontal rules into explicit scene-break boundaries.
        text = regexReplace("<hr\\b[^>]*>", in: text, with: blockSentinel + sceneBreakSentinel + blockSentinel, options: [.caseInsensitive])

        // Convert block boundaries into paragraph separators.
        let blockPatterns = [
            "</p\\s*>",
            "</div\\s*>",
            "</h[1-6]\\s*>",
            "</li\\s*>",
            "</blockquote\\s*>",
            "<br\\s*/?\\s*>",
        ]
        for pattern in blockPatterns {
            text = regexReplace(pattern, in: text, with: blockSentinel, options: [.caseInsensitive])
        }

        // Remove any remaining tags and decode entities.
        text = regexReplace("<[^>]+>", in: text, with: "", options: [.dotMatchesLineSeparators])
        text = decodeEntities(in: text)

        // Collapse all remaining whitespace (including source newlines and
        // non-breaking spaces) so paragraphs are cleanly separated by the
        // sentinel.
        text = regexReplace("\\s+", in: text, with: " ", options: [])

        return text.components(separatedBy: blockSentinel).compactMap { raw in
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }
    }

    private static func isVisualSceneBreak(_ text: String) -> Bool {
        let stripped = text.filter { !$0.isWhitespace }
        guard !stripped.isEmpty, stripped.count <= 9 else { return false }
        let markers = CharacterSet(charactersIn: "*•·—–-_=~#~§†‡")
        return stripped.unicodeScalars.allSatisfy { markers.contains($0) }
    }

    // MARK: - Sentence splitting

    /// Splits a paragraph at sentence boundaries while preserving terminal
    /// punctuation and curly/straight closing quotes.
    private static func splitSentences(_ paragraph: String) -> [String] {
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

    // MARK: - HTML helpers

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
