import Foundation
import Testing
@testable import RectoCore

@Suite("Kindle Notebook import parsing")
struct KindleNotebookParserTests {
    private let sampleHTML = """
    <!DOCTYPE html>
    <html xmlns="http://www.w3.org/TR/1999/REC-html-in-xml">
    <head>
      <style>.noteText { color: #333; }</style>
      <script>var ignored = "<div class='noteText'>No</div>";</script>
    </head>
    <body>
      <div class="bodyContainer">
        <div class="notebookFor">Notebook Export</div>
        <div class="bookTitle">
          Blue <i>Sisters</i>
        </div>
        <div class="authors">Coco Mellors</div>
        <div class="citation">Mellors, Coco. Blue Sisters.</div>
        <div class="sectionHeading">
          Chapter One: Lucky
        </div>
        <div class="noteHeading">
          Highlight(<span class="highlight_pink">pink</span>) - Page 15 · Location 148
        </div>
        <div class="noteText">
          Calling her felt like being an amputee who, believing she still has legs,
          keeps trying to stand &amp; keeps trying.
        </div>
        <div class="noteHeading">
          Highlight(<span class="highlight_yellow">yellow</span>) - Page 24 · Location 272
        </div>
        <div class="noteText">
          Lucky had this theory that having a bad dad was like growing up in a place with a long, rough winter.
        </div>
        <div class="noteHeading">
          Note - Page 24 · Location 272
        </div>
        <div class="noteText">
          The winter metaphor returns in the final chapter.
        </div>
        <div class="noteHeading">
          Highlight(<span class="highlight_blue">blue</span>) - Page 25 · Location 280
        </div>
        <div class="noteText">
          He was the only man in the house&#8212;but he also was the house.
        </div>
        <div class="noteHeading">
          Bookmark - Page 202 · Location 2590
        </div>
        <div class="sectionHeading">Chapter Two: Bonnie</div>
        <div class="noteHeading">
          Highlight(<span class="highlight_green">green</span>) - Page 34 · Location 397
        </div>
        <div class="noteText">
          the desire to keep his attention coupled with an equally powerful desire to escape it,
        </div>
        <div class="noteHeading">
          Note - Page 34 · Location 397
        </div>
        <div class="noteText">  Separate Kindle note.  </div>
        <div class="noteHeading">
          Highlight(<span class="highlight_aqua">aqua</span>) - Page 35 · Location 409
        </div>
        <div class="noteText">imperturbable</div>
        <div class="noteHeading">
          Note - Page 35 · Location 409
        </div>
        <div class="noteText">The word means calm.</div>
        <div class="sectionHeading">Chapter Three: Avery</div>
        <div class="noteHeading">
          Note - Page 40 · Location 500
        </div>
        <div class="noteText">A standalone note without its own highlight is kept.</div>
      </div>
    </body>
    </html>
    """

