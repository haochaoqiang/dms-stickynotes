# QML conventions and gotchas

Concrete rules learned while implementing auto-sizing and Markdown preview in this
plugin. Each rule names the function or property that carries the behavior; line
numbers are intentionally omitted.

## Dux desktop widget size is host-owned

**Rule**: the stack must never resize itself. `widgetWidth`/`widgetHeight` are
injected by Dux's `DesktopWidgetContent`, and the host persists geometry from its own
edit handles. The plugin only has a transient `requestResize(width, height)` that
sets a drag override and is not persisted; saved sizes come from Dux edit-mode drags.

**Why**: calling `requestResize` from the plugin fights the user's configured size and
grid snapping, and the override is lost after remount.

**Contract**: the stack (`src/StickyNotes.qml`) fills `parent`, derives `workArea` from
the probe surface and keeps its geometry in `hostGeometry`. Only **peeled (detached)
notes** auto-size.

## Notes data and privacy

**Rule**: `notes.json` holds personal data. Never log, copy into a commit, or include
its contents in screenshots. For UI testing, back up the file, write demo notes,
restore the original, and compare bytes.

**Compatibility**: version 1 validation only requires `id`, `text`, `color`, `font`
(strings). Extra fields are tolerated, and old readers keep unknown fields when
rewriting a note. Detached-note `w`/`h` fields are now legacy: the plugin neither
reads nor writes them; they stay in existing files untouched.

## Detached-note auto-sizing

**Rule** (`src/StickyNotes.qml`, `loose` delegate + root `activeAutoWidth` /
`activeAutoHeight`):

- width = `ceil(natural line width) + 2 * horizontalPadding`, clamped to
  `[minDetachedWidth=180, min(maxAutoWidth=420, workArea.width - 2 * edgeGap)]`;
- height = `text height + 2 * band + Theme.spacingXS + topPadding + bottomPadding`,
  clamped to `[minDetachedHeight=160, workArea.height - 2 * edgeGap]`;
- source-mode text height comes from `looseEditor.contentHeight`; rendered-mode height
  comes from the preview `TextEdit.contentHeight`;
- natural line width is measured by a hidden `Text` with `wrapMode: Text.NoWrap`,
  `font: looseEditor.font`, and the same `textFormat` as the current view mode.

**Why**: `DTextEdit.contentHeight` already reflects wrapped layout in the editor, while
a hidden `Text` is needed for natural (unwrapped) width and for rendered Markdown width.

**Do not** keep the old corner resize handler, write `w`/`h`, or let the placement code
use the old fixed 240 constants: `detachAt`, `peelBeside` and the tear preview use
`activeAutoWidth`/`activeAutoHeight` and `clampToArea` (with `edgeGap = 6`).

**Known behavior**: switching a note between source and rendered view can change its
size once because the two layouts differ; that is expected.

## Markdown rendering is a separate preview

**Rule**: keep the source `DTextEdit` in `TextEdit.PlainText`. Do not switch an
editable `DTextEdit` to `TextEdit.MarkdownText`; render with a separate preview
`TextEdit { textFormat: TextEdit.MarkdownText }` inside the `DFlickable`
(`stackPreviewArea` for the stack, `loosePreviewArea` for a peeled note).

**Preview must stay editable but unfocused**: Qt only toggles checkboxes when the
`TextEdit` is not `readOnly` (verified: `readOnly: true` ignores checkbox clicks), and
typing Markdown in WYSIWYG mode is unsupported. Set `activeFocusOnPress: false`,
`activeFocusOnTab: false`, `selectByMouse: false` and never call `forceActiveFocus()`
on the preview. Clicking a checkbox then toggles it without stealing focus; typing
cannot reach the rendered document.

**Cursor**: do not attach a cursor-shape `HoverHandler` to the preview `TextEdit`,
and **do** keep a no-op `onLinkHovered` handler on it. Qt's `TextEdit` only forwards
hover events to its text control when the `linkHovered` signal has a handler
(`QQuickTextEdit::hoverMoveEvent` checks `isLinkHoveredConnected()`); the control then
emits `markerHovered` for task-list markers, and `q_markerHovered` sets
`PointingHandCursor` over a checkbox and restores the default cursor when leaving
(`QQuickTextEditPrivate::updateMouseCursorShape`: I-beam for an editable non-readOnly
preview, arrow when readOnly and `selectByMouse` is false). Without the handler the
preview stays I-beam everywhere even after removing the HoverHandler. Normal text
keeps the I-beam cursor, which is appropriate because clicking it enters source
editing.

**Clickable checkboxes** (`taskStates`, `changedTaskIndex`, `toggleTaskAt`,
`syncStackPreview`, loose `syncPreview`):

