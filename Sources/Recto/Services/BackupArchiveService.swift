import Foundation
import ReadiumZIPFoundation
import RectoCore
import RectoData

/// Builds and restores `.recto-backup.zip` archives. The archive contains
/// `recto-metadata.json` and, optionally, the durable `Books/` files.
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
    /// it non-destructively. Backup EPUB files are copied into durable storage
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

        // Copy any backed-up EPUB files into durable storage without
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
                if FileManager.default.fileExists(atPath: destination.path) {
                    if relative.hasSuffix("/book.epub") {
                        availableBookHashes.insert(hash)
                    }
                    continue
                }
                try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
                try FileManager.default.copyItem(at: fileURL, to: destination)
                if relative.hasSuffix("/book.epub") {
                    availableBookHashes.insert(hash)
                }
            }
            // Existing local books are always available to merge metadata into.
            for hash in existingHashes
            where FileManager.default.fileExists(atPath: container.fileStore.url(forRelativePath: container.fileStore.standardBookRelativePath(hash: hash)).path) {
                availableBookHashes.insert(hash)
            }
        } else if manifest.includesEpubFiles {
            // No Books directory in the archive: nothing new can be restored,
            // existing local books may still receive annotations/metadata.
            for hash in try await container.bookRepo.booksByHashKeys() {
                if FileManager.default.fileExists(atPath: container.fileStore.url(forRelativePath: container.fileStore.standardBookRelativePath(hash: hash)).path) {
                    availableBookHashes.insert(hash)
                }
            }
        } else {
            for hash in try await container.bookRepo.booksByHashKeys() {
                if FileManager.default.fileExists(atPath: container.fileStore.url(forRelativePath: container.fileStore.standardBookRelativePath(hash: hash)).path) {
                    availableBookHashes.insert(hash)
                }
            }
        }

        return try await BackupMerger(db: container.db).merge(manifest: manifest, availableBookHashes: availableBookHashes)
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
