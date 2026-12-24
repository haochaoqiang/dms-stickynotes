# Create endpoints with middle click and remove connect mode

## Goal

Replace the connect mode with direct middle-click endpoint creation/linking on detached notes, let pin clicks select/complete links in normal mode, and remove the top-band link button and mode overlay.

## Confirmed Facts

- Current code (commit `0f1bc75`, branch `feature/note-connections`): `deskMode` (`"" | "link"`), top-band `link` IconButton (checked tint), `toggleDeskMode`/`exitDeskMode`, `handleDeskClick` only works while `deskMode === "link"`, a mode `MouseArea` overlay per detached Sheet intercepts note-content clicks, pin MouseArea accepts left only (drag moves, double-click deletes, plain left click in link mode forwards to `handleDeskClick`), pins have a `DTooltipHost`.
- User decided: middle-click creates endpoints in pairs; pending endpoints stay transient (not written), exactly like the current connect flow; no standalone persisted zero-link pins. Do not change the data model/invariant.
- Qt 6.12 offscreen probes verified: an overlay Item with `TapHandler { acceptedButtons: Qt.MiddleButton }` above a MouseArea lets left clicks through, captures middle clicks with `eventPoint.position` relative to the overlay item, and does not override cursor. A `TapHandler` on the pin (above) receives middle clicks exclusively (overlay does not also fire); plain left clicks still reach the pin MouseArea. Flickable drag and wheel scrolling work under such an overlay.

## Requirements

- R1: Remove connect mode completely: root `deskMode`, `toggleDeskMode`, `exitDeskMode`, the top-band `link` button, and the mode `MouseArea` overlay. The top-band Row returns to stacks + eye; remove `IconButton.checked` if unused. Delete no longer mode-dependent; `pinModels`/`linkModels`/data unchanged.
- R2: A transparent per-note overlay Item (inside the detached Sheet, above content, below top band and bottom toolbar Row; `anchors.fill` with `topMargin: root.band`, `bottomMargin: root.band + Theme.spacingXS` matching content area) holds `TapHandler { acceptedButtons: Qt.MiddleButton }`. On `onTapped`, call `handleDeskClick(noteId, eventPoint.position.x, eventPoint.position.y + root.band, width, height)`. The overlay never intercepts left clicks, wheel, or flick/drag scrolling and does not set a cursor (preserves I-beam/checkbox pointing-hand).
- R3: Each pin Item also gets `TapHandler { acceptedButtons: Qt.MiddleButton }` that calls `handleDeskClick(noteId, u * width, v * height, width, height)` using the pin's anchor coords, so middle-clicking a pin reuses/selects it; the pin TapHandler exclusively receives middle clicks above the overlay (verified).
- R4: `handleDeskClick` works without any mode: if there is a pending anchor on the same note within 12px of the click, cancel pending; otherwise reuse an existing visible pin within 12px (`nearestAnchor` over `pinModels`) or create a transient pending descriptor at the clicked local point; if no pending set it as pending (and request keyboard focus to `deskKeyCatcher` so Esc works), else `commitLink(pending, target)` and clear pending. Self/duplicate rejects unchanged; pending is never persisted.
- R5: Pin plain left click (press/release without moving >4px) now always forwards to `handleDeskClick` at the anchor's local point (normal mode included), so clicking pin A then pin B connects them; clicking a pin while pending on the same point cancels; clicking pin A then a different point on another/same note completes (via the overlay middle click or pin click). Drag (>4px) still moves and commits once; double-click still deletes via `deleteAnchor` with the `handledDouble` guard; no drag triggers click/double-click.
- R6: Pending lifecycle: `pendingAnchor` is the only link-progress state. `cancelPendingAnchor()` clears `pendingAnchor` and any `dragAnchor`; `deskKeyCatcher` `focus: root.pendingAnchor !== null` and `Keys.onEscapePressed: root.cancelPendingAnchor()`; `editorKeys`/`looseKeys` Esc guard checks `root.pendingAnchor` only and calls `cancelPendingAnchor()`; middle-click or left-click on the pending point also cancels. Pending ring (pendingPin layer) stays as is.
- R7: Pin visuals/tooltip/cursor: keep 20x20 hit area, 12px dot; tooltip `Drag to move · Click to connect · Double-click to delete`; cursor pointing hand while hovering (click connects), closed hand while dragging; no mode-dependent cursor logic.
- R8: README and `.trellis/spec/desktop-plugin/qml-conventions.md` updated: no connect/delete modes, middle-click pairs, pin left-click connect, drag/double-click, transient pending, Esc; keep connection data/catenary/sway documentation.

## Acceptance Criteria

- [ ] No top-band link button; no `deskMode`/mode overlay; normal editing, rendered click-to-edit, checkbox toggling, wheel scrolling and flick scrolling on detached notes work unchanged.
- [ ] Middle-click on empty note content creates a pending endpoint ring; middle-click on another point/pin creates the endpoint if needed and completes the string, pending clears, repeatable; middle-click pending cancels; middle-click existing pin reuses it; no self/duplicate links; middle-click on stack notes/desktop unaffected.
- [ ] Left-clicking an existing pin selects it as pending; left-clicking another pin/point completes or cancels; drag moves the pin (strings/ring follow) with one save on release; double-click deletes the pin and cascades; no click action fires after a drag.
- [ ] Esc cancels pending (when desk/creator focused or editor focus guard active); no stale pending/pending ring after cancel/commit; pending never written to notes.json.
- [ ] `qmlformat -n`, `qmllint`, `git diff --check` pass; plugin rescan/re-enable journal clean; offscreen Node harness tests updated for no-mode `handleDeskClick`/`cancelPendingAnchor` plus drag/commit/prune/link/cascade; Qt 6.12 QML probes for overlay pass-through, pin middle precedence, Flickable scrolling pass; user verifies live.
- [ ] README/spec match behavior and data compatibility unchanged.

## Out Of Scope

- Persisted standalone pins (zero-link anchors) or relaxing `pruneGraph`/`pinModels` invariants.
- Right-click menus, Ctrl+click fallback, touchpad-specific gestures.
- Moving anchors across notes; undo for anchor moves/deletes.

## Key Decisions

- Middle-click overlay handled by a pointer `TapHandler` (not MouseArea) so left clicks/cursors/flick scrolling are untouched (verified in Qt 6.12).
- Pin taps for both left (on release, via existing MouseArea) and middle (TapHandler) route to the same `handleDeskClick`, sharing link logic.
- Keep pending transient until a link completes; no data/schema changes.
- Focus request to `deskKeyCatcher` only when a pending anchor is first set, to keep Esc reliable (same as previous mode entry; may blur an editor while pending, acceptable).

## Risks / Deferred

- Middle click discoverability and touchpads without a middle button; documented in README/tooltip. Can add Ctrl+left fallback later.
- TapHandler vs MouseArea event ordering verified in probes; full live check still required.
- Focus steal when creating pending while editing a note (accepted; Esc/ending pending releases focus).

## Spec Basis

- `.trellis/spec/desktop-plugin/index.md`, `.trellis/spec/desktop-plugin/qml-conventions.md`; branch `feature/note-connections`, base `main` at `d25afdc`; no knowledge-base sub-repo.
