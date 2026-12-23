Product Requirements Document (PRD): Recto — Local-First BYOB EPUB Reader (iOS)
1. Document Control & Executive Summary
| Field | Specification |
|---|---|
| Product Name | Recto (Tagline: "Your books. Just the page.") |
| Document Status | Ready for Implementation — AI Coding Agent Handoff Spec |
| Target Platform | iOS 17.0+ (iPhone primary; iPad adaptive layout supported out of the box) |
| Tech Stack | Swift 5.10 / Swift 6, SwiftUI, UIKit bridge (UIViewControllerRepresentable), Readium Swift Toolkit (3.9.x), GRDB.swift (SQLite + FTS5) |
| Business / Ownership Model | 100% Local-First, Bring Your Own Books (BYOB), Zero-Account, Zero-Storefront, Zero-Telemetry |
| Primary Deliverable | Production-grade iOS MVP focused exclusively on DRM-free EPUB 2 & EPUB 3.3 reading, large-library organization, per-book typography control, and unlimited Markdown/JSON annotation export |
Executive Summary
Recto is a fast, distraction-free iOS EPUB reader built for readers who already own DRM-free ebooks and are tired of walled-garden storefronts, silently offloaded files, capped highlight exports, and inconsistent publisher formatting. Named after the right-hand page of an open book, Recto treats the interface as an unobtrusive binding: crisp, tactile, and invisible the moment reading begins.
2. Brand Identity, Positioning & Design System
2.1 Brand Strategy
 * Name: Recto (derived from bookbinding and typography: the front/right-hand leaf of an open codex).
 * Brand Archetype: The Master Bookbinder — quiet confidence, mechanical precision, zero hype.
 * Voice & Microcopy Rules:
   * Plain-spoken, terse, utilitarian. State facts, never cheerlead.
   * Good: "No books yet. Import an EPUB from Files or share one to Recto."
   * Banned: "Welcome to your magical reading sanctuary! Let's spark your journey!"
   * Never use exclamation marks in system states, empty states, or confirmations.
   * Never invent streaks, reading goals popups, badges, or AI-generated motivational banners.
