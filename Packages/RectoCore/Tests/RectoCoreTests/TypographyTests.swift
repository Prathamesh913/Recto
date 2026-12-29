import Foundation
import Testing
@testable import RectoCore

@Suite("Typography, themes and CSS")
struct TypographyTests {
    @Test("Per-book overrides inherit untouched fields from global defaults")
    func overrideInheritance() {
        var defaults = ReadingDefaults.standard
        defaults.typography.themeId = .sepia
        defaults.typography.fontSizeScale = 1.2

        var overrides = BookTypographyOverrides(bookId: "b1")
        overrides.fontFamily = .inter
        overrides.lineHeight = 1.7

        let resolved = defaults.resolved(overrides: overrides)
        #expect(resolved.themeId == .sepia)
        #expect(resolved.fontSizeScale == 1.2)
        #expect(resolved.fontFamily == .inter)
        #expect(resolved.lineHeight == 1.7)
        #expect(resolved.marginPreset == .standard)
    }

    @Test("Only values differing from defaults are persisted as overrides")
    func overrideDiff() {
        let defaults = ReadingDefaults.standard
        var overrides = BookTypographyOverrides(bookId: "b1")
        var resolved = defaults.typography
        resolved.themeId = .oled
        resolved.textAlignment = .justified
        resolved.fontSizeScale = 1.5
        overrides.store(resolved, defaults: defaults)

        #expect(overrides.themeId == .oled)
        #expect(overrides.textAlignment == .justified)
        #expect(overrides.fontSizeScale == 1.5)
        #expect(overrides.fontFamily == nil)
        #expect(overrides.cssMode == nil)
        #expect(overrides.hasAnyOverride)

        overrides.store(defaults.typography, defaults: defaults)
        #expect(!overrides.hasAnyOverride)
    }

    @Test("Resolved values clamp to supported ranges and round consistently")
    func clamping() {
        var resolved = ResolvedTypography.default
        resolved.fontSizeScale = 9.0
        resolved.lineHeight = 0.2
        let clamped = resolved.clamped()
        #expect(clamped.fontSizeScale == 2.20)
        #expect(clamped.lineHeight == 1.1)
        resolved.fontSizeScale = 1.234
        #expect(resolved.clamped().fontSizeScale == 1.23)
    }

    @Test("Changing a global default does not disturb an explicit per-book override")
    func typographySovereignty() {
        var defaults = ReadingDefaults.standard
        var overrides = BookTypographyOverrides(bookId: "book-a")
        var bookAResolved = defaults.typography
        bookAResolved.fontSizeScale = 1.65
        overrides.store(bookAResolved, defaults: defaults)

        defaults.typography.fontSizeScale = 0.85
        let resolvedA = defaults.resolved(overrides: overrides)
        let resolvedB = defaults.resolved(overrides: nil)
        #expect(resolvedA.fontSizeScale == 1.65)
        #expect(resolvedB.fontSizeScale == 0.85)
    }

    @Test("All four reading themes carry the specified tokens")
    func themeTokens() {
        #expect(RectoThemeSpecs.paper.backgroundHex == "#FBF9F5")
        #expect(RectoThemeSpecs.sepia.backgroundHex == "#F3EBD8")
        #expect(RectoThemeSpecs.slate.backgroundHex == "#1F2022")
        #expect(RectoThemeSpecs.oled.backgroundHex == "#000000")
        #expect(RectoThemeSpecs.slate.isDark)
        #expect(!RectoThemeSpecs.paper.isDark)
        #expect(RectoThemeSpecs.oled.linkHex == "#E0735A")
    }

    @Test("Highlight specs expose light and dark fills")
    func highlightTokens() {
        let ochre = RectoHighlightSpecs.spec(for: .ochre)
        #expect(ochre.lightHex == "#F4C430")
        #expect(ochre.lightAlpha == 0.32)
        #expect(ochre.darkHex == "#E5B526")
        #expect(ochre.darkAlpha == 0.28)
        #expect(RectoHighlightSpecs.all.map(\.key) == HighlightColorKey.allCases)
    }

