import Foundation

/// Purely local reading statistics derived from stored book history and
/// foreground reading sessions. No network or telemetry is involved.
public struct ReadingStats: Equatable, Sendable {
    public let totalBooks: Int
    public let finishedBooks: Int
    public let readingBooks: Int
    public let unreadBooks: Int
    public let placeholderBooks: Int
    public let ratedBooks: Int
    public let averageRating: Double?
    public let totalWords: Int
    public let finishedWords: Int
    public let finishedThisYear: Int
    public let finishedThisMonth: Int
    public let currentStreakMonths: Int
    public let longestStreakMonths: Int
    public let finishesByYear: [Int: Int]
    public let currentYearMonthly: [Int]
    public let longestFinishedTitle: String?
    public let longestFinishedWords: Int
    public let readSecondsAllTime: Int
    public let readSecondsThisYear: Int
    public let todayReadSeconds: Int
    public let wordsReadAllTime: Int
    public let wordsReadThisYear: Int
    public let sessionsAllTime: Int
    public let sessionsThisYear: Int
    public let averageSessionSeconds: Int
    public let longestSessionSeconds: Int
    public let longestSessionBookTitle: String?
    public let currentReadingDayStreak: Int
    public let longestReadingDayStreak: Int
    public let trackedBooks: Int
    public let currentYearMonthlyReadSeconds: [Int]
    public let last30DaysReadSeconds: [Int]
    public let selectedYear: Int
    public let availableYears: [Int]

    public init(
        totalBooks: Int = 0,
        finishedBooks: Int = 0,
        readingBooks: Int = 0,
        unreadBooks: Int = 0,
        placeholderBooks: Int = 0,
        ratedBooks: Int = 0,
        averageRating: Double? = nil,
        totalWords: Int = 0,
        finishedWords: Int = 0,
        finishedThisYear: Int = 0,
        finishedThisMonth: Int = 0,
        currentStreakMonths: Int = 0,
        longestStreakMonths: Int = 0,
        finishesByYear: [Int: Int] = [:],
        currentYearMonthly: [Int] = Array(repeating: 0, count: 12),
        longestFinishedTitle: String? = nil,
        longestFinishedWords: Int = 0,
        readSecondsAllTime: Int = 0,
        readSecondsThisYear: Int = 0,
        todayReadSeconds: Int = 0,
        wordsReadAllTime: Int = 0,
        wordsReadThisYear: Int = 0,
        sessionsAllTime: Int = 0,
        sessionsThisYear: Int = 0,
        averageSessionSeconds: Int = 0,
        longestSessionSeconds: Int = 0,
        longestSessionBookTitle: String? = nil,
        currentReadingDayStreak: Int = 0,
        longestReadingDayStreak: Int = 0,
        trackedBooks: Int = 0,
        currentYearMonthlyReadSeconds: [Int] = Array(repeating: 0, count: 12),
        last30DaysReadSeconds: [Int] = Array(repeating: 0, count: 30),
        selectedYear: Int = Calendar.current.component(.year, from: Date()),
        availableYears: [Int] = []
    ) {
        self.totalBooks = totalBooks
        self.finishedBooks = finishedBooks
        self.readingBooks = readingBooks
        self.unreadBooks = unreadBooks
        self.placeholderBooks = placeholderBooks
        self.ratedBooks = ratedBooks
        self.averageRating = averageRating
        self.totalWords = totalWords
        self.finishedWords = finishedWords
        self.finishedThisYear = finishedThisYear
        self.finishedThisMonth = finishedThisMonth
        self.currentStreakMonths = currentStreakMonths
        self.longestStreakMonths = longestStreakMonths
        self.finishesByYear = finishesByYear
        self.currentYearMonthly = currentYearMonthly
        self.longestFinishedTitle = longestFinishedTitle
        self.longestFinishedWords = longestFinishedWords
        self.readSecondsAllTime = readSecondsAllTime
        self.readSecondsThisYear = readSecondsThisYear
        self.todayReadSeconds = todayReadSeconds
        self.wordsReadAllTime = wordsReadAllTime
        self.wordsReadThisYear = wordsReadThisYear
        self.sessionsAllTime = sessionsAllTime
        self.sessionsThisYear = sessionsThisYear
        self.averageSessionSeconds = averageSessionSeconds
        self.longestSessionSeconds = longestSessionSeconds
        self.longestSessionBookTitle = longestSessionBookTitle
        self.currentReadingDayStreak = currentReadingDayStreak
        self.longestReadingDayStreak = longestReadingDayStreak
        self.trackedBooks = trackedBooks
        self.currentYearMonthlyReadSeconds = currentYearMonthlyReadSeconds
        self.last30DaysReadSeconds = last30DaysReadSeconds
        self.selectedYear = selectedYear
        self.availableYears = availableYears
    }

    public static let empty = ReadingStats()
}

