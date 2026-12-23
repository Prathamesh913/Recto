# Recto

**Your books. Just the page.**

Recto is a local-first, bring-your-own-EPUB reader for iOS. It imports DRM-free
EPUB 2 and EPUB 3 files into durable local storage, organizes large libraries
with collections, tags, a status-tabbed cover Reel and FTS5 search, renders books with
the Readium Swift Toolkit, keeps per-book typography overrides separate from
global defaults, and exports unlimited highlights, notes and bookmarks as
Markdown, JSON or CSV — all with zero accounts and zero telemetry. When a book
has no description, Recto automatically sends only its title to the free
Open Library API, saves the returned description locally, and remembers books
Open Library has none for so it does not keep asking. A default-on **E-Ink
Grayscale** setting keeps every screen monochrome, and a local **Goodreads
History** import updates books already in your library with shelf status,
rating, completion date, review and shelf tags.

The full product specification is in [docs/PRD.md](docs/PRD.md).

---

## Status

| Check | Result |
| --- | --- |
| Source repository | [Prathamesh913/Recto](https://github.com/Prathamesh913/Recto) |
| iOS debug build (`xtool dev build`) | Passes with zero warnings |
| iOS release build (`xtool dev build -c release`) | Passes with zero warnings |
| `RectoCore` host tests | 76 tests pass |
| `RectoData` host tests | 10 tests pass (migrations, FTS5, smart filters, collections/tags, backup merge, reading history/activity, placeholder restore) |
| FlareStore release | Published **v1.0.22 (23)** at [Prathamesh913/Recto](https://github.com/Prathamesh913/Recto) |
| Direct USB install | Requires a fresh `xtool auth login` (stored Apple Developer session expired: 401 "Your session has expired"). |
| Simulator / interactive UI run | Not run (Linux host, no simulator) |

The app target is cross-compiled for `arm64-apple-ios17.0` with Swift 6.4 and
xtool. All platform-independent logic is tested on Linux.

---

## Install via FlareStore / AltStore

Recto ships an unsigned release IPA from the `Prathamesh913/Recto`
repository. FlareStore/AltStore signs it with your Apple ID during install, so
no developer session is needed to publish or download it.

**FlareStore source URL:**

```text
https://raw.githubusercontent.com/Prathamesh913/Recto/main/apps.json
```

- Releases: <https://github.com/Prathamesh913/Recto/releases>
- Latest IPA: <https://github.com/Prathamesh913/Recto/releases/download/v1.0.22-b23/Recto.ipa>

Add the source URL in FlareStore, choose **Recto**, and install or update. The
release feed contains `apps.json`, `icon.png`, and the SHA-256 checksum and byte
size of `Recto.ipa` (`v1.0.22-b23`, 33.02 MB,
`2add4d5219e51750de210d358194bae4ee888b2de5b141c2375dfc3bb06fc85a`).

### Publishing a new build

```bash
# Unsigned release IPA only -> xtool/Recto.ipa
make ipa

# Build release IPA, update the public source feed, and upload the GitHub release
make publish-ipa

# Useful options
node tools/publish-ipa.mjs --dry-run --skip-build
node tools/publish-ipa.mjs --repo owner/Recto --notes "Release notes"
```

`tools/publish-ipa.mjs` requires `gh` authenticated with repo and release
access. It updates `apps.json` and `icon.png` on `main` of the official
`Prathamesh913/Recto` repository and uploads the IPA to GitHub Releases; the
source and README stay on `main`.

---

## Product decisions for the open questions in the PRD

1. **Sample book**: The shelf starts empty with the clean editorial empty
   state (`Your shelf is empty.` / `Import EPUB`). A lightweight public-domain
   EPUB (Project Gutenberg #11, *Alice's Adventures in Wonderland*, ~137 KB) is
   bundled and offered through a secondary **Try Sample Book** button instead
   of seeding every user's shelf automatically. It is imported through the
   normal import pipeline and can be deleted like any other book.
2. **Minimum iOS target**: **iOS 17.0**, as specified (`@Observable`,
   `MagnifyGesture`, modern sheets, `UnevenRoundedRectangle`).
3. **Milestone 2 sync priority**: Not built in the MVP. The sync-ready schema
   (`device_id`, `updated_at_ms`), non-destructive position conflict rule
   (`ProgressSyncRule`) and non-destructive `.recto-backup.zip` merge are in
   place. For M2, **iCloud Drive** is the recommended first BYOS target
   (zero-configuration for Apple users), followed by WebDAV / KOReader kosync
   compatibility.

---

## What is implemented

### Ingestion, identity and metadata

- Multi-file copy-mode document picker (select many `.epub` files at once),
  plus `CFBundleDocumentTypes` / `UTImportedTypeDeclarations` registration for
  `org.idpf.epub-container` and `.onOpenURL` handling from Files, Safari,
  AirDrop, Mail and share sheets. Copy mode is required for re-signed
  sideloads (FlareStore/AltStore/Feather): in-place pickers fail the File
  Provider identity check when the signature's app ID differs from the bundle
  ID. `ImportService` still recursively scans folder URLs when supplied, and
  stages each file with `NSFileCoordinator`.
- Stable content identity: KOReader-style partial-MD5 (`content_hash`) sampling
  1024-byte chunks at offsets `1024 * 4^i` (plus the start of the file; full
  MD5 fallback for files ≤ 64 KB) and full streaming SHA-256.
- Duplicate detection by `content_hash` with an **Already in library: [Title]**
  alert and a one-tap **Open** action.
- Durable local storage under `Application Support/Recto/Books/<hash>/book.epub`
  with cached covers beside the EPUB. Free-space check before copying.
- DRM and corrupt archive rejection before any database row is created:
  `META-INF/rights.xml`, `sinf.xml`, `license.lcpl`, and any `encryption.xml`
  algorithm other than EPUB/Adobe font obfuscation are rejected as DRM;
  Readium `AssetRetrieveError` / `PublicationOpenError` and restricted
  publications are handled cleanly. Temporary staging files are removed.
- Metadata extracted with Readium (title, authors, language, publisher,
  published date, description, EPUB 3 `belongs-to-collection` series and
  Calibre `calibre:series` / `series_index`) plus a word-count estimate.
- Cover extraction via Readium's cover service (raster or SVG). Coverless books
  get a deterministic Swiss-editorial typographic fallback cover chosen from
  five archival cloth/paper palettes hashed from `content_hash`.
- **Edit Details** sheet: title, author, series, series index, reading status,
  star rating, completed date, review/notes, description, cover replacement via
  Photos (`PHPickerViewController`, no full photo-library permission required)
  or Files, tags, and collection membership.
  User covers are stored as a new file beside the EPUB without modifying the
  original archive.

### Library — Tabs, Reel and Folio

- One unified shelf for every imported EPUB (no "Documents" silo).
- **Status tabs** (`All`, `Reading`, `Up next`, `Finished`) with live counts
  scope the shelf in a native Liquid Glass switcher on iOS 26 (glass track with
  a brighter interactive selected lens, falling back to the thin-material
  capsule on earlier releases). The book-count line under the Recto masthead
  was removed. `Unassigned` and collection filters remain in the filter menu
  alongside every sort option and the Ascending/Descending toggle.
- **Cover Reel** replaces the grid/list: a centred, large 2:3 cover with
  peeking scaled neighbours, snapped with native horizontal scroll targeting.
  Tapping a neighbour brings it to centre; tapping the focused cover opens it.
  Context menu on every cover keeps Open, Mark as Finished/Unread, Add to
  Collection, Edit Details, Export Annotations, Export Original EPUB and
  Delete Book. The Library, Reel, Index, scrubber and status counts contain
  **only imported EPUBs** — want-to-read titles not yet in the library live
  in a separate **Reading List**.
- **Folio panel** below the cover is cardless editorial type: no repeated
  title/author or CTA (tapping the cover already opens the book), letting the
  cover use the freed space. A page-style four-segment progress row shows
  percent and status; **About / Highlight / Details** are always present as
  three consistent tabs, with selected tab remembered per book. The tab panel
  reserves the tallest tab's height so switching About / Highlight / Details
  never resizes the Folio card or squeezes the cover Reel. **About**
  shows the plain-text EPUB synopsis; when missing, Recto automatically looks
  it up by title on the free keyless Open Library API, ranks candidates by
  author conservatively, saves the cleaned description locally to
  `Book.synopsis`, shows loading / not-found / retry states, and remembers
  negative results on-device to avoid repeat automatic requests (manual
  **Try again** remains available). **Highlight** shows only the
  latest highlight with color stripe, chapter context and optional note, plus
  **All highlights in Notes** which opens the Notes tab with that book
  preselected; **Details** is the third tab with Status, Progress, Words,
  Format, Rating and Completed. Unread books never show highlights or quotes.
- **Bottom scrubber** has a `Canvas` timeline of status-colored ticks (one per
  visible book), an `Index` button opening the grouped Index sheet, and a
  frozen-Reel scrub mode: while dragging, a floating preview card follows the
  thumb with the cover, status, title, author, progress and page/status detail;
  releasing animates the Reel to that book. **Haptic feedback** fires a soft
  impact when scrubbing starts and ends and a selection tick for every book
  crossed, respecting the Haptics setting.
- Search is a sheet with async FTS5 results across the whole library (title,
  authors, series, tags, collections); selecting a result switches status scope
  if needed and focuses that book in the Reel.
- Index sheet lists every book grouped by Reading / Up next / Finished with
  cover thumbnails and progress; selecting jumps to it. **Select** enters a
  bulk-edit mode with **Quick Select** (All/None/Finished/Reading/Up Next/
  Unrated/4★ & Up/Has Review) and a bottom Liquid Glass action bar to mark
  status, set/clear rating, add to a collection or create one, add a tag,
  export annotations for the selected books, or delete them.
- Collections & Tags sheet (create/rename/delete collections and tags) and the
  collection filter remain accessible from the filter menu and Add menu.
- Add menu: **Import Book**, **Import Kindle Highlights**, **Create Collection**.

### Reader (Readium Swift Toolkit 3.x)

- Linked products: `ReadiumShared`, `ReadiumStreamer`, `ReadiumNavigator` only
  (no `ReadiumLCP`, `ReadiumOPDS`, or `ReadiumAdapterGCDWebServer`).
- `EPUBNavigatorViewController` wrapped in `ReadiumEPUBContainer`.
- Distraction-free default state with zero top navigation bar and an 11 pt
  muted footer: chapter title on the left; `Ch. p. 4 / 18 · 38%` on the right.
  Tapping the right side cycles **Chapter + Book % → Book Location + % →
  Hidden** (the HUD bottom bar can cycle it back).
- Single center tap reveals the HUD with a 200 ms fade: Back, Search, Bookmark
  toggle, Typography, TOC & Annotations; bottom chapter-aware scrubber with
  chapter tick marks, current chapter label and estimated book position.
- Tap zone modes: Standard (25% / 50% / 25%), One-Handed Forward (both outer
  edges advance, swipe right to go back), Swipe Only. Optional left-edge
  vertical brightness slide (24 pt edge, thin indicator bar).
- Jump stack / **Back Pill**: TOC, search results, scrubber seeks, bookmarks,
  internal links and footnote jumps push the previous locator; a floating pill
  (`Back to Ch. 4 38%`) appears bottom-left for 12 seconds, is dismissable by
  swipe, and restores the exact prior locator.
- TOC sheet with nested chapters and current chapter highlighting; fallback
  `Section 1`, `Section 2`, … entries when a book has no TOC.
- Full-text in-book search via Readium `Publication.search` with debounced
  queries, incremental result pages grouped by chapter, bold-highlighted
  snippets, and jump-to-result.
- Reading progress persisted debounced (500 ms) on location change and
  immediately on scene background / close; restored on reopen.
- External links open in `SFSafariViewController`; internal links navigate
  in-app; EPUB `noteref` footnotes open a compact native footnote sheet with a
  **Jump to Endnotes** action.

### Typography & publisher CSS

- Global defaults + per-book overrides. Overrides only store fields that differ
  from the defaults, so untouched settings keep inheriting later global changes.
- Typography sheet scope toggle: **All Books (Default)** / **This Book Only**,
  with **Reset to Default** when a book has overrides. Changes preview live on
  the open page.
- Controls: 4 reading themes (Paper, Sepia, Slate, OLED), 7 font family options
  (Literata, Charter, Inter, Atkinson Hyperlegible Next, New York, SF Pro,
  Publisher), font size 75%–220% in 5% steps, line height 1.1–2.0, margins
  (Compact / Standard / Generous), alignment (Left / Justified) with
  hyphenation toggle, flow (Paginated / Continuous Scroll), and CSS mode.
- Bundled variable fonts registered with both `UIAppFonts` and Readium's
  `CSSFontFamilyDeclaration`: Literata, Inter, Atkinson Hyperlegible Next
  (italic + roman); Charter, New York and SF Pro use system resources.
- **Three CSS tiers**:
  - **Publisher** — `publisherStyles = true`, honors embedded CSS.
  - **Balanced (default)** — user font/size/line-height/margins/theme with
    structural emphasis preserved, plus responsive table CSS.
  - **Strict Plain** — a defensive stylesheet injected at first paint through a
    `TransformingContainer` on the publication (and refreshed by rebuilding the
    navigator when needed), overriding color, background-color and font-family
    with `!important` while leaving SVG/image subtrees untouched; includes
    scrollable wide tables and monospace code blocks.
- Tap-to-zoom image lightbox via Readium's experimental `PointerEvent.targetElement`
  (`ImageContentElement` and `SVGContentElement`): pinch zoom, double-tap 2×,
  drag when zoomed, caption display, share/save image.

### Annotations & export

- Text selection intercepts Readium's selection menu and opens a custom compact
  floating menu: four ink swatches (Ochre, Sage, Cobalt, Terracotta), underline
  style toggle, Add Note, Copy, and Define
  (`UIReferenceLibraryViewController`).
- Highlights render live via Readium's Decoration API. Tapping an existing
  highlight opens an inline edit popover to change color, add/edit note, copy
  passage, or delete.
- Triple-anchored persistence: full Readium Locator JSON, `chapter_title`,
  `total_progression`, `quote_exact`, `quote_prefix` (32 chars before),
  `quote_suffix` (32 chars after), `color_key`, `style`, `device_id` and
  timestamps.
- In-book sheet with **Contents / Highlights / Bookmarks** tabs, color and
  "Has Note" filters, delete/edit actions.
- Global **Notes** tab: cross-library searchable feed backed by
  `annotations_fts` (FTS5), with a custom Notes header matching
  Library/Settings (title left, Liquid Glass import/export capsule right) and
  an inline search field; filterable by book (book filter chip first),
  color and date with interactive Liquid Glass pills/capsules for dropdowns
  and color tags; tapping a note opens that exact passage in the reader.
  Folio's **All highlights in Notes** link opens Notes with the current book
  preselected and other filters cleared.
- Unlimited export (no caps or truncation): per-book or entire library as
  - Markdown with YAML frontmatter, chapter headings, blockquoted notes,
    `recto://open?...` deep links;
  - structured JSON;
  - RFC 4180 CSV.
- **Kindle Notebook HTML import** (Library options menu and Notes tab): parses
  Kindle `Notebook Export` HTML metadata, chapter headings, highlights, attached
  notes, standalone notes, and bookmarks; matches the book by title/author in
  the local library; maps Kindle colors onto Recto's four inks; anchors quotes
  through Readium search with chapter-locator fallback; deduplicates repeat
  imports; and preserves page/location info in imported bookmark excerpts.
- Share Sheet / Save to Files via `UIActivityViewController`, plus explicit
  Copy to Clipboard. `recto://open?hash=…&annotation=…` deep links are routed
  by `RectoApp` through `AppModel` into the reader at the exact locator.

### Backup, sync-ready schema & settings

- `.recto-backup.zip` export with `recto-metadata.json` and an optional
  "Include EPUB files" toggle that bundles the durable `Books/` tree.
- Restore extracts safely (path-traversal guarded), copies missing EPUB/cover
  files into durable storage without overwriting local files, and merges
  non-destructively by `content_hash`, annotation id, and case-insensitive
  collection/tag name. Newer local edits are kept; a newer remote annotation
  wins only when its `updated_at_ms` is newer; position conflicts larger than
  0.5% are kept locally and reported.
- **Reading history:** import a Goodreads library export CSV from Settings →
  Reading History or the Library Add menu. Updates matching imported EPUBs
  with Exclusive Shelf → status, My Rating, Date Read (normalized to
  `YYYY-MM-DD`), My Review/Private Notes → review, and custom Bookshelves
  merged into tags. Matching uses title variants plus author compatibility.
  Unmatched `to-read` rows go to a separate **Reading List** (rating, review,
  shelves preserved; re-import refreshes existing entries) instead of entering
  the Library; unmatched/ambiguous non-to-read rows are skipped. **Reading
  List** opens from **Library Add → Reading List** or **Settings → Reading
  History → Reading List**; it uses the standard sheet header, compact rows
  with tap-to-attach (paperclip), rating preview and Remove context action.
  Covers are fetched for the Reading List in a bounded 3-at-a-time sheet task
  from the free Open Library Covers API — direct by Goodreads ISBN-10/13 when
  available, with conservative title/author search fallback — cached locally,
  and preserved on attach or refresh; fallback typographic covers show until
  loaded. Attaching picks a
  copy-mode EPUB, converts the entry into a real library book and preserves
  history, cover, tags and collections. Normal EPUB imports absorb matching
  entries automatically. **Export Goodreads History (CSV)** emits a
  Goodreads-compatible 24-column CSV with status, rating, `yyyy/MM/dd` dates,
  review and shelf tags for round-tripping into Goodreads or StoryGraph. No
  Goodreads login or network call.
- **Reading stats:** local-only stats section and **Year in Review** sheet
  showing finished counts, this month/year, average rating, words read,
  monthly finish chart, all-time totals, longest finished book, current and
  longest completion streaks in months, and finishes by year — all computed
  from local imported-book/history data.
- **Reading activity:** the reader tracks foreground reading locally as
  immutable sessions (10 s minimum, idle gaps capped at 180 s, TOC/search and
  other jumps ignored for word counts). **Year in Review** adds time read this
  year and today, today's progress toward an optional **Daily Reading Goal**
  (Off or 10–60 minutes in Settings → Reading Stats), reading-day streaks,
  estimated words read from accepted forward progress, a **Last 30 days** strip,
  monthly reading-time chart, sessions, average/longest session (with book
  title), tracked books, and per-book **Time read** in Folio Details. Sessions
  are stored in `reading_sessions` (migration `v6_reading_activity`), removed
  when their book is deleted, and carried in backup manifest schema v2 (v1
  backups still decode). No network or telemetry.
- Settings: Reading defaults sheet, tap zones, smart launch (Resume Last Book /
  Open to Library), two-page spread on wide screens, left-edge brightness
  slide, haptics, an **E-Ink & Comfort** section (default-on **E-Ink
  Grayscale** for root screens/reader/sheets/lightboxes, **High-Contrast
  Text**, **Volume Buttons Turn Pages**, **Keep Screen Awake**, and **Image
  Rendering** Original/Darken/Invert), a pure white/black **E-Ink** reading
  theme, Goodreads import/export, Reading Stats, **Daily Reading Goal**,
  backup/restore, library/storage stats, and an About card.
- GRDB migrations create the 3NF tables, indexes, foreign-key cascades, and FTS5
  indexes from the PRD schema (plus `published` and `word_count` columns,
  `reading_sessions`, and an explicit `hyphenation`/`flow_mode` naming in
  overrides).

---

## Repository layout

```text
Recto/
├── apps.json                     # FlareStore / AltStore source feed
├── icon.png                      # Feed icon
├── Package.swift                 # xtool SwiftPM app package
├── xtool.yml                     # bundle ID, icon, Info.plist overlay, fonts/sample resources
├── Makefile                      # make test / build / run / install / clean
├── Assets/
│   ├── Fonts/                    # Literata, Inter, Atkinson Hyperlegible Next + OFL licenses
│   ├── Icon/                     # icon SVGs and light/dark/tinted PNGs
│   └── Sample/alice.epub         # bundled public-domain sample book
├── Packages/
│   ├── RectoCore/                # Foundation-only models, hashing, typography, exports, CSS, file store
│   │   ├── Sources/RectoCore/
│   │   └── Tests/RectoCoreTests/
│   └── RectoData/                # GRDB schema, FTS5, repositories, backup merge
│       ├── Sources/RectoData/
│       └── Tests/RectoDataTests/
├── Sources/Recto/
│   ├── App/                      # RectoApp, AppModel, RootTabView, ChromeAppearance
│   ├── Config/Info.plist         # document types, URL scheme, UIAppFonts, orientations
│   ├── DesignSystem/             # tokens, components, CoverView, fallback art, thumbnail cache
│   ├── Readium/                  # EPUBPreferencesMapper, font declarations
│   ├── Services/                 # ReadiumServices, ImportService, BackupArchiveService
│   └── Features/
│       ├── Library/              # LibraryView/ViewModel, cells, sheets, collections/tags
│       ├── Reader/               # ReaderView/ViewModel, HUD, scrubber, CSS injection, sheets
│       ├── Annotations/          # GlobalNotesView, ExportSheet
│       └── Settings/             # SettingsView, default typography, backup UI
└── docs/
    ├── PRD.md                    # product requirements
    └── IMPLEMENTATION_STATUS.md  # slice-by-slice status and verification notes
```

---

## Build and test

Prerequisites: Swift 6.4, xtool with the Darwin SDK, and an authenticated Apple
account for signed device installs (`xtool sdk status`, `xtool auth status`).

```bash
# Host unit tests (no Apple SDK required)
make test

# Cross-compile the iOS app bundle -> xtool/Recto.app
make build

# Build, sign and launch on a connected device
make run
# or target a specific device UDID
make run UDID=00008110-000601320150201E
```

The build also produces `xtool/Recto.app` with the fonts, sample EPUB, icon,
and `Info.plist` merged from `Sources/Recto/Config/Info.plist`.

---

## Notes and known environment constraints

- **Readium version**: `Package.swift` declares `3.9.0..<4.0.0`; SwiftPM
  resolved **3.11.1** (semver-compatible 3.x). The SPI
  `PointerEvent.targetElement` used for image lightbox taps was opted into with
  `@_spi(ExperimentalTargetElement)`.
- **Icons**: xtool's `iconPath` supports one primary PNG, so the bundled icon
  is `Assets/Icon/RectoIcon-1024.png`. Dark and monochrome tinted 1024 px
  variants are provided in `Assets/Icon/` as `RectoIcon-Dark-1024.png` and
  `RectoIcon-Tinted-1024.png`; wiring alternate icon appearances requires an
  asset catalog when generating an Xcode project for App Store submission.
- **On-device interaction not executed here**: this workspace is Linux with no
  simulator. The iPhone 14 is connected and paired over USB, and the
  FlareStore release (`v1.0.22-b23`) is published for device installation.
  In-place folder picking remains unavailable in re-signed sideloads because
  UIKit cannot copy directories; multi-select file import is the supported
  batch path there.
  Direct `xtool dev run --usb` signing currently requires a fresh interactive
  `xtool auth login` because the stored Apple Developer session expired;
  gesture, WebKit rendering, Photos picker and share-sheet interactions still
  need a device pass.
- **Word count** is a deliberate estimate derived from EPUB file size rather
  than a full-text pass at import time.
- **Sample book**: *Alice's Adventures in Wonderland* from Project Gutenberg is
  public domain in the USA; verify local jurisdiction before redistribution.
- **Fonts**: Literata, Inter and Atkinson Hyperlegible Next are bundled under
  the SIL Open Font License 1.1; license texts are in
  `Assets/Fonts/Licenses/`.