    @Test("Strict Plain CSS overrides ink, background and family without inverting media")
    func strictCSS() {
        let resolved = ResolvedTypography(themeId: .oled, fontFamily: .inter, cssMode: .strict)
        let css = StrictPlainCSS.strictCSS(for: resolved)
        #expect(css.contains("background-color: #000000 !important;"))
        #expect(css.contains("color: #C8C5BE !important;"))
        #expect(css.contains("\"Inter\""))
        #expect(css.contains("color: #E0735A !important;"))
        #expect(css.contains("background-color: transparent !important;"))
        #expect(css.contains("overflow-x: auto !important;"))
        #expect(!css.lowercased().contains("filter: invert"))
        #expect(css.contains(":not(svg):not(svg *)"))
        #expect(css.contains(":not(#recto-strict-never)"))
        #expect(!StrictPlainCSS.strictCSS(for: resolved).contains("publisher"))
    }

    @Test("Publisher and Balanced modes only inject responsive table CSS")
    func nonStrictModes() {
        let resolved = ResolvedTypography(themeId: .slate, fontFamily: .literata)
        let publisherCSS = StrictPlainCSS.css(for: .publisher, resolved: resolved)
        let balancedCSS = StrictPlainCSS.css(for: .balanced, resolved: resolved)
        #expect(publisherCSS == StrictPlainCSS.tableCSS())
        #expect(balancedCSS == StrictPlainCSS.tableCSS())
        #expect(!publisherCSS.contains(":root"))
    }

    @Test("Injected WKUserScript safely embeds the stylesheet and runs at document start")
    func userScript() {
        let resolved = ResolvedTypography(themeId: .paper, fontFamily: .atkinson, cssMode: .strict)
        let script = StrictPlainCSS.userScript(mode: .strict, resolved: resolved)
        #expect(script.contains("document.getElementById('recto-user-css')"))
        #expect(script.contains("DOMContentLoaded"))
        #expect(script.contains("#FBF9F5"))
        #expect(!script.contains("</script>"))
        let literal = StrictPlainCSS.jsStringLiteral("a\n\"b\"\\c")
        #expect(literal.hasPrefix("\"") && literal.hasSuffix("\""))
        #expect(literal.contains("\\n"))
    }

    @Test("Global defaults round-trip through UserDefaults store")
    func defaultsStore() throws {
        let suite = "recto.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = ReadingDefaultsStore(defaults: defaults)
        #expect(store.current == .standard)

        var changed = ReadingDefaults.standard
        changed.typography.themeId = .oled
        changed.tapZoneMode = .oneHandedForward
        changed.launchDestination = .openToLibrary
        changed.hapticsEnabled = false
        changed.twoPageSpreadEnabled = true
        changed.einkGrayscaleEnabled = false
        changed.appTheme = .signal
        store.current = changed
        #expect(store.current == changed)
        #expect(store.current.appTheme == .signal)
    }

    @Test("Comfort defaults persist and legacy payloads inherit their defaults")
    func comfortDefaults() throws {
        let standard = ReadingDefaults.standard
        #expect(!standard.highContrastText)
        #expect(!standard.volumeButtonsPageTurn)
        #expect(standard.keepScreenAwake == false)
        #expect(standard.dailyReadingGoal == .off)
        #expect(standard.appTheme == .terracotta)
        #expect(standard.imageFilter == .none)

        let suite = "recto.tests.comfort.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = ReadingDefaultsStore(defaults: defaults)
        var updated = standard
        updated.highContrastText = true
        updated.volumeButtonsPageTurn = true
        updated.keepScreenAwake = true
        updated.imageFilter = .invert
        updated.dailyReadingGoal = .twentyMinutes
        updated.appTheme = .orbital
        updated.typography.themeId = .eink
        store.current = updated
        #expect(store.current == updated)

        let encoded = try JSONEncoder().encode(ReadingDefaults.standard)
        var object = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        for key in ["high_contrast_text", "volume_buttons_page_turn", "keep_screen_awake", "image_filter", "daily_reading_goal", "app_theme"] {
            object.removeValue(forKey: key)
        }
        let legacy = try JSONDecoder().decode(
            ReadingDefaults.self,
            from: JSONSerialization.data(withJSONObject: object)
        )
        #expect(!legacy.highContrastText)
        #expect(!legacy.volumeButtonsPageTurn)
        #expect(!legacy.keepScreenAwake)
        #expect(legacy.imageFilter == .none)
        #expect(legacy.dailyReadingGoal == .off)
        #expect(legacy.appTheme == .terracotta)

        let eink = RectoThemeSpecs.spec(for: .eink)
        #expect(eink.backgroundHex == "#FFFFFF")
        #expect(eink.bodyInkHex == "#000000")
        #expect(!eink.isDark)
    }

