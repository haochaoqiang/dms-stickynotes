# Implementation Plan

## Ordered Checklist

1. Add root `dragAnchor` property and `anchorPoint` override support; add `startAnchorDrag`, `cancelAnchorDrag`, `commitAnchorDrag`; clear drag state in `toggleDeskMode`/`exitDeskMode`/`deleteAnchor`; keep `pendingAnchor` in sync after commit.
2. Rework pin delegate: 20x20 hit item with centered 12px dot, MouseArea press/move/release/double-click handling (threshold 4px, `handledDouble` guard, click forwarding to `handleDeskClick` in link mode), cursor shapes, DTooltipHost.
3. Remove delete-endpoint mode: drop `link_off` button from detached top-band Row; drop delete branch from `handleDeskClick`; simplify `modeOverlay` (visible only in link mode, crosshair cursor, remove nearAnchor hover logic).
4. Update `README.md` and `.trellis/spec/desktop-plugin/qml-conventions.md` (drag pins, double-click delete + cascade, no delete mode, tooltip, transient drag override).
5. Validate: qmlformat -i/-n, qmllint, git diff --check, plugin rescan + disable/enable journal, Node harness tests (drag override/commit/pending update + existing connection tests), user live check.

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

- `src/StickyNotes.qml` (pin interaction + drag override; base `main` d25afdc, branch `feature/note-connections`; previous note-connections feature still uncommitted).
- `notes.json` user data: never log/commit; backup/restore if demo testing.
- `.trellis` local metadata: config/.developer/workspace/.runtime never committed.

## 质量检查

- [x] `qmlformat -i src/StickyNotes.qml` + `qmlformat -n src/StickyNotes.qml` → exit 0；`qmllint src/StickyNotes.qml` → exit 0；`git diff --check` → exit 0。
- [x] 插件 rescan + desktopWidget disable→enable 重建：`journalctl --user -u dms` 无 QML error/warning；临时 demo notes（含 anchors/links，触发 pin MouseArea/DTooltipHost 实例化）加载无报错，原始 `notes.json` 已按字节还原且备份删除。
- [x] Node 离屏测试（从当前 `src/StickyNotes.qml` 实际抽取 JS helper，`/tmp/conn_test.js`）全部通过：既有悬链线/剪枝/连线/删除级联/可见模型测试 + `anchorPoint` 的 `dragAnchor` 覆盖（pin 的 `id` 与 link 的 `anchorId` 均生效、不影响其它锚点）、`startAnchorDrag` 0..1 夹取、`commitAnchorDrag` 四位小数取整/只改目标锚点/保留 links/同步更新 pendingAnchor/无变化不写 notes、`cancelAnchorDrag` 恢复、`deleteAnchor` 清理 pending/drag、`handleDeskClick` 不再有 deleteAnchor 模式删除行为。
- [x] Qt 6.12 `QQuickMouseArea` 源码核对双击信号顺序（首击 pressed/released/clicked → 第二击 doubleClicked → 第二次 released 无 clicked），`handledDouble` 守卫与之一致。
- [ ] 桌面人工交互复核（待用户）：拖磁钉时线/待定圈跟随、松手落盘一次、拖出便签夹在边缘、悬停 cursor/tooltip、单击（普通无操作、连线模式仍复用/连接）、双击删除与级联、删除端点模式按钮已消失。
