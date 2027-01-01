# Recto implementation status

Verified on 2026-12-27 on the Linux build host with Swift 6.4.4, xtool, and the
Darwin iPhoneOS 27.1 SDK.

| PRD slice | Scope | Status | Verification |
| --- | --- | --- | --- |
| 1. Foundation & storage | SwiftPM app + `RectoCore` + `RectoData`, theme tokens, migrations, SHA-256 / partial-MD5, durable file store | Implemented | `swift test --package-path Packages/RectoCore` (126 tests), `swift test --package-path Packages/RectoData` (11 tests) |
| 2. Ingestion & library UI | Copy-mode multi-file document picker via UIKit, coordinated staging, Open In, metadata/cover extraction, fallback covers, status tabs + cover Reel + cardless Folio panel, bottom scrubber with preview and haptics, grouped Index sheet, search sheet, collections/tags, sort, FTS5 search, inline editor | Implemented | Core/Data tests for hashing, duplicate identity, filters, sort, FTS5, collections/tags; app compiles arm64 iOS 17+ with zero warnings |
| 3. Core EPUB reader | Readium navigator wrapper, auto-hiding HUD, dual footer, chapter scrubber, jump stack / Back Pill, tap zones, brightness edge, TOC, in-book search | Implemented | App compiles arm64 iOS 17+ (debug + release) with zero warnings; gesture and WebKit behavior requires on-device check |
| 4. Typography & CSS engine | Global/per-book overrides, 4 themes, fonts, size/leading/margins/alignment/flow, 3 CSS tiers, table CSS, image lightbox, footnote sheet | Implemented | Core tests cover inheritance, clamping, theme/ink tokens, strict CSS generation; first-paint CSS injection via `TransformingContainer`; on-device rendering requires check |
| 5. Annotations & export | Selection menu, 4 inks + underline + notes, Decoration API, in-book/global notes, FTS5, Markdown/JSON/CSV, `recto://` router, Kindle Notebook HTML import | Implemented | Core tests cover Markdown/JSON/CSV no-truncation, deep links, Kindle parser/matcher; Data tests cover annotation CRUD, FTS reindex, global filters; app compiles |
| 6. Portability & polish | `.recto-backup.zip`, smart launch, Settings, DRM/corrupt states, Dynamic Type/VoiceOver labels, haptics | Implemented | Backup merge semantics covered by Data tests (empty restore + non-destructive merge); app compiles; physical-device install/run not executed because no device is attached |

## Environment note

The physical iPhone 14 is connected and paired over USB. Direct `xtool` USB
signing is currently blocked by an expired Apple Developer session, so Recto
uses the FlareStore/AltStore route instead:

- Toolchain upgraded to xtool 1.26.0 with slim SDK `epoch=4,darwinTools=1.1.0,oam=1.4.1`.
- `xtool dev build -c release --ipa` passed with zero warnings and produced a
  43.10 MB unsigned `Recto.ipa` (version 1.0.62, build 63).
- Published **v1.0.62 (63)** to `Prathamesh913/Recto` — **Reel Highlighter Crash
  Fix**:
  - **Pen/highlighter stability** (`ReelReaderView.swift`): breaks
    `UITextViewDelegate` recursion when applying preview tint, defers keyboard
    focus until the selectable text view is in a window, and schedules
    `onSelectionChange` off the `UIViewRepresentable` update path.
  - Release SHA-256: `3655b1c5b9f9bc6970422bf9b5ef1e7e349da2e514cd8dace2717ef069b79cc0`;
    FlareStore feed size (`45,195,743` bytes) and digest verified against the
    release asset.
- Previous release: **v1.0.61 (62)** to `Prathamesh913/Recto` — **Reel Selection Preview
  & Quick Contents**:
  - **Selection preview tint** (`ReelReaderView.swift`): paints the selected
    passage with the active highlight ink while the Reel pen toolbar is open;
    restores text-view focus without scrolling the paged card.
  - **Quick Contents** (`ReaderView.swift`, `ReelReaderView.swift`): tap the
    chapter title in the EPUB footer or HUD bottom bar, or the list button in the
    Reel top bar, to open **Contents & Annotations** on the chapter list.
  - Release SHA-256: `61166257e92862baaf4b462f4e8f15653b12d076004a0106dcd0163c48ae2c87`;
    FlareStore feed size (`45,195,847` bytes) and digest verified against the
    release asset.
- Previous release: **v1.0.60 (61)** to `Prathamesh913/Recto` — **Reel Reliability &
  Highlight Fix**:
  - **Position restore race & navigator clobber** (`ReaderView.swift`,
    `ReaderViewModel.swift`, `ReelReaderView.swift`): Reel waits until
    `!isLoading` before bootstrap; `locationDidChange` is ignored while
    `isReelModeActive`; saved locators store Reel card index in
    `locations.position` for exact page restore (progression fallback for older
    saves).
  - **Denser paging & haptics** (`ReelReaderView.swift`): tightens chrome
    insets and uses full measured text height per card; removes per-page swipe
    haptics (chapter-boundary overscroll only).
  - **Inline highlighter layout** (`ReelReaderView.swift`): blocks
    `scrollRectToVisible`, drops auto–first responder on mount, and sizes the
    selectable `UITextView` with `GeometryReader` + `sizeThatFits` so the pen
    button no longer collapses the card to a blank white slab.
  - Release SHA-256: `924d4c28b7d5adea91200e770749b01a39fe86d8fc47e06417189527668f46f2`;
    FlareStore feed size (`45,132,975` bytes) and digest verified against the
    release asset.
- Previous release: **v1.0.59 (60)** to `Prathamesh913/Recto` — **Reel Position
  Persistence & Theme Picker**:
  - **Reel position persistence & restore** (`ReaderViewModel.swift`,
    `ReaderView.swift`, `ReelReaderView.swift`): added `isReelModeActive` and
    `updateReelPosition(...)`; `saveCurrentProgress()` prefers
    `currentLocation` over the stale hidden `navigator` while Reel is active;
    reopening restores both chapter and exact page via `ScrollViewReader`, and
    exiting back to normal page view syncs the navigator to the Reel location.
  - **Dark Mode & Reel theme picker** (`ReaderView.swift`,
    `ReelReaderView.swift`): `ReaderView.preferredScheme` returns `nil` when
    Reel uses `Match App Theme` so iOS Light/Dark mode switches Notes-matched
    gradients live; added a compact `circle.lefthalf.filled` top-bar picker
    with **Match App Theme** plus **Paper**, **Sepia**, **Slate**, **OLED**,
    and **E-Ink** swatches persisted via `@AppStorage("recto.reelBackground.v1")`.
  - Release SHA-256: `b59216abda4abc9843bccfa5a2aabb5854b10baca9237e59d39401cb6c303dd9`;
    FlareStore feed size (`45,113,751` bytes) and digest verified against the
    release asset.
