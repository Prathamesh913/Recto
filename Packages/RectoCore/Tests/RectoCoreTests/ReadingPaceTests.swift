import Foundation
import Testing
@testable import RectoCore

@Suite("Reading pace")
struct ReadingPaceTests {
    private func book(id: String, wordCount: Int?) -> Book {
        Book(
            id: id,
            contentHash: "hash-\(id)",
            filePath: "Books/\(id)/book.epub",
            fileSizeBytes: 1000,
            title: "Book \(id)",
            wordCount: wordCount
        )
    }

    private func session(
        bookID: String,
        activeSeconds: Int,
        progressionRead: Double
    ) -> ReadingSession {
        ReadingSession(
            bookId: bookID,
            startedAtMs: 0,
            endedAtMs: Int64(activeSeconds) * 1000,
            activeSeconds: activeSeconds,
            progressionRead: progressionRead,
            startProgression: 0,
            endProgression: progressionRead,
            deviceId: "device",
            createdAtMs: 0
        )
    }

    @Test("Falls back to the default pace below five minutes")
    func fallbackUnderMinimum() {
        let books = [book(id: "a", wordCount: 100_000)]
        let sessions = [session(bookID: "a", activeSeconds: 299, progressionRead: 0.5)]
        #expect(ReadingPaceCalculator.measuredWordsPerMinute(books: books, sessions: sessions) == 230)
    }

    @Test("Falls back when no sessions qualify")
    func fallbackNoQualifiedSessions() {
        let books = [book(id: "a", wordCount: 100_000), book(id: "b", wordCount: 0), book(id: "c", wordCount: nil)]
        let sessions = [
            session(bookID: "a", activeSeconds: 59, progressionRead: 0.5),
            session(bookID: "a", activeSeconds: 600, progressionRead: 0.005),
            session(bookID: "b", activeSeconds: 600, progressionRead: 0.5),
            session(bookID: "c", activeSeconds: 600, progressionRead: 0.5),
            session(bookID: "missing", activeSeconds: 600, progressionRead: 0.5),
        ]
        #expect(ReadingPaceCalculator.measuredWordsPerMinute(books: books, sessions: sessions) == 230)
    }

    @Test("Measures words per minute across sessions")
    func measuredWithinRange() {
        let books = [book(id: "a", wordCount: 100_000)]
        // 100_000 * 0.1 = 10_000 words over 20 minutes = 500 wpm.
        let sessions = [session(bookID: "a", activeSeconds: 1200, progressionRead: 0.1)]
        let wpm = ReadingPaceCalculator.measuredWordsPerMinute(books: books, sessions: sessions)
        #expect(abs(wpm - 500) < 0.001)
    }

    @Test("Clamps measured words per minute to the supported range")
    func measuredClamping() {
        let books = [book(id: "a", wordCount: 100_000)]
        // 50_000 words over 5 minutes = 10_000 wpm -> clamped high.
        let fast = [session(bookID: "a", activeSeconds: 300, progressionRead: 0.5)]
        #expect(ReadingPaceCalculator.measuredWordsPerMinute(books: books, sessions: fast) == 650)

        // 500 words (0.5% of 100_000) over 20 minutes = 25 wpm -> clamped low.
        let slow = [session(bookID: "a", activeSeconds: 1200, progressionRead: 0.01)]
        #expect(ReadingPaceCalculator.measuredWordsPerMinute(books: books, sessions: slow) == 100)
    }

    @Test("Estimates book time remaining")
    func bookEstimate() {
        #expect(ReadingPaceCalculator.estimatedBookMinutesRemaining(wordCount: 100_000, totalProgression: 0, wordsPerMinute: 250) == 400)
        #expect(ReadingPaceCalculator.estimatedBookMinutesRemaining(wordCount: 100_000, totalProgression: 0.5, wordsPerMinute: 250) == 200)
        #expect(ReadingPaceCalculator.estimatedBookMinutesRemaining(wordCount: 100_000, totalProgression: 1, wordsPerMinute: 250) == nil)
        #expect(ReadingPaceCalculator.estimatedBookMinutesRemaining(wordCount: 100_000, totalProgression: 1.2, wordsPerMinute: 250) == nil)
        #expect(ReadingPaceCalculator.estimatedBookMinutesRemaining(wordCount: 100_000, totalProgression: -0.5, wordsPerMinute: 250) == 400)
        #expect(ReadingPaceCalculator.estimatedBookMinutesRemaining(wordCount: nil, totalProgression: 0.5, wordsPerMinute: 250) == nil)
        #expect(ReadingPaceCalculator.estimatedBookMinutesRemaining(wordCount: 0, totalProgression: 0.5, wordsPerMinute: 250) == nil)
        #expect(ReadingPaceCalculator.estimatedBookMinutesRemaining(wordCount: 100_000, totalProgression: 0.5, wordsPerMinute: 0) == nil)
    }

