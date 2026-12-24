import Foundation
import Testing
@testable import RectoCore

@Suite("Book formats")
struct BookFormatTests {
    @Test("Detects supported formats from paths and extensions")
    func detection() {
        #expect(BookFormat.from(fileExtension: "epub") == .epub)
        #expect(BookFormat.from(fileExtension: "EPUB") == .epub)
        #expect(BookFormat.from(fileExtension: ".cbz") == .cbz)
        #expect(BookFormat.from(fileExtension: "CBZ") == .cbz)
        #expect(BookFormat.from(fileExtension: "cbr") == nil)
        #expect(BookFormat.from(fileExtension: "cb7") == nil)

        #expect(BookFormat.detect(fromPath: "Books/abc/book.epub") == .epub)
        #expect(BookFormat.detect(fromPath: "Books/abc/book.cbz") == .cbz)
        #expect(BookFormat.detect(fromPath: "") == .epub)
    }

    @Test("Books expose their format and format metadata")
    func bookFormat() {
        let cbz = Book(
            contentHash: "h",
            filePath: "Books/h/book.cbz",
            fileSizeBytes: 10,
            title: "Comic"
        )
        #expect(cbz.format == .cbz)
        #expect(cbz.format.label == "CBZ")
        #expect(cbz.format.standardBookFileName == "book.cbz")
        #expect(!cbz.format.supportsReflowableText)
        #expect(!cbz.format.supportsTextAnnotations)

        let epub = Book(
            contentHash: "e",
            filePath: "Books/e/book.epub",
            fileSizeBytes: 10,
            title: "Novel"
        )
        #expect(epub.format == .epub)
        #expect(epub.format.label == "EPUB")
        #expect(epub.format.supportsReflowableText)
        #expect(epub.format.supportsTextAnnotations)
    }

    @Test("Recognises comic page image extensions")
    func comicPages() {
        for ext in ["jpg", "JPEG", "png", "webp", "tiff", "avif", "gif"] {
            #expect(BookFormat.isComicPageExtension(ext))
        }
        #expect(!BookFormat.isComicPageExtension("xml"))
        #expect(!BookFormat.isComicPageExtension("txt"))
        #expect(!BookFormat.isComicPageExtension("xhtml"))
        #expect(!BookFormat.isComicPageExtension(""))
    }
}
