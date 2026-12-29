import Foundation
import Observation
import RectoCore
import RectoData

enum ReaderTarget: Hashable, Sendable {
    case annotation(String)
    case progression(Double)
}

struct ReaderSession: Identifiable, Hashable, Sendable {
    let id = UUID()
    let bookID: String
    let target: ReaderTarget?
}

struct NotesBookRequest: Identifiable, Hashable, Sendable {
    let id = UUID()
    let bookID: String
}

struct RectoAlert: Identifiable {
    let id = UUID()
    var title: String
    var message: String
    var primaryTitle: String = "OK"
    var primaryAction: (() -> Void)?
    var secondaryTitle: String?
    var secondaryAction: (() -> Void)?
}

@MainActor
final class AppContainer {
    let db: AppDatabase
    let fileStore: BookFileStore
    let bookRepo: BookRepository
    let annotationRepo: AnnotationRepository
    let readium: ReadiumServices
    let deviceID: String

    init(defaults: UserDefaults = .standard) throws {
        fileStore = try BookFileStore.live()
        db = try AppDatabase(path: fileStore.databaseURL.path)
        bookRepo = BookRepository(db: db)
        annotationRepo = AnnotationRepository(db: db)
        readium = ReadiumServices()
        deviceID = DeviceIdentity.current(defaults: defaults)
    }

    static func live() -> AppContainer {
        do {
            return try AppContainer()
        } catch {
            fatalError("Recto could not open its local library: \(error.localizedDescription)")
        }
    }
}

@MainActor
@Observable
final class AppModel {
    let container: AppContainer
    let defaultsStore: ReadingDefaultsStore

    var defaults: ReadingDefaults
    var selectedRootTab: RootTab = .library
    var notesBookRequest: NotesBookRequest?
    var activeReader: ReaderSession?
    var alert: RectoAlert?
    var toast: String?
    var importing: Bool = false
    var importStatus: String?
    var dataRevision: Int = 0
    var isDiceRolling: Bool = false
    var diceRollRequestID: Int = 0
    var lastBackupAtMs: Int64?

    private static let lastBackupKey = "recto.backup.lastExportedAtMs.v1"

    private var didStartup = false
    private var handledIncomingURL = false
    private var toastTask: Task<Void, Never>?
    @ObservationIgnored private var pendingSettingsScrollAnchor: String?

    init(container: AppContainer? = nil, defaultsStore: ReadingDefaultsStore = ReadingDefaultsStore()) {
        self.container = container ?? AppContainer.live()
        self.defaultsStore = defaultsStore
        defaults = defaultsStore.current
        let storedBackupMs = (UserDefaults.standard.object(forKey: Self.lastBackupKey) as? NSNumber)?.int64Value
        if let storedBackupMs, storedBackupMs > 0 {
            lastBackupAtMs = storedBackupMs
        } else {
            lastBackupAtMs = nil
        }
    }

    // MARK: Startup

    func startup() async {
        guard !didStartup else { return }
        didStartup = true
        defaults = defaultsStore.current
        guard !handledIncomingURL, activeReader == nil else { return }
        guard defaults.launchDestination == .resumeLast else { return }
        if let last = try? await container.bookRepo.lastOpenedBook() {
            openBook(last)
        }
    }

    // MARK: Opening / closing

    func openBook(_ book: Book, target: ReaderTarget? = nil) {
        guard !book.isPlaceholderEntry else {
            alert = RectoAlert(
                title: "Want to read placeholder",
                message: "Attach an EPUB or CBZ to \(book.title) from the Library before opening it."
            )
            return
        }
        activeReader = ReaderSession(bookID: book.id, target: target)
    }

    func openReader(bookID: String, target: ReaderTarget? = nil) {
        activeReader = ReaderSession(bookID: bookID, target: target)
    }

    func closeReader() {
        activeReader = nil
        bumpDataRevision()
    }

    func openNotes(for bookID: String) {
        notesBookRequest = NotesBookRequest(bookID: bookID)
        selectedRootTab = .notes
    }

