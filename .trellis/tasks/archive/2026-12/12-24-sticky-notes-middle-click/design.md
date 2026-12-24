# Technical Design

## Change Boundary

- Files: `src/StickyNotes.qml`, `README.md`, `.trellis/spec/desktop-plugin/qml-conventions.md`.
- No data/schema change, no new imports/libraries. Top band returns to `stacks` + eye buttons.

## Removed Mode Machinery

- Remove root `deskMode`, `toggleDeskMode`, `exitDeskMode`.
- Remove the top-band `link` `IconButton` and the `IconButton.checked` property/opacity branch (no other checked user).
- Remove `modeOverlay` MouseArea; replace with the middle-click overlay described below.
- `handleDeskClick` drops the `deskMode !== "link"` guard (validates only `!w || !h`).
- `editorKeys` (stack) and `looseKeys` Esc guards become:
  ```js
  if (root.pendingAnchor) {
      root.cancelPendingAnchor();
      event.accepted = true;
      return;
  }
  ```
- `deskKeyCatcher`: `focus: root.pendingAnchor !== null`, `Keys.onEscapePressed: root.cancelPendingAnchor()`.

## Pending State & Focus

- Add `cancelPendingAnchor()`: no-op if both `pendingAnchor` and `dragAnchor` are null; otherwise clear `pendingAnchor` and `dragAnchor` (keeps previous exit behavior for any in-flight drag).
- In `handleDeskClick`, when there is no pending anchor and we set `pendingAnchor = target`, schedule focus:
  ```js
  pendingAnchor = target;
  Qt.callLater(() => {
      if (root.pendingAnchor)
          deskKeyCatcher.forceActiveFocus();
  });
  return;
  ```
  This matches the old mode-entry Esc support; pending commits/cancels clear `pendingAnchor`, making `deskKeyCatcher.focus` false again. `Qt.callLater` guard avoids focusing after a rapid cancel/commit.
- `commitLink`, `deleteAnchor`, drag functions unchanged (pending cleared on commit / matching delete; drag commit updates pending coords).

## Middle-Click Input

Per detached `loose` Sheet, replace `modeOverlay` with an invisible overlay Item placed after `looseKeys` and before the bottom toolbar Row:

```qml
Item {
    id: middleOverlay
    anchors {
        fill: parent
        topMargin: root.band
        bottomMargin: root.band + Theme.spacingXS
    }
    TapHandler {
        acceptedButtons: Qt.MiddleButton
        onTapped: (point) => {
            root.handleDeskClick(loose.modelData, point.position.x, point.position.y + root.band, loose.width, loose.height);
        }
    }
}
```

- A plain Item + TapHandler does not accept left clicks, does not set a cursor, and does not block wheel/flick scrolling (verified in Qt 6.12 offscreen: left click reached a MouseArea below, middle click gave `eventPoint.position` relative to the overlay item, Flickable drag/wheel still scrolled).
- `topMargin: root.band` matches the content area; `bottomMargin: root.band + Theme.spacingXS` matches the editor/preview bottom margin, so middle-clicks on top band or bottom toolbar do not create endpoints. Add `root.band` to y to convert overlay-local y to note-local y.
- Per-pin `TapHandler { acceptedButtons: Qt.MiddleButton }` inside the pin Item calls `handleDeskClick(noteId, modelData.u * width, modelData.v * height, width, height)` using the pin's own anchor point. Verified in Qt 6.12: when middle-clicking the pin, only the pin TapHandler fires (overlay does not double-fire); left clicks still reach the pin MouseArea; middle clicks elsewhere on note content fire the overlay once.

## Pin Left-Click / Drag / Double-Click

- `pinMouse.onReleased`: after the `handledDouble` and `moved` guards, always (no `deskMode` check) forward a plain click:
  ```js
  const item = root.noteItems[pin.modelData.noteId];
  if (item)
      root.handleDeskClick(pin.modelData.noteId, pin.modelData.u * item.width, pin.modelData.v * item.height, item.width, item.height);
  ```
  This makes pin A then pin B connect in normal mode; clicking the pending pin cancels; duplicate/self checks unchanged.
- `pinMouse.cursorShape`: closed hand while this pin is `dragAnchor.id`, otherwise pointing hand. Tooltip: `Drag to move · Click to connect · Double-click to delete`.
- Existing 4px drag threshold, `commitAnchorDrag` on release, `onCanceled` cancel, `onDoubleClicked` → `deleteAnchor` + `handledDouble` guard stay unchanged.

## Data / Behaviour

- Pending endpoint remains a transient JS descriptor (`pendingAnchor`), rendered by `pendingPin`; never persisted. Data invariant (every persisted anchor has >=1 link) and `pruneGraph`/`pinModels` stay as-is.
- `handleDeskClick` behavior (no mode):
  1. `!w || !h` → return;
  2. if pending on same note within 12px local → `pendingAnchor = null` (cancel) and return;
  3. `hit = nearestAnchor(noteId, x, y, w, h)` over visible `pinModels`; target = existing pin descriptor or a transient `{id:"", noteId, u, v}`;
  4. no pending → set pending + focus request; else `commitLink(pending, target)` (clears pending, writes link once).
- Middle-clicking an existing pin: pin TapHandler routes at anchor point → step 2 cancels if it was pending, or step 3 finds it and sets/commits; same semantics as clicking that point in the old mode.
- Middle-click while no detached notes/pins: overlay only exists per detached note; desktop and stack are unaffected.
- No mode overlay blocks editing/checkbox/preview clicks; normal interactions stay immediate.

## Validation

- Qt 6.12 offscreen probes: `TapHandler` overlay pass-through for left clicks, middle event position with top margin offset, pin TapHandler precedence (no double handling), Flickable drag + wheel under overlay.
- Node harness extracted from actual QML JS: existing catenary/prune/link/drag/commit/delete tests adjusted for no `deskMode`; `cancelPendingAnchor` clears pending and dragAnchor; `handleDeskClick` works with no mode; cancel pending on same point; existing drag/commit/pending update tests; delete cascade unchanged.
- Static: `qmlformat -i/-n`, `qmllint`, `git diff --check`; plugin rescan + widget disable/enable; journal clean; demo notes (anchors/links) smoke test with backup/restore byte check.
- Live check by user: middle-click pairs, pin left-click connect, drag/double-click, Esc cancel, editing/checkbox/flick scrolling unaffected, no link button in top band.

## Rollback

- Branch `feature/note-connections`; changes uncommitted until confirmed; `git restore -- src/StickyNotes.qml README.md .trellis/spec/desktop-plugin/qml-conventions.md` reverts the working tree to commit `0f1bc75` (pushed to fork).
