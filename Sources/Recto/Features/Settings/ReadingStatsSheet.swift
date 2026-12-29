import SwiftUI
import UIKit
import RectoCore

struct ReadingStatsSheet: View {
    @Environment(AppModel.self) private var appModel
    @Environment(\.dismiss) private var dismiss

    @State private var stats: ReadingStats?
    @State private var loadedBooks: [Book] = []
    @State private var loadedSessions: [ReadingSession] = []
    @State private var loadedPlaceholderCount = 0
    @State private var loadFailed = false
    @State private var showYearInReviewShare = false
    @State private var selectedYear: Int = Calendar.current.component(.year, from: Date())
    @State private var selectedReadMonth: Int?
    @State private var selectedFinishMonth: Int?

    private var calendar: Calendar { Calendar.current }

    private var dailyGoal: DailyReadingGoal {
        appModel.defaults.dailyReadingGoal
    }

    var body: some View {
        ZStack {
            RectoColors.bgPrimary.ignoresSafeArea()
            VStack(spacing: 0) {
                SheetHeader(
                    title: "Reading Stats",
                    subtitle: "Year in Review · \(String(selectedYear))",
                    onClose: { dismiss() }
                )
                if let stats {
                    if stats.availableYears.count > 1 {
                        yearSwitcher(stats.availableYears)
                    }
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
        .sheet(isPresented: $showYearInReviewShare) {
            if let stats {
                YearInReviewShareSheet(
                    stats: stats,
                    shelf: yearInReviewShelf,
                    year: selectedYear,
                    grayscale: appModel.defaults.einkGrayscaleEnabled
                )
                .rectoAppGrayscale()
            }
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
            loadedBooks = books
            loadedSessions = sessions
            loadedPlaceholderCount = placeholders
            stats = ReadingStatsCalculator.calculate(
                books: books,
                readingSessions: sessions,
                placeholderCount: placeholders,
                targetYear: selectedYear
            )
            loadFailed = false
        } catch {
            loadFailed = true
        }
    }

    private func selectYear(_ year: Int) {
        guard year != selectedYear else { return }
        selectedYear = year
        selectedReadMonth = nil
        selectedFinishMonth = nil
        recalculateStats()
    }

    private func recalculateStats() {
        stats = ReadingStatsCalculator.calculate(
            books: loadedBooks,
            readingSessions: loadedSessions,
            placeholderCount: loadedPlaceholderCount,
            targetYear: selectedYear
        )
    }

    private func yearSwitcher(_ years: [Int]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: RectoSpacing.xs) {
                ForEach(years, id: \.self) { year in
                    let isSelected = year == selectedYear
                    Button {
                        selectYear(year)
                    } label: {
                        Text(verbatim: String(year))
                            .font(.subheadline.weight(isSelected ? .semibold : .medium))
                            .monospacedDigit()
                            .foregroundStyle(isSelected ? RectoColors.onAccent : RectoColors.textSecondary)
                            .padding(.horizontal, 14)
                            .frame(height: 34)
                            .background(
                                isSelected ? RectoColors.accent : RectoColors.bgSubtle,
                                in: Capsule(style: .continuous)
                            )
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text(verbatim: "Year \(String(year))"))
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
            .padding(.horizontal, RectoSpacing.md)
        }
    }

    private var yearInReviewShelf: [YearInReviewShelfItem] {
        let finishedThisYear = loadedBooks
            .compactMap { book -> (Book, String)? in
                guard book.status == .finished,
                      let raw = book.dateRead,
                      let normalized = GoodreadsHistoryParser.normalizeDate(raw),
                      normalized.hasPrefix("\(String(selectedYear))-") else { return nil }
                return (book, normalized)
            }
            .sorted { $0.1 > $1.1 }
            .map(\.0)

        let pool: [Book]
        if finishedThisYear.isEmpty {
            pool = loadedBooks
                .filter { !$0.isPlaceholderEntry }
                .sorted { lhs, rhs in
                    let left = lhs.lastOpenedAtMs ?? lhs.updatedAtMs
                    let right = rhs.lastOpenedAtMs ?? rhs.updatedAtMs
                    return left > right
                }
        } else {
            pool = finishedThisYear
        }

        return pool.prefix(4).map { book in
            YearInReviewShelfItem(
                book: book,
                coverURL: appModel.container.fileStore.coverURL(for: book)
            )
        }
    }

    private func content(_ stats: ReadingStats) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: RectoSpacing.lg) {
                summaryGrid(stats)
                shareReviewButton
                recentActivityCard(stats)
                if stats.readSecondsThisYear > 0 {
                    panel {
                        VStack(alignment: .leading, spacing: RectoSpacing.sm) {
                            SectionLabel(title: "Reading time each month · \(String(selectedYear))")
                            monthlyChart(
                                stats.currentYearMonthlyReadSeconds,
                                selection: $selectedReadMonth,
                                valueLabel: { seconds in
                                    ReadingDurationFormatter.spoken(seconds)
                                },
                                readoutLabel: { seconds in
                                    ReadingDurationFormatter.compact(seconds)
                                }
                            )
                        }
                    }
                }
                panel {
                    VStack(alignment: .leading, spacing: RectoSpacing.sm) {
                        SectionLabel(title: "Finished each month · \(String(selectedYear))")
                        monthlyChart(
                            stats.currentYearMonthly,
                            selection: $selectedFinishMonth,
                            valueLabel: { count in
                                "\(count) \(count == 1 ? "book" : "books")"
                            },
                            readoutLabel: { count in
                                "\(count) \(count == 1 ? "book" : "books")"
                            }
                        )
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

    private var shareReviewButton: some View {
        Button {
            showYearInReviewShare = true
        } label: {
            Label("Share \(String(selectedYear)) Review", systemImage: "square.and.arrow.up")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(RectoColors.onAccent)
                .frame(maxWidth: .infinity, minHeight: 46)
                .background(RectoColors.accent, in: Capsule(style: .continuous))
                .contentShape(Capsule(style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Share \(String(selectedYear)) Year in Review")
    }

    private func summaryGrid(_ stats: ReadingStats) -> some View {
        let isCurrentYear = selectedYear == calendar.component(.year, from: Date())
        let activeFinishMonths = stats.currentYearMonthly.filter { $0 > 0 }.count
        return LazyVGrid(
            columns: [GridItem(.flexible(), spacing: RectoSpacing.sm), GridItem(.flexible(), spacing: RectoSpacing.sm)],
            spacing: RectoSpacing.sm
        ) {
            statCard(
                label: "Read in \(String(selectedYear))",
                value: ReadingDurationFormatter.compact(stats.readSecondsThisYear),
                detail: isCurrentYear
                    ? goalDetail(stats)
                    : "\(stats.sessionsThisYear) \(stats.sessionsThisYear == 1 ? "session" : "sessions")",
                progress: isCurrentYear ? dailyGoalProgress(stats) : nil
            )
            statCard(
                label: "Reading streak",
                value: "\(stats.currentReadingDayStreak) \(dayLabel(stats.currentReadingDayStreak))",
                detail: "Longest \(stats.longestReadingDayStreak) \(dayLabel(stats.longestReadingDayStreak))"
            )
            statCard(
                label: "Words read in \(String(selectedYear))",
                value: compactWords(stats.wordsReadThisYear),
                detail: "\(stats.sessionsThisYear) \(stats.sessionsThisYear == 1 ? "session" : "sessions")"
            )
            statCard(
                label: "Finished in \(String(selectedYear))",
                value: "\(stats.finishedThisYear)",
                detail: isCurrentYear
                    ? "\(stats.finishedThisMonth) this month"
                    : "\(activeFinishMonths) active \(activeFinishMonths == 1 ? "month" : "months")"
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

    private func dailyGoalProgress(_ stats: ReadingStats) -> Double? {
        guard dailyGoal.seconds > 0 else { return nil }
        let progress = Double(stats.todayReadSeconds) / Double(dailyGoal.seconds)
        return min(max(progress, 0), 1)
    }

    private func dayLabel(_ count: Int) -> String {
        count == 1 ? "day" : "days"
    }

    private var dailyGoalMenu: some View {
        Menu {
            ForEach(DailyReadingGoal.allCases) { goal in
                Button {
                    appModel.updateDefaults { $0.dailyReadingGoal = goal }
                } label: {
                    if dailyGoal == goal {
                        Label(goal.label, systemImage: "checkmark")
                    } else {
                        Text(goal.label)
                    }
                }
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "target")
                    .font(.system(size: 10, weight: .semibold))
                Text(verbatim: dailyGoalMenuTitle(dailyGoal))
                    .font(.caption.weight(.semibold))
                    .monospacedDigit()
                    .lineLimit(1)
            }
            .foregroundStyle(dailyGoal == .off ? RectoColors.textSecondary : RectoColors.accent)
            .padding(.horizontal, 10)
            .frame(height: 28)
            .background(
                dailyGoal == .off ? RectoColors.bgSubtle : RectoColors.accent.opacity(0.14),
                in: Capsule(style: .continuous)
            )
            .overlay(
                Capsule(style: .continuous)
                    .strokeBorder(
                        dailyGoal == .off ? RectoColors.hairline : RectoColors.accent.opacity(0.4),
                        lineWidth: 0.5
                    )
            )
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Daily reading goal")
        .accessibilityValue(dailyGoal == .off ? "Off" : "\(dailyGoal.minutes) minutes per day")
    }

    private func dailyGoalMenuTitle(_ goal: DailyReadingGoal) -> String {
        goal == .off ? "Goal off" : "\(goal.minutes)m/day"
    }

    private func recentActivityCard(_ stats: ReadingStats) -> some View {
        panel {
            VStack(alignment: .leading, spacing: RectoSpacing.sm) {
                HStack(alignment: .center, spacing: RectoSpacing.xs) {
                    SectionLabel(title: "Last 30 days")
                    Spacer(minLength: 8)
                    Text("Today \(ReadingDurationFormatter.compact(stats.todayReadSeconds))")
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(RectoColors.textSecondary)
                    dailyGoalMenu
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
                let isSelected = year == selectedYear
                let count = stats.finishesByYear[year] ?? 0
                Button {
                    selectYear(year)
                } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(verbatim: String(year))
                            .font(.subheadline.weight(isSelected ? .semibold : .regular))
                            .monospacedDigit()
                            .foregroundStyle(isSelected ? RectoColors.accent : RectoColors.textSecondary)
                        if isSelected {
                            Image(systemName: "checkmark")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(RectoColors.accent)
                                .accessibilityHidden(true)
                        }
                        Spacer(minLength: 12)
                        Text("\(count) \(count == 1 ? "book" : "books")")
                            .font(.subheadline.weight(.medium))
                            .monospacedDigit()
                            .foregroundStyle(RectoColors.textPrimary)
                            .multilineTextAlignment(.trailing)
                    }
                    .padding(.vertical, 10)
                    .frame(minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(
                    Text(verbatim: "Year \(String(year)), \(count) \(count == 1 ? "book" : "books")\(isSelected ? ", selected" : "")")
                )
                .accessibilityAddTraits(.isButton)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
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

    private func statCard(
        label: String,
        value: String,
        detail: String,
        progress: Double? = nil
    ) -> some View {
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
        .overlay(alignment: .bottom) {
            if let progress {
                goalProgressBar(progress)
                    .padding(.horizontal, RectoSpacing.md)
                    .padding(.bottom, 8)
                    .accessibilityHidden(true)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func goalProgressBar(_ progress: Double) -> some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule(style: .continuous)
                    .fill(RectoColors.hairline)
                Capsule(style: .continuous)
                    .fill(RectoColors.accent)
                    .frame(width: proxy.size.width * min(max(progress, 0), 1))
            }
        }
        .frame(height: 2)
    }

    private func monthlyChart(
        _ values: [Int],
        selection: Binding<Int?>,
        valueLabel: @escaping (Int) -> String,
        readoutLabel: @escaping (Int) -> String
    ) -> some View {
        let maxValue = max(values.max() ?? 0, 1)
        let symbols = calendar.shortMonthSymbols
        let selectedMonth = selection.wrappedValue
        return VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: monthlyReadoutText(
                selectedMonth: selectedMonth,
                values: values,
                symbols: symbols,
                readoutLabel: readoutLabel
            ))
            .font(.caption.weight(.medium))
            .monospacedDigit()
            .foregroundStyle(selectedMonth == nil ? RectoColors.textSecondary : RectoColors.textPrimary)
            .lineLimit(1)
            .frame(minHeight: 18, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityHidden(true)
            HStack(alignment: .bottom, spacing: 6) {
                ForEach(Array(values.enumerated()), id: \.offset) { index, count in
                    let isSelected = selectedMonth == index
                    Button {
                        selection.wrappedValue = isSelected ? nil : index
                    } label: {
                        VStack(spacing: 6) {
                            Spacer(minLength: 0)
                            RoundedRectangle(cornerRadius: 3, style: .continuous)
                                .fill(monthlyBarColor(
                                    count: count,
                                    isSelected: isSelected,
                                    hasSelection: selectedMonth != nil
                                ))
                                .frame(height: max(CGFloat(count) / CGFloat(maxValue) * 104, count > 0 ? 5 : 2))
                            Text(String(symbols[index].prefix(1)))
                                .font(.caption2.weight(count > 0 || isSelected ? .semibold : .regular))
                                .foregroundStyle(count > 0 || isSelected ? RectoColors.textPrimary : RectoColors.textSecondary)
                        }
                        .frame(maxWidth: .infinity, minHeight: 44, maxHeight: .infinity, alignment: .bottom)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(symbols[index]): \(valueLabel(count))")
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
            .frame(height: 148, alignment: .bottom)
        }
    }

    private func monthlyBarColor(count: Int, isSelected: Bool, hasSelection: Bool) -> Color {
        if count > 0 {
            if hasSelection && !isSelected { return RectoColors.accent.opacity(0.4) }
            return RectoColors.accent
        }
        return isSelected ? RectoColors.textSecondary.opacity(0.5) : RectoColors.bgSubtle
    }

    private func monthlyReadoutText(
        selectedMonth: Int?,
        values: [Int],
        symbols: [String],
        readoutLabel: (Int) -> String
    ) -> String {
        guard let selectedMonth,
              values.indices.contains(selectedMonth),
              symbols.indices.contains(selectedMonth) else {
            return "Tap a month"
        }
        return "\(symbols[selectedMonth]) \(String(selectedYear)) · \(readoutLabel(values[selectedMonth]))"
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

// MARK: - Year in Review Share Card

struct YearInReviewShelfItem: Identifiable {
    let book: Book
    let coverURL: URL?

    var id: String { book.id }
}

enum YearInReviewCardFinish: String, CaseIterable, Identifiable {
    case theme
    case dark
    case paper

    var id: String { rawValue }

    var label: String {
        switch self {
        case .theme: return "Theme"
        case .dark: return "Dark"
        case .paper: return "Paper"
        }
    }
}

private struct YearInReviewPosterTokens {
    let ink: Color
    let muted: Color
    let hairline: Color
    let accent: Color
}

struct YearInReviewShareSheet: View {
    let stats: ReadingStats
    let shelf: [YearInReviewShelfItem]
    let year: Int
    let grayscale: Bool

    @State private var finish: YearInReviewCardFinish = .theme
    @State private var renderedImage: UIImage?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                posterView(finish: finish)
                    .aspectRatio(4.0 / 5.0, contentMode: .fit)
                    .frame(maxWidth: 340)
                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .shadow(color: Color.black.opacity(0.32), radius: 22, x: 0, y: 12)

                HStack(spacing: 6) {
                    ForEach(YearInReviewCardFinish.allCases) { option in
                        let selected = finish == option
                        Button {
                            finish = option
                        } label: {
                            Text(option.label)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(selected ? RectoColors.invertedText : RectoColors.textSecondary)
                                .padding(.horizontal, 14)
                                .frame(height: 34)
                                .background(
                                    selected ? RectoColors.textPrimary : RectoColors.bgSubtle,
                                    in: Capsule(style: .continuous)
                                )
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }

                if let renderedImage {
                    ShareLink(
                        item: Image(uiImage: renderedImage),
                        preview: SharePreview("\(String(year)) Year in Review", image: Image(uiImage: renderedImage))
                    ) {
                        Label("Share Year in Review", systemImage: "square.and.arrow.up")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(RectoColors.onAccent)
                            .frame(maxWidth: .infinity, minHeight: 46)
                            .background(RectoColors.accent, in: Capsule(style: .continuous))
                    }
                    .padding(.horizontal, 20)
                }

                Spacer(minLength: 0)
            }
            .padding(.top, 12)
            .padding(.horizontal, 20)
            .background(RectoColors.bgPrimary.ignoresSafeArea())
            .navigationTitle("Year in Review")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .onAppear {
                renderImage()
            }
            .onChange(of: finish) { _, _ in
                renderImage()
            }
            .onChange(of: colorScheme) { _, _ in
                renderImage()
            }
        }
    }

    private func posterTokens(for finish: YearInReviewCardFinish) -> YearInReviewPosterTokens {
        switch finish {
        case .theme:
            let tokens = NotesBleedPalette.cardTokens(
                theme: RectoThemeRuntime.current,
                isDark: colorScheme == .dark,
                grayscale: grayscale
            )
            return YearInReviewPosterTokens(
                ink: tokens.cardInk,
                muted: tokens.cardMuted,
                hairline: tokens.cardBorder,
                accent: tokens.ctaBg
            )
        case .dark:
            return YearInReviewPosterTokens(
                ink: NotesBleedPalette.surfaceInk(isDark: true),
                muted: NotesBleedPalette.surfaceMutedInk(isDark: true),
                hairline: Color.white.opacity(0.16),
                accent: NotesBleedPalette.inkColor(for: .terracotta, isDark: true)
            )
        case .paper:
            return YearInReviewPosterTokens(
                ink: NotesBleedPalette.surfaceInk(isDark: false),
                muted: NotesBleedPalette.surfaceMutedInk(isDark: false),
                hairline: Color.black.opacity(0.12),
                accent: NotesBleedPalette.inkColor(for: .terracotta, isDark: false)
            )
        }
    }

    @ViewBuilder
    private func posterBackground(for finish: YearInReviewCardFinish) -> some View {
        switch finish {
        case .theme:
            NotesBleedPalette.cardTokens(
                theme: RectoThemeRuntime.current,
                isDark: colorScheme == .dark,
                grayscale: grayscale
            ).gradient
        case .dark:
            NotesBleedPalette.surface(isDark: true)
        case .paper:
            NotesBleedPalette.surface(isDark: false)
        }
    }

    private var heroShowsBooks: Bool {
        stats.finishedThisYear > 0
    }

    private var heroValue: String {
        heroShowsBooks
            ? "\(stats.finishedThisYear)"
            : ReadingDurationFormatter.compact(stats.readSecondsThisYear)
    }

    private var heroLabel: String {
        if heroShowsBooks {
            return stats.finishedThisYear == 1 ? "book finished" : "books finished"
        }
        return "read this year"
    }

    private var monthlyValues: [Int] {
        let seconds = stats.currentYearMonthlyReadSeconds
        let source = (seconds.max() ?? 0) > 0 ? seconds : stats.currentYearMonthly
        if source.count == 12 { return source }
        if source.count > 12 { return Array(source.prefix(12)) }
        return source + Array(repeating: 0, count: 12 - source.count)
    }

    @ViewBuilder
    private func posterView(finish: YearInReviewCardFinish) -> some View {
        let tokens = posterTokens(for: finish)
        let primaryMetricLabel = heroShowsBooks ? "Time read" : "Books"
        let primaryMetricValue = heroShowsBooks
            ? ReadingDurationFormatter.compact(stats.readSecondsThisYear)
            : "\(stats.finishedThisYear)"

        ZStack {
            posterBackground(for: finish)

            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .center, spacing: 8) {
                    HStack(spacing: 4) {
                        Image(systemName: "bookmark.fill")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(tokens.accent)
                        Text("Recto")
                            .font(RectoType.serif(12.5, weight: .semibold))
                            .foregroundStyle(tokens.ink.opacity(0.9))
                    }
                    Spacer(minLength: 8)
                    Text(verbatim: "\(String(year)) IN REVIEW")
                        .font(.system(size: 9.5, weight: .semibold))
                        .tracking(1.1)
                        .foregroundStyle(tokens.muted)
                        .lineLimit(1)
                }

                Spacer(minLength: 10)

                VStack(alignment: .leading, spacing: 2) {
                    Text(heroValue)
                        .font(RectoType.readingSerif(54, weight: .bold, relativeTo: .largeTitle))
                        .monospacedDigit()
                        .tracking(-1.2)
                        .foregroundStyle(tokens.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.55)
                    Text(heroLabel)
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(tokens.muted)
                        .lineLimit(1)
                }

                Spacer(minLength: 12)

                HStack(alignment: .top, spacing: 8) {
                    metricColumn(label: primaryMetricLabel, value: primaryMetricValue, tokens: tokens)
                    metricColumn(label: "Words read", value: compactWords(stats.wordsReadThisYear), tokens: tokens)
                    metricColumn(label: "Best streak", value: "\(stats.longestReadingDayStreak)d", tokens: tokens)
                }

                if !shelf.isEmpty {
                    Spacer(minLength: 10)
                    HStack(spacing: 8) {
                        ForEach(Array(shelf.prefix(4))) { item in
                            NotesBleedCoverThumbnail(
                                book: item.book,
                                coverURL: item.coverURL,
                                fallbackTitle: item.book.title,
                                width: 46,
                                height: 69,
                                shadowRadius: 5,
                                shadowY: 2.5
                            )
                        }
                        Spacer(minLength: 0)
                    }
                }

                Spacer(minLength: 10)

                monthlyMiniChart(values: monthlyValues, tokens: tokens)

                Spacer(minLength: 10)

                Rectangle()
                    .fill(tokens.hairline)
                    .frame(height: 0.5)
                    .padding(.bottom, 10)

                Text(verbatim: "Reading log · \(String(year))")
                    .font(.system(size: 10.5, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(tokens.ink.opacity(0.74))
                    .lineLimit(1)
            }
            .padding(24)
        }
    }

    private func metricColumn(label: String, value: String, tokens: YearInReviewPosterTokens) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(value)
                .font(RectoType.readingSerif(18, weight: .semibold, relativeTo: .title3))
                .monospacedDigit()
                .foregroundStyle(tokens.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(label)
                .font(.system(size: 9, weight: .semibold))
                .tracking(0.7)
                .textCase(.uppercase)
                .foregroundStyle(tokens.muted)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func monthlyMiniChart(values: [Int], tokens: YearInReviewPosterTokens) -> some View {
        let maxValue = max(values.max() ?? 0, 1)
        let symbols = Calendar.current.shortMonthSymbols
        return HStack(alignment: .bottom, spacing: 6) {
            ForEach(Array(values.enumerated()), id: \.offset) { index, count in
                VStack(spacing: 5) {
                    Spacer(minLength: 0)
                    RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                        .fill(count > 0 ? tokens.accent.opacity(0.84) : tokens.ink.opacity(0.18))
                        .frame(height: max(CGFloat(count) / CGFloat(maxValue) * 32, count > 0 ? 4 : 2))
                    Text(index < symbols.count ? String(symbols[index].prefix(1)).uppercased() : "")
                        .font(.system(size: 8, weight: count > 0 ? .semibold : .regular))
                        .monospacedDigit()
                        .foregroundStyle(count > 0 ? tokens.ink.opacity(0.82) : tokens.ink.opacity(0.55))
                }
                .frame(maxWidth: .infinity)
            }
        }
        .frame(height: 48, alignment: .bottom)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Monthly reading activity for \(String(year))")
    }

    private func compactWords(_ count: Int) -> String {
        if count >= 1_000_000 { return String(format: "%.1fM", Double(count) / 1_000_000) }
        if count >= 1_000 { return "\(Int((Double(count) / 1_000).rounded()))k" }
        return "\(count)"
    }

    private func renderImage() {
        let renderer = ImageRenderer(
            content: posterView(finish: finish)
                .frame(width: 1080 / 3, height: 1350 / 3)
                .environment(\.colorScheme, colorScheme)
        )
        renderer.scale = 3.0
        renderedImage = renderer.uiImage
    }
}
