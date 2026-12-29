import Foundation
import UIKit
import ReadiumShared
import RectoCore
import RectoData
import ReadiumZIPFoundation

enum ImportIssueKind: Equatable {
    case unsupportedFormat
    case drmProtected
    case corruptArchive
    case insufficientStorage
    case ioFailure
    case other

    var title: String {
        switch self {
        case .unsupportedFormat: return "Unsupported file"
        case .drmProtected: return "This book is DRM-protected"
        case .corruptArchive: return "Could not open file"
        case .insufficientStorage: return "Not enough free storage"
        case .ioFailure: return "Import failed"
        case .other: return "Import failed"
        }
    }
}

struct ImportIssue: Identifiable, Equatable {
    let id = UUID()
    let sourceName: String
    let kind: ImportIssueKind
    let message: String
}

struct ImportOutcome {
    var imported: [Book] = []
    var duplicates: [Book] = []
    var issues: [ImportIssue] = []
}

enum ImportServiceError: Error {
    case drmProtected
    case corruptArchive
    case noComicPages
}

/// Imports DRM-free EPUB books and CBZ comics, manga or manhwa archives from
/// Files, Open In, share sheet or folders into durable local storage. Runs on
/// the main actor for UI status updates; heavy hashing and copies run in
/// detached tasks.
@MainActor
final class ImportService {
    private let container: AppContainer
    private let shrinkComicsOnImport: Bool

    init(container: AppContainer, shrinkComicsOnImport: Bool = true) {
        self.container = container
        self.shrinkComicsOnImport = shrinkComicsOnImport
    }

    func importURLs(
        _ urls: [URL],
        onProgress: @escaping @MainActor (String) -> Void = { _ in },
        onImported: @escaping @MainActor (Book) -> Void = { _ in }
    ) async -> ImportOutcome {
        var outcome = ImportOutcome()
        var activeScopes: [URL] = []
        defer {
            for url in activeScopes {
                url.stopAccessingSecurityScopedResource()
            }
        }

        var collected: [URL] = []
        for source in urls {
            if source.startAccessingSecurityScopedResource() {
                activeScopes.append(source)
            }
            var isDirectory: ObjCBool = false
            let exists = FileManager.default.fileExists(atPath: source.path, isDirectory: &isDirectory)
            if exists && isDirectory.boolValue {
                let children = collectBooks(in: source)
                if children.isEmpty {
                    outcome.issues.append(ImportIssue(
                        sourceName: source.lastPathComponent,
                        kind: .unsupportedFormat,
                        message: "No .epub or .cbz files found in this folder."
                    ))
                }
                collected.append(contentsOf: children)
            } else {
                collected.append(source)
            }
        }

        // De-duplicate resolved file URLs while preserving order.
        var seen = Set<String>()
        let files = collected.filter { seen.insert($0.standardizedFileURL.path).inserted }
        let total = files.count
        NSLog("[RectoImport] starting import for %d file(s)", total)
        guard total > 0 else { return outcome }

        for (index, url) in files.enumerated() {
            onProgress(total == 1 ? "Importing…" : "Importing \(index + 1) of \(total)…")
            let result = await importFile(at: url)
            switch result {
            case let .success(book):
                outcome.imported.append(book)
                onImported(book)
            case let .duplicate(book):
                outcome.duplicates.append(book)
            case let .failure(issue):
                outcome.issues.append(issue)
            }
        }
        return outcome
    }

    enum FileResult {
        case success(Book)
        case duplicate(Book)
        case failure(ImportIssue)
    }

