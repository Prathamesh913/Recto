import Foundation

/// Pure formatting, sorting and progress rules shared by the UI and tests.
public enum BookSorting {
    private static let leadingArticles = ["the ", "a ", "an "]

    /// Strips leading English articles for alphabetical sorting.
    public static func sortTitle(for title: String) -> String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        let lowered = trimmed.lowercased()
        for article in leadingArticles where lowered.hasPrefix(article) {
            let remainder = trimmed.dropFirst(article.count).trimmingCharacters(in: .whitespaces)
            if !remainder.isEmpty {
                return remainder
            }
        }
        return trimmed
    }

    /// Sorts by the final family name when authors are comma-separated, then
    /// falls back to the full string.
    public static func sortAuthor(for authors: String) -> String {
        let first = authors
            .split(separator: ",", maxSplits: 1, omittingEmptySubsequences: true)
            .first
            .map(String.init)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !first.isEmpty else { return "" }
        let words = first.split(whereSeparator: { $0 == " " || $0 == "\t" })
        if words.count > 1, let last = words.last {
            let remainder = words.dropLast().joined(separator: " ")
            return "\(last), \(remainder)"
        }
        return first
    }

    public static func seriesBadge(seriesName: String?, seriesIndex: Double?) -> String? {
        guard let rawName = seriesName?.trimmingCharacters(in: .whitespacesAndNewlines), !rawName.isEmpty else {
            return nil
        }
        guard let seriesIndex else { return rawName }
        return "\(rawName) · #\(formatSeriesIndex(seriesIndex))"
    }

    public static func formatSeriesIndex(_ value: Double) -> String {
        if value.rounded() == value {
            return String(Int(value))
        }
        var text = String(format: "%.2f", value)
        while text.hasSuffix("0") { text.removeLast() }
        if text.hasSuffix(".") { text.removeLast() }
        return text
    }

    /// In-memory filter mirror of the SQLite query. Useful for unit tests and
    /// small derived lists.
    public static func filter(
        _ books: [Book],
        filter: LibraryFilter,
        collectionID: String? = nil,
        collectionIDsByBook: [String: Set<String>] = [:],
        search: String = "",
        sort: LibrarySort = .recentlyRead,
        ascending: Bool = false,
        progressByBook: [String: Double] = [:],
        ratingFilter: LibraryRatingFilter = .any,
        completionFilter: LibraryCompletionFilter = .any,
        reviewFilter: LibraryReviewFilter = .any,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> [Book] {
        let needle = search.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let filtered = books.filter { book in
            let matchesFilter: Bool
            switch filter {
            case .all:
                matchesFilter = true
            case .reading:
                matchesFilter = book.status == .reading
            case .unread:
                matchesFilter = book.status == .unread
            case .finished:
                matchesFilter = book.status == .finished
            case .unassigned:
                matchesFilter = (collectionIDsByBook[book.id] ?? []).isEmpty
            }
            guard matchesFilter else { return false }

            guard matchesRating(book.rating, filter: ratingFilter) else { return false }
            guard matchesCompletion(book.dateRead, filter: completionFilter, now: now, calendar: calendar) else { return false }
            guard matchesReview(book.review, filter: reviewFilter) else { return false }

            if let collectionID, !collectionID.isEmpty {
                guard (collectionIDsByBook[book.id] ?? []).contains(collectionID) else { return false }
            }

            if needle.isEmpty { return true }
            let haystack = [
                book.title,
                book.authors,
                book.seriesName ?? "",
            ].joined(separator: " ").lowercased()
            return haystack.contains(needle)
        }

        return filtered.sorted { lhs, rhs in
            let order = compare(
                lhs,
                rhs,
                by: sort,
                ascending: ascending,
                progressByBook: progressByBook
            )
            if order == .orderedSame {
                return lhs.id < rhs.id
            }
            return order == .orderedAscending
        }
    }

    public static func matchesRating(_ rating: Int?, filter: LibraryRatingFilter) -> Bool {
        switch filter {
        case .any:
            return true
        case .rated:
            return rating != nil
        case .unrated:
            return rating == nil
        case .fourPlus:
            return (rating ?? 0) >= 4
        case .five:
            return rating == 5
        }
    }

    public static func matchesCompletion(
        _ dateRead: String?,
        filter: LibraryCompletionFilter,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> Bool {
        let value = dateRead?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        switch filter {
        case .any:
            return true
        case .completed:
            return !value.isEmpty
        case .missing:
            return value.isEmpty
        case .thisMonth:
            let year = calendar.component(.year, from: now)
            let month = calendar.component(.month, from: now)
            return value == String(format: "%04d-%02d", year, month) || value.hasPrefix(String(format: "%04d-%02d", year, month) + "-")
        case .thisYear:
            return value.hasPrefix(String(calendar.component(.year, from: now)))
        case .lastYear:
            return value.hasPrefix(String(calendar.component(.year, from: now) - 1))
        }
    }

    public static func matchesReview(_ review: String?, filter: LibraryReviewFilter) -> Bool {
        let hasReview = !(review?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
        switch filter {
        case .any:
            return true
        case .hasReview:
            return hasReview
        case .noReview:
            return !hasReview
        }
    }

    public static func compare(
        _ lhs: Book,
        _ rhs: Book,
        by sort: LibrarySort,
        ascending: Bool,
        progressByBook: [String: Double] = [:]
    ) -> ComparisonResult {
        switch sort {
        case .rating:
            if lhs.rating == nil, rhs.rating != nil { return .orderedDescending }
            if lhs.rating != nil, rhs.rating == nil { return .orderedAscending }
        case .dateCompleted:
            let left = lhs.dateRead?.isEmpty == false ? lhs.dateRead : nil
            let right = rhs.dateRead?.isEmpty == false ? rhs.dateRead : nil
            if left == nil, right != nil { return .orderedDescending }
            if left != nil, right == nil { return .orderedAscending }
        default:
            break
        }

        let result: ComparisonResult
        switch sort {
        case .recentlyRead:
            let l = Double(lhs.lastOpenedAtMs ?? 0)
            let r = Double(rhs.lastOpenedAtMs ?? 0)
            result = compareNumbers(l, r)
        case .dateAdded:
            result = compareNumbers(Double(lhs.addedAtMs), Double(rhs.addedAtMs))
        case .title:
            result = lhs.sortTitle.localizedCaseInsensitiveCompare(rhs.sortTitle)
        case .author:
            result = lhs.sortAuthor.localizedCaseInsensitiveCompare(rhs.sortAuthor)
        case .progress:
            result = compareNumbers(progressByBook[lhs.id] ?? 0, progressByBook[rhs.id] ?? 0)
        case .seriesOrder:
            let lSeries = lhs.seriesName?.lowercased() ?? "\u{FFFF}"
            let rSeries = rhs.seriesName?.lowercased() ?? "\u{FFFF}"
            let seriesResult = lSeries.localizedCaseInsensitiveCompare(rSeries)
            if seriesResult != .orderedSame {
                result = seriesResult
            } else {
                let indexResult = compareNumbers(lhs.seriesIndex ?? .greatestFiniteMagnitude,
                                                 rhs.seriesIndex ?? .greatestFiniteMagnitude)
                result = indexResult != .orderedSame ? indexResult : lhs.sortTitle.localizedCaseInsensitiveCompare(rhs.sortTitle)
            }
        case .rating:
            result = compareNumbers(Double(lhs.rating ?? 0), Double(rhs.rating ?? 0))
        case .dateCompleted:
            let left = lhs.dateRead?.isEmpty == false ? lhs.dateRead : nil
            let right = rhs.dateRead?.isEmpty == false ? rhs.dateRead : nil
            if let left, let right {
                result = left.compare(right)
            } else {
                result = .orderedSame
            }
        }
        if result == .orderedSame { return .orderedSame }
        if ascending {
            return result
        }
        return result == .orderedAscending ? .orderedDescending : .orderedAscending
    }

    private static func compareNumbers(_ lhs: Double, _ rhs: Double) -> ComparisonResult {
        if lhs < rhs { return .orderedAscending }
        if lhs > rhs { return .orderedDescending }
        return .orderedSame
    }
}

public enum RectoFormatting {
    public static func percent(_ progression: Double) -> String {
        let clamped = min(max(progression, 0), 1)
        return "\(Int((clamped * 100).rounded()))%"
    }

    public static func byteCount(_ bytes: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useKB, .useMB, .useGB]
        formatter.countStyle = .file
        return formatter.string(fromByteCount: bytes)
    }

    public static func wordCountEstimate(fileSizeBytes: Int) -> Int {
        // Rough estimate: compressed EPUB text averages several bytes per word
        // including ZIP and image overhead. Kept deliberately conservative.
        max(0, fileSizeBytes / 5)
    }

    public static func fallbackHueIndex(forHash hash: String) -> Int {
        let prefix = hash.prefix(8)
        guard let value = UInt64(prefix, radix: 16) else {
            return abs(hash.hashValue) % RectoCoverPalettes.all.count
        }
        return Int(value % UInt64(RectoCoverPalettes.all.count))
    }
}

public enum ProgressSyncRule {
    public enum Resolution: Equatable, Sendable {
        case keepLocal
        case adoptRemote
        case conflict(remote: ReadingProgress)
    }

    public static let conflictThreshold = 0.005

    /// Non-destructive position conflict rule: never silently roll a reader's
    /// page backward. Remote updates are only accepted when they are newer and
    /// within the small movement threshold; larger moves surface a banner.
    public static func resolve(
        local: ReadingProgress,
        remote: ReadingProgress,
        remoteDeviceName: String? = nil
    ) -> Resolution {
        guard remote.updatedAtMs > local.updatedAtMs else {
            return .keepLocal
        }
        let delta = abs(remote.totalProgression - local.totalProgression)
        if delta <= conflictThreshold {
            return .adoptRemote
        }
        return .conflict(remote: remote)
    }
}
