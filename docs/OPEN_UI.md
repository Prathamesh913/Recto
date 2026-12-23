# Open UI reference notes

Reference source: [21ar/open-ui](https://github.com/21ar/open-ui) · workflow:
[`AI.md`](https://github.com/21ar/open-ui/blob/main/AI.md)

Open UI is a reference catalog of recordings, `DESIGN.md` breakdowns and Swift
snippets. It is not a dependency of Recto. No license file was detected in the
upstream repository, so clips and snippets are used strictly as behavioral
references; no source or assets are copied into this project.

## Pass 1 — Library Reel + scrubber mechanics

Status: released in v1.0.9 (10).

References:

- [District 2102 — Weekend Pick Card Scroll Snap Selection](https://github.com/21ar/open-ui/blob/main/guides/shots/2102/DESIGN.md)
- [Bevel 2202 — Personality Picker Dark Mode](https://github.com/21ar/open-ui/blob/main/guides/shots/2202/DESIGN.md)
- [Lume snippet 150 — Hourly Graph Vertical Scrub](https://github.com/21ar/open-ui/blob/main/guides/snippets/150/DESIGN.md)

What was adopted:

- View-aligned, one-item-at-a-time Reel paging on iOS 18+ with the iOS 17
  view-aligned fallback; a short drag settles back, a flick commits one cover.
- The focused cover recenters after rotation, split-view resizing, or a Jacket
  height change.
- VoiceOver custom actions **Previous book** / **Next book** on each cover,
  with accessibility focus moved to the selected neighbour after the Reel
  settles; explicit accessibility hints for open vs. select.
- Scrubber preview stays inside the timeline's horizontal edges with an inset
  and clamps its caret to the card; card width adapts to narrow containers.
- Scrubber commits the exact index currently shown in the preview, resets
  cleanly if a touch is cancelled, and prepares the end-impact haptic.
- Haptics remain scrubber-only (soft start/end plus one selection tick per
  book crossed), gated by the Haptics setting.

What was deliberately left out:

- District's vertical accordion cards and Bevel's glow/avatar/mascot motion.
- Reel scroll haptics; haptics stay scoped to the scrubber as specified.
- Any new visual chrome or colour.

## Pass 2 — Tabs + Flip Jacket feedback

Status: released in v1.0.10 (11).

References:

- [Airbnb 2076 — Tactile Tab Button Interaction](https://github.com/21ar/open-ui/blob/main/guides/shots/2076/DESIGN.md)
- [X 2045 — Tabs Text Morph Swipe Interaction](https://github.com/21ar/open-ui/blob/main/guides/shots/2045/DESIGN.md)

What was adopted:

- Status tabs and Jacket tabs share a tactile press style: subtle scale (0.97)
  and opacity dim while pressed; the scale is disabled under Reduce Motion.
- The selected status pill keeps its shared-element transition.
- The Jacket underline is now one matched-geometry indicator that slides
  between tabs instead of appearing/disappearing per button.
- Overflowing tab strips scroll the selected tab into view when Dynamic Type
  or narrow layouts require horizontal scrolling.
- Jacket tab labels gained horizontal touch padding so every tab clears a
  44pt hit target while keeping the same 20pt visual rhythm.
- No text morphing, collapsing labels, skeletons or new colours.

What was deliberately left out:

- X's icon-to-text tab expansion and swipe-between-tab content paging.
- Airbnb's loading skeletons and staggered content reveal.

## Pass 3 — Sheets + Reader HUD focus polish

References:

- [Plasma 2165 — Transaction Detail Sheet Open](https://github.com/21ar/open-ui/blob/main/guides/shots/2165/DESIGN.md)
- [Bear 0679 — Pull Down to Search](https://github.com/21ar/open-ui/blob/main/guides/shots/0679/DESIGN.md)
- [Apple Books snippet 130 — Reader Menu Rows Stagger Rise](https://github.com/21ar/open-ui/blob/main/guides/snippets/130/DESIGN.md)

Status: released in v1.0.10 (11).

What was adopted:

- Library Search requests keyboard focus after the sheet has settled (with a
  cancellation guard), keeps focus when clearing the query, and lets the
  keyboard Search key dismiss the keyboard without discarding the query.
- Reader Search uses the same cancellation-safe focus request and keeps focus
  when clearing the field.
- Library Index opens scrolled to the current book (centred) and moves
  VoiceOver focus to that row after presentation.
- Choosing a result from Library Search or Index returns accessibility focus to
  the selected Reel cover, including after a filter/collection reload moves
  focus asynchronously.
- Reader HUD buttons that open Search, Typography, or Contents & Annotations
  record the opener; dismissing the sheet restores VoiceOver focus to that
  button. Sheets opened from selection, note or footnote flows keep system
  focus handling.

What was deliberately left out:

- Bear's pull-down-to-search gesture (conflicts with the Library Reel scroll
  surface; search stays an explicit toolbar action).
- Apple Books' staggered/morphing menu rows (would add decorative motion; native
  sheets and Reduce Motion discipline are kept).
- Plasma's spring/backdrop sheet treatment (native iOS sheet presentation and
  large/medium detents are retained).

## Pass 4 — Reader selection overlays + remaining sheets

References:

- [Apple Books 0807 — Menu Pop Interaction](https://github.com/21ar/open-ui/blob/main/guides/shots/0807/DESIGN.md)
- [Apple Books snippet 130 — Reader Menu Rows Stagger Rise](https://github.com/21ar/open-ui/blob/main/guides/snippets/130/DESIGN.md)
- [Plasma 2165 — Transaction Detail Sheet Open](https://github.com/21ar/open-ui/blob/main/guides/shots/2165/DESIGN.md)
- [Bear 0679 — Pull Down to Search](https://github.com/21ar/open-ui/blob/main/guides/shots/0679/DESIGN.md)

Status: released in v1.0.11 (12).

What was adopted:

- Extracted the quiet tactile press style into a shared `RectoTactileButtonStyle`
  (scale disabled under Reduce Motion, opacity press cue retained) and reused it
  on status/Jacket tabs, the selection toolbar, the highlight edit popover and
  reader HUD buttons.
- Selection toolbar now fits its declared 361pt width exactly, keeps the
  above/below flip and horizontal clamping, focuses the first highlight-colour
  action for VoiceOver on appearance, and returns reading-surface focus after
  highlighting, copying, defining or deleting.
- Highlight edit popover focuses the annotation's current colour on appearance;
  copying or deleting returns focus to the reading surface.
- Reader sheet focus restoration now falls back to the reading surface when a
  sheet came from selection/annotation/footnote flows, while HUD-opened sheets
  still restore focus to their HUD button.
- Library top-bar Search/Filter/Add sheets restore VoiceOver focus to the opener
  on cancellation/dismissal; choosing a Search or Index result still returns
  focus to the selected Reel cover instead.
- Metadata editor moves focus to Title or Series index on validation failure;
  Metadata, Export and Collections announcements use VoiceOver announcements.
- Reader progress scrubber commits the exact dragged fraction, cleans up on
  gesture cancellation and adds an adjustable-control hint; VoiceOver adjustable
  actions stay intact. No haptics or floating preview were added to this control.

What was deliberately left out:

- Decorative stagger/morph on reader overlays; native sheets and anchored
  popovers are kept.
- Reader scrubber floating preview and haptics (the compact HUD scrubber stays
  direct and quiet).

## Deliberately not adopting

- Stripe Press 3D book stack/rotation (conflicts with flat editorial identity).
- Apple Books page curl / Okuri page flip (does not fit Readium rendering).
- Apple Books menu-pop morph (native context menus are sufficient).
- Alfread streak sheets (habit gamification does not fit local-first reading).
- Baristro rotary dial (wrong input model for the horizontal timeline).