- Previous release: **v1.0.58 (59)** to `Prathamesh913/Recto` — **Reel Theme, Inline
  Highlight Bar & Chapter Swipe**:
  - **Theme-matched backgrounds** (`ReelReaderView.swift`): reuses
    `NotesBleedPalette.cardTokens(theme: appModel.defaults.appTheme, isDark:
    isDark, grayscale: isGrayscale)` so Reel matches Notes quote cards across
    all 4 themes in Light/Dark/E-Ink modes, binds progressive blur edge tints
    to gradient stops, and wraps `bottomStats` in a subtle frosted `tagBg`
    capsule for legibility.
  - **Inline floating highlight bar** (`ReelReaderView.swift`): removed
    `ReelHighlightSheet` bottom sheet; tapping the pen button makes the card's
    own text selectable in place (locking paging scroll and suppressing Apple's
    duplicate Edit Menu) with the normal-mode floating pill (`Ochre`, `Sage`,
    `Cobalt`, `Terracotta`, underline toggle, add/edit note, copy, delete,
    cancel) and `"Whole page selected"` / `"Select whole page"` chip.
  - **Removed redundant eyebrows** (`ReelReaderView.swift`): deleted uppercase
    `"COVER"` / `"CHAPTER COMPLETE"` callouts on text and media cards,
    reclaiming vertical space on page 1.
  - **Continuous vertical chapter navigation** (`ReelReaderView.swift`):
    overscrolling `72 pt` past the last page pulls into the start of the next
    chapter, and overscrolling `72 pt` past the first page pulls into the end
    of the previous chapter (skipping empty chapters backward, snapping via
    `ScrollViewReader`, `.scrollBounceBehavior(.always)` for 1-page chapters,
    light haptic, and `0.65 s` cooldown).
  - Release SHA-256: `e89172488c06c4c9d00e233e1b4855c67ec29f37ec220eeb3a9551d9f69444d6`;
    FlareStore feed size (`44,922,415` bytes) and digest verified against the
    release asset.
- Previous release: **v1.0.57 (58)** to `Prathamesh913/Recto` — **Reel Pagination &
  Metadata Fix**:
  - **Strip HTML `<head>/<title>`** (`ReelBeats.swift`, `ReelBeatsTests.swift`):
    strips `<head>...</head>` before extraction so phantom title cards (e.g.,
    `"Cover"`, `"Title Page, Project Hail Mary"`, `"Chapter 1, Project Hail
    Mary"`) no longer appear while `<svg><title>` stays preserved.
  - **Match normal reader pagination density** (`ReelReaderView.swift`): joins
    paragraphs with single `"\n"`, renders via a `VStack` with `9 pt` spacing
    and `3.5 pt` line spacing, measures each paragraph individually in
    `ReelViewportPaginator`, uses `16.5 pt` base `Literata`, and sets
    `trailing: 64` so cards hold a full page of prose.
  - **Inline wide chapter banners & tight media frames**
    (`ReelReaderView.swift`): pre-inspects chapter image aspect ratios so wide
    banners (`>= 2.4`) embed right above opening prose (`leadingBannerSrc`);
    standalone illustrations hug their natural aspect ratio instead of
    stretching a blank card slab; filters noisy publisher cataloging `alt`
    captions.
  - Release SHA-256: `92950eb4b50c990eff501d4646eec0d80d202038f66745e8ca73caabbc6fc379`;
    FlareStore feed size (`44,791,095` bytes) and digest verified against the
    release asset.
- Previous release: **v1.0.56 (57)** to `Prathamesh913/Recto` — **Reel Reader Polish**:
  - **Progressive blur & safe margins** (`ReelReaderView.swift`): added
    `ProgressiveBlurEdge` (masked `.ultraThinMaterial` + wash-color veil) behind
    top and bottom floating chrome, with measured safe-area padding and
    `trailing: 72` so pages sit cleanly at rest and glide beneath the blur
    when swiping.
  - **Normal-mode highlight selector & precise line selection**
    (`ReelReaderView.swift`): highlighter button opens `ReelHighlightSheet`
    with normal-mode color swatches, underline toggle, Add/Edit Note, Copy,
    Delete, and a pre-selected native `UITextView` for narrowing to exact lines.
    Saved highlights render inline in their actual color or underline style via
    `AttributedString`.
  - **Removed beat counts** (`ReelReaderView.swift`): removed `"Beat N"`
    eyebrows and `"1 / 56 ·"` readouts, showing clean percentage, ETA, and WPM.
  - **Viewport-accurate pagination** (`ReelReaderView.swift`): added
    `ReelViewportPaginator` measuring `Literata` font metrics via
    `NSAttributedString.boundingRect` against the real card viewport so each
    card matches normal reader page density without clipping.
  - **Inline EPUB images & diagrams** (`ReelBeats.swift`, `ReelBeatsTests.swift`,
    `ReelReaderView.swift`): added `ReelContentBlock` (`.text`, `.sceneBreak`,
    `.image`, `.svg`) and `extractBlocks(fromHTML:)`, capturing `<img>`,
    `<svg><image xlink:href="..."/></svg>` wrappers, and substantial inline
    SVGs on dedicated Editorial Wash cards via `ReelImageLoader` (Readium
    `RelativeURL.resolve`), warm Dark-mode paper backing, and tap-to-open
    `ImageLightboxView`.
  - Release SHA-256: `69dee4300bb03a883a14c35eb59d2921bcad6e8fa5f96a4d6e8aed606bd940c1`;
    FlareStore feed size (`44,700,223` bytes) and digest verified against the
    release asset.
- Previous release: **v1.0.55 (56)** to `Prathamesh913/Recto` — **Reel Beat Packing &
  Accurate Chapter ETA**:
  - **Logical Reel beat packing** (`ReelBeats.swift`, `ReelBeatsTests.swift`,
    `ReelReaderView.swift`): added `packParagraphs: Bool = true` and raised
    default `maxBeatCharacters` from `360` to `620`; packs consecutive short
    dialogue and paragraphs with `"\n\n"` breaks while respecting `<hr/>` and
    visual scene breaks (`* * *`, `***`, `---`, `• • •`). Hides decorative
    oversized `“` on multi-paragraph or already-quoted beats, tunes typography
    (`24 pt` short / `19 pt` packed), and splits paragraphs into a spaced
    vertical stack.
  - **Accurate EPUB chapter ETA** (`ReelBeats.swift`, `ReaderViewModel.swift`):
    added `ReelBeatExtractor.wordCount(inHTML:)` and cached per-chapter XHTML
    word counts (keyed by base href, cancelled in `close()`), replacing the
    zip-size-inflated estimate in `estimatedChapterTimeRemaining` so classic
    EPUB mode matches Reel mode.
  - Release SHA-256: `10d5420e1e894eaa2aca548c6b424999be6e7ce4e8132bd3d4309a589581b193`;
    FlareStore feed size (`44,062,503` bytes) and digest verified against the
    release asset.
- Previous release: **v1.0.54 (55)** to `Prathamesh913/Recto` — **Editorial Wash Reel
  Reading Mode**:
  - **Opt-in feature flag** (`Typography.swift`, `TypographyTests.swift`,
    `SettingsView.swift`, implemented with DeepSeek V4.1 Flash 1214): added
    `reelReadingEnabled: Bool = false` (`reel_reading_enabled`) on
    `ReadingDefaults` and **Settings → Reading → Reel Reading Mode** toggle.
  - **Pure EPUB beat extractor** (`ReelBeats.swift`, `ReelBeatsTests.swift`):
    strips scripts/styles/svg/comments/tags, decodes named & numeric entities,
    splits long paragraphs at sentence boundaries, and outputs deterministic
    beats (`isShort`, `washVariant`, `chapterProgression`).
  - **Native Editorial Wash vertical reader** (`ReelReaderView.swift`,
    `ReaderView.swift`, implemented with DeepSeek V4.1 Flash 1214 and
    reviewed): SwiftUI paging `ScrollView` with 3 archival gradients (Light /
    Dark + E-Ink grayscale fallback), oversized `“` + reading serif, double-tap
    highlight flash saving real GRDB annotations, Card Snap progress rail &
    pacing stats, Highlight / Bookmark / Share (`NotesQuoteShareSheet`) thumb
    stack, `"Next Chapter →"` CTA, empty-chapter fallback, and one-tap switch
    between Reel and classic page view. Promoted from `prototypes/reel-reader/`
    (deleted after review); fixed `readAsString()` deprecation to
    `read().asString()`.
  - Release SHA-256: `29dc8801ac36c1a93c6f50a199211a00300f5a2ec07720668c2c91e59c1071c7`;
    FlareStore feed size (`44,028,655` bytes) and digest verified against the
    release asset.
