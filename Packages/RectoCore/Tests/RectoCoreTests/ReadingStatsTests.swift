import Foundation
import Testing
@testable import RectoCore

@Suite("Local reading stats")
struct ReadingStatsTests {
    private func book(
        id: String,
        status: BookStatus,
        rating: Int? = nil,
        dateRead: String? = nil,
        wordCount: Int? = nil,
        placeholder: Bool = false
    ) -> Book {
        var book = Book(
            id: id,
            contentHash: "hash-\(id)",
            filePath: placeholder ? "" : "Books/\(id)/book.epub",
            fileSizeBytes: placeholder ? 0 : 1000,
            title: "Book \(id)",
            status: status,
            wordCount: wordCount,
            rating: rating,
            dateRead: dateRead,
            isPlaceholder: placeholder ? true : nil
        )
        book.updatedAtMs = 1
        return book
    }

    @Test("Calculates counts, ratings, words, yearly/monthly finishes and streaks")
    func calculate() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let now = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 15)))

        let books = [
            book(id: "a", status: .finished, rating: 5, dateRead: "2026-12-01", wordCount: 120_000),
            book(id: "b", status: .finished, rating: 3, dateRead: "2026-11-10", wordCount: 80_000),
            book(id: "c", status: .finished, rating: 4, dateRead: "2026-10-05", wordCount: 60_000),
            book(id: "d", status: .finished, dateRead: "2025-12-20", wordCount: 40_000),
            book(id: "e", status: .reading, rating: 2, wordCount: 30_000),
            book(id: "f", status: .unread, placeholder: true),
        ]

        let stats = ReadingStatsCalculator.calculate(books: books, now: now, calendar: calendar)
        #expect(stats.totalBooks == 6)
        #expect(stats.finishedBooks == 4)
        #expect(stats.readingBooks == 1)
        #expect(stats.unreadBooks == 1)
        #expect(stats.placeholderBooks == 1)
        #expect(stats.ratedBooks == 4)
        #expect(abs((stats.averageRating ?? 0) - 3.5) < 0.001)
        #expect(stats.totalWords == 330_000)
        #expect(stats.finishedWords == 300_000)
        #expect(stats.finishedThisYear == 3)
        #expect(stats.finishedThisMonth == 1)
        #expect(stats.currentStreakMonths == 3)
        #expect(stats.longestStreakMonths == 3)
        #expect(stats.finishesByYear == [2026: 3, 2025: 1])
        #expect(stats.currentYearMonthly == [0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1])
        #expect(stats.longestFinishedTitle == "Book a")
        #expect(stats.longestFinishedWords == 120_000)
    }

    @Test("Current streak carries through last month when this month is empty")
    func streakRollover() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let now = try #require(calendar.date(from: DateComponents(year: 2026, month: 2, day: 10)))
        let books = [
            book(id: "a", status: .finished, dateRead: "2026-01-11"),
            book(id: "b", status: .finished, dateRead: "2025-12-04"),
            book(id: "c", status: .finished, dateRead: "2025-10-04"),
            book(id: "d", status: .finished, dateRead: "2025-09-04"),
            book(id: "e", status: .finished, dateRead: "2025-08-04"),
        ]
        let stats = ReadingStatsCalculator.calculate(books: books, now: now, calendar: calendar)
        #expect(stats.currentStreakMonths == 2)
        #expect(stats.longestStreakMonths == 3)
        #expect(stats.finishedThisMonth == 0)
        #expect(stats.finishedThisYear == 1)
    }

    @Test("Empty library produces an empty stats snapshot")
    func empty() {
        let stats = ReadingStatsCalculator.calculate(books: [])
        #expect(stats.totalBooks == 0)
        #expect(stats.averageRating == nil)
        #expect(stats.longestFinishedTitle == nil)
        #expect(stats.currentYearMonthly == Array(repeating: 0, count: 12))
        #expect(stats.readSecondsAllTime == 0)
        #expect(stats.sessionsAllTime == 0)
        #expect(stats.longestSessionBookTitle == nil)
        #expect(stats.currentYearMonthlyReadSeconds == Array(repeating: 0, count: 12))
        #expect(stats.last30DaysReadSeconds == Array(repeating: 0, count: 30))
    }

    @Test("Aggregates foreground reading time, words, charts and daily streaks")
    func readingActivityTotals() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let now = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 15, hour: 12)))

        let books = [
            book(id: "a", status: .reading, wordCount: 100_000),
            book(id: "b", status: .finished, wordCount: 50_000),
            book(id: "c", status: .finished, wordCount: 40_000),
        ]

        func session(
            _ bookID: String,
            _ start: Date,
            seconds: Int,
            read: Double,
            id: String = UUID().uuidString
        ) -> ReadingSession {
            let ms = Int64((start.timeIntervalSince1970 * 1000).rounded())
            return ReadingSession(
                id: id,
                bookId: bookID,
                startedAtMs: ms,
                endedAtMs: ms + Int64(seconds) * 1000,
                activeSeconds: seconds,
                progressionRead: read,
                startProgression: 0,
                endProgression: read,
                deviceId: "device-test",
                createdAtMs: ms
            )
        }

        let sessions = [
            session("a", try date(2026, 1, 10, 9), seconds: 600, read: 0.25),
            session("a", try date(2026, 1, 11, 9), seconds: 1_200, read: 0.50),
            session("a", try date(2026, 1, 12, 9), seconds: 90, read: 0.0),
            session("b", try date(2026, 12, 14, 9), seconds: 300, read: 0.10),
            session("b", try date(2026, 12, 15, 8), seconds: 240, read: 0.20),
            session("b", try date(2026, 12, 15, 9), seconds: 40, read: 0.0),
            session("c", try date(2025, 6, 1, 9), seconds: 450, read: 1.0),
        ]

        let stats = ReadingStatsCalculator.calculate(
            books: books,
            readingSessions: sessions,
            now: now,
            calendar: calendar
        )

        #expect(stats.readSecondsAllTime == 2_920)
        #expect(stats.readSecondsThisYear == 2_470)
        #expect(stats.todayReadSeconds == 280)
        #expect(stats.wordsReadAllTime == 130_000)
        #expect(stats.wordsReadThisYear == 90_000)
        #expect(stats.sessionsAllTime == 7)
        #expect(stats.sessionsThisYear == 6)
        #expect(stats.averageSessionSeconds == 417)
        #expect(stats.longestSessionSeconds == 1_200)
        #expect(stats.longestSessionBookTitle == "Book a")
        #expect(stats.trackedBooks == 3)
        #expect(stats.currentReadingDayStreak == 2)
        #expect(stats.longestReadingDayStreak == 3)
        #expect(stats.currentYearMonthlyReadSeconds == [1_890, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 580])
        #expect(stats.last30DaysReadSeconds.count == 30)
        #expect(stats.last30DaysReadSeconds[27] == 0)
        #expect(stats.last30DaysReadSeconds[28] == 300)
        #expect(stats.last30DaysReadSeconds[29] == 280)
    }

    private func date(
        _ year: Int,
        _ month: Int,
        _ day: Int,
        _ hour: Int
    ) throws -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return try #require(calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour)))
    }

    @Test("Clears today's streak display after a missed day but carries yesterday's grace")
    func readingDayStreakGrace() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let now = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 16, hour: 12)))
        let books = [book(id: "a", status: .reading, wordCount: 10_000)]
        let firstMs = Int64((try date(2026, 12, 14, 9).timeIntervalSince1970 * 1000).rounded())
        let secondMs = Int64((try date(2026, 12, 15, 9).timeIntervalSince1970 * 1000).rounded())
        let sessions = [
            ReadingSession(bookId: "a", startedAtMs: firstMs, endedAtMs: firstMs + 300_000, activeSeconds: 300, progressionRead: 0.1, startProgression: 0, endProgression: 0.1, deviceId: "d", createdAtMs: firstMs),
            ReadingSession(bookId: "a", startedAtMs: secondMs, endedAtMs: secondMs + 240_000, activeSeconds: 240, progressionRead: 0.1, startProgression: 0, endProgression: 0.1, deviceId: "d", createdAtMs: secondMs),
        ]
        let stats = ReadingStatsCalculator.calculate(
            books: books,
            readingSessions: sessions,
            now: now,
            calendar: calendar
        )
        #expect(stats.todayReadSeconds == 0)
        #expect(stats.currentReadingDayStreak == 2)
        #expect(stats.longestReadingDayStreak == 2)
        #expect(stats.last30DaysReadSeconds[29] == 0)
        #expect(stats.last30DaysReadSeconds[28] == 240)
        #expect(stats.last30DaysReadSeconds[27] == 300)
    }

    @Test("Reading days need sixty seconds across all sessions that day")
    func readingDayThreshold() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let now = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 15, hour: 20)))
        let day = try date(2026, 12, 15, 8)
        let ms = Int64((day.timeIntervalSince1970 * 1000).rounded())
        let sessions = [
            ReadingSession(bookId: "a", startedAtMs: ms, endedAtMs: ms + 30_000, activeSeconds: 30, progressionRead: 0, startProgression: 0, endProgression: 0, deviceId: "d", createdAtMs: ms),
            ReadingSession(bookId: "a", startedAtMs: ms + 3_600_000, endedAtMs: ms + 3_630_000, activeSeconds: 30, progressionRead: 0, startProgression: 0, endProgression: 0, deviceId: "d", createdAtMs: ms + 3_600_000),
        ]
        let stats = ReadingStatsCalculator.calculate(
            books: [book(id: "a", status: .reading)],
            readingSessions: sessions,
            now: now,
            calendar: calendar
        )
        #expect(stats.todayReadSeconds == 60)
        #expect(stats.currentReadingDayStreak == 1)
    }

    @Test("Day buckets follow the local calendar around the UTC year boundary")
    func localTimeZoneAttribution() throws {
        var local = Calendar(identifier: .gregorian)
        local.timeZone = try #require(TimeZone(identifier: "America/New_York"))
        let now = try #require(local.date(from: DateComponents(year: 2026, month: 1, day: 1, hour: 12)))
        let sessionUTC = try #require(ISO8601DateFormatter().date(from: "2026-01-01T02:00:00Z"))
        let ms = Int64((sessionUTC.timeIntervalSince1970 * 1000).rounded())
        let session = ReadingSession(
            bookId: "a",
            startedAtMs: ms,
            endedAtMs: ms + 120_000,
            activeSeconds: 120,
            progressionRead: 0.5,
            startProgression: 0,
            endProgression: 0.5,
            deviceId: "d",
            createdAtMs: ms
        )
        let stats = ReadingStatsCalculator.calculate(
            books: [book(id: "a", status: .reading, wordCount: 1_000)],
            readingSessions: [session],
            now: now,
            calendar: local
        )
        #expect(stats.readSecondsAllTime == 120)
        #expect(stats.readSecondsThisYear == 0)
        #expect(stats.wordsReadAllTime == 500)
        #expect(stats.wordsReadThisYear == 0)
        #expect(stats.todayReadSeconds == 0)
        #expect(stats.currentYearMonthlyReadSeconds == Array(repeating: 0, count: 12))
        #expect(stats.last30DaysReadSeconds[28] == 120)
        #expect(stats.last30DaysReadSeconds[29] == 0)
    }

    @Test("Explicit placeholder count overrides books lacking placeholder rows")
    func placeholderCountOverride() {
        let stats = ReadingStatsCalculator.calculate(
            books: [book(id: "a", status: .reading)],
            placeholderCount: 3
        )
        #expect(stats.placeholderBooks == 3)
        let cleared = ReadingStatsCalculator.calculate(
            books: [book(id: "a", status: .reading, placeholder: true)],
            placeholderCount: 0
        )
        #expect(cleared.placeholderBooks == 0)
    }

    @Test("Available years are descending, deduplicated and include the current year")
    func availableYears() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let now = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 15, hour: 12)))
        let books = [
            book(id: "a", status: .finished, dateRead: "2026-12-01"),
            book(id: "b", status: .finished, dateRead: "2025-03-10"),
            book(id: "c", status: .finished, dateRead: "2025-09-10"),
            book(id: "d", status: .finished, dateRead: "2022-01-05"),
        ]
        let active2024Ms = Int64((try date(2024, 5, 1, 9).timeIntervalSince1970 * 1000).rounded())
        let inactive2023Ms = Int64((try date(2023, 5, 1, 9).timeIntervalSince1970 * 1000).rounded())
        let sessions = [
            ReadingSession(bookId: "a", startedAtMs: active2024Ms, endedAtMs: active2024Ms + 120_000, activeSeconds: 120, progressionRead: 0.1, startProgression: 0, endProgression: 0.1, deviceId: "d", createdAtMs: active2024Ms),
            ReadingSession(bookId: "a", startedAtMs: inactive2023Ms, endedAtMs: inactive2023Ms, activeSeconds: 0, progressionRead: 0.1, startProgression: 0, endProgression: 0.1, deviceId: "d", createdAtMs: inactive2023Ms),
        ]

        let stats = ReadingStatsCalculator.calculate(
            books: books,
            readingSessions: sessions,
            now: now,
            calendar: calendar
        )
        #expect(stats.selectedYear == 2026)
        #expect(stats.availableYears == [2026, 2025, 2024, 2022])

        let empty = ReadingStatsCalculator.calculate(books: [], now: now, calendar: calendar)
        #expect(empty.selectedYear == 2026)
        #expect(empty.availableYears == [2026])
    }

    @Test("Target year isolates yearly totals while today and streaks stay anchored to now")
    func targetYearIsolation() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let now = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 15, hour: 12)))

        let books = [
            book(id: "a", status: .finished, dateRead: "2026-12-01", wordCount: 100_000),
            book(id: "b", status: .finished, dateRead: "2025-06-10", wordCount: 60_000),
            book(id: "c", status: .finished, dateRead: "2026-11-10", wordCount: 40_000),
            book(id: "d", status: .reading, wordCount: 20_000),
        ]

        func session(
            _ bookID: String,
            _ start: Date,
            seconds: Int,
            read: Double,
            id: String = UUID().uuidString
        ) -> ReadingSession {
            let ms = Int64((start.timeIntervalSince1970 * 1000).rounded())
            return ReadingSession(
                id: id,
                bookId: bookID,
                startedAtMs: ms,
                endedAtMs: ms + Int64(seconds) * 1000,
                activeSeconds: seconds,
                progressionRead: read,
                startProgression: 0,
                endProgression: read,
                deviceId: "device-test",
                createdAtMs: ms
            )
        }

        let sessions = [
            session("a", try date(2026, 12, 14, 9), seconds: 300, read: 0.1),
            session("a", try date(2026, 12, 15, 8), seconds: 240, read: 0.2),
            session("b", try date(2025, 6, 15, 9), seconds: 450, read: 0.5),
            session("b", try date(2025, 12, 1, 9), seconds: 600, read: 0.1),
            session("d", try date(2024, 1, 1, 9), seconds: 100, read: 0.1),
        ]

        let current = ReadingStatsCalculator.calculate(
            books: books,
            readingSessions: sessions,
            now: now,
            calendar: calendar
        )
        #expect(current.selectedYear == 2026)
        #expect(current.availableYears == [2026, 2025, 2024])
        #expect(current.finishedThisYear == 2)
        #expect(current.currentYearMonthly == [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 1])
        #expect(current.readSecondsThisYear == 540)
        #expect(current.wordsReadThisYear == 30_000)
        #expect(current.sessionsThisYear == 2)
        #expect(current.currentYearMonthlyReadSeconds == [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 540])
        #expect(current.todayReadSeconds == 240)
        #expect(current.currentReadingDayStreak == 2)
        #expect(current.longestReadingDayStreak == 2)
        #expect(current.finishedThisMonth == 1)
        #expect(current.currentStreakMonths == 2)
        #expect(current.longestStreakMonths == 2)

        let past = ReadingStatsCalculator.calculate(
            books: books,
            readingSessions: sessions,
            targetYear: 2025,
            now: now,
            calendar: calendar
        )
        #expect(past.selectedYear == 2025)
        #expect(past.availableYears == [2026, 2025, 2024])
        #expect(past.finishedThisYear == 1)
        #expect(past.currentYearMonthly == [0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0])
        #expect(past.readSecondsThisYear == 1_050)
        #expect(past.wordsReadThisYear == 36_000)
        #expect(past.sessionsThisYear == 2)
        #expect(past.currentYearMonthlyReadSeconds == [0, 0, 0, 0, 0, 450, 0, 0, 0, 0, 0, 600])
        #expect(past.finishedThisMonth == current.finishedThisMonth)
        #expect(past.todayReadSeconds == current.todayReadSeconds)
        #expect(past.currentReadingDayStreak == current.currentReadingDayStreak)
        #expect(past.longestReadingDayStreak == current.longestReadingDayStreak)
        #expect(past.currentStreakMonths == current.currentStreakMonths)
        #expect(past.longestStreakMonths == current.longestStreakMonths)
        #expect(past.last30DaysReadSeconds == current.last30DaysReadSeconds)
    }
}
