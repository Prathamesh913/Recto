# Recto Product Backlog

> Living roadmap and prioritization log for **Recto** (*"Your books. Just the page."*).  
> Updated as device feedback, experiments, and releases land.  
> Technical history and release digests live in [`IMPLEMENTATION_STATUS.md`](IMPLEMENTATION_STATUS.md).  
> Behavioral UI notes live in [`OPEN_UI.md`](OPEN_UI.md).

**Last updated:** 2027-01-01  
**Current shipped baseline:** **v1.0.62 (63)** (`0705aaf`) — `RectoCore` 126 tests, `RectoData` 11 tests, unsigned IPA via FlareStore (`xtool` on Linux).

---

## Product North Star & Guardrails

**Target user:** Readers who own DRM-free EPUBs, comics, manga, and manhwa and want a quiet, fast, permanent iPhone/iPad library without subscriptions, feeds, or cloud lock-in.

**Core principles:**
- **Local-first by default:** Everything works offline; network is strictly opt-in/on-demand for missing descriptions and Reading List covers.
- **Calm, literary chrome:** Typography, covers, and artwork stay primary. Controls earn their pixels.
- **One coherent story per interaction:** Motion clarifies cause and effect; honor Reduce Motion, E-Ink grayscale, and VoiceOver everywhere.
- **Shippable from our build pipeline:** Features must build cleanly with `xtool` on Linux and distribute reliably via FlareStore/AltStore (unsigned IPA, user-signed via Apple ID).

**Status key:** `Backlog` · `Ready` · `In Progress` · `In Review` · `Device Test` · `Shipped` · `Parked` · `Won't Do`

**Priority key:** `P0` Blocking/bug · `P1` High leverage · `P2` Worthwhile polish · `P3` Exploratory bet

**Effort key:** `XS` (<1h) · `S` (half-day) · `M` (1–2 days) · `L` (multi-day+)

---

## 1. Now — Validation & Open Decisions

Items from recent releases waiting on real iPhone feedback or a quick product call.

| ID | Item | Area | Priority | Effort | Status | Notes / Acceptance Criteria |
| --- | --- | --- | --- | --- | --- | --- |
| REC-01 | Keep **Dice Roll Animation** styles in Settings (validated) | Library | P1 | XS | Shipped | Validated on iPhone in v1.0.51 (`1.75 s` **Die Drives Reel** pacing). All 3 styles remain selectable in **Settings → Reading → Dice Roll Animation**. |
| REC-02 | Validate **Comic white-margin trim & thumbnail strip** | Comic Reader | P1 | XS | Shipped | Validated on iPhone in v1.0.49–1.0.51. |
| REC-03 | Validate **Reading Stats year switcher & monthly readouts** | Stats | P1 | XS | Shipped | Validated on iPhone in v1.0.49–1.0.51. |
| REC-04 | Resolve uncommitted **`Blood/CbzShrink` + `Web/`** changes | CBZ / Web | P1 | S | Ready | 8 modified files + `tools/blood/wasm-ld.sh` sitting uncommitted. Decide: test & merge, move to a feature branch, or revert cleanly. |
| REC-05 | Reconcile **`README.md`** with shipped features | Docs | P2 | XS | Ready | Update Privacy/Features copy: CBZ metadata/cover lookup now uses AniList/comic wikis/Wikipedia (not only Open Library), document new Comic Reader modes, margin trim, thumbnail strip, and Dice Roll styles. |
| REC-06 | Device-test **Notes Daily Quote** & **Index row context menu** | Notes / Library | P2 | XS | Shipped | Validated on iPhone in v1.0.49–1.0.51. |

---

## 2. Next — High-Leverage Product Work

Strong user-value improvements that fit Recto's existing architecture cleanly.

