# Technical Design

## Change Boundary

- Files changed: `src/StickyNotes.qml` (behavior), `README.md` (document the auto-size and render toggle).
- Files unchanged: `plugin.json`, `src/StickyNotesSettings.qml`, `notes.json` format, host Dux files.
- Not doing: stack resizing, WYSIWYG editing, custom Markdown renderer, link navigation, interactive checkboxes in render mode.

## Current Behavior To Change

- Detached `loose` items bound `width`/`height` to `note.w`/`note.h` and the corner `MouseArea` wrote them back; the render toggle plugs into the two editors (`editor`, `looseEditor`) and their key-forwarding helpers; `detachAt`/`peelBeside`/tear preview read the fixed `sheetWidth`/`sheetHeight`. Those are the replaced code paths.

## State Model

- Add `property var renderedNotes: ({})` on `root` (id → true map) and helpers `noteRendered(id)`, `setRendered(id, bool)`. Not persisted; delete cleanup optional.
- Source mode is the default (`!noteRendered(id)`).
- Render mode shows a separate read-only Markdown preview (`DFlickable` + `Text { textFormat: Text.MarkdownText }`) in place of the editor; the source editor remains `PlainText`, is set `readOnly: true` and `opacity: 0` while rendered so the source text is never round-tripped through Qt's Markdown serialization. Editor `textFormat` is never switched.
- `editing` is derived from active focus plus `!noteRendered(id)`; the hidden read-only editor retains focus when it already had it, so `Ctrl+M`/`Esc` forwarding still works in rendered mode.
- Syncing guard: the existing `syncing` pattern remains; `onTextEdited` is ignored while rendered, and mode switches never call `root.update`.

## Click-To-Edit And Focus

- The preview wraps the Markdown `Text` in a `DFlickable`; a transparent `MouseArea` inside the Flickable (above the text, below the top/bottom toolbar areas) handles clicks. This pattern was validated offscreen with Qt: click fires, wheel scrolling works, and Flickable drag steals the press so scrolling does not enter edit.
- `onClicked`: `root.setRendered(id, false)`, then `Qt.callLater(() => editor.forceActiveFocus())` (or `looseEditor`). The editor keeps its previous cursor position; clicking anywhere on the rendered area enters source editing.
- Render mode is read-only: links do not navigate and task checkboxes are not toggled; clicking anything enters edit. Checkboxes are edited in source as `- [x]`.
- `Esc` in `editorKeys` / `looseKeys`: `setRendered(id, true)` (if editing) and drop editor focus; in rendered mode Esc only drops focus.
- `Ctrl+M`: toggle in `editorKeys` (stack) and `looseKeys` (detached); keys are forwarded through the existing `keyForwardTargets`. Add a toggle `IconButton` to the top-band row of both the stack and detached sheets (`visibility` in source mode, `edit` in render mode; tooltip shows `Ctrl+M`), visible with the existing chrome rules.
- Focus order: switch rendered state first, then focus the editor via `Qt.callLater`; the editor is hidden by `opacity` (not `visible`), keeping focus and avoiding any readOnly/textFormat switch.

## Auto-Size

- Constants: `minDetachedWidth = 180`, `minDetachedHeight = 160`, `maxAutoWidth = 420`, `edgeGap = 6` (used by `clampToArea`); `maxDetachedWidth`/`maxDetachedHeight` clamp to the work area minus the gap.
- Per detached note, a hidden `Text` (`naturalMeasure`, `wrapMode: Text.NoWrap`, `font: looseEditor.font`, `textFormat` Markdown/Plain per the note's rendered state) measures the natural line width:
  - width = clamp(ceil(implicitWidth) + 2 * `looseEditor.horizontalPadding`, `minDetachedWidth`, `maxDetachedWidth`).
  - height (source mode) = clamp(`looseEditor.contentHeight` + `looseEditor.topPadding` + `looseEditor.bottomPadding` + `2 * band` + `Theme.spacingXS`, min..max), using the visible editor's own layout height.
  - height (rendered mode) = clamp(`loosePreviewText.implicitHeight` + the same vertical chrome, min..max), using the rendered preview's layout height.
- Root-level `activeNatural`/`activeWrapped` hidden `Text` items and `activeAutoWidth`/`activeAutoHeight` compute the pending peeled size for the active note (source or rendered) so `detachAt`/`peelBeside`/tear preview use the content size; they never touch `note.w`/`note.h`.
- In `loose`: `width`/`height` are derived bindings; the corner resize `MouseArea`, the `south_east` icon, `sizing` state and `rebind()`'s size bindings are removed; `rebind()` only restores x/y bindings after dragging.
- `x`/`y` bindings clamp with the computed width/height; growing notes stay inside the work area.
- Tear preview Sheet binds width/height to `root.activeAutoWidth`/`root.activeAutoHeight`; the tear drag clamp uses the same values.

## Verification Notes

- Offscreen harnesses confirmed: MouseArea inside Flickable click/wheel/drag behavior; readOnly TextEdit focus + key forwarding; opacity 0 focus retention; Qt 6.12 MarkdownText measurements (NoWrap `implicitWidth` / Wrap `implicitHeight`).
- Plugin rescan and widget disable/enable produced no QML errors; the locked session blocked screenshots until unlock, after which the user verified the behavior.

## Compatibility

- `notes.json` stays version 1; legacy `w`/`h` fields are ignored and never written. Rendered mode never writes to the note; only source editing (including `- [x]` checkboxes) changes text.

## Validation Plan

- Static: `qmlformat -n src/StickyNotes.qml` (format with `qmlformat -i`), `qmllint`, `git diff --check`.
- Runtime: `dms ipc call plugin-scan rescan stickyNotes` + `journalctl --user -u dms`; after unlock the user confirmed detached auto-size, stack size, Markdown preview, click-to-edit and Esc/Ctrl+M/button.
- Data/offscreen: demo `notes.json` restored byte-identically and never logged/committed; offscreen harness covered MarkdownText measurement, focus/readOnly and Flickable click/wheel/drag.

## Rollback

- Git baseline is `4f22f56` (`main`, clean, equals `origin/main`). Implementation is uncommitted until the commit step; any regression is reversible with `git restore` on the changed files (or returning to the baseline commit). Do not create/switch branches or run destructive Git commands without the user's explicit decision.
