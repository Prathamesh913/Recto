import Foundation
import Testing
@testable import RectoCore

@Suite("Durable book file store")
struct BookFileStoreTests {
    private func makeStore() throws -> (BookFileStore, URL) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("recto-store-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let store = BookFileStore(rootURL: root)
        try store.ensureDirectories()
        return (store, root)
    }

    @Test("Import staging moves an EPUB into Books/<hash>/book.epub")
    func commitBook() throws {
        let (store, root) = try makeStore()
        defer { try? FileManager.default.removeItem(at: root) }
        let temp = try store.makeTempURL()
        try Data("epub-bytes".utf8).write(to: temp)
        let path = try store.commitBook(from: temp, hash: "abc123")
        #expect(path == "Books/abc123/book.epub")
        let destination = store.url(forRelativePath: path)
        #expect(FileManager.default.fileExists(atPath: destination.path))
        #expect(try Data(contentsOf: destination) == Data("epub-bytes".utf8))
        #expect(!FileManager.default.fileExists(atPath: temp.path))
        #expect(store.totalBytesUsed() == 10)
    }

    @Test("Import staging moves a CBZ comic into Books/<hash>/book.cbz")
    func commitComic() throws {
        let (store, root) = try makeStore()
        defer { try? FileManager.default.removeItem(at: root) }
        let temp = try store.makeTempURL(fileExtension: "cbz")
        try Data("cbz-bytes".utf8).write(to: temp)
        let path = try store.commitBook(from: temp, hash: "comic1", format: .cbz)
        #expect(path == "Books/comic1/book.cbz")
        let destination = store.url(forRelativePath: path)
        #expect(FileManager.default.fileExists(atPath: destination.path))
        #expect(try Data(contentsOf: destination) == Data("cbz-bytes".utf8))
        #expect(store.existingBookURL(hash: "comic1")?.path == destination.path)
        #expect(BookFormat.detect(fromPath: path) == .cbz)
    }

    @Test("Committing a duplicate hash never overwrites the durable file")
    func duplicateCommit() throws {
        let (store, root) = try makeStore()
        defer { try? FileManager.default.removeItem(at: root) }
        let firstTemp = try store.makeTempURL()
        try Data("original".utf8).write(to: firstTemp)
        _ = try store.commitBook(from: firstTemp, hash: "dup")
        let secondTemp = try store.makeTempURL()
        try Data("replacement".utf8).write(to: secondTemp)
        _ = try store.commitBook(from: secondTemp, hash: "dup")
        let destination = store.url(forRelativePath: store.standardBookRelativePath(hash: "dup"))
        #expect(try Data(contentsOf: destination) == Data("original".utf8))
        #expect(!FileManager.default.fileExists(atPath: secondTemp.path))
    }

    @Test("Covers are cached and user covers replace the previous file")
    func covers() throws {
        let (store, root) = try makeStore()
        defer { try? FileManager.default.removeItem(at: root) }
        let imported = try store.saveCoverData(Data([1, 2, 3]), hash: "hash1")
        #expect(imported == "Books/hash1/cover.jpg")
        #expect(try Data(contentsOf: store.url(forRelativePath: imported)) == Data([1, 2, 3]))

        let replaced = try store.saveUserCoverData(Data([4, 5]), hash: "hash1", replacing: imported)
        #expect(replaced != imported)
        #expect(!FileManager.default.fileExists(atPath: store.url(forRelativePath: imported).path))
        #expect(try Data(contentsOf: store.url(forRelativePath: replaced)) == Data([4, 5]))
    }

    @Test("Deleting a book removes its hash directory")
    func deleteFiles() throws {
        let (store, root) = try makeStore()
        defer { try? FileManager.default.removeItem(at: root) }
        let temp = try store.makeTempURL()
        try Data("bytes".utf8).write(to: temp)
        _ = try store.commitBook(from: temp, hash: "gone")
        let bookURL = store.url(forRelativePath: store.standardBookRelativePath(hash: "gone"))
        #expect(FileManager.default.fileExists(atPath: bookURL.path))
        store.deleteBookFiles(hash: "gone")
        #expect(!FileManager.default.fileExists(atPath: bookURL.path))
        #expect(store.totalBytesUsed() == 0)
    }

    @Test("Discarding a temp file outside Temp is refused")
    func tempContainment() throws {
        let (store, root) = try makeStore()
        defer { try? FileManager.default.removeItem(at: root) }
        let outside = root.appendingPathComponent("outside.txt")
        try Data("keep".utf8).write(to: outside)
        store.discardTemp(outside)
        #expect(FileManager.default.fileExists(atPath: outside.path))
    }
}
