import Foundation
import Testing
@testable import RectoCore

@Suite("Reel beat extraction")
struct ReelBeatsTests {
    @Test("Strips scripts, styles, svg, comments, and tags")
    func stripsMarkup() {
        let html = """
        <!-- hidden comment -->
        <style>.x { color: red; }</style>
        <script>var leak = "secret";</script>
        <svg><path d="M0 0"/><text>vector</text></svg>
        <div class="chapter">
          <h1>Chapter One</h1>
          <p>First real <em>paragraph</em> here.</p>
          <p>Second   paragraph   follows.</p>
        </div>
        """
        let beats = ReelBeatExtractor.extract(fromHTML: html, chapterIndex: 2, packParagraphs: false)
        #expect(beats.map(\.text) == [
            "Chapter One",
            "First real paragraph here.",
            "Second paragraph follows.",
        ])
        #expect(beats.map(\.id) == ["ch-2-b-0", "ch-2-b-1", "ch-2-b-2"])
        #expect(beats.map(\.index) == [0, 1, 2])
    }

    @Test("Packs consecutive short dialogue paragraphs into logical page-sized beats")
    func packsShortParagraphs() {
        let html = """
        <p>“What’s two plus two?”</p>
        <p>Something about the question irritates me. I’m tired. I drift back to sleep.</p>
        <p>A few minutes pass, then I hear it again. “What’s two plus two?”</p>
        <p>The soft, feminine voice lacks emotion. It’s a computer. A computer is hassling me.</p>
        <hr/>
        <p>Hours later, the lights flickered on.</p>
        <p>I opened my eyes slowly.</p>
        """
        let beats = ReelBeatExtractor.extract(fromHTML: html, chapterIndex: 0)
        #expect(beats.count == 2)
        #expect(beats[0].text.contains("“What’s two plus two?”\n\nSomething about"))
        #expect(beats[0].text.contains("A computer is hassling me."))
        #expect(!beats[0].isShort)
        #expect(beats[1].text == "Hours later, the lights flickered on.\n\nI opened my eyes slowly.")
        #expect(!beats[1].isShort)

        // Visual scene break markers also flush the current beat.
        let starred = ReelBeatExtractor.extract(
            fromHTML: "<p>Before the break.</p><p>* * *</p><p>After the break.</p>"
        )
        #expect(starred.map(\.text) == ["Before the break.", "After the break."])
    }

    @Test("Counts words across markup accurately")
    func wordCount() {
        let html = """
        <style>.x{color:red}</style>
        <p>One two three.</p>
        <hr/>
        <p>Four <em>five</em>&nbsp;six!</p>
        """
        #expect(ReelBeatExtractor.wordCount(inHTML: html) == 6)
    }

    @Test("Decodes named and numeric entities including smart quotes and em dash")
    func decodesEntities() {
        let html = """
        <p>&ldquo;Wait,&rdquo; she said&mdash;then paused&hellip;</p>
        <p>&lsquo;Tom&rsquo;s &amp; Jerry&rsquo;s &lt;tale&gt; &quot;ok&quot; &apos;fine&apos; &#39;yes&#39;.</p>
        <p>Spaces&nbsp;stay&#33; Hex &#x2014; dash&#x201D; end.</p>
        """
        let beats = ReelBeatExtractor.extract(fromHTML: html, packParagraphs: false)
        #expect(beats.count == 3)
        #expect(beats[0].text == "\u{201C}Wait,\u{201D} she said\u{2014}then paused\u{2026}")
        #expect(beats[1].text == "\u{2018}Tom\u{2019}s & Jerry\u{2019}s <tale> \"ok\" 'fine' 'yes'.")
        #expect(beats[2].text == "Spaces stay! Hex \u{2014} dash\u{201D} end.")
    }

    @Test("Splits long paragraphs at sentence boundaries without cutting words")
    func splitsLongParagraphs() {
        let first = "The first sentence is comfortably short."
        let second = "The second sentence carries a little more detail for the reader."
        let third = "The third sentence closes out this paragraph nicely."
        let html = "<p>\(first) \(second) \(third)</p>"

        // A limit that fits two sentences but not all three.
        let limit = first.count + 1 + second.count
        let beats = ReelBeatExtractor.extract(fromHTML: html, maxBeatCharacters: limit, packParagraphs: false)
        #expect(beats.map(\.text) == [
            "\(first) \(second)",
            third,
        ])
        for beat in beats {
            #expect(beat.text.count <= limit)
        }

        // Verify none of the original words were cut.
        let allWords = beats.flatMap { $0.text.split(separator: " ") }
        let originalWords = "\(first) \(second) \(third)".split(separator: " ")
        #expect(allWords == originalWords)
    }

    @Test("Handles quoted sentence endings and keeps oversized single sentences whole")
    func quotedAndOversizedSentences() {
        let quoted = "\"Is this split?\" Yes, it is.\u{201D} Next sentence follows here."
        let beats = ReelBeatExtractor.extract(fromHTML: "<p>\(quoted)</p>", maxBeatCharacters: 30, packParagraphs: false)
        #expect(beats.map(\.text) == [
            "\"Is this split?\" Yes, it is.\u{201D}",
            "Next sentence follows here.",
        ])

        let longSentence = String(repeating: "word ", count: 30).trimmingCharacters(in: .whitespaces)
        let oversized = ReelBeatExtractor.extract(fromHTML: "<p>\(longSentence)</p>", maxBeatCharacters: 40, packParagraphs: false)
        #expect(oversized.count == 1)
        #expect(oversized[0].text == longSentence)
    }

    @Test("Computes short flag, wash variants, deterministic ids, and monotonic progression")
    func metadata() {
        let short = "Short beat."
        let medium = "This sentence is intentionally made long enough to exceed one hundred and thirty five characters so that it is not considered short by the extractor."
        #expect(medium.count > 135)
        let html = "<p>\(short)</p><p>\(medium)</p><p>Third beat is here.</p>"

        let beats = ReelBeatExtractor.extract(fromHTML: html, chapterTitle: "Ignored Title", chapterIndex: 7, packParagraphs: false)
        #expect(beats.count == 3)
        #expect(beats[0].isShort)
        #expect(!beats[1].isShort)
        #expect(beats[2].isShort)
        #expect(beats.map(\.washVariant) == [0, 1, 2])
        #expect(beats.map(\.id) == ["ch-7-b-0", "ch-7-b-1", "ch-7-b-2"])
        #expect(beats[0].chapterProgression == 0)
        #expect(beats[2].chapterProgression == 1)
        for pair in zip(beats, beats.dropFirst()) {
            #expect(pair.0.chapterProgression < pair.1.chapterProgression)
        }
        for beat in beats {
            #expect((0...1).contains(beat.chapterProgression))
        }

        // Deterministic for the same input.
        let again = ReelBeatExtractor.extract(fromHTML: html, chapterTitle: "Ignored Title", chapterIndex: 7, packParagraphs: false)
        #expect(beats == again)

        // Single beat has progression zero and variant zero.
        let single = ReelBeatExtractor.extract(fromHTML: "<p>Only one beat.</p>")
        #expect(single.count == 1)
        #expect(single[0].chapterProgression == 0)
        #expect(single[0].washVariant == 0)
    }

    @Test("Extracts img tags, SVG-wrapped images, and substantial inline SVGs in order")
    func extractsMediaBlocks() {
        let html = """
        <p>Before the diagram.</p>
        <figure>
          <img src="../Images/ship_diagram.png?v=1&amp;x=2" alt="Hail Mary Deck Plan" />
        </figure>
        <svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" viewBox="0 0 800 1200">
          <title>Cover Art</title>
          <image width="800" height="1200" xlink:href="images/cover.jpg"/>
        </svg>
        <svg width="24" height="24"><path d="M0 0 L10 10"/></svg>
        <svg width="300" height="200" aria-label="Orbit sketch"><circle cx="100" cy="100" r="80"/></svg>
        <p>After the diagrams.</p>
        """

        let blocks = ReelBeatExtractor.extractBlocks(fromHTML: html)
        #expect(blocks.count == 5)
        #expect(blocks[0] == .text("Before the diagram."))
        #expect(blocks[1] == .image(src: "../Images/ship_diagram.png?v=1&x=2", alt: "Hail Mary Deck Plan"))
        #expect(blocks[2] == .image(src: "images/cover.jpg", alt: "Cover Art"))
        if case let .svg(markup, alt) = blocks[3] {
            #expect(markup.contains("<circle"))
            #expect(alt == "Orbit sketch")
        } else {
            Issue.record("Expected inline SVG block at index 3, got \(blocks[3])")
        }
        #expect(blocks[4] == .text("After the diagrams."))

        // Image-only chapter must not be empty.
        let imageOnly = """
        <html><body>
          <svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink">
            <image xlink:href="../Images/hail_mary_ship.jpg"/>
          </svg>
        </body></html>
        """
        let beats = ReelBeatExtractor.extract(fromHTML: imageOnly, chapterIndex: 1)
        #expect(beats.count == 1)
        #expect(beats[0].isMedia)
        #expect(beats[0].kind == .image(src: "../Images/hail_mary_ship.jpg", alt: nil))
    }

    @Test("Strips head title metadata without losing SVG titles")
    func stripsHeadMetadata() {
        let html = """
        <html xmlns="http://www.w3.org/1999/xhtml">
        <head>
          <title>Chapter 1, Project Hail Mary</title>
          <meta charset="utf-8"/>
          <link rel="stylesheet" href="style.css"/>
        </head>
        <body>
          <p>“What’s two plus two?”</p>
          <svg viewBox="0 0 800 1200">
            <title>Ship Diagram</title>
            <image xlink:href="../Images/ship.jpg"/>
          </svg>
        </body>
        </html>
        """
        let blocks = ReelBeatExtractor.extractBlocks(fromHTML: html)
        #expect(blocks == [
            .text("“What’s two plus two?”"),
            .image(src: "../Images/ship.jpg", alt: "Ship Diagram"),
        ])
    }

    @Test("Empty or boilerplate-only HTML returns no beats")
    func emptyAndBoilerplate() {
        #expect(ReelBeatExtractor.extract(fromHTML: "").isEmpty)
        #expect(ReelBeatExtractor.extract(fromHTML: "   \n  ").isEmpty)
        #expect(ReelBeatExtractor.extract(fromHTML: "<p> </p><div></div><br/>").isEmpty)
        #expect(ReelBeatExtractor.extract(fromHTML: "<p>hi</p>").isEmpty)
        #expect(ReelBeatExtractor.extract(fromHTML: "<!-- only a comment -->").isEmpty)
        #expect(ReelBeatExtractor.extract(fromHTML: "<script>let x = 1;</script><style>p{}</style>").isEmpty)
        #expect(ReelBeatExtractor.extract(fromHTML: "<svg><text>graphic</text></svg>").isEmpty)
    }
}