    @Test("Parses metadata, chapter headings, highlights, attached notes, and bookmarks")
    func parsesKindleNotebook() {
        let notebook = KindleNotebookParser.parse(html: sampleHTML)

        #expect(notebook.title == "Blue Sisters")
        #expect(notebook.authors == "Coco Mellors")
        #expect(notebook.citation?.contains("Mellors, Coco.") == true)
        #expect(notebook.highlights.count == 6)
        #expect(notebook.bookmarks.count == 1)

        let first = notebook.highlights[0]
        #expect(first.quote.contains("Calling her felt like being an amputee"))
        #expect(first.quote.contains("legs, keeps trying to stand & keeps trying."))
        #expect(first.note == nil)
        #expect(first.chapterTitle == "Chapter One: Lucky")
        #expect(first.page == 15)
        #expect(first.location == 148)
        #expect(first.colorKey == .terracotta)

        let second = notebook.highlights[1]
        #expect(second.colorKey == .ochre)
        #expect(second.page == 24)
        #expect(second.location == 272)
        #expect(second.note == "The winter metaphor returns in the final chapter.")

        let third = notebook.highlights[2]
        #expect(third.colorKey == .cobalt)
        #expect(third.quote.contains("in the house—but he also was the house."))

        let bookmark = notebook.bookmarks[0]
        #expect(bookmark.chapterTitle == "Chapter One: Lucky")
        #expect(bookmark.page == 202)
        #expect(bookmark.location == 2590)

        let fourth = notebook.highlights[3]
        #expect(fourth.chapterTitle == "Chapter Two: Bonnie")
        #expect(fourth.colorKey == .sage)
        #expect(fourth.note == "Separate Kindle note.")

        let fifth = notebook.highlights[4]
        #expect(fifth.colorKey == .sage)
        #expect(fifth.quote == "imperturbable")
        #expect(fifth.note == "The word means calm.")

        let sixth = notebook.highlights[5]
        #expect(sixth.quote == "A standalone note without its own highlight is kept.")
        #expect(sixth.chapterTitle == "Chapter Three: Avery")
        #expect(sixth.note == nil)
        #expect(sixth.page == 40)
        #expect(sixth.location == 500)
    }

    @Test("Handles malformed Kindle headings and single-quoted classes")
    func malformedMarkup() {
        let html = """
        <div class='bookTitle'>Dune</div>
        <div class='authors'>Frank Herbert</div>
        <div class='sectionHeading'>Book One</div>
        <h3 class='noteHeading'>Highlight (<span class='highlight_yellow'>yellow</span>) - Location 12</div>
        <div class='noteText'>Fear is the mind-killer.</h3>
        <div class='noteHeading'>Highlight (blue) - Page 4 · Location 20</div>
        <div class='noteText'>A beginning is the time for taking the most delicate care.</div>
        """
        let notebook = KindleNotebookParser.parse(html: html)
        #expect(notebook.title == "Dune")
        #expect(notebook.authors == "Frank Herbert")
        #expect(notebook.highlights.count == 2)
        #expect(notebook.highlights[0].quote == "Fear is the mind-killer.")
        #expect(notebook.highlights[0].location == 12)
        #expect(notebook.highlights[0].colorKey == .ochre)
        #expect(notebook.highlights[1].colorKey == .cobalt)
        #expect(notebook.highlights[1].page == 4)

        let other = KindleNotebookParser.parse(html: "<html><body>No notebook here</body></html>")
        #expect(other.isEmpty)
        #expect(other.title == nil)
    }

    @Test("Kindle colors map onto the four Recto inks")
    func colorMapping() {
        func color(_ value: String) -> HighlightColorKey {
            KindleNotebookParser.parse(html: """
            <div class='bookTitle'>T</div>
            <div class='noteHeading'>Highlight(<span class='highlight_\(value)'>\(value)</span>) - Location 1</div>
            <div class='noteText'>Quote</div>
            """).highlights.first?.colorKey ?? .ochre
        }
        #expect(color("yellow") == .ochre)
        #expect(color("orange") == .ochre)
        #expect(color("green") == .sage)
        #expect(color("aqua") == .sage)
        #expect(color("blue") == .cobalt)
        #expect(color("pink") == .terracotta)
        #expect(color("red") == .terracotta)
    }
}

@Suite("Kindle notebook book matching")
struct KindleBookMatcherTests {
    private func book(id: String, title: String, authors: String) -> Book {
        Book(
            id: id,
            contentHash: "hash-\(id)",
            filePath: "Books/\(id)/book.epub",
            fileSizeBytes: 100_000,
            title: title,
            authors: authors
        )
    }