- Previous release: **v1.0.53 (54)** to `Prathamesh913/Recto` — **Smart Shelves,
  EPUB Reading-Pace ETA & Notes Icons**:
  - **Saved smart shelves (`REC-14`)** (`SmartShelf.swift`,
    `SmartShelfTests.swift`, `LibraryViewModel.swift`, `LibraryView.swift`,
    implemented with DeepSeek V4.1 Flash 1214): `UserDefaults`-backed
    `SmartShelfPreset` / `SmartShelfStore` integrated inside the Library Filter
    menu (`Save Current View…`, apply, checkmark, delete).
  - **EPUB reading-pace ETA (`REC-18`)** (`ReadingPace.swift`,
    `ReadingPaceTests.swift`, `ReaderViewModel.swift`, implemented with
    DeepSeek V4.1 Flash 1214): `ReadingPaceCalculator` measures local reading
    speed (`230 WPM` default, clamped `100...650 WPM` after ≥ 5 min history)
    once per EPUB load (comics untouched) and appends chapter/book ETA to
    `footerRightText`.
  - **Notes header icon fixes (`REC-17`)** (`GlobalNotesView.swift`): replaced
    wrapped `"Select"` / `"Done"` text with `checklist` / accent `checkmark`
    inside the `44×44` capsule, and replaced the copy-like card-feed icon with
    `rectangle.stack`.
  - Release SHA-256: `943410a27bc5b10083fd9569137d2f90916b330cb3769f831fb80ee00924fa7d`;
    FlareStore feed size (`43,539,823` bytes) and digest verified against the
    release asset.
- Previous release: **v1.0.52 (53)** to `Prathamesh913/Recto` — **Comic Spread
  Offset, Backup Preview, Stats & Notes Polish**:
  - **Comic reader (`REC-10`, `REC-11`)** (`ReaderModels.swift`,
    `ComicReaderView.swift`, `ReaderView.swift`, implemented with DeepSeek
    V4.1 Flash 1214): added per-book `offsetSpreadsByOne` toggle for
    landscape double-page spreads and direct `"Go to Page"` jump alert from
    the comic `bottomBar` readout.
  - **Backup restore dry-run preview (`REC-15`)** (`BackupArchiveService.swift`,
    `AppModel.swift`, `SettingsView.swift`, implemented with DeepSeek V4.1
    Flash 1214 and reviewed): read-only `previewRestore(from:)` filtering
    `isStandardBookFile(_:)` plus `BackupRestorePreviewSheet` before merging
    `.recto-backup.zip`.
  - **Stats & Notes polish (`REC-16`, `REC-17`)** (`ReadingStatsSheet.swift`,
    `GlobalNotesView.swift`, `NotesFolioBleedComponents.swift`): inline Daily
    Goal menu + tappable `By Year` rows in Stats, List-mode multi-select
    (`All/None`, `Copy`, confirmed `Delete`) in Notes, and `"Show note"`
    toggle on `NotesQuoteShareSheet`.
  - **Export & format guidance (`REC-19`, `REC-13`)** (`Export.swift`,
    `ExportTests.swift`, `ImportService.swift`): added `ReadwiseExporter.csv`
    (RFC 4180, exact Readwise columns, no truncation) and clearer CBR/CB7
    conversion guidance.
  - Release SHA-256: `ad22ea160a11fadac62c7f69848327335eeee49a75ee6ef41c0aafb1eaf99e8c`;
    FlareStore feed size (`43,429,511` bytes) and digest verified against the
    release asset.
- Previous release: **v1.0.51 (52)** to `Prathamesh913/Recto` — **Die Drives
  Reel Pacing**:
  - Slowed the default **Die Drives Reel** animation (`LibraryView.swift`) from
    `1.15 s` to `1.75 s` with a `260 ms` post-exit settle pause before **Your
    Next Read** so every bounce and `0.20 s` Reel glide completes cleanly.
  - **Throw & Reveal**, **Reel Spin**, and the Settings picker remain
    unchanged.
  - Release SHA-256: `7e4bd4c96b59011769bb88337c8b927ccd44562f4876a03c22ddc1e913dc8a28`;
    FlareStore feed size (`42,725,111` bytes) and digest verified against the
    release asset.
- Previous release: **v1.0.50 (51)** to `Prathamesh913/Recto` — **Coherent
  Dice Roll Animation Styles**:
  - **Dice Roll Animation setting** (`Typography.swift`, `TypographyTests.swift`,
    `SettingsView.swift`, implemented with DeepSeek V4.1 Flash 1214 and
    reviewed prior to release): added `DiceRollAnimationStyle`
    (`.dieDrivesReel`, `.throwAndReveal`, `.reelSpin`, default
    `.dieDrivesReel`) on `ReadingDefaults` with backward-compatible Codable
    decoding and a **Dice Roll Animation** picker under Settings → Reading.
  - **Single-clock dice choreography** (`LibraryDiceRollOverlay.swift`,
    `LibraryReelComponents.swift`, `LibraryView.swift`): added style-specific
    `DicePhysics.impactFractions(for:)` and `pose(at:landedFace:style:)`,
    lighter backdrop dimmers, brisk `0.15 s` exit (`scale 0.90`), suppressed
    the competing floating `ScrubPreviewCard` during rolls while keeping the
    scrubber accent tick, eliminated stacked final bounce/landing haptics, and
    synced `topBarDiceFace` cleanly across all three styles.
  - Release SHA-256: `2a0113acc30c49ab3e1a9a9d0e67f33ef25400547dbd60ca817ab9680e5992aa`;
    FlareStore feed size (`42,725,111` bytes) and digest verified against the
    release asset.
