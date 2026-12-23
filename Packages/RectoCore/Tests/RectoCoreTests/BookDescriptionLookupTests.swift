import Foundation
import Testing
@testable import RectoCore

@Suite("Open Library description lookup helpers")
struct BookDescriptionLookupTests {
    @Test("Search URL carries only the title plus result fields")
    func searchURL() throws {
        let url = try #require(BookDescriptionLookup.searchURL(title: "  Flowers   for Algernon  ", limit: 5))
        let components = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
        #expect(components.scheme == "https")
        #expect(components.host == "openlibrary.org")
        #expect(components.path == "/search.json")

        let items = Dictionary(uniqueKeysWithValues: (components.queryItems ?? []).map { ($0.name, $0.value) })
        #expect(items["title"] == "Flowers for Algernon")
        #expect(items["limit"] == "5")
        #expect(items["fields"] == "key,title,author_name,first_publish_year,cover_i")
        #expect(items["author"] == nil)
        #expect(BookDescriptionLookup.searchURL(title: "   ") == nil)

        let seriesURL = try #require(BookDescriptionLookup.searchURL(title: "The Housemaid (The Housemaid, #1)"))
        let seriesComponents = try #require(URLComponents(url: seriesURL, resolvingAgainstBaseURL: false))
        let seriesItems = Dictionary(uniqueKeysWithValues: (seriesComponents.queryItems ?? []).map { ($0.name, $0.value) })
        #expect(seriesItems["title"] == "The Housemaid")
        let coverURL = try #require(BookDescriptionLookup.coverURL(forID: 9267242))
        #expect(coverURL.absoluteString == "https://covers.openlibrary.org/b/id/9267242-L.jpg?default=false")
        #expect(BookDescriptionLookup.coverURL(forID: 0) == nil)
        #expect(
            BookDescriptionLookup.coverURL(forISBN: "978-0-15-601219-5")?.absoluteString
                == "https://covers.openlibrary.org/b/isbn/9780156012195-L.jpg?default=false"
        )
        #expect(BookDescriptionLookup.coverURL(forISBN: "9780156012195") != nil)
        #expect(BookDescriptionLookup.coverURL(forISBN: "12345") == nil)
    }

    @Test("Work URLs validate the key and stay on openlibrary.org")
    func workURL() throws {
        let url = try #require(BookDescriptionLookup.workURL(forKey: "/works/OL515754W"))
        #expect(url.absoluteString == "https://openlibrary.org/works/OL515754W.json")
        #expect(BookDescriptionLookup.workURL(forKey: "/works/OL515754W.json") == url)
        #expect(BookDescriptionLookup.workURL(forKey: "https://example.com/works/OL1W") == nil)
        #expect(BookDescriptionLookup.workURL(forKey: "/works/../OL1W") == nil)
        #expect(BookDescriptionLookup.workURL(forKey: "/works/") == nil)
        #expect(BookDescriptionLookup.workURL(forKey: "/authors/OL1A") == nil)
    }

    @Test("Search parsing skips malformed rows and decodes year, authors and key")
    func parseSearchResponse() throws {
        let json = """
        {
          "docs": [
            {
              "key": "/works/OL515754W",
              "title": "Flowers for Algernon",
              "author_name": ["Daniel Keyes"],
              "first_publish_year": 1966,
              "cover_i": 12947700
            },
            { "key": "/works/OLBROKEN", "title": "  " },
            { "key": "/works/OL2W", "title": "No Author Work" }
          ]
        }
        """
        let candidates = BookDescriptionLookup.parseSearchResponse(Data(json.utf8))
        #expect(candidates.count == 2)
        #expect(candidates[0] == BookDescriptionCandidate(
            key: "/works/OL515754W",
            title: "Flowers for Algernon",
            authors: ["Daniel Keyes"],
            firstPublishYear: 1966,
            coverID: 12947700
        ))
        #expect(candidates[1].coverID == nil)
        #expect(candidates[1].authors.isEmpty)
        #expect(candidates[1].firstPublishYear == nil)
        #expect(BookDescriptionLookup.parseSearchResponse(Data("not json".utf8)).isEmpty)
    }

    @Test("Matching prefers exact title with the right author")
    func matchingPrefersExactTitleAndAuthor() {
        let candidates = [
            BookDescriptionCandidate(key: "/works/wrong", title: "Good Material", authors: ["Another Writer"]),
            BookDescriptionCandidate(key: "/works/right", title: "Good Material", authors: ["Dolly Alderton"]),
            BookDescriptionCandidate(key: "/works/subtitle", title: "Good Material: A Novel", authors: ["Dolly Alderton"]),
        ]
        let match = BookDescriptionLookup.bestCandidate(
            title: "Good Material",
            authors: "Dolly Alderton",
            candidates: candidates
        )
        #expect(match?.key == "/works/right")
    }

    @Test("Matching handles subtitle variants and reordered author names")
    func matchingHandlesVariants() {
        let dune = [
            BookDescriptionCandidate(key: "/works/dune", title: "Dune", authors: ["Frank Herbert"]),
        ]
        #expect(BookDescriptionLookup.bestCandidate(
            title: "Dune",
            authors: "Herbert, Frank",
            candidates: dune
        )?.key == "/works/dune")
        let duneNovel = [
            BookDescriptionCandidate(key: "/works/dune-novel", title: "Dune: A Novel", authors: ["Frank Herbert"]),
        ]
        #expect(BookDescriptionLookup.bestCandidate(
            title: "Dune",
            authors: "Frank Herbert",
            candidates: duneNovel
        )?.key == "/works/dune-novel")

        let settingSun = [
            BookDescriptionCandidate(key: "/works/ja", title: "The setting sun", authors: ["太宰 治"]),
            BookDescriptionCandidate(
                key: "/works/en",
                title: "The Setting Sun",
                authors: ["Dazai, Osamu", "Keene, Donald [Translator]"]
            ),
        ]
        #expect(BookDescriptionLookup.bestCandidate(
            title: "The Setting Sun",
            authors: "Osamu Dazai",
            candidates: settingSun
        )?.key == "/works/en")
    }

    @Test("Matching strips trailing series parentheses and still rejects sequels")
    func matchingSeriesParentheticalTitles() {
        let housemaid = [
            BookDescriptionCandidate(key: "/works/housemaid", title: "The Housemaid", authors: ["Freida McFadden"]),
        ]
        #expect(BookDescriptionLookup.bestCandidate(
            title: "The Housemaid (The Housemaid, #1)",
            authors: "Freida McFadden",
            candidates: housemaid
        )?.key == "/works/housemaid")
        #expect(BookDescriptionLookup.bestCandidate(
            title: "The Housemaid's Secret (The Housemaid, #2)",
            authors: "Freida McFadden",
            candidates: housemaid
        ) == nil)

        let suffixedDune = [
            BookDescriptionCandidate(key: "/works/dune", title: "Dune (Dune Chronicles, #1)", authors: ["Frank Herbert"]),
        ]
        #expect(BookDescriptionLookup.bestCandidate(
            title: "Dune",
            authors: "Frank Herbert",
            candidates: suffixedDune
        )?.key == "/works/dune")
    }

    @Test("Matching rejects same-title books by a different known author")
    func matchingRejectsWrongAuthor() {
        let candidates = [
            BookDescriptionCandidate(key: "/works/other", title: "The Setting Sun", authors: ["Edith Wharton"]),
            BookDescriptionCandidate(key: "/works/wrong", title: "Good Material", authors: ["Edith Nesbit"]),
        ]
        #expect(BookDescriptionLookup.bestCandidate(
            title: "The Setting Sun",
            authors: "Osamu Dazai",
            candidates: candidates
        ) == nil)
        #expect(BookDescriptionLookup.bestCandidate(
            title: "Good Material",
            authors: "Edith Wharton",
            candidates: candidates
        ) == nil)

        let exact = [BookDescriptionCandidate(key: "/works/good", title: "Good Material", authors: ["Dolly Alderton"])]
        #expect(BookDescriptionLookup.bestCandidate(
            title: "Good Material",
            authors: "Unknown",
            candidates: exact
        )?.key == "/works/good")
    }

    @Test("Matching tolerates diacritics and rejects weak title overlap")
    func matchingNormalizationAndWeakTitles() {
        let candidates = [
            BookDescriptionCandidate(key: "/works/marquez", title: "Cien años de soledad", authors: ["Gabriel García Márquez"]),
        ]
        #expect(BookDescriptionLookup.bestCandidate(
            title: "Cien anos de soledad",
            authors: "Gabriel Garcia Marquez",
            candidates: candidates
        )?.key == "/works/marquez")

        let weak = [BookDescriptionCandidate(key: "/works/weak", title: "Good", authors: ["Dolly Alderton"])]
        #expect(BookDescriptionLookup.bestCandidate(
            title: "Good Material",
            authors: "Dolly Alderton",
            candidates: weak
        ) == nil)

        let partial = [BookDescriptionCandidate(key: "/works/partial", title: "Good Husband Material", authors: ["Dolly Alderton"])]
        #expect(BookDescriptionLookup.bestCandidate(
            title: "Good Material",
            authors: "Dolly Alderton",
            candidates: partial
        ) == nil)

        let noArticle = [BookDescriptionCandidate(key: "/works/sun", title: "Setting Sun", authors: ["Osamu Dazai"])]
        #expect(BookDescriptionLookup.bestCandidate(
            title: "The Setting Sun",
            authors: "Osamu Dazai",
            candidates: noArticle
        )?.key == "/works/sun")
    }

    @Test("Work description accepts strings and type/value objects")
    func workDescriptionShapes() throws {
        let stringJSON = #"{"title":"Flowers for Algernon","description":"A quiet, moving story."}"#
        #expect(BookDescriptionLookup.parseWorkDescription(Data(stringJSON.utf8)) == "A quiet, moving story.")

        let objectJSON = #"{"description":{"type":"/type/text","value":"A quiet, moving story."}}"#
        #expect(BookDescriptionLookup.parseWorkDescription(Data(objectJSON.utf8)) == "A quiet, moving story.")

        let emptyJSON = #"{"description":null}"#
        #expect(BookDescriptionLookup.parseWorkDescription(Data(emptyJSON.utf8)) == nil)
        #expect(BookDescriptionLookup.parseWorkDescription(Data(#"{"title":"No description"}"#.utf8)) == nil)
    }

    @Test("No-description memory avoids repeat automatic lookups and clears on success")
    func lookupMemory() {
        let suite = "recto.tests.lookup-memory.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let memory = BookDescriptionLookupMemory(
            defaults: defaults,
            storageKey: "test.notFound"
        )

        #expect(!memory.wasNotFound(for: "hash-a"))
        memory.markNotFound(for: "hash-a")
        memory.markNotFound(for: "hash-a")
        #expect(memory.wasNotFound(for: "hash-a"))
        #expect(!memory.wasNotFound(for: "hash-b"))

        memory.clearNotFound(for: "hash-a")
        #expect(!memory.wasNotFound(for: "hash-a"))
    }

    @Test("Description cleaning strips markup, entities and extra whitespace")
    func descriptionCleaning() {
        let raw = "<p>First&nbsp;line.<br/>Second &amp; <em>third</em>.</p>\r\n\r\n“Quoted” &#8217;text&#x2014;done&hellip;"
        #expect(BookDescriptionLookup.cleanDescription(raw)
            == "First line. Second & third. “Quoted” ’text—done…")
        #expect(BookDescriptionLookup.cleanDescription("<p> </p>\n") == nil)
        #expect(BookDescriptionLookup.cleanDescription("   ") == nil)
        #expect(BookDescriptionLookup.cleanDescription(nil) == nil)
    }
}
