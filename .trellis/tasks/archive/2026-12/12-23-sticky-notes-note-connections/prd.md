# Connect detached notes with sagging red strings

## Goal

Add endpoint anchors and red string links between detached (peeled) notes: a connect mode with continuous two-click linking, a delete-endpoint mode with orphan pruning, catenary sag with a light 30fps sway, and a layered thread material. The stack notes are not connectable, and the stack's size/behavior stays unchanged.

## Confirmed Facts

- Detached notes are `loose` delegates inside the full-screen layer-shell `desk` PanelWindow (`src/StickyNotes.qml`, `Repeater { model: root.deskIds }`). Each has live `x`, `y`, `width` (auto), `height` (auto), `rotation` (tilt when idle, 0 while editing/dragging), `scale` (1.02 while dragging) and top-band drag via `drag.target: loose`.
- The desk surface's input `mask` covers only `root.hitRegions` (the note items); any extra drawing on the desk is click-through unless regions are added.
- `notes.json` stays `version: 1`; validation only requires string `id`/`text`/`color`/`font` per note. `update()` uses `Object.assign` and `persist()` serialises the notes array verbatim, so extra per-note fields survive edits and old readers.
- Rendered previews already use a `MouseArea` + a `TextEdit` in each preview; `loose` content is blocked by a new mode overlay only while a connection mode is active.
- The Dux runtime has `QtQuick.Shapes` available (used by Dux widgets). No new dependency is needed.

## Requirements

- R1: Only detached notes host anchors/links. Anchors are normalised local points `{ id, u, v }` (0..1 of the note's width/height); a link is stored on the note owning its `from` anchor as `{ id, from, to, length }`. Links are rendered only while both endpoint notes are detached; returning one to the stack hides the string/pins but keeps the data, and peeling it again brings them back. Stack notes are not connectable.
- R2: `notes.json` keeps `version: 1` with optional per-note `anchors`/`links` arrays. On load, prune links whose anchors are missing and anchors with zero links; never crash on malformed optional fields. Deleting a note leaves dormant links in other notes so the existing Undo (which restores the note) also brings its strings back; the next load prunes dangling leftovers.
- R3: Add two top-band buttons on detached notes: **connect mode** (`link`) and **delete-endpoint mode** (`link_off`), with a checked visual state. Modes are transient (`deskMode`: `"" | "link" | "deleteAnchor"`). `Esc` exits the mode and discards any pending endpoint. Only detached note content is clickable in a mode; top-band toolbar buttons stay usable.
- R4: Connect mode is continuous: each click on note content picks an anchor. Clicking near an existing anchor (about 12px in note-local units) reuses it; clicking elsewhere creates a **transient pending** anchor. The next click reuses/creates another anchor and commits a link, then pending clears and the mode stays active for the next pair. Clicking the pending anchor itself cancels pending. Self-links are rejected; duplicate links between the same anchor pair are rejected. A pending anchor is never persisted and Esc discards it.
- R5: Delete-endpoint mode: clicking near an anchor deletes it, removes all links referencing it, then removes every anchor that now has zero links (cascade). After the operation the stored graph must satisfy: every persisted anchor has at least one link. A single notes array update/persist per operation.
- R6: Each link has a rope `length` fixed at creation = current endpoint distance + max(24, 8% of distance), so it sags slightly; when notes move apart past `length`, it becomes taut straight. Endpoints follow live note geometry (including drag, auto-size, tilt rotation and drag scale) without saving on every move.
- R7: Draw red strings above notes with layered strokes (dark shadow, red main, light highlight, dashed braid texture), rounded caps; draw pin dots at anchors above the strings; highlight the pending anchor. Strings/pins are non-interactive (no mask change).
- R8: Add a subtle swing: a damped lateral oscillation (one spring state per link) started/updated by note dragging, evaluated at ~30fps only while active, and the timer stops once settled. No full Verlet rope and no extra library.
- R9: Normal (no mode) behavior is unchanged: clicking edits, checkboxes toggle, `Ctrl+M`/Esc/eye-toggle work, stack size stays Dux-configured.

## Acceptance Criteria

- [ ] In connect mode on two detached notes: first click marks a pending pin; second click creates a red string; mode stays active and further pairs can be created; clicking existing pins reuses them for multiple strings; pending pin cancels on re-click/Esc; no self/duplicate links.
- [ ] Deleting an endpoint in delete mode removes it, all its strings, and any endpoint left without strings; no orphan anchors remain in the stored notes; deletion persists once.
- [ ] Strings render with sag, follow note drag/auto-size/tilt rotation live, stay taut when stretched beyond rope length, and have visible layered/material strokes and pin dots.
- [ ] A light sway is visible while/after dragging and decays; timer stops at rest; idle CPU is unaffected.
- [ ] Esc exits either mode; after exiting, note editing/checkbox clicking/eye toggle work as before; clicking rendered preview in normal mode still edits.
- [ ] `notes.json` keeps version 1; old fields untouched; anchors/links survive text/color/font edits; malformed link data is pruned on load without errors; returning a note to the stack hides strings and re-peeling restores them.
- [ ] `qmlformat -n src/StickyNotes.qml`, `qmllint`, `git diff --check` pass; plugin rescan/widget re-enable yields no QML errors; offscreen harness validates catenary math, prune cascade, and link-toggle logic.

## Out Of Scope

- Connections to stack notes or across displays.
- Click-to-delete a string itself (delete endpoints instead), dragging anchors, rubber-band preview across desktop gaps, line hit regions.
- Photoreal textures / shader material; full Verlet rope physics.

## Key Decisions

- Store anchors/links as optional fields on note objects (backward compatible with main-branch builds).
- Normalised anchor coordinates, rope length stored per link, catenary sag with a parabolic fallback for degenerate/vertical geometry.
- Light spring-damper lateral sway at 30fps only while active; not a full rope simulation.
- Rendering via `QtQuick.Shapes` layers; no new library.

## Risks / Deferred

- Mode overlay must not block top-band/bottom-toolbar buttons; Esc focus handling across the stack/desk surfaces.
- Binding dependency tracking for live geometry updates (id→item map must be reactive).
- Deleting notes vs undo vs dormant links; graph pruning on load.
- Very large numbers of strings would add rendering paths; typical counts are small.

## Spec Basis

- `.trellis/spec/desktop-plugin/index.md`, `.trellis/spec/desktop-plugin/qml-conventions.md`; no knowledge-base sub-repo. Branch `feature/note-connections` created from `main` at `d25afdc`; evaluation in the session is the source of the approved design.