- Previous release: **v1.0.49 (50)** to `Prathamesh913/Recto` — **Comic
  Reader, Stats Year Switcher & Daily Quote**:
  - **Comic/manga reader polish** (`ReaderModels.swift`, `ComicReaderView.swift`,
    `ReaderView.swift`, implemented with DeepSeek V4.1 Flash 1214 and reviewed
    prior to release): added `trimMargins` (`ComicReaderSettings` +
    `"Trim white margins"` toggle, cached trimmed images across Page, landscape
    spread, and Webtoon modes with safe `≤ 18%` per-edge cap and blank-page
    guard), plus `ComicThumbnailLoader` (80-item cache lifted to
    `ReaderContentView` across HUD toggles) and RTL-aware `ComicThumbnailStrip`
    docked above `ScrubberView` with `Text(verbatim:)` page labels.
  - **Reading Stats year switcher & monthly readout** (`ReadingStats.swift`,
    `ReadingStatsTests.swift`, `ReadingStatsSheet.swift`, implemented with
    DeepSeek V4.1 Flash 1214): added `selectedYear`, `availableYears`, and
    `targetYear` while keeping today/30-day/streak metrics anchored to `now`,
    in-memory year switching, `2 pt` daily-goal hairline progress bar,
    past-year-aware summary card details, and tappable monthly bars with
    reserved-height `monospacedDigit()` readouts.
  - **Notes Daily Quote & Index row menu** (`GlobalNotesView.swift`,
    `LibraryReelSheets.swift`, implemented with DeepSeek V4.1 Flash 1214):
    added deterministic FNV-1a calendar-day **Daily** quote mode inside the
    `Newest / Shuffle / Daily` order menu and a non-selecting row context menu
    (`Open`, `Select`, and `Mark ...`) in Library Index.
  - **Code hygiene** (`NotesFolioBleedComponents.swift`,
    `ReadingStatsSheet.swift`, `LibraryDiceRollOverlay.swift`): shared
    `NotesBleedCoverThumbnail` instead of duplicating
    `YearInReviewCoverThumbnail`, and removed dead `shadowRect`.
  - Release SHA-256: `1b28bc8cb8c5a1806d182a17293a682fb63662ecf6e081b02489bca6b88b01cb`;
    FlareStore feed size (`42,685,519` bytes) and digest verified against the
    release asset.
- Previous release: **v1.0.48 (49)** to `Prathamesh913/Recto` — **3D Dice Toss
  Motion & Preview Card Polish**:
  - **Scrub preview crispness** (`LibraryReelComponents.swift`): disabled
    implicit crossfade transactions inside `ScrubPreviewCard` to eliminate
    double-exposure text/cover ghosting during rapid steps.
  - **Watertight 3D die & rendering efficiency** (`LibraryDiceRollOverlay.swift`):
    added Pass 1 watertight un-inset bevel quads behind the six rounded faces
    (fixing hollow corners and red-pip slivers), precomputed static face and
    circle geometry, replaced the offscreen blurred shadow with a soft radial
    gradient ellipse, softened spin deceleration (`1 - pow(1 - spinT, 2.2)`),
    and added a `180 ms` scale/fade exit transition (`0.92`, ease-out).
  - **Synchronized roll pacing & launch cue** (`LibraryView.swift`): capped
    rolls to `10–16` steps, derived `rollDuration` directly from the sum of
    scrubber step delays so the die stays active until landing, removed
    crossfade animation on `rollingBookID` swaps, added a `-3 pt` top-bar dice
    launch nudge with `RectoTactileButtonStyle`, and synced die exit with the
    reel focus transition.
  - **Your Next Read entrance stagger** (`LibraryDiceResultSheet.swift`): added
    non-blocking `40 ms` / `80 ms` staggered entrance (cover scale `0.96 → 1`,
    details/synopsis lift `6 pt → 0` + opacity; Reduce Motion keeps `180 ms`
    opacity-only).
  - Release SHA-256: `c04bfbf9b466fb452c6149dff4105f58a2ce92f7d7d5dc90f6b2899cf8174a3e`;
    FlareStore feed size (`42,307,711` bytes) and digest verified against the
    release asset.
- Previous release: **v1.0.47 (48)** to `Prathamesh913/Recto` — **3D Dice Toss
  & Year in Review Polish**:
  - **Literal 3D tumbling die toss** (`LibraryDiceRollOverlay.swift`,
    `LibraryView.swift`): pure SwiftUI `Canvas` perspective-projected 3D cube
    with rounded matte ivory (Light) / obsidian (Dark) faces, directional
    shading, recessed accent `1`-pip face, back-face culling + depth sorting,
    parabolic throw from the top-right dice button with 3 decaying bounces,
    dynamic blurred contact shadow, bounce-synced `heavy → medium → light`
    haptics, and animated top-bar `die.face.1...6.fill` icon transitions.
  - **Year in Review & Backup Health polish** (`ReadingStatsSheet.swift`,
    `SettingsView.swift`): removed the `2,026` thousands-separator comma using
    `String(year)` / `Text(verbatim:)`, softened the active monthly bar and
    lifted bottom footer/month contrast over the Theme wash, and optically
    centered the green dot beside single-line Backup Health text.
  - Release SHA-256: `0b9537d01c20e854e4136be3f5e2112a4f87d0fc0521379afc9a728f63d7a2a0`;
    FlareStore feed size (`42,231,167` bytes) and digest verified against the
    release asset.
- Previous release: **v1.0.46 (47)** to `Prathamesh913/Recto` — **Year in
  Review Share Card, Series Grouping & Backup Health**:
  - **2026 Year in Review share card** (`ReadingStatsSheet.swift`, implemented
    with DeepSeek V4.1 Flash 1214 and reviewed prior to release): added
    `"Share 2026 Review"` capsule CTA and `YearInReviewShareSheet` (4:5 poster
    via `ImageRenderer` at `3×`, `Theme` / `Dark` / `Paper` finishes, hero
    stat with time-read fallback, 3-column metrics strip, up to 4 covers,
    12-month bar chart, and `ShareLink`).
  - **Series grouping & "Next in Series"** (`LibraryReelSheets.swift`,
    implemented with DeepSeek V4.1 Flash 1214): added `Shelves` / `Series`
    segmented picker (shown when books have `seriesName`, persisted with
    `@AppStorage`), collapsible series headers with `"X of Y finished"` count
    and `2 pt` progress bar, `"Next: #N"` quick-jump accent pill, and a
    `"Standalone"` section below.
  - **Backup health status & gentle nudge** (`AppModel.swift`,
    `SettingsView.swift`, implemented with DeepSeek V4.1 Flash 1214): tracks
    `recto.backup.lastExportedAtMs.v1` on successful `createBackup` and shows a
    calm status row above `"Include book files"` (`Not backed up yet`,
    `Last backed up today`, `X days ago`, or `≥ 14 days` nudge).
  - Release SHA-256: `065a6dc510a280988a0cd6eec957cca0151dccc0b7599ab192f13d7685f444b5`;
    FlareStore feed size (`42,109,007` bytes) and digest verified against the
    release asset.
- Previous release: **v1.0.45 (46)** to `Prathamesh913/Recto` — **Comic
  Landscape Spread & Footer Fix**:
  - **Flush spine-joined landscape spreads** (`ComicReaderView.swift`): fixed
    `ComicSpreadView.layoutSubviews()` so both pages compute their actual
    aspect-fitted size and join flush at the horizontal center (`0 pt` gap,
    centered as one open spread in both LTR and RTL, scaling proportionally on
    ultra-wide pairs), calling `setNeedsLayout()` as async images arrive.
  - **Cleaner comic footer** (`ReaderViewModel.swift`): displays percent (e.g.
    `11%`) or `4 / 28 · 11%` on tap instead of `Ch. p. 4 / 28 · 11%` alongside
    `Page 4 of 28`; EPUB footers untouched.
  - Release SHA-256: `797d98e6472a7d2da4aadaef02ba0cf25a8b93a43289924eae4f1a862d330f40`;
    FlareStore feed size (`41,408,071` bytes) and digest verified against the
    release asset.