    /// Invoked by the dice button in the Library top bar.
    func requestDiceRoll() {
        selectedRootTab = .library
        diceRollRequestID += 1
    }

    // MARK: Settings

    func setDefaults(_ newValue: ReadingDefaults) {
        if defaults.appTheme != newValue.appTheme {
            RectoThemeRuntime.set(newValue.appTheme)
            ChromeAppearance.configure()
        }
        defaults = newValue
        defaultsStore.current = newValue
    }

    func updateDefaults(_ mutate: (inout ReadingDefaults) -> Void) {
        var copy = defaults
        mutate(&copy)
        setDefaults(copy)
    }

    func requestSettingsScroll(to anchor: String) {
        pendingSettingsScrollAnchor = anchor
    }

    func consumeSettingsScrollAnchor() -> String? {
        defer { pendingSettingsScrollAnchor = nil }
        return pendingSettingsScrollAnchor
    }

    // MARK: Deep links / incoming URLs

    func handleIncomingURL(_ url: URL) async {
        handledIncomingURL = true
        if url.isFileURL {
            await importURLs([url])
            return
        }
        guard let link = RectoDeepLinkParser.parse(url) else {
            alert = RectoAlert(
                title: "Link not supported",
                message: "This link isn't supported."
            )
            return
        }
        await handleDeepLink(link)
    }

    func handleDeepLink(_ link: RectoDeepLink) async {
        switch link {
        case let .open(hash, annotationID, progression):
            guard let book = try? await container.bookRepo.book(contentHash: hash) else {
                alert = RectoAlert(
                    title: "Book not found",
                    message: "This Recto link points to a book that is not in your library."
                )
                return
            }
            if let annotationID, let annotation = try? await container.annotationRepo.annotation(id: annotationID) {
                openBook(book, target: .annotation(annotation.id))
            } else if let progression {
                openBook(book, target: .progression(progression))
            } else {
                openBook(book)
            }
        }
    }

    // MARK: Import

    @discardableResult
    func importURLs(_ urls: [URL]) async -> ImportOutcome {
        guard !importing else { return ImportOutcome() }
        importing = true
        importStatus = "Preparing import…"
        defer {
            importing = false
            importStatus = nil
        }
        let service = ImportService(
            container: container,
            shrinkComicsOnImport: defaults.shrinkComicsOnImport
        )
        let outcome = await service.importURLs(
            urls,
            onProgress: { [weak self] status in
                self?.importStatus = status
            },
            onImported: { [weak self] _ in
                self?.bumpDataRevision()
            }
        )
        for imported in outcome.imported {
            await absorbMatchingPlaceholderIfNeeded(for: imported)
        }
        NSLog("[RectoImport] finished imported=%d duplicates=%d issues=%d", outcome.imported.count, outcome.duplicates.count, outcome.issues.count)
        bumpDataRevision()
        presentImportOutcome(outcome)
        return outcome
    }

    func importSampleBook() async {
        guard let url = Bundle.main.url(forResource: "alice", withExtension: "epub") else {
            alert = RectoAlert(title: "Sample unavailable", message: "The bundled sample book could not be found.")
            return
        }
        await importURLs([url])
    }

    func importKindleNotebook(from url: URL) async {
        guard !importing else { return }
        importing = true
        importStatus = "Reading Kindle notebook…"
        defer {
            importing = false
            importStatus = nil
        }
        do {
            let outcome = try await KindleImportService(container: container).importNotebook(from: url) { [weak self] status in
                self?.importStatus = status
            }
            bumpDataRevision()
            presentKindleOutcome(outcome)
        } catch {
            alert = RectoAlert(
                title: "Could not import Kindle notebook",
                message: error.localizedDescription
            )
        }
    }

    // MARK: Goodreads history