    @Test("Matches title and author variants including subtitles and author order")
    func titleAuthorMatching() {
        let blue = book(id: "blue", title: "Blue Sisters", authors: "Coco Mellors")
        let farseer = book(id: "farseer", title: "The Farseer Trilogy", authors: "Robin Hobb")

        switch KindleBookMatcher.bestMatch(title: "Blue Sisters", authors: "Coco Mellors", in: [blue, farseer]) {
        case let .match(matched): #expect(matched.id == blue.id)
        default: Issue.record("Expected Blue Sisters to match")
        }

        switch KindleBookMatcher.bestMatch(title: "Blue Sisters: A Novel", authors: "Mellors, Coco", in: [blue, farseer]) {
        case let .match(matched): #expect(matched.id == blue.id)
        default: Issue.record("Expected subtitle and reordered author to match")
        }

        switch KindleBookMatcher.bestMatch(title: "Farseer Trilogy", authors: "Robin Hobb", in: [blue, farseer]) {
        case let .match(matched): #expect(matched.id == farseer.id)
        default: Issue.record("Expected article-stripped title to match")
        }
    }

    @Test("Returns ambiguous for multiple editions and none for unknown books")
    func ambiguityAndMisses() {
        let first = book(id: "first", title: "Blue Sisters", authors: "Coco Mellors")
        let second = book(id: "second", title: "Blue Sisters", authors: "Coco Mellors")
        let other = book(id: "other", title: "Dune", authors: "Frank Herbert")

        switch KindleBookMatcher.bestMatch(title: "Blue Sisters", authors: "Coco Mellors", in: [first, second, other]) {
        case let .ambiguous(books): #expect(Set(books.map(\.id)) == ["first", "second"])
        default: Issue.record("Expected two same-title books to be ambiguous")
        }

        switch KindleBookMatcher.bestMatch(title: "Blue Sisters", authors: "Some Other Writer", in: [first, other]) {
        case let .match(matched): #expect(matched.id == first.id)
        default: Issue.record("Expected the only title match to be selected")
        }

        switch KindleBookMatcher.bestMatch(title: "Blue Sisters", authors: nil, in: [first, second]) {
        case let .ambiguous(books): #expect(books.count == 2)
        default: Issue.record("Expected missing author with two editions to be ambiguous")
        }

        switch KindleBookMatcher.bestMatch(title: "Invisible Cities", authors: "Italo Calvino", in: [first, second, other]) {
        case .none: break
        default: Issue.record("Expected an unknown book to return none")
        }
    }

    @Test("Matches trailing series and edition parentheses without cross-matching sequels")
    func seriesParentheticalTitles() {
        let housemaid = book(id: "housemaid", title: "The Housemaid", authors: "Freida McFadden")
        let secret = book(id: "secret", title: "The Housemaid's Secret", authors: "Freida McFadden")
        let dune = book(id: "dune", title: "Dune (Dune Chronicles, #1)", authors: "Frank Herbert")

        switch KindleBookMatcher.bestMatch(
            title: "The Housemaid (The Housemaid, #1)",
            authors: "Freida McFadden",
            in: [housemaid, secret, dune]
        ) {
        case let .match(matched): #expect(matched.id == "housemaid")
        default: Issue.record("Expected series-suffixed Housemaid to match the plain library title")
        }

        switch KindleBookMatcher.bestMatch(
            title: "The Housemaid (The Housemaid, #1) (Hardcover)",
            authors: "Freida McFadden",
            in: [housemaid, secret, dune]
        ) {
        case let .match(matched): #expect(matched.id == "housemaid")
        default: Issue.record("Expected multiple trailing parentheticals to strip")
        }

        switch KindleBookMatcher.bestMatch(
            title: "The Housemaid's Secret (The Housemaid, #2)",
            authors: "Freida McFadden",
            in: [housemaid, secret, dune]
        ) {
        case let .match(matched): #expect(matched.id == "secret")
        default: Issue.record("Expected sequel to match its own title, not the first book")
        }

        switch KindleBookMatcher.bestMatch(title: "Dune", authors: "Frank Herbert", in: [dune]) {
        case let .match(matched): #expect(matched.id == "dune")
        default: Issue.record("Expected plain title to match a library title with series suffix")
        }
    }
}