    @Test("Estimates chapter time remaining")
    func chapterEstimate() {
        // 10 of 100 pages = 10% of 100_000 = 10_000 words; 50% through leaves 5_000 = 25 min at 200 wpm.
        #expect(ReadingPaceCalculator.estimatedChapterMinutesRemaining(
            wordCount: 100_000,
            chapterPageCount: 10,
            bookPositionCount: 100,
            chapterProgression: 0.5,
            wordsPerMinute: 200
        ) == 25)
        #expect(ReadingPaceCalculator.estimatedChapterMinutesRemaining(
            wordCount: 100_000,
            chapterPageCount: 10,
            bookPositionCount: 100,
            chapterProgression: 0,
            wordsPerMinute: 200
        ) == 50)
        // Share clamps to the whole book when the chapter is larger than the book position count.
        #expect(ReadingPaceCalculator.estimatedChapterMinutesRemaining(
            wordCount: 60_000,
            chapterPageCount: 10,
            bookPositionCount: 5,
            chapterProgression: 0,
            wordsPerMinute: 300
        ) == 200)
        #expect(ReadingPaceCalculator.estimatedChapterMinutesRemaining(
            wordCount: 100_000,
            chapterPageCount: 10,
            bookPositionCount: 100,
            chapterProgression: 1,
            wordsPerMinute: 200
        ) == nil)
        #expect(ReadingPaceCalculator.estimatedChapterMinutesRemaining(
            wordCount: nil,
            chapterPageCount: 10,
            bookPositionCount: 100,
            chapterProgression: 0.5,
            wordsPerMinute: 200
        ) == nil)
        #expect(ReadingPaceCalculator.estimatedChapterMinutesRemaining(
            wordCount: 0,
            chapterPageCount: 10,
            bookPositionCount: 100,
            chapterProgression: 0.5,
            wordsPerMinute: 200
        ) == nil)
        #expect(ReadingPaceCalculator.estimatedChapterMinutesRemaining(
            wordCount: 100_000,
            chapterPageCount: 0,
            bookPositionCount: 100,
            chapterProgression: 0.5,
            wordsPerMinute: 200
        ) == nil)
        #expect(ReadingPaceCalculator.estimatedChapterMinutesRemaining(
            wordCount: 100_000,
            chapterPageCount: 10,
            bookPositionCount: 0,
            chapterProgression: 0.5,
            wordsPerMinute: 200
        ) == nil)
        #expect(ReadingPaceCalculator.estimatedChapterMinutesRemaining(
            wordCount: 100_000,
            chapterPageCount: 10,
            bookPositionCount: 100,
            chapterProgression: 0.5,
            wordsPerMinute: 0
        ) == nil)
    }

    @Test("Formats time remaining")
    func formatting() {
        #expect(ReadingPaceCalculator.formatTimeRemaining(minutes: 0) == "<1m left")
        #expect(ReadingPaceCalculator.formatTimeRemaining(minutes: -5) == "<1m left")
        #expect(ReadingPaceCalculator.formatTimeRemaining(minutes: 1) == "1m left")
        #expect(ReadingPaceCalculator.formatTimeRemaining(minutes: 12) == "12m left")
        #expect(ReadingPaceCalculator.formatTimeRemaining(minutes: 59) == "59m left")
        #expect(ReadingPaceCalculator.formatTimeRemaining(minutes: 60) == "1h left")
        #expect(ReadingPaceCalculator.formatTimeRemaining(minutes: 120) == "2h left")
        #expect(ReadingPaceCalculator.formatTimeRemaining(minutes: 135) == "2h 15m left")
    }
}