    @Test("E-ink grayscale defaults on and legacy defaults payloads inherit it")
    func einkGrayscaleDefaults() throws {
        #expect(ReadingDefaults.standard.einkGrayscaleEnabled)

        let suite = "recto.tests.grayscale.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = ReadingDefaultsStore(defaults: defaults)
        var updated = ReadingDefaults.standard
        updated.einkGrayscaleEnabled = false
        store.current = updated
        #expect(store.current.einkGrayscaleEnabled == false)

        // Simulate a payload written before the setting existed.
        let encoded = try JSONEncoder().encode(ReadingDefaults.standard)
        var object = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        object.removeValue(forKey: "eink_grayscale_enabled")
        let legacyData = try JSONSerialization.data(withJSONObject: object)
        let decoded = try JSONDecoder().decode(ReadingDefaults.self, from: legacyData)
        #expect(decoded.einkGrayscaleEnabled)
    }

    @Test("Dice roll animation defaults to die-drives-reel and all styles round-trip")
    func diceRollAnimationDefaults() throws {
        #expect(ReadingDefaults.standard.diceRollAnimation == .dieDrivesReel)
        #expect(DiceRollAnimationStyle.allCases.map(\.label) == [
            "Die Drives Reel", "Throw & Reveal", "Reel Spin",
        ])

        for style in DiceRollAnimationStyle.allCases {
            var defaults = ReadingDefaults.standard
            defaults.diceRollAnimation = style
            let encoded = try JSONEncoder().encode(defaults)
            let decoded = try JSONDecoder().decode(ReadingDefaults.self, from: encoded)
            #expect(decoded.diceRollAnimation == style)
            #expect(decoded == defaults)
        }

        // Simulate a payload written before the setting existed.
        let encoded = try JSONEncoder().encode(ReadingDefaults.standard)
        var object = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        object.removeValue(forKey: "dice_roll_animation")
        let legacyData = try JSONSerialization.data(withJSONObject: object)
        let legacy = try JSONDecoder().decode(ReadingDefaults.self, from: legacyData)
        #expect(legacy.diceRollAnimation == .dieDrivesReel)
    }

    @Test("Comics shrink on import by default and the preference round-trips")
    func shrinkComicsDefaults() throws {
        #expect(ReadingDefaults.standard.shrinkComicsOnImport)
        #expect(ComicShrinkPolicy.maxLongEdge == 2560)
        #expect(ComicShrinkPolicy.jpegQuality == 85)
        #expect(ComicShrinkPolicy.targetBytes == 15_000_000)

        let suite = "recto.tests.shrink.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = ReadingDefaultsStore(defaults: defaults)
        var updated = ReadingDefaults.standard
        updated.shrinkComicsOnImport = false
        store.current = updated
        #expect(store.current.shrinkComicsOnImport == false)

        // Simulate a payload written before the setting existed.
        let encoded = try JSONEncoder().encode(ReadingDefaults.standard)
        var object = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        object.removeValue(forKey: "shrink_comics_on_import")
        let legacyData = try JSONSerialization.data(withJSONObject: object)
        let decoded = try JSONDecoder().decode(ReadingDefaults.self, from: legacyData)
        #expect(decoded.shrinkComicsOnImport)
    }

    @Test("Reel reading defaults off, round-trips, and legacy payloads inherit false")
    func reelReadingDefaults() throws {
        #expect(!ReadingDefaults.standard.reelReadingEnabled)

        for enabled in [true, false] {
            var defaults = ReadingDefaults.standard
            defaults.reelReadingEnabled = enabled
            let encoded = try JSONEncoder().encode(defaults)
            let decoded = try JSONDecoder().decode(ReadingDefaults.self, from: encoded)
            #expect(decoded.reelReadingEnabled == enabled)
            #expect(decoded == defaults)
        }

        // Simulate a payload written before the setting existed.
        let encoded = try JSONEncoder().encode(ReadingDefaults.standard)
        var object = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        #expect(object["reel_reading_enabled"] as? Bool == false)
        object.removeValue(forKey: "reel_reading_enabled")
        let legacyData = try JSONSerialization.data(withJSONObject: object)
        let legacy = try JSONDecoder().decode(ReadingDefaults.self, from: legacyData)
        #expect(!legacy.reelReadingEnabled)
    }
}

