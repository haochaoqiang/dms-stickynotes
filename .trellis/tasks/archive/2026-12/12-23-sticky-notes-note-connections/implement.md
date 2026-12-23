# Implementation Plan

## Ordered Checklist

1. Data/graph helpers on root: `cloneGraphNotes`, `pruneGraph` (used in FileView.onLoaded and delete), `newGraphId`, `registerNoteItem`/`unregisterNoteItem`, `anchorPoint`.
2. Model cache: `refreshLinkModels` (linkModels/pinModels/signature) wired into `onNotesChanged`.
3. Math/rendering: `ropeCurve` (catenary + fallback + swing), swing state/functions/timer; add `import QtQuick.Shapes`.
4. Modes/input: `deskMode`, `pendingAnchor`, `toggleDeskMode`, `exitDeskMode`, `nearestAnchor`, `handleDeskClick`, `commitLink`, `deleteAnchor`; Esc handling in `deskKeyCatcher`, `editorKeys`, `looseKeys`; mode overlay MouseArea in the detached Sheet; mode buttons + IconButton `checked` in the loose top band.
5. Rendering layers in `desk`: rope layer (Shapes with four ShapePaths), pin layer, pending pin layer; z above notes; no mask change.
6. Swing kicks from the loose drag MouseArea using pointer deltas mapped to `loose.parent` (not item-local deltas, since the item follows the pointer); timer 33ms while running.
7. Update `README.md` and `.trellis/spec/desktop-plugin/qml-conventions.md` with anchors/links, modes, catenary/swing, material, storage/compat notes.
8. Validate: qmlformat, qmllint, git diff --check, rescan/re-enable journal, offscreen harness tests (math/prune/link handlers), user visual check.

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

- `src/StickyNotes.qml` (all logic; base `d25afdc`, branch `feature/note-connections`).
- `notes.json`: user data; never log/commit; keep backup/restore discipline if testing with real data.
- `.trellis` local metadata: config/.developer/workspace are never committed.

## 质量检查

- [x] `qmlformat -i src/StickyNotes.qml` + `qmlformat -n src/StickyNotes.qml` → exit 0；`qmllint src/StickyNotes.qml` → exit 0；`git diff --check` → exit 0。
- [x] 插件 rescan + desktopWidget disable→enable 重建后 `journalctl --user -u dms` 无 QML error/warning；widget 仍 enabled。另用临时 demo notes（含 anchors/links）验证带连线/锚点数据加载时无 QML 错误，原始 `notes.json` 已按字节还原且备份已删除。
- [x] 离屏算法测试（Node 从 `src/StickyNotes.qml` 实际抽取的 JS helper，`/tmp/conn_test.js`）：悬链线采样（端点精确、下垂、绷直、近垂直回退、无 NaN）、坐标旋转/缩放映射、`pruneGraph`（悬空 link/孤儿 anchor 清理、有效链接保留）、连线创建/复用已有锚点/重复拒绝/待定取消、删除锚点级联清理（共享锚点另一端点保留）、`refreshLinkModels` 在便签回堆叠时隐藏且 pin 同步清空；`nearestAnchor` 仅命中可见 `pinModels`（休眠钉不可点）—— ALL PASSED。
- [x] Qt 6.12.1 offscreen 验证 `QtQuick.Shapes` 的 `ShapePath` 枚举与 `Repeater` + `Shape` + `required property var modelData` + `PathPolyline{path: ...}` 组合可加载无错误。
- [ ] 桌面上的人工交互复核（解锁后）：连线模式连续点击/复用锚点/Esc、删除端点级联、下垂/轻摆动/拖动跟随、材质外观、普通模式交互回归——待用户实际确认。