    func importGoodreadsHistory(from url: URL) async {
        defer { discardDisposableImportCopy(url) }
        do {
            let outcome = try await GoodreadsImportService(container: container).importHistory(from: url)
            if outcome.updatedBooks > 0
                || outcome.placeholdersAdded > 0
                || outcome.placeholdersUpdated > 0
                || outcome.tagsAdded > 0 {
                bumpDataRevision()
            }
            // Let the document picker dismissal finish before presenting the
            // summary alert; otherwise UIKit drops the alert because its
            // presenter is still dismissing the picker.
            try? await Task.sleep(nanoseconds: 380_000_000)
            if outcome.totalRecords == 0 {
                alert = RectoAlert(
                    title: "No books found",
                    message: "This Goodreads export didn’t contain any book rows."
                )
                return
            }
            let placeholdersChanged = outcome.placeholdersAdded + outcome.placeholdersUpdated
            if outcome.matchedBooks == 0 && placeholdersChanged == 0 {
                alert = RectoAlert(
                    title: "No matching books",
                    message: "None of the \(outcome.totalRecords) Goodreads \(outcome.totalRecords == 1 ? "row" : "rows") matched a book in your library. Import your books first, then try again."
                )
                return
            }
            var parts: [String] = []
            if outcome.matchedBooks > 0 {
                parts.append("Matched \(outcome.matchedBooks) of \(outcome.totalRecords) Goodreads \(outcome.totalRecords == 1 ? "book" : "books") in your library.")
            } else {
                parts.append("Read \(outcome.totalRecords) Goodreads \(outcome.totalRecords == 1 ? "row" : "rows").")
            }
            if outcome.updatedBooks > 0 {
                parts.append("Updated \(outcome.updatedBooks) \(outcome.updatedBooks == 1 ? "book" : "books") with imported status, rating, completion date, review or shelf tags.")
            } else if outcome.matchedBooks > 0 {
                parts.append("Everything matched was already up to date.")
            }
            if outcome.placeholdersAdded > 0 {
                parts.append("Added \(outcome.placeholdersAdded) \(outcome.placeholdersAdded == 1 ? "title" : "titles") to Reading List — attach a book file when ready.")
            }
            if outcome.placeholdersUpdated > 0 {
                parts.append("Refreshed \(outcome.placeholdersUpdated) \(outcome.placeholdersUpdated == 1 ? "title" : "titles") in Reading List.")
            }
            if outcome.tagsAdded > 0 {
                parts.append("Added \(outcome.tagsAdded) shelf \(outcome.tagsAdded == 1 ? "tag" : "tags").")
            }
            let skippedUnmatched = max(0, outcome.unmatchedRecords - placeholdersChanged)
            if skippedUnmatched > 0 {
                parts.append("\(skippedUnmatched) \(skippedUnmatched == 1 ? "row was" : "rows were") not in your library and skipped.")
            }
            if outcome.ambiguousRecords > 0 {
                parts.append("\(outcome.ambiguousRecords) \(outcome.ambiguousRecords == 1 ? "row matched" : "rows matched") more than one book and skipped.")
            }
            alert = RectoAlert(
                title: "Goodreads history imported",
                message: parts.joined(separator: " ")
            )
        } catch {
            // Some rows may already have been saved before a later write failed;
            // refresh the library so partial progress is reflected truthfully.
            bumpDataRevision()
            try? await Task.sleep(nanoseconds: 380_000_000)
            alert = RectoAlert(
                title: "Could not import Goodreads history",
                message: error.localizedDescription
            )
        }
    }

    private func discardDisposableImportCopy(_ url: URL) {
        let tmp = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().path
        let path = url.resolvingSymlinksInPath().path
        let root = tmp.hasSuffix("/") ? tmp : tmp + "/"
        guard path.hasPrefix(root) else { return }
        try? FileManager.default.removeItem(at: url)
    }

