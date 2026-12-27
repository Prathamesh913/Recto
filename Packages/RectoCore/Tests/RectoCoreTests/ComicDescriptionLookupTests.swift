import Foundation
import Testing
@testable import RectoCore

@Suite("Comic, manga, and manhwa description lookup helpers")
struct ComicDescriptionLookupTests {
    @Test("Source ordering routes publishers and manga metadata to the best free source first")
    func sourceOrdering() {
        #expect(ComicDescriptionLookup.orderedSources(publisher: "Marvel Comics").first == .marvelFandom)
        #expect(ComicDescriptionLookup.orderedSources(publisher: "DC Comics").first == .dcFandom)
        #expect(ComicDescriptionLookup.orderedSources(publisher: "Vertigo").first == .dcFandom)
        #expect(ComicDescriptionLookup.orderedSources(publisher: "Image Comics").first == .imageFandom)
        #expect(ComicDescriptionLookup.orderedSources(publisher: "VIZ Media").first == .aniList)
        #expect(ComicDescriptionLookup.orderedSources(language: "ja").first == .aniList)
        #expect(ComicDescriptionLookup.orderedSources(language: "ko").first == .aniList)

        let unknown = ComicDescriptionLookup.orderedSources(publisher: nil, language: nil)
        #expect(unknown == [.aniList, .marvelFandom, .dcFandom, .imageFandom, .wikipedia])
    }

    @Test("Base title and issue number parse common CBZ naming schemes")
    func queryShaping() {
        #expect(ComicDescriptionLookup.baseTitle(from: "What If...? Secret Wars #1", seriesName: nil) == "What If...? Secret Wars")
        #expect(ComicDescriptionLookup.issueNumber(title: "What If...? Secret Wars #1", seriesIndex: nil) == 1)
        #expect(ComicDescriptionLookup.issueNumber(title: "Saga", seriesIndex: 1) == 1)
        #expect(ComicDescriptionLookup.fandomQuery(title: "Saga 001", seriesName: "Saga", seriesIndex: 1) == "Saga 1")
        #expect(ComicDescriptionLookup.baseTitle(from: "Berserk Vol. 1 #1", seriesName: nil) == "Berserk")
    }

    @Test("Fandom URLs target MediaWiki API on the expected host")
    func fandomURLs() throws {
        let search = try #require(ComicDescriptionLookup.fandomSearchURL(source: .marvelFandom, query: "What If...? Secret Wars 1"))
        let searchComponents = try #require(URLComponents(url: search, resolvingAgainstBaseURL: false))
        #expect(searchComponents.host == "marvel.fandom.com")
        #expect(searchComponents.path == "/api.php")

        let page = try #require(ComicDescriptionLookup.fandomPageURL(source: .dcFandom, title: "Batman Vol 1 1"))
        let pageComponents = try #require(URLComponents(url: page, resolvingAgainstBaseURL: false))
        #expect(pageComponents.host == "dc.fandom.com")
    }

    @Test("Fandom title matching prefers exact issue pages and skips movies or wrong issues")
    func fandomMatching() {
        let marvelCandidates = [
            "What If...? Secret Wars Vol 1",
            "What If...? Secret Wars Vol 1 1",
            "What If...? Secret Wars Vol 1 2",
        ]
        #expect(
            ComicDescriptionLookup.bestFandomTitle(
                title: "What If...? Secret Wars #1",
                seriesName: nil,
                seriesIndex: 1,
                candidates: marvelCandidates
            ) == "What If...? Secret Wars Vol 1 1"
        )

