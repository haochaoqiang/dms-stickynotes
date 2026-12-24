# Implementation Plan

## Ordered Checklist

1. Root functions/state: remove `deskMode`, `toggleDeskMode`, `exitDeskMode`; add `cancelPendingAnchor` (clears pending + dragAnchor); make `handleDeskClick` mode-free and request `deskKeyCatcher.forceActiveFocus()` via `Qt.callLater` when setting a pending anchor.
2. Keys/focus: `deskKeyCatcher.focus` bound to `pendingAnchor !== null`, Esc → `cancelPendingAnchor`; update `editorKeys`/`looseKeys` Esc guards to pending-only.
3. Detached Sheet: remove `modeOverlay` MouseArea; add transparent content-area Item with middle-button `TapHandler` calling `handleDeskClick(noteId, x, y + root.band, w, h)`.
4. Pin Item: add middle-button `TapHandler` routing to `handleDeskClick` at the anchor's local point; make `pinMouse.onReleased` plain click always call `handleDeskClick` (no mode check); cursor closed-hand dragging else pointing-hand; tooltip update. Keep drag threshold/commit/cancel/double-click guard.
5. Top band: remove `link` IconButton; remove unused `IconButton.checked` property/branch.
6. Docs: update `README.md` and `.trellis/spec/desktop-plugin/qml-conventions.md`; remove mode references; document middle-click pairs, pin left-click connect, drag/double-click, transient pending, Esc.
7. Validate: qmlformat, qmllint, git diff --check; Node harness; Qt6 TapHandler/Flickable probes; plugin rescan/re-enable + journal; demo-notes smoke; user live check.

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

- `src/StickyNotes.qml` (input handling; base commit `0f1bc75`, branch `feature/note-connections`).
- `notes.json` user data: never log/commit; backup/restore if demo testing.
- `.trellis` local metadata: config/.developer/workspace/.runtime never committed.

## 质量检查

- [x] `qmlformat -i src/StickyNotes.qml` + `qmlformat -n src/StickyNotes.qml` → exit 0；`qmllint src/StickyNotes.qml` → exit 0；`git diff --check` → exit 0。
- [x] 插件 rescan + desktopWidget disable→enable：`journalctl --user -u dms` 无 QML error/warning；临时 demo notes（含 anchors/links，触发新 pin TapHandler/middleOverlay 实例化）加载无报错，原始 `notes.json` 已按字节还原、备份删除。
- [x] Qt 6.12.1 离屏探针：`TapHandler{acceptedButtons: Qt.MiddleButton}` 覆盖层下左键穿透到底层 MouseArea（编辑器/预览/复选框点击路径）、中键拿到相对覆盖层的坐标（含 topMargin 偏移换算）、pin 上的中键 TapHandler 独占（覆盖层不重复触发）、Flickable 左键拖动与滚轮在覆盖层下仍可滚动；左键点击 pin 仍由 pin MouseArea 接收。
- [x] Node 离屏测试（从当前 `src/StickyNotes.qml` 实际抽取 JS helper，`/tmp/conn_test.js`）全部通过：无模式 `handleDeskClick`（设置 pending、请求焦点、同点再次点击取消、新建 pending、发起与已有 pin 的连线并按 from 便签落链）、`cancelPendingAnchor` 清 pending+dragAnchor；既有悬链线/剪枝/连线去重/删除级联/拖动覆盖与提交/模型可见性测试仍通过。
- [ ] 桌面人工交互复核（待用户）：中键成对连线（空白点/已有钉/取消）、左键点钉选中与完成、拖钉/双击删、Esc 取消待定、普通编辑/预览勾选/滚动回归、顶栏无 link 按钮。