    private func presentKindleOutcome(_ outcome: KindleImportOutcome) {
        var parts: [String] = []
        if outcome.importedHighlights > 0 {
            parts.append("\(outcome.importedHighlights) highlight\(outcome.importedHighlights == 1 ? "" : "s")")
        }
        if outcome.importedNotes > 0 {
            parts.append("\(outcome.importedNotes) note\(outcome.importedNotes == 1 ? "" : "s")")
        }
        if outcome.importedBookmarks > 0 {
            parts.append("\(outcome.importedBookmarks) bookmark\(outcome.importedBookmarks == 1 ? "" : "s")")
        }
        guard !parts.isEmpty else {
            if outcome.skippedDuplicates > 0 {
                showToast("Already imported · \(outcome.book.title).")
            } else {
                showToast("Nothing to import.")
            }
            return
        }
        var message = "Imported \(Self.naturalList(parts)) into \(outcome.book.title)."
        if outcome.skippedDuplicates > 0 {
            message += " \(outcome.skippedDuplicates) already imported."
        }
        showToast(message)
    }

    private static func naturalList(_ parts: [String]) -> String {
        switch parts.count {
        case 0: return ""
        case 1: return parts[0]
        case 2: return "\(parts[0]) and \(parts[1])"
        default:
            return parts.dropLast().joined(separator: ", ") + ", and " + (parts.last ?? "")
        }
    }

    private func presentImportOutcome(_ outcome: ImportOutcome) {
        let importedCount = outcome.imported.count
        let duplicateCount = outcome.duplicates.count
        let issueCount = outcome.issues.count

        if importedCount > 0, duplicateCount == 0, issueCount == 0 {
            showToast(importedCount == 1 ? "Imported \(outcome.imported[0].title)." : "Imported \(importedCount) books.")
            return
        }

        if importedCount == 0, issueCount == 0, let duplicate = outcome.duplicates.first {
            let extra = duplicateCount > 1 ? " and \(duplicateCount - 1) more" : ""
            alert = RectoAlert(
                title: "Already in library",
                message: "Already in library: \(duplicate.title)\(extra)",
                primaryTitle: "Open",
                primaryAction: { [weak self] in self?.openBook(duplicate) },
                secondaryTitle: "OK",
                secondaryAction: nil
            )
            return
        }

        if importedCount == 0, duplicateCount == 0, let issue = outcome.issues.first {
            let extra = issueCount > 1 ? " (\(issueCount - 1) more failed)" : ""
            alert = RectoAlert(title: issue.kind.title, message: issue.message + extra)
            return
        }

        if importedCount == 0, duplicateCount == 0, issueCount == 0 {
            showToast("Nothing to import.")
            return
        }

        var parts: [String] = []
        if importedCount > 0 {
            parts.append(importedCount == 1 ? "Imported \(outcome.imported[0].title)." : "Imported \(importedCount) books.")
        }
        if duplicateCount > 0 {
            let extra = duplicateCount > 1 ? " and \(duplicateCount - 1) more" : ""
            parts.append("Already in library: \(outcome.duplicates[0].title)\(extra).")
        }
        if let issue = outcome.issues.first {
            let extra = issueCount > 1 ? " (\(issueCount - 1) more failed)" : ""
            parts.append(issue.message + extra)
        }
        alert = RectoAlert(title: "Import finished", message: parts.joined(separator: " "))
    }

    // MARK: Placeholder attachment

    /// Attaches an EPUB or CBZ to a Goodreads want-to-read placeholder,
    /// converting it into a readable library book while preserving imported
    /// history, tags and collection memberships.
    func attachBook(to placeholder: Book, from url: URL) async {
        guard placeholder.isPlaceholderEntry, !importing else { return }
        importing = true
        importStatus = "Attaching book…"
        defer {
            importing = false
            importStatus = nil
        }
        let outcome = await ImportService(
            container: container,
            shrinkComicsOnImport: defaults.shrinkComicsOnImport
        ).importURLs(
            [url],
            onProgress: { [weak self] status in
                self?.importStatus = status
            }
        )
        if let imported = outcome.imported.first {
            let merged = await mergePlaceholder(placeholder, into: imported)
            bumpDataRevision()
            showToast("Attached \(imported.format.label) to \(merged?.title ?? imported.title).")
        } else if let duplicate = outcome.duplicates.first {
            let merged = await mergePlaceholder(placeholder, into: duplicate)
            bumpDataRevision()
            showToast("Merged history into \(merged?.title ?? duplicate.title).")
        } else if let issue = outcome.issues.first {
            alert = RectoAlert(title: "Could not attach book", message: issue.message)
        } else {
            showToast("Nothing to import.")
        }
    }