| ID | Item | Area | Priority | Effort | Status | Notes / Acceptance Criteria |
| --- | --- | --- | --- | --- | --- | --- |
| REC-10 | **Spread cover-offset toggle** for landscape comics | Comic Reader | P1 | S | Shipped | Validated on iPhone in v1.0.52 (`offsetSpreadsByOne` toggle in `ComicSettingsSheet`, aligns double covers / frontispieces). |
| REC-11 | **Comic page jump & progress polish** | Comic Reader | P2 | S | Shipped | Validated on iPhone in v1.0.52 (tap comic `bottomBar` readout → `"Go to Page"` alert). Chapter/section marks remain future work. |
| REC-12 | **PDF import & reading evaluation** | Formats | P1 | L | Ready | **Evaluation complete:** `ReadiumServices.swift:21` already wires `pdfFactory: DefaultPDFDocumentFactory()`. Recommended path: native `PDFKit` reader matching our zero-WebKit comic architecture (or Readium PDF Navigator if Readium annotations are required). Needs go-ahead before coding. |
| REC-13 | **CBR / CB7 conversion UX** (or archive support) | Formats | P2 | XS | Device Test | Released in v1.0.52 (actionable extract/re-zip-as-CBZ rejection copy). True unrar/7z decoding remains parked pending binary-size/license review. |
| REC-14 | **Saved smart shelves / filter presets** | Library | P2 | M | Device Test | Released in v1.0.53 (`SmartShelfPreset` / `SmartShelfStore` in `UserDefaults`, integrated inside Library Filter menu). |
| REC-15 | **Backup restore preview & integrity check** | Portability | P1 | M | Device Test | Released in v1.0.52 (`previewRestore(from:)` filters `isStandardBookFile`, zero writes during dry-run + `BackupRestorePreviewSheet`). |
| REC-16 | **Reading Stats: daily-goal editing & tappable year rows** | Stats | P2 | S | Shipped | Validated on iPhone in v1.0.52 (inline Daily Goal `Menu` inside Stats + tappable `byYearCard` rows jumping directly to that year). |
| REC-17 | **Notes: bulk actions & quote-card enhancements** | Notes | P2 | S | Device Test | Icon fixes released in v1.0.53 (`checklist`/`checkmark` and `rectangle.stack`). Confirm capsule fit on iPhone. |
| REC-18 | **EPUB reader ergonomics pass** | EPUB Reader | P2 | M | Device Test | Reading-pace ETA released in v1.0.53 (`ReadingPaceCalculator` in EPUB `footerRightText`). Dictionary/Look Up check remains pending. |
| REC-19 | **Export compatibility check (StoryGraph / Readwise)** | Portability | P2 | S | Device Test | `ReadwiseExporter.csv` released in v1.0.52 (RFC 4180, exact Readwise columns, no truncation). UI export-sheet option + StoryGraph header audit queued as follow-up. |

---

## 3. Later — Expansion & Bigger Bets

Valuable directions to tackle once the core reading + library loop feels bulletproof.

