# Technical Design

## Change Boundary

- Files: `src/StickyNotes.qml` (pin interaction, drag override, delete-mode removal), `README.md`, `.trellis/spec/desktop-plugin/qml-conventions.md`.
- Unchanged: data schema, `notes.json` version, stack geometry, other dependencies. No new imports/libraries.

## State & Helpers

- Add root `property var dragAnchor: null` (transient). `anchorPoint(anchor)` resolves the anchor id (`anchor.id || anchor.anchorId`) and, when `dragAnchor` matches, uses `dragAnchor.u/v` instead of `anchor.u/v` for the local-to-desk transform. Reading `dragAnchor` in that function keeps pin/string bindings reactive during dragging.
- `startAnchorDrag(anchorId, noteId, u, v)`: sets `dragAnchor = {id, noteId, u:clamp01(u), v:clamp01(v)}` (new object each move to notify bindings).
- `cancelAnchorDrag()`: `dragAnchor = null`.
- `commitAnchorDrag()`: take `dragAnchor`, clear it, clone notes (`cloneGraphNotes`), find the anchor by id across notes, compute rounded u/v (4 decimals); if changed, set, `notes = next`, `saveTimer.restart()`, and if `pendingAnchor && pendingAnchor.id === dragged.id` update `pendingAnchor` to the rounded `{id, noteId, u, v}`. No change → no notes write.
- `anchorPoint` existing geometry math otherwise unchanged (scale then rotation around item centre).
- `deleteAnchor` also clears `dragAnchor` if it points at the deleted anchor; `toggleDeskMode`/`exitDeskMode` clear `dragAnchor` along with `pendingAnchor`.

## Pin Delegate (desktop `pinLayer`)

Restructure the pin item from 12x12 to 20x20 hit area while keeping a 12px visual dot centered (shadow/dot/highlight positions adjusted x/y by +4):

- `required property var modelData`, `pt: root.anchorPoint(modelData)`, `x/y: pt ± width/2` (hide offscreen when pt null).
- Child `MouseArea { id: pinMouse; anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.LeftButton; ... }`
  - `property point pressPoint` (note-local), `property bool moved`, `property bool handledDouble`.
  - `cursorShape`: closed hand while this pin is the `dragAnchor`; pointing hand in link mode; open hand otherwise.
  - `onPressed(mouse)`: if the note item exists, `pressPoint = mapToItem(noteItem, mouse.x, mouse.y)`; `moved = false; handledDouble = false`.
  - `onPositionChanged(mouse)`: only while `pressed`; map pointer to note-local via the note item; if not moved and distance > 4 px, set `moved = true`; then call `root.startAnchorDrag(modelData.id, modelData.noteId, p.x / item.width, p.y / item.height)`.
  - `onReleased(mouse)`: if `handledDouble` → reset and return; if `moved` → `root.commitAnchorDrag()`; reset `moved = false`; return; otherwise (plain click) → if `root.deskMode === "link"`, call `root.handleDeskClick(noteId, modelData.u * item.width, modelData.v * item.height, item.width, item.height)`; in normal mode do nothing. (Note: use the anchor's own current local point; this is the pin the user clicked.)
  - `onDoubleClicked(mouse)`: if `moved` return; `handledDouble = true`; `root.deleteAnchor(modelData.id)`. (First click's `onReleased` already ran single-click logic; the second release is ignored via `handledDouble` or the delegate is destroyed by the model refresh.)
  - `onCanceled`: `root.cancelAnchorDrag()` (revert transient override).
- `DTooltipHost { text: "Drag to move · Double-click to delete"; target: pin; hoverArea: pinMouse }` (same pattern as `IconButton`).

Drag/click ordering (verified from Qt 6.12 QQuickMouseArea source): first click emits pressed/released/clicked; second press emits doubleClicked (and does not emit pressed); second release emits released but not clicked when a doubleClicked handler is connected. The `handledDouble` guard covers that second release.

## Remove Delete-Endpoint Mode

- Top-band Row on detached notes: remove the `link_off` `IconButton`; keep `link` with checked tint (IconButton.checked remains).
- `handleDeskClick`: keep only connect-mode logic (click point normalisation, pending hit cancel within 12px, `nearestAnchor` on visible pinModels, create/select pending, `commitLink`). Remove the `deleteAnchor` branch.
- `modeOverlay`: `visible: root.deskMode === "link"`, `cursorShape: Qt.CrossCursor`, drop `nearAnchor` property and its `onPositionChanged`/`onExited`. Overlay remains below the top band and bottom toolbar row; clicks on empty note content in link mode still go to `handleDeskClick`.
- `deleteAnchor` stays as the cascade implementation for double-click; it still clears pending if needed.
- Esc handling unchanged (`deskKeyCatcher`, `editorKeys`/`looseKeys` guards) exits link mode and clears pending/drag.

## Click Consistency

- Pin MouseArea is above the note content/overlay; clicks on the pin no longer reach `modeOverlay`. In link mode the pin handler forwards the click at the anchor's local position to `handleDeskClick`, which uses `nearestAnchor` over visible `pinModels` → same select/cancel/connect behavior. Elsewhere in the note, `modeOverlay` remains the click target.
- Normal mode: pin hit area consumes clicks (no edit) — acceptable 20px zone; drag moves the anchor.
- `nearestAnchor` stays based on visible `pinModels`; no hit on dormant/hidden anchors.

## Compatibility & Performance

- No schema change; `anchors.u/v` still normalised; rounding only on drag release.
- During drag: only transient `dragAnchor` reassignment + binding re-evaluation of affected pins/strings; no notes array change, no `refreshLinkModels`, no save. On release: one notes clone/assign, one debounced save, model refresh once (u/v are part of the model signature, so shapes may rebuild once — acceptable for typical link counts).
- No new library (`QtQuick.Shapes` already used).

## Validation

- Offscreen Node harness (extracted JS helpers): existing note-connections tests + new cases:
  - `anchorPoint` with `dragAnchor` override uses dragged u/v; clearing restores.
  - `commitAnchorDrag` writes rounded u/v to the right anchor, leaves other anchors/links untouched, updates matching `pendingAnchor`, persists once (saveTimer stub), does not create duplicate notes.
  - `deleteAnchor` cascade unchanged; `handleDeskClick` no longer deletes in any mode.
- Qt 6.12 offscreen QML probe for MouseArea double-click signal order (source-verified); static qmlformat/qmllint/diff check; plugin rescan/widget re-enable journal clean; user live test (drag pin, tooltip/cursor, double-click delete, connect mode click behavior, no delete-mode button).
- Avoid touching user notes; if demo data is needed use backup/restore with byte check.

## Rollback

- Branch `feature/note-connections` (base `main` `d25afdc`); uncommitted; `git restore -- src/StickyNotes.qml README.md .trellis/spec/desktop-plugin/qml-conventions.md` reverts to pre-feature state (note: this also reverts the earlier note-connections changes if uncommitted).
