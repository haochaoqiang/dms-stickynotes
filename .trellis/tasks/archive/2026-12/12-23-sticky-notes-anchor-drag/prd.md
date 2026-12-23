# Drag anchors and double-click to delete endpoints

## Goal

Make connection pins draggable on their note and delete an endpoint (with its strings and orphan pins) by double-clicking it; remove the separate delete-endpoint mode.

## Confirmed Facts

- Connections are implemented on `feature/note-connections` (uncommitted): per-note `anchors` (`{id,u,v}`, normalised) / `links` (`{id,from,to,length}`); `anchorPoint(anchor)` maps normalised coords through live note `x/y/width/height/rotation/scale`; pins are `pinModels` drawn in `pinLayer` (12px items, non-interactive); `nearestAnchor` searches visible `pinModels`; `deleteAnchor(anchorId)` removes an anchor, all links referencing it, and prunes zero-degree anchors; `toggleDeskMode` / `exitDeskMode` / `handleDeskClick` implement connect and delete-endpoint modes; the top band on detached notes has `link` and `link_off` buttons.
- Source/rendered view and auto-size change note dimensions, so normalised anchors drift from the intended content position; dragging a pin lets the user fix it. A pin at `u/v` in [0,1] remains inside the note rect, which is covered by the desk input mask.
- MouseArea double-click semantics (Qt source + probe): first click emits pressed/released/clicked; second press emits doubleClicked; second release emits released but not clicked when a doubleClicked handler is connected. A double-click guard flag is needed in `onReleased`.

## Requirements

- R1: Visible pins become interactive: a 20x20 hit area per pin around the 12px visual dot. Drag (press then move >~4px) moves the anchor; a press-release without movement is a click. A drag never triggers single-click behavior or double-click deletion.
- R2: Drag mapping: pointer position is mapped into the anchor's note-local coordinates via `mapToItem(noteItem, ...)`, divided by the live note width/height and clamped to `[0,1]`; rotation/tilt and scale are handled by the item mapping. While dragging, a transient `dragAnchor` (`{id,noteId,u,v}`) overrides `anchorPoint(anchor)` for that id, so pins, strings, pending highlight ring and sway continue to follow live. No notes write happens during movement.
- R3: On release after a drag, commit once: write rounded `u/v` (4 decimals) into the anchor in a cloned notes array, update `pendingAnchor` coordinates if it referenced that anchor, clear `dragAnchor`, `saveTimer.restart()`. If the pointer didn't move, no write.
- R4: Double-click a pin: delete that endpoint through the existing `deleteAnchor(anchorId)` (removes its links across notes and cascades to any anchor left with zero links), clear pending/drag state if matching. Works in normal and connect modes; in connect mode the first click of a double-click may still perform the normal single-click action before deletion, which is acceptable (final state is endpoint + all its links removed). If the delegate is destroyed before the second release, nothing else happens; a `handledDouble` guard prevents the second release from running single-click logic.
- R5: Single click on a pin: normal mode no-op (no edit); connect mode behaves like clicking that point in `handleDeskClick` (select existing/cancel pending/complete link). Clicking near (not on) a pin in connect mode still goes through the note `modeOverlay` + `nearestAnchor`.
- R6: Remove the separate delete-endpoint mode: remove the top-band `link_off` button, `deleteAnchor` mode branch in `handleDeskClick`, delete-mode cursor logic in `modeOverlay`, and delete-mode references in README/spec. `deskMode` is effectively `"" | "link"`; `Esc` still exits link mode and clears pending; `deleteAnchor` remains for double-click.
- R7: Pin hover tooltip: `Drag to move · Double-click to delete` via Dux `DTooltipHost`; cursor open-hand (normal) / pointing-hand (link mode) / closed-hand while dragging. Pin visual dot stays 12px centered in the 20px hit item.
- R8: Data format unchanged (same `anchors`/`links` fields, version 1). No new dependency. Performance only affects drag/click; no per-move disk writes; at most a few Shape/pin bindings re-evaluate during drag.

## Acceptance Criteria

- [ ] Hovering a pin shows a draggable cursor + tooltip; dragging it moves the dot, all connected strings and the pending ring smoothly; releasing updates the stored `u/v` and persists once; dragging to/cross the note edge clamps to the edge; Esc/leave doesn't leave a stale override.
- [ ] A plain click on a pin in connect mode behaves as before; a click in normal mode doesn't edit the note text; a drag doesn't fire click/double-click; a double-click on a pin removes that pin, its strings and orphan pins (cascade), with no stray second-release click action.
- [ ] Delete-endpoint mode UI is gone (no link_off button / no delete mode state); connect mode + Esc still work; README/spec match.
- [ ] `qmlformat -n`, `qmllint`, `git diff --check` pass; plugin rescan/re-enable clean in journal.
- [ ] Offscreen Node harness (extracted JS helpers) verifies drag override mapping, commit rounding/notes update/pending update, and delete cascade remains intact.
- [ ] User verifies drag + double-click in the live desktop.

## Out Of Scope

- Cross-note anchor drag (moving an endpoint to another note by dragging onto it) — anchors stay on their own note.
- Undo for anchor moves/deletes; content-coordinate anchoring so pins follow text across view-mode changes.
- Dragging strings themselves or adding a new pin by dragging; multiple select; confirm dialog on delete.

## Key Decisions

- Pin interaction lives in the pin delegate's MouseArea (always above note content); clicks are forwarded to `handleDeskClick` in connect mode so overlay/pin behavior stays consistent.
- Use a transient `dragAnchor` override in `anchorPoint` rather than updating notes on each move; commit once on release.
- Keep the existing `deleteAnchor` cascade and reuse it for double-click; the separate delete mode is removed.
- Accept the first-click side effect of double-click in connect mode (immediate single click, then delete); no artificial click delay.

## Risks / Deferred

- MouseArea double-click second-release ordering; guarded with `handledDouble`. Also the pin delegate can be destroyed during `onDoubleClicked` after notes update; handlers check model validity/guard.
- 20px pin hit area blocks a small region of note text from editing in normal mode (acceptable).
- No undo for accidental double-click deletion; user can recreate the pin and re-link.

## Spec Basis

- `.trellis/spec/desktop-plugin/index.md`, `.trellis/spec/desktop-plugin/qml-conventions.md` (note-connections section updated with anchor dragging/double-click and removal of delete mode); no knowledge-base sub-repo. Current branch `feature/note-connections`, base `main` at `d25afdc`.