@Suite("Sorting and progress rules")
struct SortingTests {
    @Test("Leading articles are stripped for title sorting")
    func sortTitles() {
        #expect(BookSorting.sortTitle(for: "The Hobbit") == "Hobbit")
        #expect(BookSorting.sortTitle(for: "A Brief History of Time") == "Brief History of Time")
        #expect(BookSorting.sortTitle(for: "An Immense World") == "Immense World")
        #expect(BookSorting.sortTitle(for: "The") == "The")
        #expect(BookSorting.sortTitle(for: "Dune") == "Dune")
    }

    @Test("Author sorting moves the family name first")
    func sortAuthors() {
        #expect(BookSorting.sortAuthor(for: "Martin Kleppmann") == "Kleppmann, Martin")
        #expect(BookSorting.sortAuthor(for: "Ursula K. Le Guin") == "Guin, Ursula K. Le")
        #expect(BookSorting.sortAuthor(for: "Ursula K. Le Guin, Others") == "Guin, Ursula K. Le")
    }

    @Test("Series badge formats whole and fractional indexes")
    func seriesBadges() {
        #expect(BookSorting.seriesBadge(seriesName: "Dune", seriesIndex: 1) == "Dune · #1")
        #expect(BookSorting.seriesBadge(seriesName: "Dune", seriesIndex: 1.5) == "Dune · #1.5")
        #expect(BookSorting.seriesBadge(seriesName: nil, seriesIndex: 2) == nil)
    }

    @Test("Percent formatting rounds and clamps")
    func percentages() {
        #expect(RectoFormatting.percent(0.384) == "38%")
        #expect(RectoFormatting.percent(-1) == "0%")
        #expect(RectoFormatting.percent(2) == "100%")
        #expect(RectoFormatting.fallbackHueIndex(forHash: "a94f3c2e1b8d7f04") == 4)
    }

    @Test("In-memory filtering and sorting mirrors library expectations")
    func libraryFiltering() {
        let base = nowMs()
        let a = Book(id: "a", contentHash: "ha", filePath: "Books/ha/book.epub", fileSizeBytes: 1, title: "The Hobbit", authors: "J. R. R. Tolkien", seriesName: "Middle-earth", seriesIndex: 1, status: .unread, addedAtMs: base, lastOpenedAtMs: nil, updatedAtMs: base)
        let b = Book(id: "b", contentHash: "hb", filePath: "Books/hb/book.epub", fileSizeBytes: 1, title: "Dune", authors: "Frank Herbert", seriesName: "Dune", seriesIndex: 1, status: .reading, addedAtMs: base + 1, lastOpenedAtMs: base + 5, updatedAtMs: base + 5)
        var c = Book(id: "c", contentHash: "hc", filePath: "Books/hc/book.epub", fileSizeBytes: 1, title: "Children of Time", authors: "Adrian Tchaikovsky", seriesName: "Dune", seriesIndex: 2, status: .finished, addedAtMs: base + 2, lastOpenedAtMs: base + 3, updatedAtMs: base + 3)
        c.seriesName = "Dune"

        let books = [a, b, c]
        let collections = ["a": Set(["col-1"])]
        #expect(BookSorting.filter(books, filter: .unassigned, collectionIDsByBook: collections).map(\.id) == ["b", "c"])
        #expect(BookSorting.filter(books, filter: .all, collectionID: "col-1", collectionIDsByBook: collections).map(\.id) == ["a"])
        #expect(BookSorting.filter(books, filter: .reading).map(\.id) == ["b"])
        #expect(BookSorting.filter(books, filter: .all, search: "tolkien").map(\.id) == ["a"])
        #expect(BookSorting.filter(books, filter: .all, sort: .title, ascending: true).map(\.id) == ["c", "b", "a"])
        #expect(BookSorting.filter(books, filter: .all, sort: .recentlyRead, ascending: false).map(\.id) == ["b", "c", "a"])
        #expect(BookSorting.filter(books, filter: .all, sort: .seriesOrder, ascending: true).map(\.id) == ["b", "c", "a"])
    }