| ID | Item | Area | Priority | Effort | Status | Notes / Acceptance Criteria |
| --- | --- | --- | --- | --- | --- | --- |
| REC-20 | **Local Wi-Fi / browser drop import** | Ingestion | P2 | M | Backlog | Tiny on-device HTTP upload page (`http://<iphone>.local`) for dragging EPUB/CBZ files from a laptop without touching Files/iCloud. Strictly local LAN, user-started/auto-stopped. |
| REC-21 | **iPad reading & library layout pass** | iPad | P2 | M | Backlog | Side-by-side Library + book details on wide screens, keyboard shortcuts (`←/→` pages, `Cmd+F` search, `Space` next page), and Split View polish. |
| REC-22 | **Home Screen & Lock Screen widgets** | System | P2 | L | Backlog | `"Currently Reading"` progress, reading streak, and `"Quote of the Day"` widgets. **Risk:** WidgetKit extensions require matching entitlements and verifying `xtool` + FlareStore/AltStore multi-target signing behavior. |
| REC-23 | **App Intents / Shortcuts & Spotlight** | System | P3 | M | Backlog | Index library titles in Spotlight and expose Shortcuts actions (`Open Current Book`, `Pick Random Unread`, `Log Reading Goal`). |
| REC-24 | **Local OPDS catalog browser** | Ingestion | P3 | M | Backlog | Connect to a user's self-hosted **Calibre / Kavita / Komga** server over LAN to pull EPUB/CBZ directly — zero Recto accounts, keeps power users thrilled. |
| REC-25 | **Text-to-Speech / Listen mode** | EPUB Reader | P3 | M | Backlog | `AVSpeechSynthesizer` chapter playback with background audio, speed control, and sentence highlighting for EPUBs. |
| REC-26 | **Metadata editor polish & batch series tagging** | Library | P3 | S | Backlog | Assign/auto-number a series across multiple selected CBZ/EPUB volumes directly from Library Index bulk actions. |
| REC-27 | **Optional folder-based sync (no accounts)** | Portability | P3 | L | Backlog | Evaluate conflict-safe backup sync via a user-chosen Files / iCloud Drive folder using existing merge semantics (must not compromise zero-account privacy or FlareStore signing). |
| REC-28 | **Automated UI regression & screenshot harness** | Quality | P3 | M | Backlog | Only viable once a macOS simulator/runner is available. Add snapshot checks across all 4 app themes + E-Ink grayscale + Dynamic Type sizes. |

---

## 4. Icebox / Parked

Evaluated deliberately and parked so we don't re-litigate them without a triggering change.

| ID | Item | Reason Parked | Revisit Trigger |
| --- | --- | --- | --- |
| REC-90 | **NitroUI (`margelo/nitro-ui`) port** | Requires Apple Silicon Mac + Xcode 27 + Bun; incompatible with Linux `xtool` IPA pipeline. Full feature parity would be a ground-up rewrite of 55+ Swift files + native Readium/GRDB/CBZ modules. | Access to an Apple Silicon Mac with Xcode 27 and a decision to target Android. |
| REC-91 | **Rewrite `RectoCore` production logic in Blood** | Blood is early pre-alpha with no demonstrated iOS/Swift bridge or audited TLS. Best kept strictly as an external verifier/CLI (`Blood/CbzShrink`). | Blood matures with stable iOS static-lib tooling and clear benchmarks beating Swift. |
| REC-92 | **Android native port** | Single maintainer + FlareStore iOS focus; native SwiftUI/UIKit gives best iOS experience today. | Decision to build a separate cross-platform/Android track. |

---

## 5. Won't Do (Product Guardrails)

- User accounts, cloud logins, or proprietary sync servers
- In-app storefront, book recommendations feed, or social profiles
- Ads, analytics, crash-reporting SDKs, or telemetry
- DRM removal or Kindle `.azw` / `.kfx` decryption

---

## 6. Recent Shipped Milestones (Reference)