        let dcCandidates = [
            "Batman: Year One (Movie)",
            "Batman: Year One (Collected)",
            "Batman: Year One",
        ]
        #expect(
            ComicDescriptionLookup.bestFandomTitle(
                title: "Batman: Year One",
                seriesName: nil,
                seriesIndex: nil,
                candidates: dcCandidates
            ) == "Batman: Year One"
        )

        // Wrong issue number must not match.
        #expect(
            ComicDescriptionLookup.bestFandomTitle(
                title: "Saga #1",
                seriesName: "Saga",
                seriesIndex: 1,
                candidates: ["Saga Vol 1 54"]
            ) == nil
        )
    }

    @Test("Fandom wikitext parser prefers spoiler-free Solicit over Synopsis and strips markup")
    func fandomDescriptionParsing() throws {
        let wikitext = """
        {{Marvel Database:Comic Template
        | Solicit = '''WHAT IF''' the [[Ultimate Universe|Ultimate]] world survived?<ref>Marvel.com</ref>

        Starring [[Peter Parker (Earth-616)|Spider-Man]] after losing everything!
        | Synopsis1 = A full spoiler plot summary that should not be used when Solicit exists.
        }}
        """
        let payload: [String: Any] = [
            "query": [
                "pages": [
                    "123": [
                        "revisions": [
                            ["slots": ["main": ["*": wikitext]]]
                        ]
                    ]
                ]
            ]
        ]
        let data = try JSONSerialization.data(withJSONObject: payload)
        #expect(
            ComicDescriptionLookup.parseFandomDescription(data)
                == "WHAT IF the Ultimate world survived? Starring Spider-Man after losing everything!"
        )
    }

    @Test("AniList matching handles manga/manhwa English and Romaji titles and rejects mismatches")
    func aniListMatching() throws {
        let json = """
        {
          "data": {
            "Page": {
              "media": [
                {
                  "title": { "romaji": "Na Honjaman Level Up", "english": "Solo Leveling", "native": "나 혼자만 레벨업" },
                  "synonyms": [],
                  "description": "In a world where awakened beings called Hunters battle monsters, Sung Jinwoo is the weakest. (Source: Yen Press)",
                  "countryOfOrigin": "KR",
                  "format": "MANGA"
                }
              ]
            }
          }
        }
        """
        let candidates = ComicDescriptionLookup.parseAniListResponse(Data(json.utf8))
        let match = ComicDescriptionLookup.bestAniListCandidate(
            title: "Solo Leveling #1",
            seriesName: "Solo Leveling",
            candidates: candidates
        )
        #expect(match == "In a world where awakened beings called Hunters battle monsters, Sung Jinwoo is the weakest.")

        #expect(
            ComicDescriptionLookup.bestAniListCandidate(
                title: "What If...? Secret Wars #1",
                seriesName: nil,
                candidates: candidates
            ) == nil
        )
    }

    @Test("Wikipedia summary rejects non-comic articles and accepts graphic novels")
    func wikipediaSummaryGuard() {
        let comicJSON = #"{"type":"standard","extract":"Watchmen is an American comic book maxiseries written by Alan Moore and illustrated by Dave Gibbons."}"#
        #expect(ComicDescriptionLookup.parseWikipediaSummary(Data(comicJSON.utf8))?.contains("maxiseries") == true)

        let nonComicJSON = #"{"type":"standard","extract":"Secret is a small village located in northern France with a population of roughly 400 residents."}"#
        #expect(ComicDescriptionLookup.parseWikipediaSummary(Data(nonComicJSON.utf8)) == nil)

        #expect(
            ComicDescriptionLookup.bestWikipediaTitle(
                title: "Watchmen",
                seriesName: nil,
                candidates: ["Watchmen (film)", "Watchmen"]
            ) == "Watchmen"
        )
    }

    @Test("Strips multiple trailing CBZ release tags and ranks issue #1 ahead of empty volume stubs")
    func stripsMultipleTagsAndRanksOneShotIssue() {
        let noisyTitle = "What If...? Secret Wars 001 (2026) (Digital) (Zone-Empire)"
        #expect(ComicDescriptionLookup.baseTitle(from: noisyTitle, seriesName: nil) == "What If...? Secret Wars")
        #expect(ComicDescriptionLookup.issueNumber(title: noisyTitle, seriesIndex: nil) == 1)

        let taggedBeforeIssue = "What If...? Secret Wars (2026) #001 (of 001)"
        #expect(ComicDescriptionLookup.baseTitle(from: taggedBeforeIssue, seriesName: nil) == "What If...? Secret Wars")
        #expect(ComicDescriptionLookup.issueNumber(title: taggedBeforeIssue, seriesIndex: nil) == 1)

        let ranked = ComicDescriptionLookup.rankedFandomTitles(
            title: "What If...? Secret Wars",
            seriesName: nil,
            seriesIndex: nil,
            candidates: [
                "What If...? Secret Wars Vol 1",
                "What If...? Secret Wars Vol 1 1",
                "What If? Secret Wars Vol 1 1",
            ]
        )
        #expect(ranked.first == "What If...? Secret Wars Vol 1 1")
        #expect(ranked.count == 3)
    }
}