- Previous release: **v1.0.44 (45)** to `Prathamesh913/Recto` — **Notes
  Consistency & Native Comic/Webtoon Reader**:
  - **Notes share card & bleed filter menu** (`NotesFolioBleedComponents.swift`,
    `GlobalNotesView.swift`, implemented with DeepSeek V4.1 Flash 1214 and
    reviewed prior to release): upgraded `NotesQuoteShareSheet` to match the
    **Large Open Archival Wash** card with a new default **Theme** finish
    (alongside `Cover`, `Dark`, and `Paper`), shared `NotesBleedCoverThumbnail`
    (`52×78 pt` feed / `44×66 pt` share), `ImageRenderer` `colorScheme` fix,
    and a compact `Filter` menu (Book, Color, Date, Clear) with an active dot
    inside the top-right glass capsule in `.bleed` mode while leaving the space
    above the cards spotless.
  - **Native CBZ comic, manga & manhwa reader** (`ComicReaderView.swift`,
    `ReaderModels.swift`, `ReaderViewModel.swift`, `ReaderView.swift`,
    implemented with DeepSeek V4.1 Flash 1214 and reviewed/compiled prior to
    release): dedicated UIKit/SwiftUI CBZ reader (zero WebKit overhead) with
    **Page** (horizontal paging, LTR/RTL from `ComicInfo.xml` or override,
    landscape double-page spreads) and **Webtoon** (zero-gap vertical
    continuous scroll) modes, native pinch (`1×–4×` / `1×–3.5×`) and double-tap
    (`1× ↔ 2.2×`) zoom, memory-safe `ImageIO` thumbnail decoding with bounded
    `NSCache` and `±2` prefetch, per-book `ComicReaderSettings` in
    `UserDefaults`, `ComicSettingsSheet`, and full progress/bookmark/volume-
    button/brightness-edge compatibility. EPUB reading path left untouched.
  - Release SHA-256: `86b94a35d12bd26f87d5f0535ef1961860634d77c446562edd80325557f21883`;
    FlareStore feed size (`41,407,863` bytes) and digest verified against the
    release asset.
- Previous release: **v1.0.43 (44)** to `Prathamesh913/Recto` — **Notes Large
  Open Header & Top Gap**:
  - **Borderless Large Open book header** (`NotesFolioBleedComponents.swift`,
    implemented with DeepSeek V4.1 Flash 1214 and reviewed prior to release):
    replaced the boxed `bookBadge` and trailing `4 / 53` counter with a
    flush-left `HStack(alignment: .center, spacing: 16)` featuring a
    `52×78 pt` (`2:3`) `CoverView` thumbnail (with scaled serif monogram
    fallback jacket), `19 pt` semibold title (`lineLimit(2)`), and
    `"Quote X of Y"` monospaced subtitle directly on the theme gradient.
  - **Library-matched top gap:** raised the card wrapper's top padding in
    `NotesFolioBleedFeed` from `2 pt` to `16 pt` (`18 pt` total below the
    top-right glass capsule, matching the Library cover spacing) and trimmed
    inner card top padding to `22 pt`.
  - Removed the exploration prototype folder `prototypes/notes-badge/`.
  - Release SHA-256: `5a9efba93703a1840199bc283583c7b9964130acc624d472753491749244876e`;
    FlareStore feed size (`40,851,383` bytes) and digest verified against the
    release asset.
- Previous release: **v1.0.42 (43)** to `Prathamesh913/Recto` — **Notes
  Archival Wash Redesign**:
  - **Archival Wash theme-gradient quote cards** (`NotesFolioBleedComponents.swift`,
    `GlobalNotesView.swift`, implemented with DeepSeek V4.1 Flash 1214 and
    reviewed prior to release): replaced the solid Paper/Dark card with a
    `168°` hard gradient driven dynamically by `RectoThemeRuntime.current`
    (`Terracotta`, `Lime`, `Signal`, `Orbital` in Light & Dark, with a neutral
    E-Ink grayscale fallback) matching exact theme tokens for text, borders,
    badges, CTAs, and icon buttons.
  - **Concentric book badge & cover thumbnail:** replaced the top capsule with
    a `13 pt` rounded badge (`7 pt` padding + `14 pt` trailing) framing a
    readable `28×42 pt` (`2:3`) `CoverView` thumbnail (`RectoRadius.cover`
    `6 pt`, with a crisp spine/frame monogram jacket fallback) beside the book
    title and tabular `1 / N` counter.
  - **Quote-first layout & footer actions:** vertically centered bold reading
    serif quote (`18–29 pt` kinetic sizing) with author below, pinned
    `View in book` capsule CTA on the bottom left, and circular Note
    (`pencil` / filled `doc.text` indicator dot) and Share buttons on the
    bottom right (`44×44 pt` hit targets).
  - **Native Note sheet:** added `NotesCardNoteSheet` (`.medium` / `.large`
    detents, `lineLimit(3...6)`, quote preview, focused multiline editor,
    `Clear`, `Cancel`, and `Save Note`, `.rectoAppGrayscale()`).
  - **Removed row above the card:** hid `filterBar` in `.bleed` card feed mode
    (kept in `.list` mode), showing a single dismissible active-filter summary
    chip only when filters are active. Cleaned up `StarredNotesStore`,
    `NotesBleedDrawerTab`, the old 2-tab drawer, heart/share row, double-tap
    star flash, and unused `onCycleInk` / `progressByBook` plumbing.
  - Removed the exploration prototype folder `prototypes/notes-card/`.
  - Release SHA-256: `c1e737e416ea1ac62767adb217c970d49dbccf02905edfb78d49f958d9db6d39`;
    FlareStore feed size (`40,867,023` bytes) and digest verified against the
    release asset.
- Previous release: **v1.0.41 (42)** to `Prathamesh913/Recto` — **Notes Card
  Cleanup & Better Comic Lookup**:
  - **Notes Folio Bleed UI (DeepSeek V4.1 Flash 1214):** switched card
    backgrounds from cover gradients to the crisp solid Paper (`#F6F2EA`) /
    Dark (`#141413`) surfaces shared with `NotesQuoteShareSheet`; removed the
    right-edge scrub hairline, `Context` tab, truncated chapter label, and
    ambiguous `Save` button inside the `Note` tab; vertically centered the
    quote with its opening `“` glyph directly above it; placed **Favorite**
    (`heart` / `heart.fill`) and **Share** icon actions right beneath the
    quote (`44×44 pt` hit targets); gave empty notes a clean `Add a note…`
    tappable card; moved the category tag chip to the drawer header row; and
    moved chapter/percent into the `Book` tab alongside `Read`.
  - **Comic description lookup:** fixed `ComicDescriptionLookup` to strip all
    trailing parenthetical/bracketed CBZ release tags before and after issue
    extraction, rank issue `#1` ahead of empty volume stubs (breaking ties on
    exact punctuation), and fall through up to 4 ranked Fandom candidates (plus
    a base-title fallback search) in `BookDescriptionLookupService`. Bumped
    the CBZ miss cache to `recto.descriptionLookup.cbz.notFound.v2` so
    previously missed comics retry automatically.
  - `RectoCore` (98) and `RectoData` (11) tests pass; release build completed
    with zero warnings.
  - Release SHA-256: `bb830e011419dc2047315980dcdb61b5778b3dea5fc8f868d35d89c72d6425e0`;
    FlareStore feed size (`40,785,639` bytes) and digest verified against the
    release asset.