    private func absorbMatchingPlaceholderIfNeeded(for imported: Book) async {
        let repo = container.bookRepo
        guard let placeholders = try? await repo.placeholderBooks() else { return }
        guard !placeholders.isEmpty else { return }
        if case let .match(placeholder) = KindleBookMatcher.bestMatch(
            title: imported.title,
            authors: imported.authors,
            in: placeholders
        ) {
            _ = await mergePlaceholder(placeholder, into: imported)
        }
    }

    @discardableResult
    private func mergePlaceholder(_ placeholder: Book, into target: Book) async -> Book? {
        guard placeholder.isPlaceholderEntry, placeholder.id != target.id else { return target }
        let repo = container.bookRepo
        var merged = target
        if placeholder.status != .unread {
            merged.status = placeholder.status
        }
        if let rating = placeholder.rating { merged.rating = rating }
        if let dateRead = placeholder.dateRead { merged.dateRead = dateRead }
        if let review = placeholder.review { merged.review = review }
        if merged.coverPath == nil || merged.coverPath?.isEmpty == true {
            if let placeholderCoverURL = container.fileStore.coverURL(for: placeholder),
               let coverData = try? Data(contentsOf: placeholderCoverURL),
               let copiedPath = try? container.fileStore.saveCoverData(coverData, hash: target.contentHash) {
                merged.coverPath = copiedPath
            }
        }
        merged.updatedAtMs = nowMs()
        do {
            try await repo.saveBook(merged)
            let targetTags = try await repo.tags(forBookID: target.id).map(\.name)
            let placeholderTags = try await repo.tags(forBookID: placeholder.id).map(\.name)
            let targetKeys = Set(targetTags.map { $0.lowercased() })
            let additions = placeholderTags.filter { !targetKeys.contains($0.lowercased()) }
            if !additions.isEmpty {
                _ = try await repo.setTags(bookID: target.id, names: targetTags + additions)
            }
            let targetCollections = Set(try await repo.collections(forBookID: target.id).map(\.id))
            let placeholderCollections = Set(try await repo.collections(forBookID: placeholder.id).map(\.id))
            let combinedCollections = targetCollections.union(placeholderCollections)
            if combinedCollections != targetCollections {
                try await repo.setCollections(bookID: target.id, collectionIDs: combinedCollections)
            }
            _ = try await repo.deleteBook(id: placeholder.id)
            container.fileStore.deleteBookFiles(hash: placeholder.contentHash)
            return merged
        } catch {
            return nil
        }
    }

    // MARK: Library actions

    func deleteBook(_ book: Book) async {
        do {
            let deleted = try await container.bookRepo.deleteBook(id: book.id)
            if deleted {
                container.fileStore.deleteBookFiles(hash: book.contentHash)
                CoverImageCache.shared.invalidate()
                if activeReader?.bookID == book.id { activeReader = nil }
                bumpDataRevision()
                showToast("Deleted \(book.title).")
            }
        } catch {
            alert = RectoAlert(title: "Could not delete book", message: error.localizedDescription)
        }
    }

    func deleteBooks(_ books: [Book]) async {
        guard !books.isEmpty else { return }
        var deleted = 0
        var failed = 0
        for book in books {
            do {
                if try await container.bookRepo.deleteBook(id: book.id) {
                    container.fileStore.deleteBookFiles(hash: book.contentHash)
                    if activeReader?.bookID == book.id {
                        activeReader = nil
                    }
                    deleted += 1
                }
            } catch {
                failed += 1
            }
        }
        if deleted > 0 {
            CoverImageCache.shared.invalidate()
            bumpDataRevision()
            if failed == 0 {
                showToast(deleted == 1 && books.count == 1 ? "Deleted \(books[0].title)." : "Deleted \(deleted) books.")
            }
        }
        if failed > 0 {
            alert = RectoAlert(
                title: "Could not delete every book",
                message: "\(failed) \(failed == 1 ? "book" : "books") could not be removed."
            )
        }
    }

