import Foundation

/// Shared title normalization for library matching and Open Library lookups.
/// Goodreads appends series and edition notes in parentheses, such as
/// `The Housemaid (The Housemaid, #1)`, while EPUB metadata usually keeps the
/// plain title. Both sides can therefore meet at the base title.
enum BookTitleMatching {
    static func normalized(_ value: String) -> String {
        let folded = value
            .folding(
                options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
                locale: Locale(identifier: "en_US_POSIX")
            )
            .lowercased()
        return folded
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .joined(separator: " ")
    }

    static func strippingTrailingParenthetical(from raw: String) -> String? {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard value.last == ")" else { return nil }
        var depth = 0
        var index = value.endIndex
        while index > value.startIndex {
            index = value.index(before: index)
            let character = value[index]
            if character == ")" {
                depth += 1
            } else if character == "(" {
                depth -= 1
                if depth == 0 {
                    let stripped = value[..<index].trimmingCharacters(in: .whitespacesAndNewlines)
                    return stripped.isEmpty ? nil : stripped
                }
                if depth < 0 {
                    return nil
                }
            }
        }
        return nil
    }

    /// Raw forms from the full title down through up to three trailing
    /// balanced parenthetical groups.
    static func rawForms(_ title: String) -> [String] {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        var forms = [trimmed]
        var current = trimmed
        for _ in 0..<3 {
            guard let stripped = strippingTrailingParenthetical(from: current),
                  stripped != current,
                  !forms.contains(stripped)
            else { break }
            forms.append(stripped)
            current = stripped
        }
        return forms
    }

    /// Normalized title variants used by library matching: full title,
    /// article-stripped title, subtitle prefixes and parenthetical-stripped
    /// base titles.
    static func keys(for title: String) -> Set<String> {
        var variants: Set<String> = []
        func add(_ value: String) {
            let normalized = normalized(value)
            guard !normalized.isEmpty else { return }
            variants.insert(normalized)
            let words = normalized.split(separator: " ")
            if let first = words.first, ["the", "a", "an"].contains(String(first)), words.count > 1 {
                variants.insert(words.dropFirst().joined(separator: " "))
            }
        }
        func addSeparatedVariants(_ value: String) {
            add(value)
            if let colon = value.firstIndex(of: ":") {
                add(String(value[..<colon]))
            }
            for separator in [" - ", " – ", " — "] {
                if let range = value.range(of: separator) {
                    add(String(value[..<range.lowerBound]))
                }
            }
        }

        for form in rawForms(title) {
            addSeparatedVariants(form)
        }
        return variants
    }
}
