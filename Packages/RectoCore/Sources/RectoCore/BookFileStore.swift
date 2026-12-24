import Foundation

public enum BookFileStoreError: Error, LocalizedError {
    case unavailableApplicationSupport
    case insufficientStorage(requiredBytes: Int64, availableBytes: Int64)

    public var errorDescription: String? {
        switch self {
        case .unavailableApplicationSupport:
            return "Application Support storage is unavailable."
        case let .insufficientStorage(required, available):
            return "Not enough free storage on device. Need \(RectoFormatting.byteCount(required)), available \(RectoFormatting.byteCount(available))."
        }
    }
}

/// Durable local storage under `Application Support/Recto`.
///
/// Imported books are copied into `Books/<content_hash>/book.<format>` so
/// reading never depends on temporary security-scoped URLs or iCloud-evictable
/// file providers. Covers are cached beside the book in the same hash
/// directory.
public final class BookFileStore {
    public let rootURL: URL

    public init(rootURL: URL) {
        self.rootURL = rootURL
    }

    public static func live() throws -> BookFileStore {
        guard let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            throw BookFileStoreError.unavailableApplicationSupport
        }
        let store = BookFileStore(rootURL: base.appendingPathComponent("Recto", isDirectory: true))
        try store.ensureDirectories()
        return store
    }

    public var databaseURL: URL {
        rootURL.appendingPathComponent("recto.sqlite", isDirectory: false)
    }

    public var booksDirectory: URL {
        rootURL.appendingPathComponent("Books", isDirectory: true)
    }

    public var tempDirectory: URL {
        rootURL.appendingPathComponent("Temp", isDirectory: true)
    }

    public func ensureDirectories() throws {
        let fm = FileManager.default
        try fm.createDirectory(at: rootURL, withIntermediateDirectories: true)
        try fm.createDirectory(at: booksDirectory, withIntermediateDirectories: true)
        try fm.createDirectory(at: tempDirectory, withIntermediateDirectories: true)
    }

    // MARK: Relative paths

    public func standardBookRelativePath(hash: String, format: BookFormat = .epub) -> String {
        "Books/\(safeComponent(hash))/\(format.standardBookFileName)"
    }

    public func standardCoverRelativePath(hash: String) -> String {
        "Books/\(safeComponent(hash))/cover.jpg"
    }

    public func url(forRelativePath path: String) -> URL {
        rootURL.appendingPathComponent(path, isDirectory: false)
    }

    public func bookURL(for book: Book) -> URL {
        url(forRelativePath: book.filePath)
    }

    /// Returns the durable file URL for a book hash in any supported format.
    public func existingBookURL(hash: String) -> URL? {
        for format in BookFormat.allCases {
            let candidate = url(forRelativePath: standardBookRelativePath(hash: hash, format: format))
            if FileManager.default.fileExists(atPath: candidate.path) {
                return candidate
            }
        }
        return nil
    }

    public func coverURL(for book: Book) -> URL? {
        guard let coverPath = book.coverPath, !coverPath.isEmpty else { return nil }
        let url = url(forRelativePath: coverPath)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    public func coverURL(relativePath: String?) -> URL? {
        guard let relativePath, !relativePath.isEmpty else { return nil }
        let url = url(forRelativePath: relativePath)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    // MARK: Import staging

    public func makeTempURL(fileExtension: String = "epub") throws -> URL {
        try ensureDirectories()
        let name = "\(UUID().uuidString).\(fileExtension)"
        return tempDirectory.appendingPathComponent(name, isDirectory: false)
    }

    public func discardTemp(_ url: URL) {
        guard url.path.hasPrefix(tempDirectory.path) else { return }
        try? FileManager.default.removeItem(at: url)
    }

    /// Moves a staged book file into its durable hash directory. Never
    /// overwrites an existing durable file (duplicates are handled before this
    /// call).
    @discardableResult
    public func commitBook(from tempURL: URL, hash: String, format: BookFormat = .epub) throws -> String {
        try ensureDirectories()
        let relativePath = standardBookRelativePath(hash: hash, format: format)
        let destination = url(forRelativePath: relativePath)
        let fm = FileManager.default
        if fm.fileExists(atPath: destination.path) {
            discardTemp(tempURL)
            return relativePath
        }
        try fm.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        do {
            try fm.moveItem(at: tempURL, to: destination)
        } catch {
            // Cross-volume fallback should not normally be needed, but keeps
            // imports reliable if staging and destination ever differ.
            try fm.copyItem(at: tempURL, to: destination)
            try? fm.removeItem(at: tempURL)
        }
        return relativePath
    }

    // MARK: Covers

    @discardableResult
    public func saveCoverData(_ data: Data, hash: String) throws -> String {
        try ensureDirectories()
        let relativePath = standardCoverRelativePath(hash: hash)
        let destination = url(forRelativePath: relativePath)
        try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: destination, options: [.atomic])
        return relativePath
    }

    /// User-replaced covers use a unique filename so image caches never show
    /// a stale bitmap; the previous cover file is removed afterwards.
    @discardableResult
    public func saveUserCoverData(_ data: Data, hash: String, replacing oldRelativePath: String?) throws -> String {
        try ensureDirectories()
        let relativePath = "Books/\(safeComponent(hash))/cover-\(UUID().uuidString).jpg"
        let destination = url(forRelativePath: relativePath)
        try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: destination, options: [.atomic])
        if let oldRelativePath, oldRelativePath != relativePath {
            removeCover(relativePath: oldRelativePath)
        }
        return relativePath
    }

    public func removeCover(relativePath: String?) {
        guard let relativePath, !relativePath.isEmpty else { return }
        let url = url(forRelativePath: relativePath)
        guard url.path.hasPrefix(booksDirectory.path) else { return }
        try? FileManager.default.removeItem(at: url)
    }

    public func deleteBookFiles(hash: String) {
        let directory = booksDirectory.appendingPathComponent(safeComponent(hash), isDirectory: true)
        guard directory.path.hasPrefix(booksDirectory.path) else { return }
        try? FileManager.default.removeItem(at: directory)
    }

    // MARK: Capacity

    public func totalBytesUsed() -> Int64 {
        guard let enumerator = FileManager.default.enumerator(
            at: booksDirectory,
            includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else {
            return 0
        }
        var total: Int64 = 0
        for case let url as URL in enumerator {
            guard
                let values = try? url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey]),
                values.isRegularFile == true,
                let size = values.fileSize
            else { continue }
            total += Int64(size)
        }
        return total
    }

    public func availableCapacity() -> Int64? {
        #if os(iOS) || os(macOS) || os(tvOS) || os(watchOS) || os(visionOS)
        guard let values = try? rootURL.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]) else {
            return nil
        }
        return values.volumeAvailableCapacityForImportantUsage
        #else
        return nil
        #endif
    }

    public func checkCapacity(forImportingBytes bytes: Int64) throws {
        guard let available = availableCapacity() else { return }
        // Keep a small reserve so the database and cover cache still have room.
        let reserve: Int64 = 4 * 1024 * 1024
        if available < bytes + reserve {
            throw BookFileStoreError.insufficientStorage(requiredBytes: bytes + reserve, availableBytes: available)
        }
    }

    // MARK: Private

    private func safeComponent(_ value: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        return value.unicodeScalars.map { allowed.contains($0) ? Character($0) : "_" }.map(String.init).joined()
    }
}
