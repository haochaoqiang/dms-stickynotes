# Technical Design

## Change Boundary

- Files changed: `src/StickyNotes.qml` (preview + helpers), `README.md` (checkbox click behavior), `.trellis/spec/desktop-plugin/qml-conventions.md` (document the trick).
- Files unchanged: `plugin.json`, `src/StickyNotesSettings.qml`, `notes.json` schema, host Dux files.
- Not doing: link clicks, editing in rendered mode, custom Markdown renderer.

## Helpers (root)

- `taskStates(text)`: regex `^[ \t]*[-*+][ \t]+\[([ xX])\]` with `gm`; returns an array of booleans (space → false, x/X → true).
- `changedTaskIndex(before, after)`: returns the single differing index when both arrays have the same length and one entry differs; otherwise `-1` (length mismatch → `-1`).
- `toggleTaskAt(text, index)`: `String.replace` over the same marker regex; flips only the `index`-th task marker in the **original source** (space ↔ x), preserving every other character.

## Preview Component

For both stack and detached previews, replace the `Text` with a `TextEdit`:

- `textFormat: TextEdit.MarkdownText`, `wrapMode: TextEdit.Wrap`, same font/color/width/x/y as before;
- `activeFocusOnPress: false`, `activeFocusOnTab: false`, `selectByMouse: false` (never focus, never type);
- a `TapHandler` directly on the TextEdit (TapHandler on the Flickable's parent missed taps when the Flickable handled the press in the previous task; here TapHandler is on the TextEdit itself, verified in the prototype);
- a `HoverHandler { cursorShape: Qt.IBeamCursor }` for pointer feel.

Inside the `DFlickable`, keep the existing click-to-edit `MouseArea` **behind** the TextEdit (declared first, anchors fill parent) so clicks on blank space/padding enter editing; the TextEdit sits on top and receives clicks on text/checkboxes. Wheel scrolling and drag-flick still go through the Flickable (prototype verified both with the TextEdit present).

## Click Handling

On the TextEdit's `TapHandler.onTapped`, use `Qt.callLater`:

1. `states = taskStates(previewText.text)` (after any checkbox toggle has been applied by Qt);
2. `idx = changedTaskIndex(previewText.baselineStates, states)`;
3. if `idx >= 0`:
   - `sourceStates = taskStates(noteText)`;
   - if `sourceStates.length === previewText.baselineStates.length`, update the note with `toggleTaskAt(noteText, idx)` (targeted; keeps original formatting);
   - otherwise fall back to updating the note with `previewText.text` (normalized toggled Markdown);
   - stay in rendered mode; the normal note-change handler re-syncs both the source editor and the preview text/baseline;
4. else (no checkbox state change): `setRendered(id, false)` then `Qt.callLater(() => editor.forceActiveFocus())`.

`baselineStates` is a property on each preview TextEdit. A sync function (`syncStackPreview()` / local `syncPreview()` in the loose delegate) sets the preview text from the note text, then records `taskStates(previewText.text)` as the baseline. Sync points:

- Stack: `onActiveIdChanged` (when rendered), `onActiveTextChanged` (when rendered), `onActiveRenderedChanged` when it becomes true.
- Detached: `onRenderedChanged` when it becomes true, and `onNoteTextChanged` when rendered.

The source `DTextEdit`/`looseEditor` keeps its existing `opacity`/`readOnly`/`syncing` handling. No `textChanged` handler on the preview is needed.

## Auto-Size

- In the loose `height` binding and both preview Flickable `contentHeight` bindings, replace the old `implicitHeight` preview text reference with `contentHeight` of the preview `TextEdit` (plus the existing paddings).
- Everything else in auto-size (width measurement by `naturalMeasure`, source height by `looseEditor.contentHeight`, work-area clamp) stays unchanged.

## Compatibility

- `notes.json` is unchanged; tabbing/typing remains blocked in render mode; the stored source is preserved on checkbox toggle except the single marker flip.
- The previous view-mode contract (transient `renderedNotes`, `Esc`/`Ctrl+M`/button, click outside checkbox → edit) is preserved.

## Validation

- Offscreen prototype (Qt 5.15 `qmltestrunner`) confirmed the core mechanics:
  - TextEdit MarkdownText inside Flickable: checkbox click toggles + `TapHandler` fires + no focus; non-checkbox click has no text change + TapHandler fires; wheel and drag scroll work without toggling text.
  - `readOnly: true` disables checkbox toggling (so the preview must stay editable-but-unfocused).
  - `TextEdit.text` normalization (`toMarkdown`) confirmed: e.g. plain text gains trailing blank line, single newline can collapse — hence the baseline state-diff design.
- Static: `qmlformat -n src/StickyNotes.qml`, `qmllint`, `git diff --check`.
- Runtime: rescan + widget disable/enable + `journalctl --user -u dms`; visual/manual check on the unlocked desktop.

## Rollback

- Git baseline is `dc4d7fb` (`main`, clean before this task). Implementation stays uncommitted until the commit plan is confirmed; `git restore -- src/StickyNotes.qml README.md .trellis/spec/desktop-plugin/qml-conventions.md` returns to baseline.
