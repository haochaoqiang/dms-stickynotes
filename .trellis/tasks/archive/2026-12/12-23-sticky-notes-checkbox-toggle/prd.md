# Toggle checkboxes in rendered notes

## Goal

Make GitHub-style task-list checkboxes in the rendered Markdown preview clickable. Clicking a checkbox flips the matching `[ ]` / `[x]` marker in the original source and stays in rendered mode; clicking anywhere else on the note still enters source editing. The stack keeps its Dux-configured size.

## Confirmed Facts

- Rendered previews currently use a read-only `Text { textFormat: Text.MarkdownText }` under a `MouseArea` (`stackPreviewArea`, `loosePreviewArea` in `src/StickyNotes.qml`), so checkboxes only render and every click enters edit.
- Qt `TextEdit` in `TextEdit.MarkdownText` mode makes task-list checkboxes interactively clickable (Qt docs); verified in an offscreen Qt 5.15 prototype: with `activeFocusOnPress: false`, `selectByMouse: false` inside a Flickable, clicking a checkbox toggles `- [ ]` ↔ `- [x]` without taking focus, while `TapHandler` fires, clicks elsewhere do not change text, and wheel/drag scrolling still work.
- Reading `TextEdit.text` in MarkdownText mode runs `toMarkdown()`, which normalizes the document (adds trailing newlines, may reflow soft breaks). Raw text comparison is therefore not a reliable "checkbox was toggled" signal.
- The previous task (`dc4d7fb`) established the view-mode model: transient `renderedNotes` map, source `DTextEdit` hidden with `opacity: 0` + `readOnly` while rendered, `Esc`/`Ctrl+M`/top-band toggle, auto-size for detached notes.

## Requirements

- R1: Render previews (stack `stackPreviewArea` and detached `loosePreviewArea`) use a `TextEdit` in MarkdownText mode so checkboxes are interactive. The preview must never take keyboard focus (`activeFocusOnPress: false`, `activeFocusOnTab: false`, `selectByMouse: false`), so typing cannot modify rendered Markdown.
- R2: Clicking a checkbox toggles the preview and writes back a targeted change to the original note source: flip only the corresponding `[ ]`/`[x]` character, preserving all other source characters. Do not overwrite the note with the normalized `toMarkdown()` output when the source/preview task-marker lists line up.
- R3: Clicking non-checkbox text or blank preview space enters source editing and focuses the source editor (existing behavior). `Esc`, `Ctrl+M` and the top-band toggle behave as before.
- R4: Keep the preview text and a baseline task-state snapshot in sync when entering render mode or when the note text changes. Compare post-click task states against that baseline to decide between "checkbox toggled" and "enter edit".
- R5: Detached-note auto-size height in rendered mode uses the preview `TextEdit.contentHeight` (plus chrome) instead of the old `Text.implicitHeight`; auto-sizing behavior otherwise unchanged.
- R6: Both stack and detached notes support this; rendered links remain non-navigating; the stack never resizes itself.

## Acceptance Criteria

- [ ] In a rendered stack note and a rendered detached note, clicking a `- [ ]` checkbox changes it to `- [x]` and persists via the normal debounced save; clicking again flips it back.
- [ ] Only the clicked task marker changes in the stored source; all other characters (formatting, spacing, newlines) stay byte-identical.
- [ ] Clicking rendered text outside a checkbox enters source editing with focus; clicking blank preview area does the same; no text is changed by those clicks.
- [ ] A rendered preview never gains keyboard focus and typing in rendered mode cannot change the note.
- [ ] `Esc` / toggle button / `Ctrl+M` still switch modes; auto-size of a detached note still tracks rendered content height.
- [ ] `qmlformat -n src/StickyNotes.qml` and `qmllint` pass; rescan/re-enable produces no QML errors in `journalctl`.

## Out Of Scope

- Clicking checkboxes inside code blocks or other non-task-list text.
- Link navigation, WYSIWYG editing, custom Markdown rendering.

## Key Decisions

- Preview switches from `Text` to `TextEdit` (MarkdownText) to get Qt's built-in checkbox interactivity; focus/typing stays blocked by never focusing the preview.
- Toggling uses a task-state diff against a baseline snapshot, then a targeted source replacement, because Qt's markdown `text` round-trip normalizes the document.
- If the source and preview task-marker counts do not align, fall back to writing the preview's toggled Markdown text (rare edge case; keeps the click functional and preview consistent).

## Risks / Deferred

- Event ordering between checkbox toggle and `TapHandler`; handled with `Qt.callLater` before comparing states.
- Preview TextEdit layering over the click-to-edit MouseArea; must verify clicks on blank area and drag/wheel behavior on Qt 6.12.

## Spec Basis

- `.trellis/spec/desktop-plugin/index.md` and `qml-conventions.md` (created with commit `dc4d7fb`); no knowledge-base sub-repo.
