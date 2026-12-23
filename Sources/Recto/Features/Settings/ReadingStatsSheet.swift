import SwiftUI
import RectoCore

struct ReadingStatsSheet: View {
    @Environment(AppModel.self) private var appModel
    @Environment(\.dismiss) private var dismiss

    @State private var stats: ReadingStats?
    @State private var loadFailed = false

    private var calendar: Calendar { Calendar.current }

    private var currentYear: Int {
        calendar.component(.year, from: Date())
    }

    private var dailyGoal: DailyReadingGoal {
        appModel.defaults.dailyReadingGoal
    }

    var body: some View {
        ZStack {
            RectoColors.bgPrimary.ignoresSafeArea()
            VStack(spacing: 0) {
                SheetHeader(
                    title: "Reading Stats",
                    subtitle: "Year in Review · \(currentYear)",
                    onClose: { dismiss() }
                )
                if let stats {
                    content(stats)
                } else if loadFailed {
                    EmptyStateMessage(
                        headline: "Stats unavailable.",
                        message: "Recto couldn’t read your library right now."
                    )
                    Spacer()
                } else {
                    ProgressView()
                        .controlSize(.regular)
                        .padding(.top, 48)
                    Spacer()
                }
            }
        }
        .task {
            await load()
        }
    }

    @MainActor
    private func load() async {
        do {
            let repo = appModel.container.bookRepo
            async let booksTask = repo.allBooks()
            async let sessionsTask = repo.allReadingSessions()
            async let placeholdersTask = repo.countPlaceholderBooks()
            let (books, sessions, placeholders) = try await (booksTask, sessionsTask, placeholdersTask)
            stats = ReadingStatsCalculator.calculate(
                books: books,
                readingSessions: sessions,
                placeholderCount: placeholders
            )
            loadFailed = false
        } catch {
            loadFailed = true
        }
    }

