# Implementation Plan

## Ordered Checklist

1. Add root helpers `taskStates`, `changedTaskIndex`, `toggleTaskAt`.
2. Stack preview: replace `stackPreviewText` `Text` with `TextEdit` (MarkdownText, never focused), keep a behind-the-text `MouseArea` for click-to-edit, move click-to-edit to the MouseArea + checkbox click logic into a `TapHandler`; add `baselineStates`; add `syncStackPreview()` and call it from `onActiveIdChanged`/`onActiveTextChanged`/`onActiveRenderedChanged`.
3. Detached preview: same replacement for `loosePreviewText`; add local `syncPreview()`; call it on `onRenderedChanged` (true) and `onNoteTextChanged` when rendered; add behind-the-text `MouseArea`; update `TapHandler`.
4. Update height/contentHeight bindings from `implicitHeight` to `contentHeight`; keep auto-size logic otherwise untouched.
5. Update `README.md` and `.trellis/spec/desktop-plugin/qml-conventions.md` for clickable checkboxes and the normalization gotcha.
6. Validate with qmlformat/qmllint/diff-check, plugin rescan/re-enable journal check, and offscreen harness/prototype for the marker diff + toggle helpers.

## Validation Commands

```sh
cd /home/hcq/.config/dms/plugins/stickyNotes
qmlformat -i src/StickyNotes.qml && qmlformat -n src/StickyNotes.qml >/dev/null
qmllint src/StickyNotes.qml
git diff --check
dms ipc call plugin-scan rescan stickyNotes
journalctl --user -u dms --since "5 minutes ago" | tail -n 50
```

## Risky Files / Rollback Points

- `src/StickyNotes.qml` (all logic; baseline `dc4d7fb`).
- `notes.json` user data: never log/commit; testing via backup/restore with byte comparison.
- `.trellis` local metadata: config/.developer/workspace are never committed.

## 质量检查

- [x] `qmlformat -i src/StickyNotes.qml` + `qmlformat -n src/StickyNotes.qml` → exit 0。
- [x] `qmllint src/StickyNotes.qml` → exit 0；`git diff --check` → exit 0。
- [x] 插件 rescan + desktopWidget disable→enable 重建后 `journalctl --user -u dms` 无 QML error/warning；widget 仍 enabled。
- [x] 离屏逻辑测试（Qt 5.15 `qmltestrunner` 与 Qt 6.12.1 `/usr/lib/qt6/bin/qmltestrunner` 均 9/9 通过，`/tmp/qmltests/tst_checkbox_logic.qml`）：点击复选框只翻转 `[ ]`↔`[x]` 且保留其余源码字符；点文本其他位置/空白区进入编辑且不改文本；点复选框不抢焦点；`[X]`、`*` 列表符、多任务状态、`changedTaskIndex` 等 helper 结果正确；预览基线与源码状态一致。
- [x] 离屏原型（Qt 5.15）：Flickable 内 edittable-but-unfocused `TextEdit`（MarkdownText、`activeFocusOnPress: false`、`selectByMouse: false`）点复选框可切换、不聚焦；`TapHandler` 触发；滚轮/拖拽滚动正常且不误触发点击；`readOnly: true` 时复选框不响应；`TextEdit.text` 往返确实被 `toMarkdown()` 归一化（补末尾换行、软换行合并），因此采用状态基线 diff + 定向翻转源文本。
- [x] 用户已复测确认功能可用（点击复选框、点别处进入编辑、自动尺寸）。
- [x] 用户反馈复选框上鼠标图标为 I-beam：移除预览 `TextEdit` 上覆盖的 `HoverHandler { cursorShape: Qt.IBeamCursor }` 仍不生效（Qt `TextEdit::hoverMoveEvent` 只有在 `linkHovered` 有处理函数时才把 hover 交给文本控制）。已给两个预览 `TextEdit` 加上空的 `onLinkHovered` 处理函数，使 Qt 内部 `markerHovered` → `PointingHandCursor` 生效：悬停复选框为手型，普通文本保持 I-beam，空白区 I-beam（进入编辑）；rescan 后日志无 QML 错误。
- [x] Qt 6.12.1 离屏 C++/QQuickView 光标探针验证（`/tmp/cursor_test.qml` + `cursor_test2.cpp`）：带 `onLinkHovered` 时复选框区域光标为 `Qt::PointingHandCursor`(13)，任务行文字与普通文字为 `Qt::IBeamCursor`(4)；重跑 qmlformat/qmllint/rescan 无错误。
