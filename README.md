# Sticky Notes for Dux Shell

![Sticky Notes on the desktop](assets/screenshot.png)

A desktop stack of paper notes. Click the sheet and start typing; an empty stack creates a note as soon as you type. Controls stay out of the way until you hover or focus the stack:

- **Top band**: drag it to move the stack (a preview follows, and the stack lands on release). Scroll over it, use **‹ / ›**, or press Ctrl+PgUp / Ctrl+PgDn to flip sheets. **+** or Ctrl+N starts a new sheet. If the current sheet is still blank, it is reused rather than piling up empty ones.
- **Bottom row**: paper color, font (handwriting, your shell font, or your monospace font), and delete. Deleting shows **Undo** for a few seconds instead of asking for confirmation.
- **Folded corner**: drag it to peel the top sheet off and drop it anywhere on the desktop, or click it to place the sheet beside the stack.

Peeled sheets sit on the desktop, size themselves to fit their content, and are edited directly by clicking. Drag a sheet's top band to move it, and drop it on the stack (or press the stack icon) to put it back. Escape leaves the editor. Edits save automatically.

A note is stored as plain text. The eye button on the top band (or Ctrl+M) renders it as Markdown (headings, emphasis, lists, task lists, tables, code blocks and links). In the rendered view, click a task-list checkbox to toggle it; click anywhere else on the rendered sheet to edit its source, and Escape returns to the rendered view. The stack keeps the size configured in Dux; only peeled sheets auto-size.

Peeled notes can be tied together with red strings. Middle-click a point on a peeled note to start a pin, then middle-click another point (on the same or another peeled note) to tie a string; middle-clicking an existing pin reuses it, and Escape (or middle-clicking the pending pin again) cancels the pending endpoint. Left-clicking an existing pin selects it for the same pairing. Drag a pin to move that endpoint on its note; double-click a pin to remove it, its strings, and any endpoints left without strings. Strings sag with a slight sway and follow the notes while dragged. Connections belong to peeled notes only.

## Installation

Install **Sticky Notes** from Dux Settings → Plugins, enable it, then add it under Settings → Desktop Widgets.

## Settings

Each stack has its own settings under Settings → Desktop Widgets:

- **Notes folder**: where `notes.json` lives, chosen with Dux's folder browser (**Choose…**); **Use default** returns to `~/.local/share/sticky-notes`. If a chosen folder later disappears or becomes read-only, the stack shows an error instead of recreating it. Two stacks with different folders are independent.
- **Handwriting font**: any installed font for the handwriting style. The other styles follow your shell and monospace fonts.
- **Text size**: note text size relative to your shell font size.

## Local development

Requires Dux Shell 2.0 or newer; there are no other dependencies. The default handwriting font is [Gochi Hand](https://fonts.google.com/specimen/Gochi+Hand); install it for the intended look or pick another in the settings. To work on it, link the repository into the Dux plugin directory and enable it as above:

```sh
ln -s "$PWD" ~/.config/dms/plugins/stickyNotes
dms ipc call plugin-scan scan
```

If your shell needs a refresh, use the plugin browser's rescan or restart Dux. Resize the stack with Dux's desktop widget editing controls; move it by dragging its top band. Dux saves its geometry and display settings. Leave **Show on overlay** and **Show on overview** disabled: Dux's normal desktop widget surface uses the Wayland **bottom** layer, beneath application windows and launcher surfaces, above the wallpaper's background layer. Actual ordering of surfaces within a layer depends on the compositor and other shell configuration.

Notes are stored as UTF-8 JSON in `~/.local/share/sticky-notes/notes.json` (or `$XDG_DATA_HOME/sticky-notes`), created on first use. The file is written atomically. If the file is unreadable or malformed, the widget reports an error and does not overwrite it. Peeled sheets are drawn on one transparent, full-screen bottom-layer surface on the stack's display. Its input region covers only the sheets, so clicks elsewhere reach the desktop. Sheets, peels and stack moves stay inside the area left free by panels (the Dux bar, docks or other layer-shell clients), measured with an invisible probe surface. Several stacks share the one file and pick up each other's changes live, but if two stacks edit the same note at once, the last save wins. Dux placement can be configured per display, but workspace-specific notes are not implemented. The widget should not be added to the lock screen, where private notes could be visible.

## Checks

```sh
qmlformat -n src/StickyNotes.qml >/dev/null
```

## License

MIT