public enum ReadingStatsCalculator {
    public static func calculate(
        books: [Book],
        readingSessions: [ReadingSession] = [],
        placeholderCount: Int? = nil,
        targetYear: Int? = nil,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> ReadingStats {
        let totalBooks = books.count
        let finishedBooks = books.filter { $0.status == .finished }.count
        let readingBooks = books.filter { $0.status == .reading }.count
        let unreadBooks = books.filter { $0.status == .unread }.count
        let placeholderBooks = placeholderCount ?? books.filter(\.isPlaceholderEntry).count

        let ratings = books.compactMap(\.rating).filter { (1...5).contains($0) }
        let averageRating = ratings.isEmpty
            ? nil
            : Double(ratings.reduce(0, +)) / Double(ratings.count)

        let totalWords = books.reduce(0) { $0 + max($1.wordCount ?? 0, 0) }
        let finishedWithWords = books.filter { $0.status == .finished }
        let finishedWords = finishedWithWords.reduce(0) { $0 + max($1.wordCount ?? 0, 0) }
        let longestFinished = finishedWithWords
            .filter { ($0.wordCount ?? 0) > 0 }
            .max { ($0.wordCount ?? 0) < ($1.wordCount ?? 0) }

        let currentYear = calendar.component(.year, from: now)
        let currentMonth = calendar.component(.month, from: now)
        let resolvedYear = targetYear ?? currentYear
        var finishedByMonth: [Int: Int] = [:]
        var finishMonths = Set<Int>()
        var finishesByYear: [Int: Int] = [:]
        var currentYearMonthly = Array(repeating: 0, count: 12)
        var availableYears: Set<Int> = [currentYear]

        for book in books {
            guard let raw = book.dateRead, let normalized = GoodreadsHistoryParser.normalizeDate(raw) else {
                continue
            }
            let parts = normalized.split(separator: "-").compactMap { Int($0) }
            guard parts.count == 3, (1...12).contains(parts[1]) else { continue }
            let year = parts[0]
            let month = parts[1]
            finishesByYear[year, default: 0] += 1
            finishMonths.insert(year * 12 + (month - 1))
            availableYears.insert(year)
            if year == currentYear {
                finishedByMonth[month, default: 0] += 1
            }
            if year == resolvedYear {
                currentYearMonthly[month - 1] += 1
            }
        }

        let nowKey = currentYear * 12 + (currentMonth - 1)
        var streakStart: Int?
        if finishMonths.contains(nowKey) {
            streakStart = nowKey
        } else if finishMonths.contains(nowKey - 1) {
            streakStart = nowKey - 1
        }
        var currentStreak = 0
        if var cursor = streakStart {
            while finishMonths.contains(cursor) {
                currentStreak += 1
                cursor -= 1
            }
        }

        var longestStreak = 0
        var run = 0
        var previous: Int?
        for key in finishMonths.sorted() {
            if let previous, key == previous + 1 {
                run += 1
            } else {
                run = 1
            }
            longestStreak = max(longestStreak, run)
            previous = key
        }

        let activity = calculateActivity(
            books: books,
            sessions: readingSessions,
            targetYear: resolvedYear,
            now: now,
            calendar: calendar
        )

        let allAvailableYears = availableYears
            .union(activity.activeYears)
            .sorted(by: >)

        return ReadingStats(
            totalBooks: totalBooks,
            finishedBooks: finishedBooks,
            readingBooks: readingBooks,
            unreadBooks: unreadBooks,
            placeholderBooks: placeholderBooks,
            ratedBooks: ratings.count,
            averageRating: averageRating,
            totalWords: totalWords,
            finishedWords: finishedWords,
            finishedThisYear: currentYearMonthly.reduce(0, +),
            finishedThisMonth: finishedByMonth[currentMonth] ?? 0,
            currentStreakMonths: currentStreak,
            longestStreakMonths: longestStreak,
            finishesByYear: finishesByYear,
            currentYearMonthly: currentYearMonthly,
            longestFinishedTitle: longestFinished?.title,
            longestFinishedWords: longestFinished?.wordCount ?? 0,
            readSecondsAllTime: activity.readSecondsAllTime,
            readSecondsThisYear: activity.readSecondsThisYear,
            todayReadSeconds: activity.todayReadSeconds,
            wordsReadAllTime: activity.wordsReadAllTime,
            wordsReadThisYear: activity.wordsReadThisYear,
            sessionsAllTime: activity.sessionsAllTime,
            sessionsThisYear: activity.sessionsThisYear,
            averageSessionSeconds: activity.averageSessionSeconds,
            longestSessionSeconds: activity.longestSessionSeconds,
            longestSessionBookTitle: activity.longestSessionBookTitle,
            currentReadingDayStreak: activity.currentReadingDayStreak,
            longestReadingDayStreak: activity.longestReadingDayStreak,
            trackedBooks: activity.trackedBooks,
            currentYearMonthlyReadSeconds: activity.currentYearMonthlyReadSeconds,
            last30DaysReadSeconds: activity.last30DaysReadSeconds,
            selectedYear: resolvedYear,
            availableYears: allAvailableYears
        )
    }

    private struct ActivityTotals {
        let readSecondsAllTime: Int
        let readSecondsThisYear: Int
        let todayReadSeconds: Int
        let wordsReadAllTime: Int
        let wordsReadThisYear: Int
        let sessionsAllTime: Int
        let sessionsThisYear: Int
        let averageSessionSeconds: Int
        let longestSessionSeconds: Int
        let longestSessionBookTitle: String?
        let currentReadingDayStreak: Int
        let longestReadingDayStreak: Int
        let trackedBooks: Int
        let currentYearMonthlyReadSeconds: [Int]
        let last30DaysReadSeconds: [Int]
        let activeYears: Set<Int>
    }

    private static func calculateActivity(
        books: [Book],
        sessions: [ReadingSession],
        targetYear: Int,
        now: Date,
        calendar: Calendar
    ) -> ActivityTotals {
        var wordCountByBook: [String: Int] = [:]
        var titleByBook: [String: String] = [:]
        for book in books {
            wordCountByBook[book.id] = max(book.wordCount ?? 0, 0)
            titleByBook[book.id] = book.title
        }

        let todayStart = calendar.startOfDay(for: now)
        var totalSeconds = 0
        var yearSeconds = 0
        var wordsAllTime = 0
        var wordsThisYear = 0
        var sessionsAllTime = 0
        var sessionsThisYear = 0
        var longestSessionSeconds = 0
        var longestSessionBookTitle: String?
        var trackedBookIDs = Set<String>()
        var secondsByDay: [Date: Int] = [:]
        var monthlyReadSeconds = Array(repeating: 0, count: 12)
        var activeYears = Set<Int>()

        for session in sessions {
            let seconds = max(session.activeSeconds, 0)
            guard seconds > 0 else { continue }
            let startedAt = Date(timeIntervalSince1970: Double(session.startedAtMs) / 1000)
            let year = calendar.component(.year, from: startedAt)
            let month = calendar.component(.month, from: startedAt)
            let day = calendar.startOfDay(for: startedAt)
            let wordCount = wordCountByBook[session.bookId] ?? 0
            let progressionRead = min(max(session.progressionRead, 0), 1)
            let words = Int((progressionRead * Double(wordCount)).rounded())

            totalSeconds += seconds
            wordsAllTime += words
            sessionsAllTime += 1
            trackedBookIDs.insert(session.bookId)
            secondsByDay[day, default: 0] += seconds
            activeYears.insert(year)

            if seconds > longestSessionSeconds {
                longestSessionSeconds = seconds
                longestSessionBookTitle = titleByBook[session.bookId]
            }

            if year == targetYear {
                yearSeconds += seconds
                wordsThisYear += words
                sessionsThisYear += 1
                if (1...12).contains(month) {
                    monthlyReadSeconds[month - 1] += seconds
                }
            }
        }

        let threshold = ReadingActivityPolicy.readingDayThresholdSeconds
        let readingDays = Set(secondsByDay.filter { $0.value >= threshold }.keys)

        let todayMet = secondsByDay[todayStart, default: 0] >= threshold
        var cursor = todayMet ? todayStart : calendar.date(byAdding: .day, value: -1, to: todayStart)
        var currentDayStreak = 0
        while let day = cursor, secondsByDay[day, default: 0] >= threshold {
            currentDayStreak += 1
            cursor = calendar.date(byAdding: .day, value: -1, to: day)
        }

        var longestDayStreak = 0
        var dayRun = 0
        var previousDay: Date?
        for day in readingDays.sorted() {
            if let previousDay,
               let nextDay = calendar.date(byAdding: .day, value: 1, to: previousDay),
               calendar.isDate(nextDay, inSameDayAs: day) {
                dayRun += 1
            } else {
                dayRun = 1
            }
            longestDayStreak = max(longestDayStreak, dayRun)
            previousDay = day
        }

        var last30Days: [Int] = []
        last30Days.reserveCapacity(30)
        for offset in stride(from: 29, through: 0, by: -1) {
            let day = calendar.date(byAdding: .day, value: -offset, to: todayStart)
            last30Days.append(day.map { secondsByDay[$0, default: 0] } ?? 0)
        }

        let averageSessionSeconds = sessionsAllTime == 0
            ? 0
            : Int((Double(totalSeconds) / Double(sessionsAllTime)).rounded())

        return ActivityTotals(
            readSecondsAllTime: totalSeconds,
            readSecondsThisYear: yearSeconds,
            todayReadSeconds: secondsByDay[todayStart, default: 0],
            wordsReadAllTime: wordsAllTime,
            wordsReadThisYear: wordsThisYear,
            sessionsAllTime: sessionsAllTime,
            sessionsThisYear: sessionsThisYear,
            averageSessionSeconds: averageSessionSeconds,
            longestSessionSeconds: longestSessionSeconds,
            longestSessionBookTitle: longestSessionBookTitle,
            currentReadingDayStreak: currentDayStreak,
            longestReadingDayStreak: longestDayStreak,
            trackedBooks: trackedBookIDs.count,
            currentYearMonthlyReadSeconds: monthlyReadSeconds,
            last30DaysReadSeconds: last30Days,
            activeYears: activeYears
        )
    }
}
