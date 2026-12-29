import Foundation
import ReadiumZIPFoundation
import RectoCore
import RectoData

/// Read-only summary of a `.recto-backup.zip` archive shown before restore.
struct BackupRestorePreview: Identifiable, Sendable {
    let id = UUID()
    let archiveURL: URL
    let archiveName: String
    let exportedAt: String
    let schemaVersion: Int
    let includesBookFiles: Bool
    let totalBooks: Int
    let newBooks: Int
    let existingBooks: Int
    let annotationCount: Int
    let bookmarkCount: Int
    let collectionCount: Int
    let readingSessionCount: Int
    let archivedBookFileCount: Int
    let missingBookFileCount: Int
}

/// Builds and restores `.recto-backup.zip` archives. The archive contains
/// `recto-metadata.json` and, optionally, the durable `Books/` files (EPUB and
/// CBZ).
@MainActor
final class BackupArchiveService {
    private let container: AppContainer

    init(container: AppContainer) {
        self.container = container
    }

    /// Creates a backup archive in the temporary directory and returns its URL.
    func createBackupArchive(includeEPUBFiles: Bool) async throws -> URL {
        let data = try await container.bookRepo.exportBackupData()
        let manifest = BackupManifest(
            exportedAt: BackupFormatter.exportTimestamp(),
            deviceId: container.deviceID,
            includesEpubFiles: includeEPUBFiles,
            data: data
        )
        let metadataData = try manifest.encoded()

        let staging = container.fileStore.tempDirectory
            .appendingPathComponent("backup-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: staging) }

        let metadataURL = staging.appendingPathComponent(BackupFormatter.metadataFilename)
        try metadataData.write(to: metadataURL, options: [.atomic])

        var filesToArchive: [(path: String, url: URL)] = [
            (BackupFormatter.metadataFilename, metadataURL),
        ]

        if includeEPUBFiles {
            let booksDirectory = container.fileStore.booksDirectory
            for fileURL in Self.regularFiles(under: booksDirectory) {
                let relative = fileURL.path.replacingOccurrences(of: booksDirectory.path + "/", with: "")
                guard !relative.isEmpty else { continue }
                filesToArchive.append(("Books/\(relative)", fileURL))
            }
        }

        let archiveURL = container.fileStore.tempDirectory
            .appendingPathComponent("Recto Backup \(Self.timestampForFilename(Date())).recto-backup.zip")
        try? FileManager.default.removeItem(at: archiveURL)

        let archive = try await Archive(url: archiveURL, accessMode: .create)
        for file in filesToArchive.sorted(by: { $0.path < $1.path }) {
            try await archive.addEntry(with: file.path, fileURL: file.url, compressionMethod: .deflate)
        }
        return archiveURL
    }

    /// Extracts a backup archive safely into a temporary directory and merges
    /// it non-destructively. Backup book files are copied into durable storage
    /// only when the local copy is missing.
    func restoreBackup(from archiveURL: URL) async throws -> BackupMergeResult {
        let scoped = archiveURL.startAccessingSecurityScopedResource()
        defer { if scoped { archiveURL.stopAccessingSecurityScopedResource() } }

        let staging = container.fileStore.tempDirectory
            .appendingPathComponent("restore-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: staging) }

        let archive = try await Archive(url: archiveURL, accessMode: .read)
        let entries = try await archive.entries()
        let allowedRoot = staging.standardizedFileURL.path

        for entry in entries where entry.type == .file {
            let path = entry.path
            guard !path.hasPrefix("/"), !path.contains(".."), !path.contains("\\") else {
                continue
            }
            guard path == BackupFormatter.metadataFilename || path.hasPrefix("Books/") else {
                continue
            }
            let destination = staging.appendingPathComponent(path).standardizedFileURL
            guard destination.path.hasPrefix(allowedRoot + "/") else { continue }
            try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
            if FileManager.default.fileExists(atPath: destination.path) {
                try FileManager.default.removeItem(at: destination)
            }
            _ = try await archive.extract(entry, to: destination)
        }

        let metadataURL = staging.appendingPathComponent(BackupFormatter.metadataFilename)
        guard FileManager.default.fileExists(atPath: metadataURL.path) else {
            throw BackupError.missingMetadata
        }
        let manifest = try BackupManifest.decode(from: Data(contentsOf: metadataURL))
        guard manifest.schemaVersion <= BackupManifest.currentVersion else {
            throw BackupError.unsupportedVersion(manifest.schemaVersion)
        }

        // Copy any backed-up book files into durable storage without
        // overwriting local files that already exist.
        var availableBookHashes = Set<String>()
        let backupBooksDirectory = staging.appendingPathComponent("Books", isDirectory: true)
        if FileManager.default.fileExists(atPath: backupBooksDirectory.path) {
            let existingHashes = try await container.bookRepo.booksByHashKeys()
            for fileURL in Self.regularFiles(under: backupBooksDirectory) {
                let relative = fileURL.path.replacingOccurrences(of: backupBooksDirectory.path + "/", with: "")
                let components = relative.split(separator: "/")
                guard let hash = components.first.map(String.init), !hash.isEmpty else { continue }
                let destination = container.fileStore.booksDirectory.appendingPathComponent(relative)
                let isStandardBookFile = Self.isStandardBookFile(relative)
                if FileManager.default.fileExists(atPath: destination.path) {
                    if isStandardBookFile {
                        availableBookHashes.insert(hash)
                    }
                    continue
                }
                try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
                try FileManager.default.copyItem(at: fileURL, to: destination)
                if isStandardBookFile {
                    availableBookHashes.insert(hash)
                }
            }
            // Existing local books are always available to merge metadata into.
            for hash in existingHashes
            where container.fileStore.existingBookURL(hash: hash) != nil {
                availableBookHashes.insert(hash)
            }
        } else if manifest.includesEpubFiles {
            // No Books directory in the archive: nothing new can be restored,
            // existing local books may still receive annotations/metadata.
            for hash in try await container.bookRepo.booksByHashKeys() {
                if container.fileStore.existingBookURL(hash: hash) != nil {
                    availableBookHashes.insert(hash)
                }
            }
        } else {
            for hash in try await container.bookRepo.booksByHashKeys() {
                if container.fileStore.existingBookURL(hash: hash) != nil {
                    availableBookHashes.insert(hash)
                }
            }
        }

        return try await BackupMerger(db: container.db).merge(manifest: manifest, availableBookHashes: availableBookHashes)
    }

    /// Inspects a backup archive without extracting book files or mutating the
    /// library. Only the metadata file is extracted to a temporary directory.
    func previewRestore(from archiveURL: URL) async throws -> BackupRestorePreview {
        let scoped = archiveURL.startAccessingSecurityScopedResource()
        defer { if scoped { archiveURL.stopAccessingSecurityScopedResource() } }

        let staging = container.fileStore.tempDirectory
            .appendingPathComponent("preview-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: staging) }

        let archive = try await Archive(url: archiveURL, accessMode: .read)
        let entries = try await archive.entries()

        var archivedHashes = Set<String>()
        var archivedBookFileCount = 0
        for entry in entries where entry.type == .file {
            let path = entry.path
            guard !path.hasPrefix("/"), !path.contains(".."), !path.contains("\\") else {
                continue
            }
            guard path.hasPrefix("Books/") else { continue }
            let relative = String(path.dropFirst("Books/".count))
            guard Self.isStandardBookFile(relative) else { continue }
            let components = relative.split(separator: "/")
            guard let hash = components.first.map(String.init), !hash.isEmpty else { continue }
            archivedHashes.insert(hash)
            archivedBookFileCount += 1
        }

        guard let metadataEntry = entries.first(where: {
            $0.type == .file && $0.path == BackupFormatter.metadataFilename
        }) else {
            throw BackupError.missingMetadata
        }
        let metadataURL = staging.appendingPathComponent(BackupFormatter.metadataFilename)
        _ = try await archive.extract(metadataEntry, to: metadataURL)
        let manifest = try BackupManifest.decode(from: Data(contentsOf: metadataURL))
        guard manifest.schemaVersion <= BackupManifest.currentVersion else {
            throw BackupError.unsupportedVersion(manifest.schemaVersion)
        }

        let localHashes = try await container.bookRepo.booksByHashKeys()
        let localFileHashes = Set(localHashes.filter { hash in
            container.fileStore.existingBookURL(hash: hash) != nil
        })

        var newBooks = 0
        var existingBooks = 0
        var missingBookFileCount = 0
        for book in manifest.books {
            if localHashes.contains(book.contentHash) {
                existingBooks += 1
            } else {
                newBooks += 1
            }
            guard !book.isPlaceholderEntry else { continue }
            if !localFileHashes.contains(book.contentHash) && !archivedHashes.contains(book.contentHash) {
                missingBookFileCount += 1
            }
        }

        return BackupRestorePreview(
            archiveURL: archiveURL,
            archiveName: archiveURL.lastPathComponent,
            exportedAt: manifest.exportedAt,
            schemaVersion: manifest.schemaVersion,
            includesBookFiles: manifest.includesEpubFiles,
            totalBooks: manifest.books.count,
            newBooks: newBooks,
            existingBooks: existingBooks,
            annotationCount: manifest.annotations.count,
            bookmarkCount: manifest.bookmarks.count,
            collectionCount: manifest.collections.count,
            readingSessionCount: manifest.readingSessions.count,
            archivedBookFileCount: archivedBookFileCount,
            missingBookFileCount: missingBookFileCount
        )
    }

    /// Recognises `Books/<hash>/book.epub` and `book.cbz` entries inside a
    /// backup so restored hashes match their durable file.
    private static func isStandardBookFile(_ relativePath: String) -> Bool {
        let components = relativePath.split(separator: "/")
        guard components.count == 2 else { return false }
        let fileName = String(components[1])
        guard fileName.hasPrefix("book.") else { return false }
        return BookFormat.from(fileExtension: String(fileName.dropFirst("book.".count))) != nil
    }

    private static func regularFiles(under root: URL) -> [URL] {
        guard let enumerator = FileManager.default.enumerator(
            at: root,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else { return [] }
        var result: [URL] = []
        for case let fileURL as URL in enumerator {
            let values = try? fileURL.resourceValues(forKeys: [.isRegularFileKey])
            if values?.isRegularFile == true {
                result.append(fileURL)
            }
        }
        return result
    }

    private static func timestampForFilename(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH.mm"
        return formatter.string(from: date)
    }
}

enum BackupError: Error, LocalizedError {
    case missingMetadata
    case unsupportedVersion(Int)
    case unreadableArchive

    var errorDescription: String? {
        switch self {
        case .missingMetadata:
            return "This archive does not contain a Recto backup metadata file."
        case let .unsupportedVersion(version):
            return "This backup was created by a newer version of Recto (schema \(version))."
        case .unreadableArchive:
            return "The backup archive appears damaged."
        }
    }
}

extension BookRepository {
    /// Helper used by backup restore to know which hashes already exist.
    public func booksByHashKeys() async throws -> Set<String> {
        let books = try await allBooks()
        return Set(books.map(\.contentHash))
    }
}
