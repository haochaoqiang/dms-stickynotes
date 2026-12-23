# Technical Design

## Change Boundary

- Files changed: `src/StickyNotes.qml` (all logic/rendering), `README.md`, `.trellis/spec/desktop-plugin/qml-conventions.md`.
- Unchanged: `plugin.json`, settings page, `notes.json` schema version, Dux host files, stack geometry.
- New imports in `StickyNotes.qml`: `QtQuick.Shapes` (built into Qt 6).

## Data Model

Optional per-note fields (version stays 1; old builds ignore/preserve them):

```js
note.anchors = [{ id, u, v }]                 // u/v normalized to note width/height
note.links   = [{ id, from, to, length }]     // stored on the note that owns `from`
```

- An anchor belongs to the note whose `anchors` contains it. A link's `from` anchor lives in the owner note; `to` is any anchor in any note.
- IDs use the same generator style as note IDs.
- `length` is the rope length in desk pixels at creation: `dist + Math.max(24, dist * 0.08)`.
- Links/pins are only rendered if both anchor-owning notes exist and are detached; otherwise dormant (data kept). Returning a note to the stack hides strings but preserves undo/redo-like behavior on re-peel.

## Root State & Helpers

New transient state on `root`:

- `deskMode: "" | "link" | "deleteAnchor"`, `pendingAnchor: null | { id?, noteId, u, v }`
- `linkModels: []`, `pinModels: []`, `linkSignature` (stable model cache)
- `swingStates: ({})`, `swingTick: 0`, `swingRunning: false`
- `noteItems: ({})` id→live `loose` item map

Functions:

- `registerNoteItem/unregisterNoteItem` — maintain `noteItems` (copy/replace to notify bindings), called from `loose` Component.onCompleted/Destruction alongside `hitRegions`.
- `anchorPoint(anchor)` — uses `noteItems[noteId]` and the item's live `x/y/width/height/rotation/scale` to map normalized coords to desk coordinates (rotation/scale about the item center, matching QML defaults). Returns `{x,y}` or null.
- `cloneGraphNotes()`, `pruneGraph(nextNotes)` — clone note objects with copied `anchors`/`links`; drop links with missing anchors and anchors with zero degree; delete empty optional fields. Used on mutations and on file load.
- `refreshLinkModels()` — scans all notes' anchors/links, resolves links whose both endpoint notes are detached, builds `linkModels` (resolved `{id, length, from:{noteId,u,v,anchorId}, to:{...}}`) and `pinModels` (unique anchors used by visible links). Compare a JSON signature and only reassign model properties when it changes (so typing/auto-size does not recreate delegates). Called from `onNotesChanged`.
- Task/task helper for modes: `toggleDeskMode(mode)`, `exitDeskMode()` (clear mode/pending), `nearestAnchor(noteId, localX, localY, w, h)` (12px tolerance), `handleDeskClick(noteId, x, y, w, h)`, `commitLink(from, to)`, `deleteAnchor(anchorId)`, `newGraphId()`.
- Catenary/math: `ropeCurve(link)` returns an array of `Qt.point` sampled along the sagging curve (12–36 points), plus swing offset. Reads `swingTick` so bindings refresh on each animation step.
  - Base curve: endpoints `a`, `b`; rope length `L`; if `L - dist < 0.5` → straight; else catenary in a horizontal local coordinate (`h = |dx|`, solve `sinh(u)/u = R` by bisection for the parameter, derive `a`, vertex offset via `atanh(dy/L)`), with a parabolic fallback when `h` is tiny (nearly vertical) or the solver range is exhausted. Implement `sinh/cosh/atanh` via `Math.exp/log` for compatibility.
  - Swing: one lateral offset per link from `swingStates[link.id]`, applied along the chord normal with `sin(π t)` weight (zero at endpoints).
- Swing: `kickSwings(noteId, dx, dy)` adds velocity impulses to states of links touching that note (clamped), sets `swingRunning = true`; `stepSwing()` at 33ms integrates `v += (-k*x - c*v)*dt; x += v*dt` (k≈110, c≈3.2, dt=1/30), increments `swingTick`, and sets `swingRunning = false` when all states settle. Timer `interval: 33; repeat: true; running: root.swingRunning`.

## Modes & Input

- Detached `loose` top band Row gains two `IconButton`s: link (icon `link`), delete endpoints (icon `link_off`), `visible: loose.active`, `checked: root.deskMode === "link"/"deleteAnchor"`, `onClicked: root.toggleDeskMode(...)`. `IconButton` gains a `checked` property for its background tint.
- In `loose` Sheet, a mode overlay `MouseArea` is placed above the editor/preview and below the bottom toolbar Row; it excludes the top band (`topMargin: root.band`). `visible: root.deskMode !== ""`, `hoverEnabled: true`, `cursorShape`: crosshair in link mode; arrow/pointing-hand over an anchor in delete mode (track hover via `onPositionChanged` + `nearestAnchor`).
  - `onClicked: root.handleDeskClick(loose.modelData, mouse.x, mouse.y, loose.width, loose.height)`.