- a `TapHandler` directly on the preview `TextEdit` fires for any click on the text;
  a `MouseArea` **behind** the `TextEdit` (declared first, inside the Flickable)
  handles clicks on blank space/padding and enters source edit;
- reading `TextEdit.text` in MarkdownText mode returns `toMarkdown()` output, which
  normalizes the document (adds trailing newlines, may reflow soft breaks). **Never**
  compare `previewText.text !== noteText` to detect a checkbox toggle;
- keep a `baselineStates` snapshot (`taskStates(previewText.text)`) updated on every
  preview sync; after a click use `changedTaskIndex(baselineStates, taskStates(text))`
  to detect whether a checkbox flipped; if so, update the note with
  `toggleTaskAt(originalSource, index)` so only that one `[ ]`/`[x]` character changes.
  If source/preview task-marker counts disagree, fall back to the preview's toggled
  Markdown text;
- sync preview text + baseline when rendered becomes true and whenever the note text
  changes while rendered (stack: `onActiveIdChanged`/`onActiveTextChanged`/
  `onActiveRenderedChanged`; loose: `onRenderedChanged`/`onNoteTextChanged`);
- no checkbox state change on tap → `setRendered(id, false)` then
  `Qt.callLater(() => editor.forceActiveFocus())` (do not force focus before the
  bindings update).

**Why**: a separate preview never touches the stored source. The baseline diff is
needed because Qt's Markdown text round-trip is lossy/normalizing; the targeted
`toggleTaskAt` then preserves the user's original formatting.

**Supported rendering**: Qt 6.12 `MarkdownText` covers CommonMark plus GitHub tables
and task lists (headings, emphasis, strikethrough, inline code, lists, blockquotes,
code blocks, links). Code blocks have no highlight box and block quotes have no rule —
that is Qt's built-in look; do not build a custom renderer for it.

## Source/render view state and focus

**Rule** (`src/StickyNotes.qml`, `renderedNotes`, `noteRendered`, `setRendered`,
`toggleStackRender`):

- view mode is a transient per-note map, never written to `notes.json`; default is
  source mode;
- render mode sets the source editor `readOnly: true` and `opacity: 0` instead of
  `visible: false`, so focus (and `Ctrl+M` forwarding through `keyForwardTargets`)
  survives the toggle; `editing` is `focused && !rendered`;
- the preview `TextEdit` sits on top of the click-to-edit `MouseArea` inside the
  `DFlickable`; a `TapHandler` on the Flickable's parent missed taps when the
  Flickable handled the press (verified on Qt 5.15), while a `TapHandler` on the
  `TextEdit` itself fires for checkbox and text clicks (verified together with
  behind-`MouseArea` click, wheel and drag-flick scrolling);
- `Esc` returns to render mode and drops focus; in render mode `Esc` only drops focus;
- `onTextEdited` is ignored while rendered; programmatic text sync keeps the existing
  `syncing` guard;
- links do not navigate in rendered mode (click enters edit); task checkboxes are the
  exception and toggle without entering edit.

**Do not** auto-switch modes on focus loss: the desk layer's keyboard focus is
on-demand (and drops to `None` during screenshots), which would flip views
unexpectedly. Toggling is explicit (button / `Ctrl+M`), entering edit is clicking the
preview, and leaving edit is `Esc`.

## Tooling and verification

- Format: `qmlformat -i src/StickyNotes.qml`; parse check:
  `qmlformat -n src/StickyNotes.qml >/dev/null`.
- Reload: `dms ipc call plugin-scan rescan stickyNotes`; force a real remount with
  `dms ipc call desktopWidget disable <instanceId>` then `enable <instanceId>` if
  needed. Check `journalctl --user -u dms` for `qml:` errors.
- New QML files require restarting the DMS shell (`systemctl --user restart dms`) —
  Dux caches plugin folders (per `AGENTS.md`).
- Offscreen checks used here: Qt 5.15 `qmltestrunner` (Flickable/MouseArea click,
  wheel, drag; readOnly focus + `Ctrl+M`; `opacity: 0` focus retention; MarkdownText
  `TextEdit` checkbox clicks: an unfocused editable `TextEdit` with
  `activeFocusOnPress: false` toggles checkboxes without taking focus, `TapHandler`
  fires, a behind `MouseArea` catches blank-space clicks, and `readOnly: true`
  disables checkbox clicks; `TextEdit.text` round-trip normalization confirmed) and
  Qt 6.12 `qml6` with `QT_QPA_PLATFORM=offscreen` (MarkdownText `implicitWidth` /
  `implicitHeight`, auto-size binding chain without loops). Run with
  `QT_FORCE_STDERR_LOGGING=1` so `console.log` appears.
- Locked desktop: `dms screenshot output ...` captures the lock screen only. Verify
  interactive behavior after unlocking instead of claiming a screenshot proves it.
