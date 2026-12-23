# Auto-size detached notes and add Markdown render toggle

## Goal

Detached (peeled) sticky notes size themselves to fit their content; the desktop stack keeps its Dux-configured size. Any sticky note can be switched manually between plain-text source editing and rendered Markdown; clicking a rendered note enters source editing.

## Confirmed Facts

- The stack's size belongs to the Dux desktop widget host: `widgetWidth`/`widgetHeight` are injected bindings and Dux persists geometry; the stack sheet and editor fill that box (`src/StickyNotes.qml:18`, `:479`, `:644`). The plugin must not call `requestResize`.
- Detached notes persist `x`, `y`, `w`, `h`, `z`, `detached` in `notes.json`; missing `w`/`h` fall back to 240×240 (`src/StickyNotes.qml:52`, `:960`). The bottom-right drag resizes between 180×160 and the work area (`src/StickyNotes.qml:1134`).
- Placement and tear preview assume fixed `sheetWidth`/`sheetHeight` = 240 (`src/StickyNotes.qml:313`, `:332`, `:1205`).
- `DTextEdit` exposes `contentHeight` (internal TextEdit content height) and `textFormat`; the text wraps and scrolls (`DTextEdit.qml:17`, `:39`, `:88-130`).
- Qt 6.12 `TextEdit.MarkdownText` / `Text.MarkdownText` supports CommonMark + GitHub tables and task lists, headings, emphasis, strikethrough, inline code, lists, blockquotes, code blocks and links. Offscreen render verified in this session. Qt does not support typing Markdown formatting in WYSIWYG mode; source and rendered views must be separate modes.
- `notes.json` validation only requires `id`/`text`/`color`/`font` types and tolerates extra fields (`src/StickyNotes.qml:445`).

## Requirements

- R1: Detached notes auto-size both width and height from their content. Stack size stays exactly as configured in Dux.
- R2: Auto width = natural width of the longest line + horizontal text chrome, clamped to `[180, 420]` (further capped by the work area minus the clamp gap); past the cap the text wraps. Auto height = text height + vertical chrome, minimum 160, bounded by the work area so the editor scrolls when content exceeds it. Font family or font pixel-size changes recompute the size.
- R3: Remove the detached manual resize corner handle. Existing `w`/`h` values in `notes.json` are ignored and no longer written; the fields stay in the schema for backward compatibility.
- R4: Every note (stack and detached) supports Markdown rendering. Each note has a transient source/render view mode (not persisted). New notes start in source mode.
- R5: Provide an explicit toolbar toggle button and `Ctrl+M` for the source/render switch. In render mode the view is read-only and clicking anywhere on the rendered text enters source editing with focus. `Esc` exits editing back to render mode. Clicking rendered links does not navigate, and task checkboxes are not toggled in render mode (click = enter edit).
- R6: Switching views must not modify the saved text. While in render mode, `DTextEdit` is read-only. Auto-size is measured in the currently displayed form (source vs rendered), so a manual render toggle may change the note size once.
- R7: Detached placement (`detachAt`, `peelBeside`) and the tear preview use the computed auto size instead of the fixed 240 constant. Auto-size notes stay inside the work area.

## Acceptance Criteria

- [ ] A detached note with short text renders small; a long single line grows in width up to 420 then wraps and grows in height; deleting text shrinks it back; the note stays inside the work area; overflowing text scrolls inside the editor.
- [ ] Changing the note font or the plugin text-size setting recomputes the detached note size.
- [ ] An empty detached note keeps the minimum size and still shows its placeholder.
- [ ] Switching the stack's view or typing in it never changes the Dux-configured stack size.
- [ ] Both stack and detached notes render Markdown (headings, bold/italic/strikethrough, inline code, lists, blockquote, code block, table, task list, link) after toggling; toggling alone does not alter the stored text in `notes.json`.
- [ ] Clicking rendered text enters source edit with keyboard focus; typing works; `Esc` returns to render; the toggle button and `Ctrl+M` do the same switch; no focus loop and no QML warnings.
- [ ] Old `notes.json` files load without migration; existing detached notes are auto-sized; stored `w`/`h` are ignored.
- [ ] `qmlformat -n src/StickyNotes.qml` passes; after rescanning the plugin, `journalctl --user -u dms` shows no QML errors from Sticky Notes.

## Out Of Scope

- In-place WYSIWYG Markdown editing while typing.
- Stack auto-sizing / `requestResize`.
- Syntax-highlighted code blocks or a custom Markdown renderer beyond Qt's `MarkdownText`.
- Clickable links or interactive checkboxes in render mode.
- Screen-resolution-driven scaling.

## Key Decisions

- Detached notes are purely auto-sized; the manual resize handle is removed. Legend says old `w`/`h` fields remain in the file but are unused.
- Markdown rendering uses Qt's built-in `MarkdownText`; no new dependency.
- View mode is transient per note; not written into `notes.json`.
- Render mode is read-only; click enters edit; `Esc` / button / `Ctrl+M` switch back.
- UI text and code comments in the repo stay in English, matching the existing plugin.

## Risks / Deferred

- Width measurement must be accurate for CJK, proportional and monospace fonts and multi-line text; verify with a hidden measuring `Text` and real fonts.
- `textFormat` switching must not rewrite source text; guard with a syncing flag and verify against Qt's cached-text behavior.
- Click-to-edit focus ordering: switch the mode first, then give focus; use `Qt.callLater` if needed to avoid focus loops.

## Spec Basis

- No knowledge-base sub-repo (`starnet_knowledge` absent, no `.gitmodules` entries) and no `.trellis/spec/` before this task.
- Conventions taken from `AGENTS.md` (Dux widgets/Theme tokens, `qmlformat`, plugin rescan, privacy of notes data) and the existing `src/StickyNotes.qml`.