- Previous release: **v1.0.40 (41)**, 39.01 MB, Folio Bleed Notes Feed:
  - Replaced the default **Notes** list with the full-screen vertical paging
    **Dark Bleed (Folio Bleed)** feed in `NotesFolioBleedComponents.swift`
    and `GlobalNotesView.swift`: cover-sampled atmospheric gradient washes
    (reusing `CoverImageCache.dominantColor`, auto-off in E-Ink grayscale),
    subtle matte paper grain, floating book-stamp pill, kinetic `Literata`
    sizing (`16–25 pt`) with a soft bottom alpha-fade scroll mask, and subtle
    interactive vertical `scrollTransition` depth.
  - Added a live scrubbable right-edge progress hairline (with haptics and an
    ephemeral `X / Y` pill), double-tap to star highlights (persisted locally
    in `StarredNotesStore`), a frosted 3-tab drawer (**Note** with inline
    editing and ink role re-tagging, **Context** with tappable sibling
    highlights from the same book, and **Book** with live reading progress,
    `Read`, and `Share`), a 4:5 **Share Quote Card** sheet (`Cover` / `Dark` /
    `Paper` finishes rendered via `ImageRenderer`), a `Newest` / `Shuffle`
    order pill, and a 1-tap toggle back to the classic **List** view.
  - Removed the exploration prototype folder `prototypes/notes-deck/`.
  - `RectoCore` (97) and `RectoData` (11) tests pass; release build completed
    with zero warnings.
  - Release SHA-256: `3698d9ff23cc4eae042c107f2f53955c46e212eccd5443b5cfe210cf107c9796`;
    FlareStore feed size (`40,905,839` bytes) and digest verified against the
    release asset.
- Previous release: **v1.0.39 (40)**, 38.02 MB, Library UI & Editorial Polish:
  - **Cover Reel:** subtle 3D tilt/arc depth and horizontal edge fade mask on
    peeking covers, adaptive rim hairline for dark/light covers, deeper spine
    crease with trailing page-edge strip on larger covers, two-layer hardcover
    drop shadow, `0.97` tactile press detent, cached cover-tinted ambient
    radial glow (skipped in E-Ink grayscale), upgraded linen-style archival
    fallback covers (diagonal sheen, inset frame, accent rule), and native
    iOS 18+ cover-to-reader zoom transition via `matchedTransitionSource` /
    `navigationTransition(.zoom)`.
  - **Folio & Typography:** parses inline Markdown (`**bold**`, `*italic*`)
    into `AttributedString` for real `Literata` weights, removes the 3-line
    truncation on `About` with a soft bottom alpha-fade mask, sharpens the
    progress bar into a `2 pt` hairline with quarter notches and a luminous
    leading dot (quieter `percentText` at `0%`), tints the active tab
    underline with `RectoColors.accent`, upgrades the `Highlight` quote bar
    and tinted serif opening quote glyph, formats `Details` as a 3-column
    colophon grid (2 at `> .xLarge`) with hairline rules, refines vertical
    spacing, and cross-fades the Folio as the active book changes.
  - **Scrubber:** camera-dial graduated ticks around the active needle with
    outer-edge opacity fade on dense shelves and an ephemeral `X / Y` position
    counter in `ScrubPreviewCard` shown only while scrubbing/rolling.
  - `RectoCore` (97) and `RectoData` (11) tests pass; release build completed
    with zero warnings.
  - Release SHA-256: `2f2e65601389cf21422bef08df3c681ea622ddf41266b8ac6f4a085973cc0fae`;
    FlareStore feed size (`39,865,719` bytes) and digest verified against the
    release asset.
- Previous release: **v1.0.38 (39)**, 37.78 MB, Single-Row Library Header:
  - Moved **Index** into the top-right glass capsule as an icon-only
    `list.bullet` button between **Filter** and **Dice**
    (`[Search · Filter · Index · Dice]`), keeping `44×44 pt` hit targets and
    adding `.index` to `TopBarControl` for VoiceOver focus restoration.
  - Removed the `X of Y` position counter and the default second header row.
  - Kept the compact tappable active-filter clear pill (`activeFilterRow`)
    only when a status, collection, rating, completion, or review filter is
    active.
  - `RectoCore` (97) and `RectoData` (11) tests pass; release build completed
    with zero warnings.
  - Release SHA-256: `86af2e9ca5bb830149f8f26aa08bb97cc9fb7b2f63616c8c85c46b56797b0e0e`;
    FlareStore feed size (`39,619,207` bytes) and digest verified against the
    release asset.
- Previous release: **v1.0.37 (38)**, 37.82 MB, Cleaner Library Header:
  - Removed the redundant segmented `LibraryStatusTabs` row above the Reel
    (`All / Reading / Up next / Finished` remain in the top-bar Filter menu),
    freeing vertical space for book covers and leaving just the `Recto` bar
    and the `Index` / position row.
  - Added a compact, tappable active-filter clear pill beside `Index` in
    `headRow` that appears only when a status, collection, rating,
    completion, or review filter is active (with `+<n>` when multiple filters
    apply).
  - `RectoCore` (97) and `RectoData` (11) tests pass; release build completed
    with zero warnings.
  - Release SHA-256: `daecb2c4f0282ca09a26e1e762ba2328d636bc5a835db9b83ed9542a0f5c4db1`;
    FlareStore feed size (`39,653,951` bytes) and digest verified against the
    release asset.
- Previous release: **v1.0.36 (37)**, 37.90 MB, Consistent Reel Layout &
  Comic Description Lookup:
  - Locked `LibraryJacketCard.evidenceContent` to a single Dynamic Type–scaled
    height (`96–148 pt`) with internal vertical scrolling when content
    overflows, `progressRow` to `34 pt`, and `headRow` to `28 pt` at standard
    sizes so swiping between books no longer resizes the cover or shifts the
    layout vertically.
  - Moved the **Index** control off the scrubber line to the leading side of
    `headRow` (balanced across from the book count / collection label), giving
    the scrubber timeline the full screen width, and increased bottom padding
    above the Liquid Glass tab bar (`4 pt` → `26 pt`).
  - Added `ComicDescriptionLookup` in `RectoCore` for free, keyless CBZ
    comic/manga/manhwa description lookup: Marvel, DC and Image Comics Fandom
    MediaWiki APIs (preferring spoiler-free `Solicit` copy), AniList GraphQL
    for manga/manhwa/manhua, and a comic-guarded Wikipedia fallback. EPUBs keep
    Open Library; CBZ uses a separate miss cache so previously missed comics
    retry automatically. Updated Settings privacy copy and FlareStore feed
    description accordingly.
  - `RectoCore` (97) and `RectoData` (11) tests pass; release build completed
    with zero warnings.
  - Release SHA-256: `2428feeb35ed8b495069917f4d95219bccb7db96880c77f8fa850ddb335a2997`;
    FlareStore feed size (`39,737,583` bytes) and digest verified against the
    release asset.