2.2 App Icon Specification
 * Concept: Tactile Swiss-editorial book leaf.
 * Composition: Warm bone-paper field (#F6F2E9) filling the squircle, a subtle 12% inner gutter shadow along the left edge evoking a bound spine, a single thin horizontal rule (#181715 at 12% opacity) suggesting set type, and a crisp Bookbinder's Vermilion (#C84B31) ribbon bookmark tucked flush against the top-right margin.
 * Dark & Tinted iOS Icon Variants: Provide a dark-mode alternate (Charcoal Cloth #1C1B19 background with Vermilion #E06348 ribbon) and monochrome tinted asset for iOS Home Screen customization.
2.3 Design Aesthetic & Anti-Slop Guardrails (Mandatory for Coding Agent)
The aesthetic merges Swiss Editorial Typography with Fine Press Bookbinding. Every visual decision must follow these strict constraints:
 * Zero decorative clutter: No aurora/mesh gradients, no glowing ambient shadows, no glassmorphism stacked over text, no pulsing status dots, no monospace eyebrow kickers.
 * Native iOS ergonomics: Use native SwiftUI NavigationStack, system sheet detents (.medium, .large), standard pull-to-search, 0.5 pt hairline dividers, and consistent SF Symbols (weight: .regular in chrome, .medium in active controls).
 * Tabular numerals everywhere: Apply .monospacedDigit() to all progress percentages, page counts, chapter counts, timestamps, and file sizes so dynamic readouts never jitter.
 * Crisp cover framing: Display covers at a locked 2:3 trade-paperback aspect ratio with a 6 pt corner radius, a subtle 0.5 pt outer stroke (Color.primary.opacity(0.10)), and a 1 pt left-edge inner specular highlight so white book covers never bleed into light backgrounds.
 * Minimum touch targets: Every interactive control must maintain at least a 44 × 44 pt hit area.
2.4 Color Token System
App Chrome Tokens (Adaptive Light / Dark)
| Token | Light Mode | Dark Mode | Usage |
|---|---|---|---|
| chrome.bg.primary | #FAF9F6 | #121211 | Main library and sheet canvas |
| chrome.bg.elevated | #FFFFFF | #1C1B1A | Dense list surfaces, modals, popovers |
| chrome.bg.subtle | #F1EFEA | #262523 | Search fields, segmented controls, chips |
| chrome.text.primary | #181715 | #F2EFE9 | Book titles, primary labels |
| chrome.text.secondary | #636059 | #9E9A90 | Authors, metadata, timestamps |
| chrome.border.hairline | #181715 @ 8% | #F2EFE9 @ 10% | Dividers, cover edges, table rows |
| chrome.accent | #C84B31 | #E06348 | Primary CTA, active progress bar, bookmark fill |
| chrome.destructive | #B82E2E | #E55353 | Delete book / delete annotation |
Reading Canvas Themes (4 Curated Presets)
| Theme ID | Background | Body Ink | Muted Ink (Headers/Footers) | Link / Accent |
|---|---|---|---|---|
| paper (Light) | #FBF9F5 | #1C1B18 | #7A766D | #B54028 |
| sepia (Warm) | #F3EBD8 | #2E261B | #7C6E58 | #9E3C22 |
| slate (Soft Dark) | #1F2022 | #D8D5CE | #86847E | #E0735A |
| oled (True Black) | #000000 | #C8C5BE | #6E6C67 | #E0735A |
Highlight Ink Palette (Translucent, WCAG-Tuned Across All 4 Themes)
| Color Key | Light / Sepia Fill | Dark / OLED Fill | Semantic Default (User-Editable Label) |
|---|---|---|---|
| ochre | #F4C430 @ 32% | #E5B526 @ 28% | General / Key Idea |
| sage | #4CAF73 @ 26% | #56C27F @ 24% | Evidence / Fact |
| cobalt | #4A8FE7 @ 24% | #5C9FF2 @ 26% | Question / Follow-Up |
| terracotta | #D9604C @ 26% | #E6715E @ 26% | Quote / Favorite |
2.5 Typography & Spacing Scale
 * UI Chrome Font: iOS System (SF Pro) with full Dynamic Type support (xSmall through accessibilityExtraExtraLarge).
 * Bundled Offline Reading Fonts (shipped inside app bundle Resources/Fonts/):
   * Literata (Variable Book Serif — default reading typeface)
   * Charter (iOS built-in serif — zero bundle overhead)
   * Inter (Clean humanist sans for technical/non-fiction books)
   * Atkinson Hyperlegible Next (High-legibility accessibility typeface)
   * System Serif (New York) & System Sans (SF Pro)
 * Spacing Scale: 4, 8, 12, 16, 20, 24, 32 pt.
 * Corner Radii: Covers 6 pt, Chips/Inputs 10 pt, Modals/Sheets/Popovers 16 pt.
3. Problem Statement, Goals, Metrics & Non-Goals
3.1 Problem Statement
Mainstream iOS ebook apps (Kindle, Apple Books) optimize for store conversion and ecosystem retention rather than reading ownership. Users with personal DRM-free EPUB libraries face five compounding failures:
 * No true local control: Files are silently evicted by iCloud or quarantined in second-class "Documents" buckets.
 * Broken organization at scale: Libraries above 50 books become unmanageable without dense list views, series sorting, multi-tags, and an "Unassigned" filter.
 * Hostile annotation silos: Publisher clipping caps and proprietary export formats lock reader notes away from Obsidian, Notion, and plain Markdown workflows.
 * Global typography collisions: Changing font size for one badly styled book distorts every other book; hardcoded publisher CSS breaks dark mode.
 * Clunky non-linear reading: Inspecting maps, wide tables, or footnotes throws readers off their page with no effortless way back.
3.2 MVP Goals & Measurable Success Criteria
| Goal | Target Metric |
|---|---|
| Instant launch-to-reading | Cold launch directly into last open book in under 400 ms on iPhone 13 or newer |
| Frictionless local ownership | 100% of core features (import, read, organize, highlight, export) functional in Airplane Mode with zero sign-in |
| Zero-loss annotation portability | 100% of highlights and notes exportable as clean Markdown (with YAML frontmatter), JSON, and CSV with zero character or percentage caps |
| Typography sovereignty | Per-book overrides inherit from global defaults and override hardcoded publisher colors/fonts cleanly across all 4 reading themes |
| Safe non-linear navigation | Any TOC/footnote/scrubber jump spawns a 1-tap return pill (← Back to Ch. X, YY%) |
3.3 Explicit Non-Goals (MVP Scope Guardrails)
The coding agent must NOT build any of the following in MVP:
 * No built-in bookstore, affiliate links, or book discovery feeds.
 * No user accounts, sign-in screens, or proprietary cloud backends.
 * No DRM decryption or Readium LCP licensing flows (strictly DRM-free EPUBs; DRM-protected files fail gracefully with a clear explanation).
 * No PDF, CBZ/CBR comic, or Audiobook playback in MVP (architecture stays extensible for v1.1).
 * No reading streaks, gamified goals, social sharing feeds, or embedded AI chat panels.
 * No third-party analytics, ad SDKs, or crash trackers that phone home.
4. Target Personas & Core Jobs-to-be-Done (JTBD)
Recto is a single-owner local utility (no multi-role RBAC). Design flows around three real usage modes:
 * The Knowledge Reader (Non-Fiction / Technical): Imports DRM-free technical books and essays, highlights heavily across 4 semantic colors, adds margin notes, and exports clean Markdown straight into an Obsidian vault or Files folder.
 * The Backlist Collector (200+ Books): Imports folders of EPUBs exported from Calibre or Standard Ebooks, relies on Dense List view, Series indexing, Unassigned filters, and inline cover/metadata fixes to keep shelves orderly.
 * The Commuter (Offline / One-Handed): Reads on flights and subways with zero network, relies on durable local storage (no OS offloading), one-handed tap zones, OLED dark mode, and effortless footnote/map peeking without losing place.
5. Information Architecture & Functional Requirements
5.1 App Structure & Launch Behavior
 * Root Navigation: Lightweight 3-tab TabView (Library, Notes, Settings) — hidden completely while reading.
 * Smart Launch Setting: Configurable in Settings:
   * Resume Last Book (Default): Opens straight into the active ReaderView over the Library stack so tapping Back returns cleanly to the Library.
   * Open to Library: Lands directly on the Library shelf.
5.2 Module A: Book Ingestion, Identity & Metadata Repair
Functional Requirements
 * FR-A1 — Multi-Channel Import:
   * In-app + button invoking .fileImporter for .epub files (multi-select enabled) and folders (recursively scans for .epub).
   * iOS Open In / Share Sheet registration (CFBundleDocumentTypes + UTImportedTypeDeclarations for org.idpf.epub-container) so tapping any .epub in Files, Safari, AirDrop, or Mail opens and imports directly into Recto.
 * FR-A2 — Content Hashing (File-Identity Stability):
   * Compute a fast deterministic Partial MD5 Content Hash (matching the KOReader partial-MD5 algorithm: sampling 1024-byte chunks at powers-of-4 offsets 1024 * 4^i, plus full fallback for tiny files) and store the full SHA-256 hash asynchronously.
   * Duplicate Handling: If an imported .epub matches an existing content_hash, do not duplicate the book. Present a clean toast/alert: "Already in library: [Book Title]" with an Open button.
 * FR-A3 — Durable Local Pinning:
   * Copy imported .epub files into Application Support/Recto/Books/<content_hash>/book.epub (never rely on temporary security-scoped bookmarks that break or get evicted by iCloud Drive).
   * Extract and cache cover image at Application Support/Recto/Books/<content_hash>/cover.jpg (using Readium's ResourceCoverService, which supports both raster and SVG covers).
 * FR-A4 — Metadata Parsing & Inline Editor:
   * Auto-extract title, subtitle, authors, language, description, publisher, published_date, identifier, series_name, series_position (EPUB 3 belongs-to-collection & Calibre calibre:series meta tags), and word_count estimate.
   * Provide a "Edit Details" sheet accessible from any book's context menu to override title, author(s), series name, series index, reading status, and replace the cover image via Photos/Files (stored non-destructively in SQLite + cached cover file without mutating the original .epub).
 * FR-A5 — Deterministic Fallback Cover Generator:
   * When an EPUB contains no cover image, render a crisp Swiss typographic cover using the book's title, author, and a muted archival paper hue hashed deterministically from content_hash (e.g., Warm Linen, Sage Cloth, Slate Buckram, Ochre Kraft, Deep Navy).
5.3 Module B: Unified Library (Built for Scale)
Functional Requirements
 * FR-B1 — Unified Shelf (Zero "Documents" Silo): Every imported EPUB appears in one primary Library with full metadata, collections, tags, and progress tracking.
 * FR-B2 — Dual Layout Modes:
   * Grid View: 3 columns on iPhone (16 pt horizontal padding, 12 pt column gap), 5–6 columns on iPad. Shows 2:3 cover, crisp 2-line title, 1-line author, and a subtle 2 pt horizontal progress hairline at the bottom of the cover.
   * Dense List View: Compact rows (~64 pt height) showing mini cover thumbnail (36 × 54 pt), title, author, series badge (e.g., Dune · #1), thin progress bar, tabular % read, and status indicator. Optimized to scan 10–12 titles per iPhone screen.
 * FR-B3 — Smart Filters & Multi-Axis Sorting:
   * Status Filter Bar (Horizontal Scroll Chips): All, Reading, Unread, Finished, Unassigned (books belonging to zero collections).
   * Collections & Tags Drawer / Picker: Create, rename, and delete Collections (books can belong to multiple collections) and lightweight Tags.
   * Sort Menu: Recently Read (default), Date Added, Title (A–Z), Author (Last/Full), Progress %, Series Order, with Ascending/Descending toggle.
 * FR-B4 — Instant Search: Native .searchable bar filtering title, author, series, tags, and collections in under 50 ms via SQLite FTS5.
 * FR-B5 — Quick Book Actions (Context Menu & Swipe):
   * Long-press (Grid) or Swipe (List): Open, Mark as Finished / Unread, Add to Collection, Edit Details, Export Annotations, Export Original EPUB, Delete Book (confirms whether to delete book + annotations or keep exported Markdown copy).
5.4 Module C: EPUB Reading Engine (Readium Swift Toolkit 3.9.x)
Functional Requirements
 * FR-C1 — Core Rendering Engine:
   * Integrate Readium Swift Toolkit (3.9.x) via Swift Package Manager (ReadiumShared, ReadiumStreamer, ReadiumNavigator — note that ReadiumAdapterGCDWebServer is no longer required in 3.9+).
   * Wrap EPUBNavigatorViewController in a dedicated ReadiumEPUBContainer: UIViewControllerRepresentable managed by a @MainActor ReaderViewModel.
 * FR-C2 — Distraction-Free Reader Chrome:
   * Default State (Reading): Edge-to-edge text canvas with zero top navigation bar. Minimal bottom margin footer (11 pt, muted ink, .monospacedDigit()) displaying:
     * Left: Current chapter title (truncated cleanly)
     * Right: Ch. p. 4 / 18  ·  38% (tappable to cycle: Chapter + Book % → Book Location + % → Hidden).
   * HUD State (Single Center Tap): Smooth 200 ms fade-in revealing:
     * Top Bar: Back (←), Search (magnifyingglass), Bookmark toggle (bookmark), Typography (textformat.size), TOC & Annotations (list.bullet).
     * Bottom Bar: Chapter-aware progress scrubber with chapter tick marks, current chapter label, and estimated book position.
 * FR-C3 — Global Defaults + Per-Book Typography Overrides:
   * Typography Sheet (Aa) presents a segmented scope toggle at the top: All Books (Default) vs This Book Only (with a Reset to Default action when overrides exist).
   * Controls:
     * Theme: Paper, Sepia, Slate, OLED (instant preview without closing sheet).
     * Font Family: Literata, Charter, Inter, Atkinson, New York, SF Pro, Publisher.
     * Font Size: Stepper + slider (75% to 220% in 5% increments).
     * Line Height: 1.1 to 2.0.
     * Page Margins: Compact, Standard, Generous.
     * Text Alignment: Left (Ragged Right) (default for better legibility) or Justified (with hyphenation toggle).
     * Flow Mode: Paginated (horizontal swipe/tap) or Continuous Scroll (vertical).
 * FR-C4 — 3-Tier Publisher CSS Mode (Per Book):
   * Publisher Default: publisherStyles = true — honors book's embedded CSS.
   * Balanced Override (Default): Applies user's font family, size, line height, margins, and theme colors while preserving structural emphasis (em, strong, blockquote, headings, code blocks).
   * Strict Plain: Injects a defensive user stylesheet overriding hardcoded inline color, background-color, and font-family declarations (!important rules scoped safely so images/SVGs aren't inverted destructively) — guarantees dark/OLED mode never shows black text on black backgrounds.
 * FR-C5 — Visuals, Tables & Non-Linear Navigation:
   * Tap-to-Zoom Image Lightbox: Listen to Readium 3.9's PointerEvent.targetElement when a user taps an <img> or <svg> inside the EPUB. Open a native SwiftUI fullscreen zoomable lightbox (MagnifyGesture + double-tap 2x zoom + caption display + Share/Save image).
   * Wide HTML Tables: Inject lightweight responsive CSS (table { display: block; overflow-x: auto; max-width: 100%; }) so data tables scroll cleanly rather than clipping off-page.
   * Inline Footnote Popovers: Intercept EPUB 3 epub:type="noteref" and anchor footnote links via EPUBNavigatorDelegate and render the target note content inside a compact native popover sheet directly over the reading canvas (with an optional "Jump to Endnotes" button).
   * Temporary Jump Stack ("Back Pill"): Whenever the user jumps non-linearly (TOC tap, search result, scrubber drag, bookmark tap, or internal link), push the previous Locator onto an in-memory jumpStack and display a sleek floating pill at bottom-left (← Back to Ch. 4, 38%) for 12 seconds (or dismissable with a swipe). Tapping pops the stack and restores exact position.
 * FR-C6 — Ergonomics & Gestures:
   * Tap Zones: Configurable in Settings:
     * Standard (Left 25% previous, Center 50% HUD, Right 25% next)
     * One-Handed Forward (Both Left and Right outer zones advance next; swipe right to go back — solves single-thumb phone reading)
     * Swipe Only (Taps only toggle HUD)
   * Left-Edge Brightness Slide: Optional vertical drag along the leftmost 24 pt edge smoothly adjusts UIScreen.main.brightness with a thin vertical indicator bar.
   * Full-Text In-Book Search: Powered by Readium's Publication.findSearchService / Search API, grouped by chapter with highlighted snippet context; tapping a result jumps there and pushes the prior position onto jumpStack.
5.5 Module D: Unlimited Annotations & Portable Export
Functional Requirements
 * FR-D1 — Zero Clipping Limits: Readers can highlight 100% of a book if they wish; zero character caps, zero truncation.
 * FR-D2 — Text Selection & Highlighting:
   * Selecting text inside EPUBNavigatorViewController presents a custom compact floating menu: 4 circular ink color swatches (Ochre, Sage, Cobalt, Terracotta), Underline style toggle, Add Note, Copy, and Define (iOS system UIReferenceLibraryViewController offline dictionary).
   * Render highlights live on the page via Readium's Decoration API.
   * Tapping an existing highlight opens an inline edit popover to switch color, add/edit note, copy passage, or delete.
 * FR-D3 — Resilient Triple-Anchor Persistence:
   * Every highlight/bookmark persists:
     * Full serialized Readium Locator JSON (canonical href, locations.progression, locations.totalProgression, locations.position).
     * Explicit chapter_title and total_progression columns for fast SQL sorting.
     * quote_exact, quote_prefix (32 chars before), and quote_suffix (32 chars after) so annotations remain readable and exportable even outside Readium.
 * FR-D4 — Book & Global Annotations Hub:
   * In-Book Sheet: Tabs for Contents (nested TOC with current chapter highlighted), Highlights & Notes (filterable by ink color or "Has Note"), and Bookmarks.
   * Global Notes Tab (Root): Searchable, cross-library feed of every highlight and note across all books (powered by SQLite FTS5), filterable by Book, Color, or Date. Tapping any note jumps straight to that exact passage inside the book.
 * FR-D5 — 1-Click Portable Export (Markdown, JSON, CSV):
   * Export either a single book's annotations or the entire library via iOS Share Sheet / Save to Files / Copy to Clipboard.
   * Markdown Format (Obsidian / Logseq / Notion Ready):
---
title: "Designing Data-Intensive Applications"
author: "Martin Kleppmann"
book_hash: "a94f3c2e1b8d7f04"
exported_at: "2026-12-21T18:00:00Z"
highlights_count: 14
---

# Designing Data-Intensive Applications
*Martin Kleppmann*

## Chapter 3: Storage and Retrieval

> Log-structured storage engines divide the database into variable-size segments, typically several megabytes or more in size, and always write a segment sequentially.
>
> **Note:** Compare this directly with B-tree random write amplification in SQLite.
> — *Ochre · 24% · [Open in Recto](recto://open?hash=a94f3c2e1b8d7f04&pos=0.2412)*

 * Custom URL Scheme (recto://open?hash=<hash>&annotation=<uuid>): Register recto URL scheme in Info.plist so tapping a deep link inside Obsidian, Apple Notes, or Notion launches Recto straight to the exact highlighted passage.
5.6 Module E: Backup, Portability & Sync-Ready Foundation
 * MVP (Milestone 1 — Zero External Dependencies):
   * Full Portable Backup / Restore: One-tap "Export Library Backup (.zip)" bundling recto-metadata.json (books metadata, collections, tags, reading progress, per-book overrides, all annotations, all bookmarks) with an optional toggle "Include EPUB Files". Import merges non-destructively by content_hash and annotation_id.
 * Sync-Ready Schema & Conflict Contract (Prepared in Day-1 Schema for Milestone 2 BYOS — iCloud Drive / WebDAV):
   * Every mutable record stores device_id (generated UUID stored in Keychain/UserDefaults) and updated_at_ms (UTC epoch milliseconds).
   * Non-Destructive Position Conflict Rule: Never silently roll a user's page backward. When syncing progress for a book:
     * If remote.updated_at_ms is older than local.updated_at_ms, ignore remote overwrite.
     * If remote.updated_at_ms is newer and remote.total_progression differs by more than 0.5%, present a non-blocking top banner inside the Reader: "Synced from [Device Name] · Ch. 7 (62%)  [Jump]  [Stay]".
6. States, Edge Cases & Error Handling Matrix
| Scenario / Edge Case | Expected System Behavior |
|---|---|
| DRM-Protected EPUB imported (Adobe ADEPT / Apple FairPlay / Readium LCP) | Detect encryption via Publication.isRestricted or META-INF/encryption.xml during import. Reject cleanly with a calm sheet: "This book is DRM-protected. Recto only opens DRM-free EPUB files." Never crash or leave a ghost row in SQLite. |
| Corrupt or Invalid ZIP/EPUB | Catch Readium AssetRetrieveError / PublicationOpenError. Delete temporary copy, show specific error banner ("Could not open file — archive appears damaged."), keep library intact. |
| Duplicate File Import (Renamed File) | Detect match via content_hash. Do not create duplicate entry; offer 1-tap jump to existing book. |
| Hardcoded #000000 text in Dark/OLED Mode | In Balanced or Strict Plain mode, override foreground text color to theme bodyInk so text remains legible. |
| Empty Library (First Launch) | Clean centered editorial layout (no cartoon illustrations): crisp headline "Your shelf is empty.", muted 1-line guidance, single Vermilion primary button Import EPUB, plus secondary hint "Or share any .epub file from Files, AirDrop, or Safari." |
| EPUB with No Table of Contents | Fall back gracefully to publication.readingOrder spine items labeled "Section 1", "Section 2", etc. |
| External Web Link vs Internal Footnote | Internal links (href within publication) navigate in-app (or popover if noteref) and push to jumpStack. External http/https links open in SFSafariViewController. |
| Massive Book (5,000+ pages / Anthology) | Stream chapters via Readium without loading full DOM into memory; run FTS5 indexing asynchronously on a background actor with cancellable Task. |
| Orientation Change / iPad Split View | Preserve exact Locator across size-class transitions without losing reading position; automatically switch to 2-column spread on iPad Landscape if user enables Two-Page Spread on Wide Screens. |
| iOS Low Storage During Import | Check available disk space before copying .epub; fail gracefully with "Not enough free storage on device to import [Title]." |
7. Technical Architecture, Data Schema & NFRs
7.1 Dependency & Package Stack (SPM Only)
 * Readium Swift Toolkit (3.9.0 up to next major) — [https://github.com/readium/swift-toolkit.git](https://github.com/readium/swift-toolkit.git)
   * Linked Products: ReadiumShared, ReadiumStreamer, ReadiumNavigator.
   * Explicitly do not link ReadiumLCP, ReadiumOPDS, or deprecated ReadiumAdapterGCDWebServer in MVP.
 * GRDB.swift (7.x) — [https://github.com/groue/GRDB.swift.git](https://github.com/groue/GRDB.swift.git)
   * Chosen over SwiftData for rock-solid SQLite FTS5 full-text search, explicit relational migrations, deterministic JSON backup/export, and predictable background actor reads.
 * ZIPFoundation (or Apple's Compression / Readium's bundled ZIP) — for .recto-backup.zip archive creation.
7.2 Modular Xcode Project Structure
Recto/
├── App/
│   ├── RectoApp.swift                 # App entry, URL scheme handler (recto://), scene phase
│   ├── AppContainer.swift             # Dependency container (DB, FileStore, ReadiumAssetRetriever)
│   └── RootTabView.swift              # Library / Notes / Settings + smart resume overlay
├── DesignSystem/
│   ├── ThemeTokens.swift              # Chrome colors, 4 reading themes, 4 highlight inks
│   ├── Typography.swift               # Font registration & scaled UI text styles
│   ├── CoverView.swift                # 2:3 framed cover + deterministic fallback generator
│   └── Components/                    # HairlineDivider, ProgressHairline, JumpBackPill, EmptyState
├── Core/
│   ├── Database/
│   │   ├── AppDatabase.swift          # GRDB DatabasePool setup + strict migrations
│   │   ├── Models/                    # Book, Collection, Tag, ReadingProgress, Annotation, Bookmark, Override
│   │   └── Repositories/              # BookRepository, AnnotationRepository, LibraryQuery
│   ├── Storage/
│   │   ├── BookFileStore.swift        # Application Support durable file ops + cover caching
│   │   └── ContentHasher.swift        # KOReader-compatible partial MD5 + SHA-256
│   ├── Readium/
│   │   ├── PublicationService.swift   # AssetRetriever + PublicationOpener wrapper
│   │   ├── EPUBPreferencesMapper.swift# Maps Recto Global+PerBook overrides -> Readium EPUBPreferences
│   │   └── StrictPlainCSS.swift       # Defensive CSS injection for Strict Plain & table scrolling
│   └── Export/
│       ├── MarkdownExporter.swift     # Obsidian-ready YAML + passage deep links
│       ├── JSONCSVExporter.swift      # Raw structured exports
│       └── BackupArchiveService.swift # Full local .zip backup & non-destructive restore
├── Features/
│   ├── Library/                       # LibraryView, LibraryViewModel, BookGridCell, BookListRow, MetadataEditorSheet
│   ├── Reader/                        # ReaderView, ReaderViewModel, ReadiumEPUBContainer, HUD, TypographySheet, ImageLightbox, FootnotePopover, SearchSheet, TOCSheet
│   ├── Annotations/                   # GlobalNotesView, AnnotationRow, ExportSheet
│   └── Settings/                      # SettingsView, TapZonePicker, BackupView
└── Resources/
    └── Fonts/                         # Literata, Inter, AtkinsonHyperlegibleNext (.ttf/.otf)

7.3 Relational SQLite Schema (3NF + FTS5)
-- 1. Core Books Table
CREATE TABLE books (
    id TEXT PRIMARY KEY NOT NULL,                  -- UUID string
    content_hash TEXT NOT NULL UNIQUE,             -- Partial MD5 (file identity)
    sha256 TEXT,                                   -- Optional full hash
    file_path TEXT NOT NULL,                       -- Relative path under Books/
    file_size_bytes INTEGER NOT NULL,
    title TEXT NOT NULL,
    sort_title TEXT NOT NULL,                      -- Stripped leading "The/A/An"
    subtitle TEXT,
    authors TEXT NOT NULL,                         -- Display string e.g. "Author A, Author B"
    sort_author TEXT NOT NULL,
    series_name TEXT,
    series_index REAL,                             -- Supports 1, 1.5, 2
    language TEXT,
    publisher TEXT,
    description TEXT,
    cover_path TEXT,                               -- Relative path to cached cover.jpg
    fallback_hue_index INTEGER NOT NULL DEFAULT 0, -- Deterministic 0..4
    status TEXT NOT NULL DEFAULT 'unread',         -- 'unread' | 'reading' | 'finished'
    added_at_ms INTEGER NOT NULL,
    last_opened_at_ms INTEGER,
    updated_at_ms INTEGER NOT NULL
);

CREATE INDEX idx_books_status ON books(status);
CREATE INDEX idx_books_last_opened ON books(last_opened_at_ms DESC);
CREATE INDEX idx_books_series ON books(series_name, series_index);

-- 2. Collections & Junction (Many-to-Many)
CREATE TABLE collections (
    id TEXT PRIMARY KEY NOT NULL,
    name TEXT NOT NULL UNIQUE COLLATE NOCASE,
    sort_order INTEGER NOT NULL DEFAULT 0,
    created_at_ms INTEGER NOT NULL,
    updated_at_ms INTEGER NOT NULL
);

CREATE TABLE book_collections (
    book_id TEXT NOT NULL REFERENCES books(id) ON DELETE CASCADE,
    collection_id TEXT NOT NULL REFERENCES collections(id) ON DELETE CASCADE,
    added_at_ms INTEGER NOT NULL,
    PRIMARY KEY (book_id, collection_id)
);

-- 3. Tags & Junction (Many-to-Many)
CREATE TABLE tags (
    id TEXT PRIMARY KEY NOT NULL,
    name TEXT NOT NULL UNIQUE COLLATE NOCASE
);

CREATE TABLE book_tags (
    book_id TEXT NOT NULL REFERENCES books(id) ON DELETE CASCADE,
    tag_id TEXT NOT NULL REFERENCES tags(id) ON DELETE CASCADE,
    PRIMARY KEY (book_id, tag_id)
);

-- 4. Reading Progress (Sync-Ready)
CREATE TABLE reading_progress (
    book_id TEXT PRIMARY KEY NOT NULL REFERENCES books(id) ON DELETE CASCADE,
    locator_json TEXT NOT NULL,                    -- Full serialized Readium Locator
    total_progression REAL NOT NULL DEFAULT 0.0,   -- 0.0 to 1.0
    chapter_title TEXT,
    chapter_progression REAL,
    device_id TEXT NOT NULL,
    updated_at_ms INTEGER NOT NULL
);

-- 5. Per-Book Typography Overrides (NULL = inherit from global defaults)
CREATE TABLE book_typography_overrides (
    book_id TEXT PRIMARY KEY NOT NULL REFERENCES books(id) ON DELETE CASCADE,
    theme_id TEXT,                                 -- 'paper'|'sepia'|'slate'|'oled'
    font_family TEXT,
    font_size_scale REAL,                          -- 0.75 to 2.20
    line_height REAL,
    margin_preset TEXT,                            -- 'compact'|'standard'|'generous'
    text_alignment TEXT,                           -- 'left'|'justified'
    scroll_mode INTEGER,                           -- 0=paginated, 1=scroll
    css_mode TEXT,                                 -- 'publisher'|'balanced'|'strict'
    updated_at_ms INTEGER NOT NULL
);

-- 6. Annotations (Highlights + Notes, Triple-Anchored)
CREATE TABLE annotations (
    id TEXT PRIMARY KEY NOT NULL,
    book_id TEXT NOT NULL REFERENCES books(id) ON DELETE CASCADE,
    locator_json TEXT NOT NULL,
    total_progression REAL NOT NULL,
    chapter_title TEXT,
    quote_exact TEXT NOT NULL,
    quote_prefix TEXT,
    quote_suffix TEXT,
    note_body TEXT,
    color_key TEXT NOT NULL DEFAULT 'ochre',       -- 'ochre'|'sage'|'cobalt'|'terracotta'
    style TEXT NOT NULL DEFAULT 'highlight',       -- 'highlight'|'underline'
    device_id TEXT NOT NULL,
    created_at_ms INTEGER NOT NULL,
    updated_at_ms INTEGER NOT NULL
);

CREATE INDEX idx_annotations_book_prog ON annotations(book_id, total_progression ASC);

-- 7. Bookmarks
CREATE TABLE bookmarks (
    id TEXT PRIMARY KEY NOT NULL,
    book_id TEXT NOT NULL REFERENCES books(id) ON DELETE CASCADE,
    locator_json TEXT NOT NULL,
    total_progression REAL NOT NULL,
    chapter_title TEXT,
    excerpt TEXT,
    device_id TEXT NOT NULL,
    created_at_ms INTEGER NOT NULL
);

-- 8. Full-Text Search (FTS5) for Library & Global Annotations
CREATE VIRTUAL TABLE books_fts USING fts5(
    book_id UNINDEXED,
    title,
    authors,
    series_name,
    content=''
);

CREATE VIRTUAL TABLE annotations_fts USING fts5(
    annotation_id UNINDEXED,
    book_id UNINDEXED,
    quote_exact,
    note_body,
    chapter_title,
    content=''
);

7.4 Non-Functional Requirements (NFRs)
 * Performance: Cold launch to Reader under 400 ms; opening a new 5 MB EPUB under 300 ms; library search query latency under 50 ms for 1,000 books.
 * Privacy: Zero network permissions required for MVP; NSAppTransportSecurity locked down; zero third-party SDK telemetry.
 * Accessibility: Full VoiceOver labels on all HUD buttons, covers, and highlight cards; Dynamic Type support on all UI chrome; high-contrast Atkinson Hyperlegible Next font bundled out of the box; Reduce Motion honored (cross-fade transitions instead of slide animations).
 * Battery & Thermal: Avoid polling timers in the reader; persist reading_progress debounced (500 ms) on location change and immediately on scenePhase == .background.
8. AI Coding Agent Build Sequence & Acceptance Criteria
Execute implementation in 6 sequential vertical slices. Do not move to the next slice until the current slice builds cleanly with zero warnings and passes its verification checks.
| Slice | Scope | Acceptance Criteria (Definition of Done) |
|---|---|---|
| Slice 1: Foundation & Storage | Xcode project setup, SPM packages (ReadiumShared, ReadiumStreamer, ReadiumNavigator, GRDB), ThemeTokens, AppDatabase migrations, ContentHasher, BookFileStore. | Unit tests pass for partial MD5 hashing, duplicate detection, SQLite migrations, and FTS5 insert/query. |
| Slice 2: Ingestion & Library UI | .fileImporter, Open-In .epub handler, Readium metadata/cover extraction, CoverView (with deterministic fallback), LibraryView (Grid + Dense List), Status chips, Collections, Sort, Search, Inline Metadata Editor. | Importing 5 sample EPUBs (including 1 coverless and 1 duplicate) works offline; switching Grid/List and filtering by Unassigned works instantaneously. |
| Slice 3: Core EPUB Reader | ReadiumEPUBContainer, ReaderView, auto-hiding HUD, dual progress footer, chapter scrubber, jumpStack Back Pill, tap zones, brightness slide, TOC sheet, full-text in-book search. | Opening a book restores exact last Locator; jumping via TOC or scrubber displays ← Back pill and restores exact prior page on tap; zero gesture conflict between SwiftUI HUD and Readium WebView. |
| Slice 4: Typography & CSS Engine | TypographySheet with All Books vs This Book Only override toggle, 4 themes, 6 bundled/system fonts, 3-tier Publisher CSS (Publisher/Balanced/Strict Plain), responsive table CSS, tap-to-zoom Image Lightbox, inline Footnote Popover. | Resizing font in Book A with This Book Only does not alter Book B; switching to OLED + Strict Plain renders hardcoded-black EPUBs legibly; tapping an image opens zoomable lightbox. |
| Slice 5: Annotations & Export | Text selection menu, 4 ink colors + underline + notes, Readium Decoration live rendering, In-book & Global Notes tab with FTS5 search, Markdown (YAML + recto:// deep links), JSON, CSV export, and recto:// URL router. | Exporting a book with 20+ highlights outputs valid Markdown with zero truncation; tapping a recto://open?... link from Apple Notes launches directly to the highlighted passage. |
| Slice 6: Portability & Polish | .recto-backup.zip export/import, Smart Launch preference, Settings screen, DRM/corrupt EPUB error states, Dynamic Type + VoiceOver audit, haptics. | Deleting app data and restoring from .recto-backup.zip recovers all books, collections, reading positions, and highlights intact. |
9. Technical Risks, Mitigations & Open Questions
Key Risks & Mitigations
 * SwiftUI Gesture vs. Readium WKWebView Tap Conflicts:
   * Risk: Wrapping EPUBNavigatorViewController in SwiftUI .onTapGesture can swallow text selection handles or internal link taps.
   * Mitigation: Never attach SwiftUI tap overlays over the navigator. Handle all tap zones and image taps exclusively through Readium's VisualNavigatorDelegate (navigator(_:didTapAt:) and PointerEvent.targetElement).
 * Readium CSS Injection Timing (Strict Plain & Scrollable Tables):
   * Risk: Injecting custom CSS too late causes a visible white flash when opening a book in OLED dark mode.
   * Mitigation: Pass theme background/foreground via EPUBPreferences at navigator initialization and match UIViewController.view.backgroundColor to the active theme before first frame render; register user CSS resources via Readium's EPUBNavigatorViewController.Configuration.readiumCSS / custom WKUserScript at .atDocumentStart.
 * App Store Review for BYOB Apps:
   * Risk: Reviewers testing an empty BYOB reader may mark it as "minimal functionality" if they don't have an .epub handy.
   * Mitigation: Bundle 1 lightweight public-domain classic EPUB (e.g., Alice's Adventures in Wonderland or Meditations from Standard Ebooks, ~300 KB) pre-loaded on first launch—or offer a 1-tap "Load Sample Book" button on the empty state—so reviewers and first-time users can immediately experience every reading, typography, and highlighting feature.
Open Questions to Confirm Before Coding
 * Sample Book Strategy: Should Recto pre-load 1 clean public-domain EPUB on first launch (removable anytime) or keep the shelf completely empty with a secondary "Try Sample Book" button?
 * Minimum iOS Target: Confirm iOS 17.0+ (enables @Observable, .sensoryFeedback, modern SwiftUI sheets) vs iOS 18.0+ (adds newer zoom transitions).
 * Milestone 2 Sync Priority: After MVP ships, which BYOS backend should be prioritized first—iCloud Drive (zero-config for Apple users), WebDAV (self-hosted/Nextcloud), or KOReader kosync compatibility?
