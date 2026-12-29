import Foundation

/// Estimates time remaining in an EPUB from the reader's own measured pace.
public enum ReadingPaceCalculator {
    public static let defaultWordsPerMinute: Double = 230
    public static let minimumMeasuredSeconds: Int = 300
    public static let wpmRange: ClosedRange<Double> = 100...650

    public static func measuredWordsPerMinute(books: [Book], sessions: [ReadingSession]) -> Double {
        var wordCounts: [String: Int] = [:]
        for book in books {
            wordCounts[book.id] = max(book.wordCount ?? 0, 0)
        }

        var totalWords = 0.0
        var totalSeconds = 0
        for session in sessions {
            guard session.activeSeconds >= 60,
                  session.progressionRead > 0.005,
                  let wordCount = wordCounts[session.bookId],
                  wordCount > 0
            else { continue }
            let clampedProgression = min(max(session.progressionRead, 0), 1)
            totalWords += clampedProgression * Double(wordCount)
            totalSeconds += session.activeSeconds
        }

        guard totalSeconds >= minimumMeasuredSeconds, totalWords > 0 else {
            return defaultWordsPerMinute
        }

        let wpm = totalWords / (Double(totalSeconds) / 60.0)
        return min(max(wpm, wpmRange.lowerBound), wpmRange.upperBound)
    }

    public static func estimatedBookMinutesRemaining(
        wordCount: Int?,
        totalProgression: Double,
        wordsPerMinute: Double
    ) -> Int? {
        guard let wordCount, wordCount > 0, wordsPerMinute > 0 else { return nil }
        let clamped = min(max(totalProgression, 0), 1)
        if clamped >= 1 { return nil }
        let remainingWords = Double(wordCount) * (1 - clamped)
        return Int((remainingWords / wordsPerMinute).rounded())
    }

    public static func estimatedChapterMinutesRemaining(
        wordCount: Int?,
        chapterPageCount: Int,
        bookPositionCount: Int,
        chapterProgression: Double,
        wordsPerMinute: Double
    ) -> Int? {
        guard let wordCount, wordCount > 0,
              chapterPageCount > 0,
              bookPositionCount > 0,
              wordsPerMinute > 0
        else { return nil }
        let share = min(Double(chapterPageCount) / Double(bookPositionCount), 1)
        let clampedProg = min(max(chapterProgression, 0), 1)
        if clampedProg >= 1 { return nil }
        let remainingWords = Double(wordCount) * share * (1 - clampedProg)
        return Int((remainingWords / wordsPerMinute).rounded())
    }

    public static func formatTimeRemaining(minutes: Int) -> String {
        if minutes <= 0 {
            return "<1m left"
        }
        if minutes < 60 {
            return "\(minutes)m left"
        }
        let hours = minutes / 60
        let rem = minutes % 60
        if rem == 0 {
            return "\(hours)h left"
        }
        return "\(hours)h \(rem)m left"
    }
}