- **v1.0.62 (63)** — **Reel Highlighter Crash Fix**: tapping the Reel pen no longer crashes; selection preview tint and inline highlight toolbar from 1.0.61 preserved.
- **v1.0.61 (62)** — **Reel Selection Preview & Quick Contents**: visible highlight-color preview when Reel pen opens whole-page selection; tap chapter title in EPUB footer or HUD for Contents & Annotations; Reel top-bar Contents button.
- **v1.0.60 (61)** — **Reel Reliability & Highlight Fix**: waits for saved progress before Reel bootstrap; ignores hidden Readium navigator overwrites while Reel is active; restores exact cards via locator `position`; denser viewport pagination matching normal reader; haptics only on chapter-boundary transitions; fixes highlighter pen collapsing the page (UITextView scroll-to-visible jump).
- **v1.0.59 (60)** — **Reel Position Persistence & Theme Picker**: saves and restores exact Reel chapter/page across closes/reopens (fixing stale hidden-navigator overwrites) and syncs back to normal page view; lets `Match App Theme` follow iOS System Light/Dark mode live; adds compact Reel top-bar theme picker with `Match App Theme` plus `Paper`, `Sepia`, `Slate`, `OLED`, and `E-Ink` swatches.
- **v1.0.58 (59)** — **Reel Theme, Inline Highlight Bar & Chapter Swipe**: matches Reel backgrounds/ink tokens to the selected app theme (same as Notes cards) with frosted stats pill; replaces the highlight bottom sheet with in-place selectable text + normal-mode floating pill; removes redundant top eyebrow callouts; adds continuous vertical overscroll navigation across chapter boundaries (pull up → next chapter start, pull down → previous chapter end).
- **v1.0.57 (58)** — **Reel Pagination & Metadata Fix**: strips HTML `<head>/<title>` (preserving SVG titles), fixes double-counted paragraph breaks to match normal reader page density (`16.5 pt` Literata, single `\n`, `9 pt` gap), embeds wide chapter banners above opening prose, hugs standalone illustrations tightly to aspect ratio, and filters noisy publisher `alt` captions.
- **v1.0.56 (57)** — **Reel Reader Polish**: progressive blur behind top/bottom chrome, removed beat counts, CoreText/UIKit viewport-accurate one-page-per-card pagination, EPUB images/SVG-wrapped diagrams/inline SVGs with tap-to-zoom lightbox, and normal-mode highlight selector sheet with pre-selected native `UITextView` for precise line highlights and inline colored rendering.
- **v1.0.55 (56)** — **Reel Beat Packing & Accurate Chapter ETA**: packs consecutive short dialogue/paragraphs into balanced Editorial Wash cards (~620 chars with `\n\n` and scene-break preservation), hides decorative opening quotes on multi-paragraph/already-quoted beats, and computes classic EPUB chapter ETA from cached XHTML word counts to match Reel mode.
- **v1.0.54 (55)** — Experimental **Editorial Wash Reel Reading Mode** behind opt-in **Settings → Reading → Reel Reading Mode** toggle (vertical snapping EPUB cards, double-tap highlight, Card Snap stats/rail, Highlight/Bookmark/Share stack, one-tap switch back to Page View).
- **v1.0.53 (54)** — Saved Smart Shelves inside Library Filter menu; EPUB measured reading-pace chapter & book ETA in footer; Notes header icons fixed (`checklist`/`checkmark` and `rectangle.stack`).
- **v1.0.52 (53)** — Comic spread offset toggle + `"Go to Page"` jump; Backup Restore dry-run preview sheet; Stats inline Daily Goal menu + tappable `By Year` rows; Notes List multi-select (`All/None`, `Copy`, `Delete`) + Share Card `"Show note"` toggle; clearer CBR/CB7 copy; `ReadwiseExporter.csv` in `RectoCore`.
- **v1.0.51 (52)** — Slowed **Die Drives Reel** pacing to `1.75 s` (`260 ms` settle); kept **Throw & Reveal** & **Reel Spin**.
- **v1.0.50 (51)** — Added **Settings → Reading → Dice Roll Animation** flag with 3 single-clock styles and suppressed competing `ScrubPreviewCard`.
- **v1.0.49 (50)** — Comic white-margin trim + RTL thumbnail strip; Reading Stats year switcher, daily-goal hairline, tappable monthly readouts; Notes **Daily** quote mode; Index row context menu; shared cover thumbnail & dice cleanup.
- **v1.0.48 (49)** — 3D dice toss motion polish (watertight bevels, radial shadow, synchronized roll duration, `ScrubPreviewCard` crispness, result sheet stagger).
- **v1.0.47 (48)** — Literal 3D tumbling die toss; Year in Review comma fix & contrast polish; Backup Health dot alignment.

---

## Backlog Maintenance Cadence

1. **After each FlareStore install:** update `Device Test` items (`REC-01`–`REC-06`) to `Shipped` or spawn follow-up `P0`/`P1` bugs.
2. **Before starting a sprint:** promote 2–4 items to `Ready` with clear acceptance criteria and keep `In Progress` small.
3. **After each release:** move shipped items to `Recent Shipped Milestones`, record technical details in `IMPLEMENTATION_STATUS.md`, and re-rank `Next`.