- `desk` PanelWindow gets a focusable `Item { id: deskKeyCatcher; focus: root.deskMode !== ""; Keys.onEscapePressed: root.exitDeskMode() }`. `toggleDeskMode` calls `Qt.callLater(() => deskKeyCatcher.forceActiveFocus())` when entering. Existing `editorKeys`/`looseKeys` Esc handling first checks `root.deskMode !== ""` (or pendingAnchor) → `exitDeskMode()`, so Esc still works if focus stayed in an editor.
- `handleDeskClick`:
  - `deleteAnchor` mode: find nearest anchor on this note → `deleteAnchor(noteId, anchor.id)`; otherwise no-op.
  - `link` mode: if a pending anchor exists on this note and the click is within tolerance of its local position → clear pending (cancel). Otherwise find/reuse existing anchor at the click; if none, use a new transient anchor descriptor. If no pending: set `pendingAnchor = target`; else `commitLink(pending, target)` and clear pending.
- `commitLink`: reject same existing anchor; reject duplicate pair (either direction) before creating anchors; clone graph notes, add new anchors (if any) to their notes, append the link to the from-anchor note, set `notes = next`, `saveTimer.restart()`, clear pending. One write.
- `deleteAnchor`: clone graph notes; remove anchor & all links referencing it across all notes; `pruneGraph`; assign/persist once; clear pending if it referenced the deleted anchor.
- Note deletion (`deleteNote`) is left structurally unchanged (removes the note with its own anchors/links); other notes' links to its anchors become dormant/invalid and are hidden. Undo restores the note and its strings because other notes' link objects were never deleted. Load-time `pruneGraph` cleans dangling leftovers next time the file loads.

## Rendering

Inside the `desk` PanelWindow, after the notes Repeater:

- `Item { id: ropeLayer; anchors.fill: parent; z: root.topZ() + 1; Repeater { model: root.linkModels; Shape { ... } } }`
  - Each `Shape` has `anchors.fill: parent`, `readonly property var pts: root.ropeCurve(modelData)`.
  - Four `ShapePath` layers sharing `pts` via `PathPolyline { path: shape.pts }`:
    1. shadow/edge: dark translucent, width ~3.6
    2. main red: `#b3261e`, width 2, round caps/joins
    3. highlight: light translucent red/pink, width 0.7
    4. braid texture: red-brown translucent, width ~1, `dashPattern: [2, 3]`, round caps
  - `ShapePath` has no stroke gradient; layered strokes/dash are used instead.
- `Item { id: pinLayer; z: root.topZ() + 2; Repeater { model: root.pinModels; Item { ... } } }` — each pin is a 12px item positioned at `root.anchorPoint(modelData)`, with a small shadow circle, gradient red circle and highlight dot.
- `Item { id: pendingLayer; z: root.topZ() + 3; ... }` — a ring + dot at `root.anchorPoint(root.pendingAnchor)` while pending is non-null.
- No changes to the desk input mask; lines/pins remain click-through.
- Shape/pin bindings read live note item geometry through `anchorPoint` and re-evaluate on drag/size/rotation/scale changes; all these read `root.noteItems` which is reassigned when items are created/destroyed.

## Performance Notes

- Model cache avoids delegate recreation on text edits; swing timer runs only while `swingRunning`; static case has no per-frame work.
- During drag: one curve computation per affected link per geometry change; no save/notes rewrite until release. Spring integration per link per 30fps tick is a handful of arithmetic ops; `swingTick` invalidates path bindings only while active.
- Layers: 4 `ShapePath`s per link; `Shape` uses scene-graph geometry (no full-screen texture). Pins are tiny items.

## Validation Plan

- Offscreen JS/harness tests: catenary sample points (no NaN, endpoints exact, sag > 0 for L > d, straight for L <= d, vertical fallback), `pruneGraph` cascade invariants, link creation/delete helper behavior.
- `qmlformat -i`, `qmlformat -n`, `qmllint`, `git diff --check`.
- Runtime: rescan + widget disable/enable, `journalctl --user -u dms` clean; user visual check on unlocked desktop (creating pins/lines, deleting endpoints/orphans, dragging with sag/sway, material appearance, Esc/modes, no regression in edit/checkbox behavior).
- Preserve notes privacy: use backup/restore if touching notes.json in tests; never log content.

## Rollback

- Branch `feature/note-connections` at base `d25afdc`; changes stay uncommitted until the commit plan is confirmed. `git restore -- src/StickyNotes.qml README.md .trellis/spec/desktop-plugin/qml-conventions.md` returns to baseline; switching back to `main` leaves the feature isolated.
