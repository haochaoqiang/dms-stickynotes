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
  comes from the preview `Text.implicitHeight`;
- natural line width is measured by a hidden `Text` with `wrapMode: Text.NoWrap`,
  `font: looseEditor.font`, and the same `textFormat` as the current view mode.

**Why**: `DTextEdit.contentHeight` already reflects wrapped layout in the editor, while
a hidden `Text` is needed for natural (unwrapped) width and for rendered Markdown width.

**Do not** keep the old corner resize handler, write `w`/`h`, or let the placement code
use the old fixed 240 constants: `detachAt`, `peelBeside` and the tear preview use
`activeAutoWidth`/`activeAutoHeight` and `clampToArea` (with `edgeGap = 6`).

**Known behavior**: switching a note between source and rendered view can change its
size once because the two layouts differ; that is expected.

## Markdown rendering is a separate read-only preview

**Rule**: keep the source `DTextEdit` in `TextEdit.PlainText`. Do not switch an
editable `TextEdit` to `TextEdit.MarkdownText`; render with a separate read-only
`DFlickable` + `Text { textFormat: Text.MarkdownText }` layer (`stackPreviewArea` for
the stack, `loosePreviewArea` for a peeled note).

**Why**: Qt explicitly does not support typing Markdown formatting in WYSIWYG mode,
and switching `textFormat` goes through `toMarkdown()`, which can normalize the source
text. A separate preview never touches the stored text.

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
- the preview is click-to-edit with a `MouseArea` **inside** the `DFlickable`; a
  `TapHandler` on the Flickable's parent missed taps when the Flickable handled the
  press (verified on Qt 5.15). MouseArea-inside-Flickable keeps click, wheel scrolling
  and drag-flick all working (drag does not emit `clicked`);
- click handler: `setRendered(id, false)` then
  `Qt.callLater(() => editor.forceActiveFocus())`; do not force focus before the
  bindings update;
- `Esc` returns to render mode and drops focus; in render mode `Esc` only drops focus;
- `onTextEdited` is ignored while rendered; programmatic text sync keeps the existing
  `syncing` guard;
- rendered view is read-only: links do not navigate and task checkboxes are not
  toggled (click enters edit; edit `- [x]` in source).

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
  wheel, drag; readOnly focus + `Ctrl+M`; `opacity: 0` focus retention) and Qt 6.12
  `qml6` with `QT_QPA_PLATFORM=offscreen` (MarkdownText `implicitWidth` /
  `implicitHeight`, auto-size binding chain without loops). Run with
  `QT_FORCE_STDERR_LOGGING=1` so `console.log` appears.
- Locked desktop: `dms screenshot output ...` captures the lock screen only. Verify
  interactive behavior after unlocking instead of claiming a screenshot proves it.