    private func content(_ stats: ReadingStats) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: RectoSpacing.lg) {
                summaryGrid(stats)
                recentActivityCard(stats)
                if stats.readSecondsThisYear > 0 {
                    panel {
                        VStack(alignment: .leading, spacing: RectoSpacing.sm) {
                            SectionLabel(title: "Reading time each month · \(currentYear)")
                            monthlyChart(stats.currentYearMonthlyReadSeconds) { seconds in
                                ReadingDurationFormatter.spoken(seconds)
                            }
                            .frame(height: 148)
                        }
                    }
                }
                panel {
                    VStack(alignment: .leading, spacing: RectoSpacing.sm) {
                        SectionLabel(title: "Finished each month · \(currentYear)")
                        monthlyChart(stats.currentYearMonthly) { count in
                            "\(count) \(count == 1 ? "book" : "books")"
                        }
                        .frame(height: 148)
                    }
                }
                activityAllTimeCard(stats)
                libraryAllTimeCard(stats)
                if !stats.finishesByYear.isEmpty {
                    byYearCard(stats)
                }
            }
            .padding(.horizontal, RectoSpacing.md)
            .padding(.top, RectoSpacing.xs)
            .padding(.bottom, RectoSpacing.xxl)
        }
    }

    private func summaryGrid(_ stats: ReadingStats) -> some View {
        LazyVGrid(
            columns: [GridItem(.flexible(), spacing: RectoSpacing.sm), GridItem(.flexible(), spacing: RectoSpacing.sm)],
            spacing: RectoSpacing.sm
        ) {
            statCard(
                label: "Read in \(currentYear)",
                value: ReadingDurationFormatter.compact(stats.readSecondsThisYear),
                detail: goalDetail(stats)
            )
            statCard(
                label: "Reading streak",
                value: "\(stats.currentReadingDayStreak) \(dayLabel(stats.currentReadingDayStreak))",
                detail: "Longest \(stats.longestReadingDayStreak) \(dayLabel(stats.longestReadingDayStreak))"
            )
            statCard(
                label: "Words read in \(currentYear)",
                value: compactWords(stats.wordsReadThisYear),
                detail: "\(stats.sessionsThisYear) \(stats.sessionsThisYear == 1 ? "session" : "sessions")"
            )
            statCard(
                label: "Finished in \(currentYear)",
                value: "\(stats.finishedThisYear)",
                detail: "\(stats.finishedThisMonth) this month"
            )
            statCard(
                label: "Average Rating",
                value: stats.averageRating.map { String(format: "%.1f / 5", $0) } ?? "—",
                detail: "\(stats.ratedBooks) rated"
            )
            statCard(
                label: "Currently Reading",
                value: "\(stats.readingBooks)",
                detail: "\(stats.unreadBooks) up next"
            )
        }
    }

    private func goalDetail(_ stats: ReadingStats) -> String {
        if dailyGoal == .off {
            return "Today \(ReadingDurationFormatter.compact(stats.todayReadSeconds))"
        }
        let goalSeconds = dailyGoal.seconds
        let progress = min(Double(stats.todayReadSeconds) / Double(max(goalSeconds, 1)), 1)
        let percent = Int((progress * 100).rounded())
        return "Today \(ReadingDurationFormatter.compact(stats.todayReadSeconds)) of \(ReadingDurationFormatter.compact(goalSeconds)) · \(percent)%"
    }

    private func dayLabel(_ count: Int) -> String {
        count == 1 ? "day" : "days"
    }

    private func recentActivityCard(_ stats: ReadingStats) -> some View {
        panel {
            VStack(alignment: .leading, spacing: RectoSpacing.sm) {
                HStack(alignment: .firstTextBaseline) {
                    SectionLabel(title: "Last 30 days")
                    Spacer()
                    Text("Today \(ReadingDurationFormatter.compact(stats.todayReadSeconds))")
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(RectoColors.textSecondary)
                }
                if stats.sessionsAllTime == 0 {
                    Text("Time read is tracked locally while you read in Recto. Stats fill in after your first session.")
                        .font(.footnote)
                        .foregroundStyle(RectoColors.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    recentBars(stats.last30DaysReadSeconds)
                    let today = calendar.startOfDay(for: Date())
                    let oldest = calendar.date(byAdding: .day, value: -29, to: today) ?? today
                    HStack {
                        Text(dayLabel(for: oldest))
                        Spacer()
                        Text("Today")
                    }
                    .font(.caption2)
                    .foregroundStyle(RectoColors.textSecondary)
                }
            }
        }
    }

    private func recentBars(_ values: [Int]) -> some View {
        let maxValue = max(values.max() ?? 0, 1)
        let today = calendar.startOfDay(for: Date())
        return HStack(alignment: .bottom, spacing: 4) {
            ForEach(Array(values.enumerated()), id: \.offset) { index, seconds in
                let daysAgo = max(values.count - 1 - index, 0)
                let date = calendar.date(byAdding: .day, value: -daysAgo, to: today) ?? today
                let isToday = daysAgo == 0
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(barColor(seconds: seconds, isToday: isToday))
                    .frame(maxWidth: .infinity)
                    .frame(height: max(CGFloat(seconds) / CGFloat(maxValue) * 44, seconds > 0 ? 4 : 2))
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(isToday ? "Today, " : "")\(dayLabel(for: date)): \(ReadingDurationFormatter.spoken(seconds))")
            }
        }
        .frame(height: 48, alignment: .bottom)
    }

    private func barColor(seconds: Int, isToday: Bool) -> Color {
        if seconds > 0 { return RectoColors.accent }
        return isToday ? RectoColors.textSecondary.opacity(0.35) : RectoColors.bgSubtle
    }

    private func dayLabel(for date: Date) -> String {
        let parts = calendar.dateComponents([.month, .day], from: date)
        let monthIndex = min(max((parts.month ?? 1) - 1, 0), calendar.monthSymbols.count - 1)
        return "\(calendar.monthSymbols[monthIndex]) \(parts.day ?? 1)"
    }

    private func activityAllTimeCard(_ stats: ReadingStats) -> some View {
        VStack(alignment: .leading, spacing: RectoSpacing.xs) {
            SectionLabel(title: "Reading Activity")
            infoRow("Time read", value: ReadingDurationFormatter.compact(stats.readSecondsAllTime))
            infoRow("Sessions", value: "\(stats.sessionsAllTime)")
            infoRow("Average session", value: ReadingDurationFormatter.compact(stats.averageSessionSeconds))
            if stats.longestSessionSeconds > 0 {
                let duration = ReadingDurationFormatter.compact(stats.longestSessionSeconds)
                let value = stats.longestSessionBookTitle.map { "\(duration) · \($0)" } ?? duration
                infoRow("Longest session", value: value)
            }
            infoRow("Words read", value: compactWords(stats.wordsReadAllTime))
            infoRow(
                "Reading streak",
                value: "\(stats.currentReadingDayStreak) \(dayLabel(stats.currentReadingDayStreak))"
            )
            infoRow(
                "Longest reading streak",
                value: "\(stats.longestReadingDayStreak) \(dayLabel(stats.longestReadingDayStreak))"
            )
            infoRow("Books with tracked time", value: "\(stats.trackedBooks)")
        }
        .padding(.horizontal, RectoSpacing.md)
        .padding(.vertical, RectoSpacing.xs)
        .background(RectoColors.bgElevated)
        .clipShape(RoundedRectangle(cornerRadius: RectoRadius.sheet, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: RectoRadius.sheet, style: .continuous)
                .strokeBorder(RectoColors.hairline, lineWidth: 0.5)
        )
    }

    private func libraryAllTimeCard(_ stats: ReadingStats) -> some View {
        VStack(alignment: .leading, spacing: RectoSpacing.xs) {
            SectionLabel(title: "All Time")
            infoRow("Books finished", value: "\(stats.finishedBooks)")
            infoRow("Finished words", value: compactWords(stats.finishedWords))
            infoRow("Total library words", value: compactWords(stats.totalWords))
            infoRow(
                "Finish streak",
                value: "\(stats.currentStreakMonths) \(stats.currentStreakMonths == 1 ? "month" : "months")"
            )
            infoRow(
                "Longest finish streak",
                value: "\(stats.longestStreakMonths) \(stats.longestStreakMonths == 1 ? "month" : "months")"
            )
            if let title = stats.longestFinishedTitle {
                infoRow("Longest finished book", value: "\(title) · \(compactWords(stats.longestFinishedWords))")
            }
            if stats.placeholderBooks > 0 {
                infoRow("Want-to-read placeholders", value: "\(stats.placeholderBooks)")
            }
        }
        .padding(.horizontal, RectoSpacing.md)
        .padding(.vertical, RectoSpacing.xs)
        .background(RectoColors.bgElevated)
        .clipShape(RoundedRectangle(cornerRadius: RectoRadius.sheet, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: RectoRadius.sheet, style: .continuous)
                .strokeBorder(RectoColors.hairline, lineWidth: 0.5)
        )
    }

    private func byYearCard(_ stats: ReadingStats) -> some View {
        VStack(alignment: .leading, spacing: RectoSpacing.xs) {
            SectionLabel(title: "By Year")
            ForEach(stats.finishesByYear.keys.sorted(by: >), id: \.self) { year in
                infoRow(
                    "\(year)",
                    value: "\(stats.finishesByYear[year] ?? 0) \(stats.finishesByYear[year] == 1 ? "book" : "books")"
                )
            }
        }
        .padding(.horizontal, RectoSpacing.md)
        .padding(.vertical, RectoSpacing.xs)
        .background(RectoColors.bgElevated)
        .clipShape(RoundedRectangle(cornerRadius: RectoRadius.sheet, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: RectoRadius.sheet, style: .continuous)
                .strokeBorder(RectoColors.hairline, lineWidth: 0.5)
        )
    }

    private func panel<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        content()
            .padding(RectoSpacing.md)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RectoColors.bgElevated)
            .clipShape(RoundedRectangle(cornerRadius: RectoRadius.sheet, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: RectoRadius.sheet, style: .continuous)
                    .strokeBorder(RectoColors.hairline, lineWidth: 0.5)
            )
    }

    private func statCard(label: String, value: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.caption)
                .foregroundStyle(RectoColors.textSecondary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            Text(value)
                .font(RectoType.readingSerif(24, weight: .semibold, relativeTo: .title2))
                .monospacedDigit()
                .foregroundStyle(RectoColors.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.65)
            Text(detail)
                .font(.caption)
                .foregroundStyle(RectoColors.textSecondary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(RectoSpacing.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RectoColors.bgElevated)
        .clipShape(RoundedRectangle(cornerRadius: RectoRadius.sheet, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: RectoRadius.sheet, style: .continuous)
                .strokeBorder(RectoColors.hairline, lineWidth: 0.5)
        )
        .accessibilityElement(children: .combine)
    }

    private func monthlyChart(_ values: [Int], valueLabel: @escaping (Int) -> String) -> some View {
        let maxValue = max(values.max() ?? 0, 1)
        let symbols = calendar.shortMonthSymbols
        return HStack(alignment: .bottom, spacing: 6) {
            ForEach(Array(values.enumerated()), id: \.offset) { index, count in
                VStack(spacing: 6) {
                    Spacer(minLength: 0)
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .fill(count > 0 ? RectoColors.accent : RectoColors.bgSubtle)
                        .frame(height: max(CGFloat(count) / CGFloat(maxValue) * 104, count > 0 ? 5 : 2))
                    Text(String(symbols[index].prefix(1)))
                        .font(.caption2.weight(count > 0 ? .semibold : .regular))
                        .foregroundStyle(count > 0 ? RectoColors.textPrimary : RectoColors.textSecondary)
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(symbols[index]): \(valueLabel(count))")
            }
        }
    }

    private func infoRow(_ label: String, value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: RectoSpacing.sm) {
            Text(label)
                .font(.subheadline)
                .foregroundStyle(RectoColors.textSecondary)
            Spacer(minLength: 12)
            Text(value)
                .font(.subheadline.weight(.medium))
                .monospacedDigit()
                .foregroundStyle(RectoColors.textPrimary)
                .multilineTextAlignment(.trailing)
        }
        .padding(.vertical, 10)
        .accessibilityElement(children: .combine)
    }

    private func compactWords(_ count: Int) -> String {
        if count >= 1_000_000 { return String(format: "%.1fM", Double(count) / 1_000_000) }
        if count >= 1_000 { return "\(Int((Double(count) / 1_000).rounded()))k" }
        return "\(count)"
    }
}