- Previous release: **v1.0.35 (36)**, 37.84 MB, Smarter Comic Compression (also
  included the `4d7c086` / `caa9252` interactive page-curl responsiveness,
  flicker-fix and cleanup commits):
  - CBZ shrinking now targets a **15 MB** byte budget instead of a fixed
    encode. It starts at JPEG quality 85 and 2560 px on the long edge, then
    retries with a proportional edge reduction (square-root size scaling,
    floored at 1080 px) and finally quality steps of 6 (floored at 40), up to
    7 attempts. The best attempt that fits the budget wins; if none fits, the
    smallest attempt smaller than the original is stored, and otherwise the
    original is kept.
  - PNG pages are converted to JPEG (flattened onto white) and renamed from
    `.png` to `.jpg` (skipped on case-insensitive path collisions), which makes
    PNG-based CBZs compressible too. `ComicInfo.xml`, page order and all
    non-image entries are preserved byte-for-byte.
  - Adaptive attempts reuse prepared entries (deflated pages are inflated once;
    stored pages are read in place) to keep import memory bounded.
  - Host measurements with the Blood C entry point: 61.4 MB CBZ → 14.38 MB,
    83.8 MB → 14.17 MB, 155.0 MB → 12.05 MB (all JPEG, 22–30 pages); a
    14.94 MB 12-page PNG CBZ → 8.96 MB; a 6.92 MB fixture stayed at 4.76 MB.
  - `Blood` (12), `RectoCore` (90) and `RectoData` (11) tests pass; debug and
    release builds zero warnings.
  - Release SHA-256: `9fc2db9af539abe61569942e4924111cc6c60f978ddb4ceb0d5036092cd2601b`;
    FlareStore feed size and digest verified against the release asset.
- Previous release: **v1.0.34 (35)**, 37.86 MB, Book Size in Details:
  - The Folio **Details** tab shows each book's stored **Size** alongside
    Format, Rating and Completed, using the stored `Book.fileSizeBytes` value
    (the shrunk CBZ size for comics imported with shrinking, or the original
    size otherwise), formatted with `RectoFormatting.byteCount`. Entries
    without an attached file show `—`.
  - `Blood` (7), `RectoCore` (90) and `RectoData` (11) tests pass; debug and
    release builds zero warnings.
  - Release SHA-256: `4b44156f7e5783164ab4d6c5cc5fc8c1b5f2e5f70cc8935e42e024c5ca8cfa1d`;
    FlareStore feed size and digest verified against the release asset.
- Previous release: **v1.0.33 (34)**, 37.86 MB, Shrink Comics on Import:
  - CBZ imports shrink the archive before hashing and storing it, on by
    default, with a **Shrink Comics on Import** toggle in Settings → Library &
    Storage. The user's original file is never modified.
  - Pages are re-encoded at JPEG quality 85 with 4:2:0 chroma and over 2560 px
    on the long edge are scaled proportionally with Lanczos resampling.
    `ComicInfo.xml`, page order and non-image entries are preserved, and any
    page that cannot decode or would not get smaller keeps its original bytes.
    The whole archive falls back to the original when nothing improved, so an
    import never grows or fails because of shrinking.
  - The shrink pipeline (ZIP read/write, image decode/resize/encode, C entry
    point) is written in Blood in `Blood/CbzShrink`, tested with 7 Blood tests,
    and linked into the app as an `ios-arm64` static library via
    `Sources/CRectoCbzShrink`. `make build`/`make ipa`/`make publish-ipa` build
    the Blood library first.
  - `Blood` (7), `RectoCore` (90) and `RectoData` (11) tests pass; debug and
    release builds zero warnings.
  - Release SHA-256: `e44a283767290aed6641d4a3d8d0182ab8559bc55b1730cc6083145f8ec71d57`;
    FlareStore feed size and digest verified against the release asset.
- Previous release: **v1.0.32 (33)**, 36.39 MB, Interactive Page Curl Fix:
  - Fixed swipes being swallowed in 1.0.31: the page-curl pan is a
    dedicated `InteractivePageCurlController` recognizer driving Core Image
    curl frames over frozen outgoing/incoming page stills, with Readium moved
    underneath and restored on cancellation.
  - Taps and volume buttons keep the native `UIPageViewController` curl;
    Reduce Motion keeps the instant fallback; page-edge guards and RTL
    manga/manhwa progression remain.
  - `RectoCore` (89) and `RectoData` (11) tests pass; debug and release builds
    zero warnings.
  - Release SHA-256: `fcc77a86bfd79635712fb5c951d905196403c9177bca1cc8b4208d6acf45c924`;
    FlareStore feed size and digest verified against the release asset.
- Previous release: **v1.0.31 (32)**, 36.36 MB, Interactive Page Curl:
  - First interactive curl release. It attached `UIPageViewController`'s pan
    to the Readium view, which swallowed swipes on device and was replaced by
    the 1.0.32 dedicated pan recognizer and Core Image renderer.
  - Taps and volume buttons kept the programmatic native curl; Reduce Motion
    kept the non-animated swipe fallback; page-edge guards and manga/manhwa
    RTL progression were preserved.
  - `RectoCore` (89) and `RectoData` (11) tests pass; debug and release builds
    zero warnings.
  - Release SHA-256: `83d84ba35a308fc949df1ec840fac04a3b8e965fd676d2d72d58034584be38d6`;
    FlareStore feed size and digest verified against the release asset.
- Previous release: **v1.0.30 (31)**, 36.33 MB, Comics, Manga & Manhwa +
  Library Polish:
  - Added DRM-free CBZ comic, manga and manhwa import alongside EPUBs from
    Files, Open In, share sheets and folders. Readium renders page images as
    fixed-layout publications; `ComicInfo.xml` supplies title, series, writer,
    summary, cover page and right-to-left manga progression.
  - CBZ storage uses `Books/<hash>/book.cbz`, is recognized as its own format
    in details, survives backups/restores and can attach to Reading List
    entries. CBR and CB7 are rejected with guidance to convert to CBZ.
  - Moved Pick My Next Read dice to the Library top bar in place of the
    redundant add control (the native tab bar keeps the dedicated `+`), returned
    the scrubber to timeline + Index, and swapped Your Next Read actions so
    Pick Another is left and Start Reading is the primary action on the right.
  - `RectoCore` (89) and `RectoData` (11) tests pass; debug and release builds
    zero warnings.
  - Release SHA-256: `eb510b416353474582077a10c246277d9ee9b570b413d34646ffdf4583d500fc`;
    FlareStore feed size and digest verified against the release asset.
- Previous release: **v1.0.29 (30)**, 36.40 MB, Page Curl & Native Tab Bar:
  - Paginated page turns now use an Apple Books-style page curl over Readium:
    tap zones, volume buttons and horizontal swipes curl between pages while
    scroll mode stays native and Reduce Motion skips the curl.
  - Root navigation now uses the system Liquid Glass tab bar with icon-only
    Library, Notes and Settings tabs, VoiceOver labels, and a detached circular
    `+` at the trailing edge that opens the Add sheet for EPUB import, Kindle
    highlights, Goodreads history, Reading List and collections.
  - Removed the custom floating bottom bar, its safe-area compensation and the
    opaque tab bar appearance override; Pick My Next Read moves back beside the
    Library scrubber so the dice stays available.
  - `RectoCore` (85) and `RectoData` (10) tests pass; debug and release builds
    zero warnings.
  - Release SHA-256: `2929ac070057facda6361216bfe5e56c0b604c19674351f06a2e91819c21ed31`;
    FlareStore feed size and digest verified against the release asset.
