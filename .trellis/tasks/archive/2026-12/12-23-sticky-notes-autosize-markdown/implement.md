# Implementation Plan

## Ordered Checklist

1. Add transient render-mode state and helpers on `root` (`renderedNotes`, `noteRendered`, `setRendered`), plus constants for detached auto-size (`minDetachedWidth=180`, `minDetachedHeight=160`, `maxAutoWidth=420`, gap 6) and a text-measuring helper (hidden `Text`).
2. Wire Markdown rendering into both editors:
   - Keep the source `DTextEdit` PlainText; in render mode set it `readOnly: true` + `opacity: 0` and show a separate read-only `DFlickable` + `Text { textFormat: Text.MarkdownText }` preview over the same area.
   - Click-to-edit: `MouseArea` inside the preview Flickable → `setRendered(false)` + `Qt.callLater(forceActiveFocus)` on the editor.
   - Update `editorKeys`/`looseKeys`: Escape returns to render + drops focus; add `Ctrl+M`.
   - Add toggle `IconButton` to the top-band row of both the stack and detached sheets (visibility/edit icons, tooltip with Ctrl+M).
   - Mode switching never calls `root.update`; `onTextEdited` is ignored while rendered and the existing `syncing` flag guards text sync.
3. Detached auto-size:
   - Replace `loose` width/height bindings with computed auto-size (width from measured natural width clamped 180–420 and work-area width; height from `looseEditor.contentHeight` + vertical chrome clamped min 160 / work-area height).
   - Remove the corner resize `MouseArea`, the `south_east` icon, `sizing` state, and `rebind()` size bindings (keep x/y rebind).
   - Update `detachAt`/`peelBeside` to use computed size for clamping/placement and to stop writing `w`/`h`.
   - Update the tear preview Sheet to use the active note's computed size.
4. Update `README.md`: detached notes auto-size (no resize handle); Markdown render toggle (button/`Ctrl+M`), click rendered to edit, `Esc` back to render.
5. Format and validate:
   - `qmlformat -i src/StickyNotes.qml` (check `qmlformat -n src/StickyNotes.qml`).
   - `dms ipc call plugin-scan rescan stickyNotes`; inspect `journalctl --user -u dms` for QML errors.
   - Functional pass: detached auto-size (short/long/CJK/wrap/overflow/empty), font & text-size change, stack size constant, Markdown toggle on both surfaces, click-to-edit focus, Esc/Ctrl+M/button, old `notes.json` loads.
   - Offscreen/`qmlformat` harness for measurement if live verification is limited.
6. Close-out: ensure `prd.md`/`design.md`/`implement.md` exist; follow the repository's check/commit flow (`trellis-check`, then `trellis-commit` with the user's commit decision).

## Risky Files / Rollback Points

- `src/StickyNotes.qml`: all functional changes. Baseline `4f22f56`; work is uncommitted so `git restore` reverts cleanly.
- `notes.json` (user data, untracked, `~/.local/share/sticky-notes/notes.json`): never logged/committed; do not overwrite while testing—use temp notes folder or backup/restore if needed.
- `.trellis/` (local task metadata; `config.yaml` must not be committed).

## Validation Commands

```sh
cd /home/hcq/.config/dms/plugins/stickyNotes
qmlformat -n src/StickyNotes.qml
dms ipc call plugin-scan rescan stickyNotes
journalctl --user -u dms --since "5 minutes ago" | tail -n 50
git diff --stat
```

## 质量检查

- [x] `qmlformat -n src/StickyNotes.qml` → exit 0（已先执行 `qmlformat -i`）。
- [x] `qmllint src/StickyNotes.qml` → exit 0，无输出。
- [x] `git diff --check` → exit 0，无空白错误。
- [x] 重新加载插件（`dms ipc call plugin-scan rescan stickyNotes`）并对 widget 执行 disable→enable 强制重建；`journalctl --user -u dms` 无 QML error/warning/TypeError。桌面处于锁屏，无法截图验证真实点击；**用户随后已复测并确认功能没问题**。
- [x] 离屏 Qt 验证（`/tmp` 临时 harness，不进仓库）：
  - Qt 5.15 `qmltestrunner`：Flickable 内 `MouseArea` 点击触发、滚轮滚动、拖拽被 Flickable 接管且不触发点击；`readOnly` TextEdit 保持焦点并转发 Ctrl+M；`opacity: 0` 保持焦点。
  - Qt 6.12 `qml6`（offscreen）：`Text.MarkdownText` 的 NoWrap `implicitWidth` / Wrap `implicitHeight` 可同步读取；自动尺寸绑定链（宽度→编辑器 contentHeight→高度）无绑定循环警告。
- [x] 数据：测试用的 demo `notes.json` 已用备份还原（字节一致）；原始内容未打印/未入库。
- [x] 范围：只改 `src/StickyNotes.qml` 与 `README.md`；未动 `plugin.json`、设置页、Dux 宿主文件。
- [x] Spec 同步：本项目无知识库、无 `.trellis/spec/`，无需额外 spec 更新（仓库约定见 `AGENTS.md`）。