    // MARK: Reading history export

    func exportGoodreadsHistoryCSV() async -> URL? {
        do {
            let repo = container.bookRepo
            let books = try await repo.allBooks()
            var shelvesByBookID: [String: [String]] = [:]
            for book in books {
                shelvesByBookID[book.id] = try await repo.tags(forBookID: book.id).map(\.name)
            }
            let csv = GoodreadsHistoryExporter.csv(for: books, shelvesByBookID: shelvesByBookID)
            let directory = FileManager.default.temporaryDirectory
                .appendingPathComponent("RectoExports", isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let url = directory.appendingPathComponent("Recto Goodreads History.csv")
            try? FileManager.default.removeItem(at: url)
            try Data(csv.utf8).write(to: url, options: [.atomic])
            return url
        } catch {
            alert = RectoAlert(
                title: "Could not export reading history",
                message: error.localizedDescription
            )
            return nil
        }
    }

    func bumpDataRevision() {
        dataRevision += 1
    }

    func showToast(_ text: String) {
        toast = text
        toastTask?.cancel()
        toastTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_400_000_000)
            guard !Task.isCancelled else { return }
            if self?.toast == text {
                self?.toast = nil
            }
        }
    }

    // MARK: Backup

    var lastBackupDate: Date? {
        guard let lastBackupAtMs else { return nil }
        return Date(timeIntervalSince1970: TimeInterval(lastBackupAtMs) / 1000)
    }

    func markBackupExported(at date: Date = Date()) {
        let timestamp = Int64(date.timeIntervalSince1970 * 1000)
        lastBackupAtMs = timestamp
        UserDefaults.standard.set(timestamp, forKey: Self.lastBackupKey)
    }

    func createBackup(includeEPUBFiles: Bool) async -> URL? {
        do {
            let url = try await BackupArchiveService(container: container).createBackupArchive(includeEPUBFiles: includeEPUBFiles)
            markBackupExported()
            return url
        } catch {
            alert = RectoAlert(title: "Backup failed", message: error.localizedDescription)
            return nil
        }
    }

    func previewBackupRestore(from url: URL) async -> BackupRestorePreview? {
        do {
            return try await BackupArchiveService(container: container).previewRestore(from: url)
        } catch let error as BackupError {
            alert = RectoAlert(
                title: "Could not read backup",
                message: error.errorDescription ?? "This archive does not look like a Recto backup."
            )
            return nil
        } catch {
            alert = RectoAlert(
                title: "Could not read backup",
                message: "This archive does not look like a Recto backup. Choose a .recto-backup.zip exported from Recto."
            )
            return nil
        }
    }

    func restoreBackup(from url: URL) async {
        do {
            let result = try await BackupArchiveService(container: container).restoreBackup(from: url)
            bumpDataRevision()
            CoverImageCache.shared.invalidate()
            var parts: [String] = []
            if result.booksAdded > 0 {
                parts.append("\(result.booksAdded) \(result.booksAdded == 1 ? "book" : "books") added")
            }
            if result.booksUpdated > 0 {
                parts.append("\(result.booksUpdated) updated")
            }
            if result.annotationsAdded > 0 {
                parts.append("\(result.annotationsAdded) \(result.annotationsAdded == 1 ? "highlight" : "highlights") restored")
            }
            if result.progressConflicts > 0 {
                parts.append("\(result.progressConflicts) \(result.progressConflicts == 1 ? "book" : "books") kept the reading position on this device")
            }
            if result.booksSkippedMissingFile > 0 {
                parts.append("\(result.booksSkippedMissingFile) \(result.booksSkippedMissingFile == 1 ? "book" : "books") couldn't be added because the backup didn't include the book file")
            }
            if parts.isEmpty { parts.append("Everything in this backup is already in your library") }
            alert = RectoAlert(
                title: "Backup restored",
                message: parts.joined(separator: " · ") + "."
            )
        } catch {
            alert = RectoAlert(title: "Restore failed", message: error.localizedDescription)
        }
    }
}