- Previous release: **v1.0.28 (29)**, 36.20 MB, Floating Dice Nav & Next Read
  Sheet Polish:
  - Moved Pick My Next Read out of the scrubber row into a separate circular
    floating button beside a custom glass root navigation pill (Library, Notes,
    Settings); hidden native tab bar is replaced via `safeAreaInset` with an
    animated selected-tab pill.
  - The floating dice works from every root tab, switches to Library and starts
    the roll; AppModel owns request and rolling state so the bar disables while
    rolling.
  - Your Next Read now shows the full synopsis without truncation, with Start
    Reading and Pick Another pinned side by side at the bottom as rounded
    capsule buttons with tactile press feedback and Reduce Motion support.
  - `RectoCore` (85) and `RectoData` (10) tests pass; debug and release builds
    zero warnings.
  - Release SHA-256: `fe273e050eaddd13c734cffc003a902cd63044368e9777a62a36b3c2aa71b022`;
    FlareStore feed size and digest verified against the release asset.
- Previous release: **v1.0.27 (28)**, 36.08 MB, Pick My Next Read:
  - Added a dice button beside the Reel scrubber that plans a random walk over
    the library, drives the existing scrubber timeline and floating preview card
    with eased pacing, prewarms covers off-main, ticks haptics per book, lands
    on an unread (`Up next`) title and presents a **Your Next Read** sheet with
    Start Reading and Pick Another actions.
  - Increased the Reel cover cap from 350 to 420 pt and gave the Reel layout
    priority over the spacer so covers fill the previous empty gap. Added
    selection haptics when swiping between covers.
  - Respects Reduce Motion and Haptics settings, cancels rolls when leaving the
    tab or opening a sheet, and shows a toast when no unread books exist.
  - `RectoCore` (85) and `RectoData` (10) tests pass; debug and release builds
    zero warnings.
  - Release SHA-256: `a0e3328f51e38e65f8e762cbf0d94c4eb98b93db409aae67643d73ffe29379f0`;
    FlareStore feed size and digest verified against the release asset.
- Previous release: **v1.0.26 (27)**, 35.81 MB, Library & Editing Polish:
  - Enlarged the Reel cover cap from 318 to 350 pt (Reel frame 338 to 370 pt).
  - Removed tab counts from the status switcher and replaced the custom glass
    lens with a native segmented `Picker`, keeping a scrollable accent-pill
    fallback for large Dynamic Type.
  - Added title/author/series search to Index and Select Books, including
    filtered counts, Select All Results, and a clear-search empty state.
  - Simplified selection CTAs: one Quick Select menu and a contextual bottom
    bar with Actions, Export and Delete that appears only when books are
    selected.
  - Rebuilt Edit Details around a native SwiftUI `Form` with `LabeledContent`
    text fields, native segmented status, switches for collections and native
    multiline review/description fields.
  - `RectoCore` (80) and `RectoData` (10) tests pass; debug and release builds
    zero warnings.
  - Release SHA-256: `efdb143003be56c65428f8d2380c8bfe233b3a23a703a1c9af3cee96482dfa30`;
    FlareStore feed size and digest verified against the release asset.
- Previous release: **v1.0.25 (26)**, 35.91 MB, App Themes:
  - Added **Terracotta**, **Lime**, **Signal** and **Orbital** app chrome themes
    below App Icon in Settings, each with light and dark palettes, four-stripe
    previews, persisted selection (`app_theme`) and contrast-tested tokens.
  - Theme selection recolors chrome, sheets and controls, keeps reading page
    themes separate under Default Typography, and restores the Settings scroll
    position after switching. E-Ink Grayscale remains independent.
  - `RectoCore` (80) and `RectoData` (10) tests pass; debug and release builds
    zero warnings.
  - Release SHA-256: `2c46b521cd200c6088a0e6f7cef330492e78a32683ddd892910e5ecb08daccb5`;
    FlareStore feed size and digest verified against the release asset.
- Previous release: **v1.0.24 (25)**, 35.78 MB, Alternate App Icons & Better
  Goodreads Matching:
  - Added three selectable app icons (Terracotta Cloth default, Paper & Ribbon,
    Classic) in Settings with alternate icon resources in `Info.plist`.
  - Shared title normalization strips trailing balanced series/edition
    parentheses for Goodreads history, Kindle notebook and placeholder
    matching, plus Open Library description and Reading List cover lookups.
  - `RectoCore` (79) and `RectoData` (10) tests pass; debug and release builds
    zero warnings.
  - Release SHA-256: `fe40e841b1ee507547a3ffb4c54617c2b8c9f2a77cf2b08493e806b6aa6cb0f0`;
    FlareStore feed size and digest verified against the release asset.
- Previous release: **v1.0.23 (24)**, 33.28 MB, Reading Activity & Daily Goal:
  - Added local foreground reading sessions: time read, estimated words from
    accepted forward page progress, sessions, daily reading streaks, Last 30
    days strip, monthly reading-time chart, and per-book Time read in Folio
    Details (migration `v6_reading_activity`).
  - Added the optional **Daily Reading Goal** in Settings, activity cards and
    Reading Activity rows in Year in Review, and backup manifest schema v2 with
    v1-compatible decoding plus idempotent session merge.
  - Fixed the want-to-read placeholder count in Reading Stats.
  - `RectoCore` (76) and `RectoData` (10) tests pass; debug build zero warnings.
  - Release SHA-256: `9a9e070979942dd2bbb9e37db97b99bf2ccc0421fe138e991c228210724c2375`;
    FlareStore feed size and digest verified against the release asset.
- Previous release: **v1.0.22 (23)**, 33.02 MB, reading-list cover fixes;
  `xtool dev build -c release --ipa` passed with zero warnings.
- Published **v1.0.22 (23)** to `Prathamesh913/Recto` — **Reading
  List cover loading fix**:
  - Moved cover loading out of per-row `.task` modifiers into the
    `ReadingListSheet` task as a coordinated bounded (3) task group, then
    applying completed covers to the DB and local rows; stale/missing paths
    are retried and overwritten.
  - Added `Book.isbn` (migration `v5_isbn`), parsed Goodreads ISBN-13/ISBN-10
    (including `="..."` wrappers), and carried ISBN through placeholders,
    updates, export and backups.
  - Cover lookup now tries Open Library Covers API directly by ISBN before
    falling back to search by title/author; cover JPEGs are cached locally,
    preserved on re-import/attach, and cleaned up with placeholder files.
  - All `RectoCore` (64) and `RectoData` (8) tests pass.
- Release SHA-256: `2add4d5219e51750de210d358194bae4ee888b2de5b141c2375dfc3bb06fc85a`;
  FlareStore feed size and digest verified against the release asset.
- Includes all 1.0.21 / 1.0.20 / 1.0.17–1.0.19 fixes and E-Ink & Reading
  History features (summarized in the release notes on GitHub).
- See `docs/OPEN_UI.md` for Open UI references, adopted mechanics and deferred
  patterns.
- Bulk import uses `UIDocumentPickerViewController(forOpeningContentTypes:asCopy: true)`
  presented directly by UIKit, fixing the sideloaded-signing File Provider
  identity failure that made in-place pickers spin or return nothing.
- Official repository: `https://github.com/Prathamesh913/Recto`
- FlareStore source URL:
  `https://raw.githubusercontent.com/Prathamesh913/Recto/main/apps.json`

Installing via FlareStore signs the IPA on-device; the final interactive pass
(on-device reading, gestures, WebKit CSS paint timing, volume controls,
Photos picker, share sheet, install/launch) remains outstanding and is called
out in the README rather than claimed as verified.
