# Desktop plugin (QML) spec index

Applies to this repository: a single Dux Shell 2.0 desktop plugin written in QML
(`src/StickyNotes.qml`, `src/StickyNotesSettings.qml`).

## Pre-Development Checklist

- Read `qml-conventions.md` before changing widget geometry, editors, notes data or
  interactions.
- Use Dux widgets (`qs.DCommon.Widgets`) and `Theme` tokens for chrome; fixed colors
  only for the paper palette and ink (see `AGENTS.md`).
- Check `notes.json` handling for privacy and backward compatibility before touching
  persistence.

## Quality Check

- [ ] `qmlformat -i src/*.qml` then `qmlformat -n src/StickyNotes.qml` passes.
- [ ] `dms ipc call plugin-scan rescan stickyNotes` after edits; `journalctl --user -u dms`
      shows no QML error/warning from the plugin.
- [ ] Visible changes are verified on the unlocked desktop (click/wheel/focus);
      a locked session only renders the lock screen, so `dms screenshot` is not evidence
      for widget visuals.
- [ ] Anything touching `notes.json` uses a backup/restore cycle (compare byte-for-byte)
      and never logs or commits note contents.
- [ ] `git diff --check` passes.