    private func collectBooks(in folder: URL) -> [URL] {
        guard let enumerator = FileManager.default.enumerator(
            at: folder,
            includingPropertiesForKeys: [.isRegularFileKey, .isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else { return [] }
        var urls: [URL] = []
        for case let url as URL in enumerator {
            guard BookFormat.from(fileExtension: url.pathExtension) != nil else { continue }
            let values = try? url.resourceValues(forKeys: [.isRegularFileKey])
            if values?.isRegularFile == true {
                urls.append(url)
            }
        }
        return urls.sorted { $0.path.localizedCaseInsensitiveCompare($1.path) == .orderedAscending }
    }

    private func importFile(at sourceURL: URL) async -> FileResult {
        let fileName = sourceURL.lastPathComponent
        let baseName = sourceURL.deletingPathExtension().lastPathComponent

        // Copy-mode pickers place disposable copies in the app's tmp Inbox;
        // remove the inbox copy once this file has been staged or rejected.
        let isDisposableCopy = Self.isInsideTemporaryDirectory(sourceURL)
        defer {
            if isDisposableCopy {
                try? FileManager.default.removeItem(at: sourceURL)
            }
        }

        guard let format = BookFormat.from(fileExtension: sourceURL.pathExtension) else {
            let ext = sourceURL.pathExtension.lowercased()
            let message: String
            if ext == "cbr" || ext == "cb7" {
                message = "\(ext.uppercased()) archives aren’t supported yet. Extract the pages and zip them as a .cbz file (or convert with a comic tool), then import the CBZ."
            } else {
                message = "Only DRM-free EPUB and CBZ files can be imported."
            }
            return .failure(ImportIssue(
                sourceName: fileName,
                kind: .unsupportedFormat,
                message: message
            ))
        }

        // Materialize the selected (possibly iCloud-backed) file into a local
        // staging copy with file coordination. Copying runs off the main actor
        // so the picker dismisses immediately and progress stays responsive.
        let tempURL: URL
        do {
            tempURL = try container.fileStore.makeTempURL(fileExtension: format.fileExtension)
        } catch {
            return .failure(ImportIssue(
                sourceName: fileName,
                kind: .ioFailure,
                message: "Could not prepare storage for \(fileName)."
            ))
        }
        var tempConsumed = false
        var workingURL = tempURL
        var shrinkTempURL: URL?
        defer {
            if !tempConsumed {
                container.fileStore.discardTemp(workingURL)
            }
            if tempURL != workingURL {
                container.fileStore.discardTemp(tempURL)
            }
            if let shrinkTempURL, shrinkTempURL != workingURL {
                container.fileStore.discardTemp(shrinkTempURL)
            }
        }

        do {
            let src = sourceURL
            let dst = tempURL
            try await Task.detached(priority: .userInitiated) {
                try Self.copyCoordinated(from: src, to: dst)
            }.value
            NSLog("[RectoImport] staged file successfully")
        } catch {
            NSLog("[RectoImport] staging failed: %@", String(describing: error))
            return .failure(ImportIssue(
                sourceName: fileName,
                kind: .ioFailure,
                message: "Could not read \(fileName). Make sure the file is downloaded and try again."
            ))
        }

        // By default shrink CBZ comics before they are hashed and stored. The
        // Blood shrinker re-encodes pages at high quality and keeps the
        // original archive whenever it cannot make it smaller, so a failed or
        // non-beneficial shrink never blocks the import.
        if format == .cbz, shrinkComicsOnImport,
           let candidateURL = try? container.fileStore.makeTempURL(fileExtension: format.fileExtension)
        {
            shrinkTempURL = candidateURL
            let src = tempURL
            let dst = candidateURL
            let outcome = await Task.detached(priority: .userInitiated) {
                ComicShrinkService.shrink(from: src, to: dst)
            }.value
            switch outcome {
            case let .shrunk(originalBytes, shrunkBytes):
                workingURL = candidateURL
                container.fileStore.discardTemp(tempURL)
                NSLog("[RectoImport] shrunk CBZ %lld -> %lld bytes", originalBytes, shrunkBytes)
            case let .keptOriginal(bytes):
                container.fileStore.discardTemp(candidateURL)
                shrinkTempURL = nil
                NSLog("[RectoImport] kept original CBZ (%lld bytes)", bytes)
            case let .failed(status):
                container.fileStore.discardTemp(candidateURL)
                shrinkTempURL = nil
                NSLog("[RectoImport] CBZ shrink skipped (status %d)", status)
            }
        }

        let attributes = try? FileManager.default.attributesOfItem(atPath: workingURL.path)
        let fileSize = (attributes?[.size] as? NSNumber)?.intValue ?? 0

        // Storage check before parsing and committing.
        do {
            try container.fileStore.checkCapacity(forImportingBytes: Int64(fileSize))
        } catch {
            return .failure(ImportIssue(
                sourceName: fileName,
                kind: .insufficientStorage,
                message: "Not enough free storage on device to import \(fileName)."
            ))
        }

        // Hash off the main actor.
        let hashes: ContentHashResult
        do {
            let url = workingURL
            hashes = try await Task.detached(priority: .userInitiated) {
                try ContentHasher.hash(fileAt: url)
            }.value
        } catch {
            return .failure(ImportIssue(
                sourceName: fileName,
                kind: .ioFailure,
                message: "Could not read \(fileName). The file may be unavailable."
            ))
        }

        // Duplicate check by stable partial-MD5 content hash.
        if let existing = try? await container.bookRepo.book(contentHash: hashes.partialMD5) {
            NSLog("[RectoImport] duplicate book detected")
            return .duplicate(existing)
        }
        NSLog("[RectoImport] hashed staged %@", format.label)

        // Inspect archive structure / DRM before handing to Readium.
        do {
            switch format {
            case .epub:
                try await inspectEPUBForDRM(at: workingURL)
            case .cbz:
                try await inspectComicArchive(at: workingURL)
            }
        } catch ImportServiceError.drmProtected {
            return .failure(ImportIssue(
                sourceName: fileName,
                kind: .drmProtected,
                message: "This book is DRM-protected. Recto only opens DRM-free EPUB and CBZ files."
            ))
        } catch ImportServiceError.noComicPages {
            return .failure(ImportIssue(
                sourceName: fileName,
                kind: .corruptArchive,
                message: "This CBZ doesn’t contain any comic page images."
            ))
        } catch {
            return .failure(ImportIssue(
                sourceName: fileName,
                kind: .corruptArchive,
                message: "Could not open file — archive appears damaged."
            ))
        }

        NSLog("[RectoImport] archive inspection passed")
        // Parse with Readium.
        let opened = await container.readium.openPublication(at: workingURL)

        let publication: Publication
        switch opened {
        case let .success(value):
            if value.isRestricted || value.isProtected {
                return .failure(ImportIssue(
                    sourceName: fileName,
                    kind: .drmProtected,
                    message: "This book is DRM-protected. Recto only opens DRM-free EPUB and CBZ files."
                ))
            }
            publication = value
        case let .failure(error):
            switch error {
            case .formatNotSupported:
                return .failure(ImportIssue(
                    sourceName: fileName,
                    kind: .corruptArchive,
                    message: format == .cbz
                        ? "Could not open comic — the archive is damaged or has no readable pages."
                        : "Could not open file — archive appears damaged."
                ))
            case .reading:
                return .failure(ImportIssue(
                    sourceName: fileName,
                    kind: .corruptArchive,
                    message: format == .cbz
                        ? "Could not open comic — the archive is damaged or has no readable pages."
                        : "Could not open file — archive appears damaged."
                ))
            }
        }

        // Extract metadata.
        let metadata = publication.metadata
        let title = nonEmpty(metadata.title) ?? nonEmpty(baseName) ?? "Untitled"
        var authorNames = metadata.authors.map(\.name).filter { !$0.isEmpty }
        if authorNames.isEmpty, format == .cbz {
            authorNames = metadata.pencilers.map(\.name).filter { !$0.isEmpty }
        }
        let authors = authorNames.isEmpty ? "Unknown" : authorNames.joined(separator: ", ")
        let series = metadata.belongsToSeries.first
        let seriesName = nonEmpty(series?.name)
        let seriesIndex = series?.position
        let language = nonEmpty(metadata.languages.first)
        let publisher = nonEmpty(metadata.publishers.first?.name)
        let published: String? = metadata.published.map { date in
            let formatter = DateFormatter()
            formatter.calendar = Calendar(identifier: .gregorian)
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = "yyyy-MM-dd"
            return formatter.string(from: date)
        }
        let synopsis = nonEmpty(metadata.description)
        let fallbackHue = RectoFormatting.fallbackHueIndex(forHash: hashes.partialMD5)

        // Cover extraction (raster or SVG rendered to bitmap by Readium).
        var coverData: Data?
        if format == .cbz {
            if case let .success(image?) = await publication.coverFitting(
                maxSize: CGSize(width: 1024, height: 1536)
            ) {
                coverData = image.jpegData(compressionQuality: 0.86)
            }
        } else if case let .success(image?) = await publication.cover() {
            coverData = image.jpegData(compressionQuality: 0.86)
        }

        // Commit the book file and save the cover before touching SQLite.
        let relativePath: String
        do {
            relativePath = try container.fileStore.commitBook(
                from: workingURL,
                hash: hashes.partialMD5,
                format: format
            )
            tempConsumed = true
        } catch {
            return .failure(ImportIssue(
                sourceName: fileName,
                kind: .insufficientStorage,
                message: "Not enough free storage on device to import \(fileName)."
            ))
        }

        var coverPath: String?
        if let coverData {
            coverPath = try? container.fileStore.saveCoverData(coverData, hash: hashes.partialMD5)
        }

        let now = nowMs()
        var book = Book(
            contentHash: hashes.partialMD5,
            sha256: hashes.sha256,
            filePath: relativePath,
            fileSizeBytes: fileSize,
            title: title,
            authors: authors,
            seriesName: seriesName,
            seriesIndex: seriesIndex,
            language: language,
            publisher: publisher,
            published: published,
            synopsis: synopsis,
            coverPath: coverPath,
            fallbackHueIndex: fallbackHue,
            status: .unread,
            wordCount: format == .epub ? RectoFormatting.wordCountEstimate(fileSizeBytes: fileSize) : nil,
            addedAtMs: now,
            lastOpenedAtMs: nil,
            updatedAtMs: now
        )
        if let first = metadata.authors.first {
            let sort = nonEmpty(first.sortAs) ?? BookSorting.sortAuthor(for: authors)
            book.sortAuthor = sort
        }
        book.sortTitle = BookSorting.sortTitle(for: title)

        do {
            try await container.bookRepo.saveBook(book)
        } catch {
            NSLog("[RectoImport] database save failed: %@", String(describing: error))
            container.fileStore.deleteBookFiles(hash: hashes.partialMD5)
            return .failure(ImportIssue(
                sourceName: fileName,
                kind: .ioFailure,
                message: "Could not save \(title) to your library."
            ))
        }
        NSLog("[RectoImport] saved book successfully")
        return .success(book)
    }

    // MARK: Staging

    private nonisolated static func isInsideTemporaryDirectory(_ url: URL) -> Bool {
        let tmp = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().path
        let path = url.resolvingSymlinksInPath().path
        let root = tmp.hasSuffix("/") ? tmp : tmp + "/"
        return path.hasPrefix(root)
    }

    /// Copies a user-selected file into local staging while coordinating with
    /// File Provider. Coordinated reads trigger iCloud downloads and avoid
    /// racing a placeholder that is not yet materialized on disk.
    private nonisolated static func copyCoordinated(from source: URL, to destination: URL) throws {
        let fm = FileManager.default
        if let values = try? source.resourceValues(forKeys: [.isUbiquitousItemKey]),
           values.isUbiquitousItem == true
        {
            try? fm.startDownloadingUbiquitousItem(at: source)
        }

        var coordinationError: NSError?
        var copyError: Error?
        let coordinator = NSFileCoordinator(filePresenter: nil)
        coordinator.coordinate(readingItemAt: source, options: [], error: &coordinationError) { readURL in
            do {
                if fm.fileExists(atPath: destination.path) {
                    try fm.removeItem(at: destination)
                }
                try fm.copyItem(at: readURL, to: destination)
            } catch {
                copyError = error
            }
        }
        if let coordinationError { throw coordinationError }
        if let copyError { throw copyError }
    }

    // MARK: DRM / archive inspection

    private func inspectComicArchive(at url: URL) async throws {
        let archive: Archive
        do {
            archive = try await Archive(url: url, accessMode: .read)
        } catch {
            throw ImportServiceError.corruptArchive
        }

        let entries: [Entry]
        do {
            entries = try await archive.entries()
        } catch {
            throw ImportServiceError.corruptArchive
        }
        guard !entries.isEmpty else { throw ImportServiceError.corruptArchive }

        let hasPage = entries.contains { entry in
            let name = entry.path.split(separator: "/").last.map(String.init) ?? entry.path
            guard !name.hasPrefix("."), name.lowercased() != "thumbs.db" else { return false }
            return BookFormat.isComicPageExtension((name as NSString).pathExtension)
        }
        guard hasPage else { throw ImportServiceError.noComicPages }
    }

    private func inspectEPUBForDRM(at url: URL) async throws {
        let archive: Archive
        do {
            archive = try await Archive(url: url, accessMode: .read)
        } catch {
            throw ImportServiceError.corruptArchive
        }

        let entries: [Entry]
        do {
            entries = try await archive.entries()
        } catch {
            throw ImportServiceError.corruptArchive
        }
        guard !entries.isEmpty else { throw ImportServiceError.corruptArchive }

        let paths = Set(entries.map(\.path))
        guard paths.contains("META-INF/container.xml") else {
            throw ImportServiceError.corruptArchive
        }

        let lowerPaths = Set(paths.map { $0.lowercased() })
        if lowerPaths.contains("meta-inf/rights.xml")
            || lowerPaths.contains("meta-inf/sinf.xml")
            || lowerPaths.contains("meta-inf/license.lcpl")
        {
            throw ImportServiceError.drmProtected
        }

        if let entry = entries.first(where: { $0.path.lowercased() == "meta-inf/encryption.xml" }) {
            let inspectDirectory = container.fileStore.tempDirectory
                .appendingPathComponent("inspect-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: inspectDirectory, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: inspectDirectory) }
            let xmlURL = inspectDirectory.appendingPathComponent("encryption.xml")
            do {
                _ = try await archive.extract(entry, to: xmlURL)
            } catch {
                throw ImportServiceError.corruptArchive
            }
            let xml = (try? String(contentsOf: xmlURL, encoding: .utf8)) ?? ""
            let allowedAlgorithms: Set<String> = [
                "http://www.idpf.org/2008/embedding",
                "http://ns.adobe.com/pdf/enc#RC",
            ]
            let pattern = #"Algorithm\s*=\s*["']([^"']+)["']"#
            let regex = try? NSRegularExpression(pattern: pattern)
            let range = NSRange(xml.startIndex..., in: xml)
            let matches = regex?.matches(in: xml, range: range) ?? []
            for match in matches {
                guard
                    match.numberOfRanges > 1,
                    let algorithmRange = Range(match.range(at: 1), in: xml)
                else { continue }
                let algorithm = String(xml[algorithmRange])
                if !allowedAlgorithms.contains(algorithm) {
                    throw ImportServiceError.drmProtected
                }
            }
        }
    }

    private func nonEmpty(_ value: String?) -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }
}