    @Test("Smart filters and rating/date sorts mirror the library query")
    func smartFiltersAndSorts() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let now = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 15)))

        var a = Book(id: "a", contentHash: "ha", filePath: "p", fileSizeBytes: 1, title: "Alpha", status: .finished)
        a.rating = 5
        a.dateRead = "2026-12-01"
        a.review = "Loved it"
        var b = Book(id: "b", contentHash: "hb", filePath: "p", fileSizeBytes: 1, title: "Beta", status: .finished)
        b.rating = 4
        b.dateRead = "2026-01-20"
        var c = Book(id: "c", contentHash: "hc", filePath: "p", fileSizeBytes: 1, title: "Gamma", status: .reading)
        c.rating = 2
        c.dateRead = "2025-12-31"
        var d = Book(id: "d", contentHash: "hd", filePath: "p", fileSizeBytes: 1, title: "Delta", status: .unread)
        d.dateRead = nil
        d.review = "   "

        let books = [a, b, c, d]
        #expect(BookSorting.filter(books, filter: .all, ratingFilter: .unrated).map(\.id) == ["d"])
        #expect(BookSorting.filter(books, filter: .all, ratingFilter: .fourPlus).map(\.id) == ["a", "b"])
        #expect(BookSorting.filter(books, filter: .all, ratingFilter: .five).map(\.id) == ["a"])
        #expect(BookSorting.filter(books, filter: .all, completionFilter: .thisYear, now: now, calendar: calendar).map(\.id) == ["a", "b"])
        #expect(BookSorting.filter(books, filter: .all, completionFilter: .thisMonth, now: now, calendar: calendar).map(\.id) == ["a"])
        #expect(BookSorting.filter(books, filter: .all, completionFilter: .lastYear, now: now, calendar: calendar).map(\.id) == ["c"])
        #expect(BookSorting.filter(books, filter: .all, completionFilter: .missing, now: now, calendar: calendar).map(\.id) == ["d"])
        #expect(BookSorting.filter(books, filter: .all, completionFilter: .completed, now: now, calendar: calendar).map(\.id) == ["a", "b", "c"])
        #expect(BookSorting.filter(books, filter: .all, reviewFilter: .hasReview).map(\.id) == ["a"])
        #expect(Set(BookSorting.filter(books, filter: .all, reviewFilter: .noReview).map(\.id)) == ["b", "c", "d"])

        let byRating = BookSorting.filter(books, filter: .all, sort: .rating, ascending: false)
            .map(\.id)
        #expect(byRating == ["a", "b", "c", "d"])
        let byRatingAscending = BookSorting.filter(books, filter: .all, sort: .rating, ascending: true)
            .map(\.id)
        #expect(byRatingAscending == ["c", "b", "a", "d"])
        let byDate = BookSorting.filter(books, filter: .all, sort: .dateCompleted, ascending: false)
            .map(\.id)
        #expect(byDate == ["a", "b", "c", "d"])
        let byDateAscending = BookSorting.filter(books, filter: .all, sort: .dateCompleted, ascending: true)
            .map(\.id)
        #expect(byDateAscending == ["c", "b", "a", "d"])
    }

    @Test("Progress sync rule never rolls back silently on large conflicting moves")
    func progressConflictRule() {
        let local = ReadingProgress(bookId: "b", locatorJson: "{}", totalProgression: 0.62, deviceId: "local", updatedAtMs: 200)
        let olderRemote = ReadingProgress(bookId: "b", locatorJson: "{}", totalProgression: 0.10, deviceId: "remote", updatedAtMs: 100)
        #expect(ProgressSyncRule.resolve(local: local, remote: olderRemote) == .keepLocal)

        let minorRemote = ReadingProgress(bookId: "b", locatorJson: "{}", totalProgression: 0.624, deviceId: "remote", updatedAtMs: 300)
        #expect(ProgressSyncRule.resolve(local: local, remote: minorRemote) == .adoptRemote)

        let jumpRemote = ReadingProgress(bookId: "b", locatorJson: "{}", totalProgression: 0.33, deviceId: "remote", updatedAtMs: 300)
        #expect(ProgressSyncRule.resolve(local: local, remote: jumpRemote) == .conflict(remote: jumpRemote))
    }

    @Test("Backup manifest round-trips through JSON")
    func backupRoundTrip() throws {
        let book = Book(contentHash: "hash", filePath: "Books/hash/book.epub", fileSizeBytes: 10, title: "Title")
        let annotation = Annotation(bookId: book.id, locatorJson: "{}", totalProgression: 0.1, quoteExact: "Quote", deviceId: "d")
        let session = ReadingSession(
            id: "session-1",
            bookId: book.id,
            startedAtMs: 1_000,
            endedAtMs: 301_000,
            activeSeconds: 300,
            progressionRead: 0.125,
            startProgression: 0.1,
            endProgression: 0.225,
            deviceId: "d",
            createdAtMs: 301_000
        )
        let data = LibraryBackupData(
            books: [book],
            collections: [Collection(name: "Essays")],
            tags: [Tag(name: "philosophy")],
            bookCollections: [BookCollection(bookId: book.id, collectionId: "c1")],
            bookTags: [BookTag(bookId: book.id, tagId: "t1")],
            readingProgress: [ReadingProgress(bookId: book.id, locatorJson: "{}", totalProgression: 0.2, deviceId: "d")],
            typographyOverrides: [BookTypographyOverrides(bookId: book.id, themeId: .oled)],
            annotations: [annotation],
            bookmarks: [],
            readingSessions: [session]
        )
        let manifest = BackupManifest(exportedAt: "2026-12-21T18:00:00Z", deviceId: "d", includesEpubFiles: true, data: data)
        let decoded = try BackupManifest.decode(from: manifest.encoded())
        #expect(decoded == manifest)
        #expect(decoded.schemaVersion == 2)
        #expect(decoded.annotations.count == 1)
        #expect(decoded.books.first?.contentHash == "hash")
        #expect(decoded.readingSessions == [session])
    }

    @Test("Version 1 backup metadata without reading sessions still decodes")
    func backupV1Compatibility() throws {
        let book = Book(contentHash: "hash", filePath: "Books/hash/book.epub", fileSizeBytes: 10, title: "Title")
        let data = LibraryBackupData(
            books: [book],
            collections: [],
            tags: [],
            bookCollections: [],
            bookTags: [],
            readingProgress: [],
            typographyOverrides: [],
            annotations: [],
            bookmarks: []
        )
        let manifest = BackupManifest(exportedAt: "2026-12-21T18:00:00Z", deviceId: "d", includesEpubFiles: true, data: data)
        let encoded = try manifest.encoded()
        var object = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        object.removeValue(forKey: "reading_sessions")
        object["schema_version"] = 1
        let legacyData = try JSONSerialization.data(withJSONObject: object)
        let legacy = try BackupManifest.decode(from: legacyData)
        #expect(legacy.schemaVersion == 1)
        #expect(legacy.readingSessions.isEmpty)
        #expect(legacy.books.map(\.contentHash) == ["hash"])
    }
}
