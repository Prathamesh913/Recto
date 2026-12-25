# Recto

**Your books. Just the page.**

Recto is a calm, local-first reader for iPhone and iPad. Bring your own DRM-free books, comics, manga and manhwa, read them without distractions, highlight and take notes, and keep everything on your device.

No account. No storefront. No ads. No tracking.

## What you can do

- **Build your own shelf.** Import several EPUB or CBZ files at once from Files, Safari, AirDrop, Mail or other apps. CBZ comics are shrunk on import by default toward a 15 MB budget: pages are re-encoded at high quality, starting at JPEG quality 85 and 2560 px on the long edge and stepping down only when needed, while ComicInfo.xml and page order are preserved. You can turn this off in Settings → Library & Storage. Recto pulls in covers and book details, catches duplicates, and helps you organize with collections, tags, ratings and search. Tap the dice in the Library top bar to roll through your library and land on an Up next pick.
- **Read without clutter.** A clean reading page for EPUB books and CBZ comics, manga and manhwa, with an optional footer, tap zones, an interactive Apple Books-style page curl that follows your finger for paginated turns, a chapter-aware progress bar, table of contents, in-book search, footnotes, bookmarks, and a Back button for when you jump around. Manga and manhwa CBZ files with ComicInfo.xml right-to-left metadata turn in the right direction.
- **Make the page yours.** Pick from four reading themes or a pure white and black E-Ink theme. Adjust the font, size, spacing, margins, alignment and reading flow. Choose publisher styles, a balanced default, or strict plain text. Each book can keep its own settings. You can also choose from three app icons and four app themes: Terracotta, Lime, Signal and Orbital.
- **Highlight and annotate.** Four ink colors, underlines, notes, and a searchable Notes view across your library. Tap a highlight or note to jump straight to that passage. Export everything to Markdown, JSON or CSV with no limits.
- **Bring your reading history.** Import a Goodreads CSV to update books already in your library with shelves, ratings, dates, reviews and tags. Want-to-read titles go to a separate Reading List with Open Library covers. Attach an EPUB or CBZ when you are ready. Kindle Notebook highlights can be imported too, and you can export your history back out for Goodreads or StoryGraph.
- **See your reading.** Reading Stats and Year in Review show books finished, time read, words read, sessions, streaks, average ratings and a last-30-days view. Set an optional daily reading goal.
- **Made for E-Ink too.** Turn on app-wide grayscale, heavier text for contrast, volume buttons for page turns, keep screen awake, and image darkening or inversion.
- **Back up and move.** Export a single backup archive with optional book files (EPUB and CBZ), then restore or merge it on another device without overwriting newer notes or reading positions.

## Privacy

Everything stays on your device. There are no accounts, ads, analytics or storefronts.

Recto only uses the network to look up a missing book description or a Reading List cover on Open Library. It sends only the book details needed for that lookup, such as title, author or ISBN. Your library, notes and reading history are never sent anywhere.

## Requirements

- iPhone or iPad on iOS 17 or later
- DRM-free EPUB 2 or EPUB 3 books, and CBZ comic/manga/manhwa archives. CBR and CB7 are not supported yet — convert them to CBZ first. Recto does not open Kindle files or books locked with DRM.
- Books are copied into Recto when you import them. Use **Settings → Backup** to keep your own copy before deleting the app or switching devices.

## Install

### Option 1: FlareStore or AltStore (easiest)

1. Make sure FlareStore or AltStore is installed on your device.
2. Add this source URL:

```text
https://raw.githubusercontent.com/Prathamesh913/Recto/main/apps.json
```

3. Open the source, choose **Recto**, and install. Your Apple ID signs the app during install. Updates appear through the same source.

### Option 2: Download the IPA

Get the latest `Recto.ipa` from the [Releases page](https://github.com/Prathamesh913/Recto/releases/latest) and sign it with your own Apple ID using your preferred sideloading tool. The IPA is unsigned.

### Option 3: Build from source

Requires Swift 6.4 and xtool with the Darwin SDK.

```bash
git clone https://github.com/Prathamesh913/Recto.git
cd Recto
make test
make build
make run
```

`make test` runs the host tests. `make build` creates `xtool/Recto.app`. `make run` builds, signs and launches on a connected device. Signed device builds need `xtool auth login`.

## Web tools

`Web/` contains Recto Tools, a local-first browser utility for preparing comics. The MVP is the CBZ Shrinker, which runs the same Blood compression pipeline compiled to WebAssembly.

```bash
make web-serve   # builds Web/cbz_shrink.wasm and serves Web/ on http://localhost:4173
make web-test    # runs the Web helper and WebAssembly tests
```

See [Web/README.md](Web/README.md) for the browser build details.

## More

- [Product requirements](docs/PRD.md)
- [Implementation notes](docs/IMPLEMENTATION_STATUS.md)
- [Releases](https://github.com/Prathamesh913/Recto/releases)
- [Source code](https://github.com/Prathamesh913/Recto)

## Credits

Built with the Readium Swift Toolkit. CBZ size reduction is implemented in Blood (`Blood/CbzShrink`) and linked into the app as a static library. The bundled fonts Literata, Inter and Atkinson Hyperlegible Next are under the SIL Open Font License 1.1; license files are in `Assets/Fonts/Licenses/`. The sample book, *Alice's Adventures in Wonderland*, comes from Project Gutenberg and is public domain in the USA.
