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
  comes from the preview `TextEdit.contentHeight`;
- natural line width is measured by a hidden `Text` with `wrapMode: Text.NoWrap`,
  `font: looseEditor.font`, and the same `textFormat` as the current view mode.

**Why**: `DTextEdit.contentHeight` already reflects wrapped layout in the editor, while
a hidden `Text` is needed for natural (unwrapped) width and for rendered Markdown width.

**Do not** keep the old corner resize handler, write `w`/`h`, or let the placement code
use the old fixed 240 constants: `detachAt`, `peelBeside` and the tear preview use
`activeAutoWidth`/`activeAutoHeight` and `clampToArea` (with `edgeGap = 6`).

**Known behavior**: switching a note between source and rendered view can change its
size once because the two layouts differ; that is expected.

## Markdown rendering is a separate preview

**Rule**: keep the source `DTextEdit` in `TextEdit.PlainText`. Do not switch an
editable `DTextEdit` to `TextEdit.MarkdownText`; render with a separate preview
`TextEdit { textFormat: TextEdit.MarkdownText }` inside the `DFlickable`
(`stackPreviewArea` for the stack, `loosePreviewArea` for a peeled note).

**Preview must stay editable but unfocused**: Qt only toggles checkboxes when the
`TextEdit` is not `readOnly` (verified: `readOnly: true` ignores checkbox clicks), and
typing Markdown in WYSIWYG mode is unsupported. Set `activeFocusOnPress: false`,
`activeFocusOnTab: false`, `selectByMouse: false` and never call `forceActiveFocus()`
on the preview. Clicking a checkbox then toggles it without stealing focus; typing
cannot reach the rendered document.

**Cursor**: do not attach a cursor-shape `HoverHandler` to the preview `TextEdit`,
and **do** keep a no-op `onLinkHovered` handler on it. Qt's `TextEdit` only forwards
hover events to its text control when the `linkHovered` signal has a handler
(`QQuickTextEdit::hoverMoveEvent` checks `isLinkHoveredConnected()`); the control then
emits `markerHovered` for task-list markers, and `q_markerHovered` sets
`PointingHandCursor` over a checkbox and restores the default cursor when leaving
(`QQuickTextEditPrivate::updateMouseCursorShape`: I-beam for an editable non-readOnly
preview, arrow when readOnly and `selectByMouse` is false). Without the handler the
preview stays I-beam everywhere even after removing the HoverHandler. Normal text
keeps the I-beam cursor, which is appropriate because clicking it enters source
editing.

**Clickable checkboxes** (`taskStates`, `changedTaskIndex`, `toggleTaskAt`,
`syncStackPreview`, loose `syncPreview`):

- a `TapHandler` directly on the preview `TextEdit` fires for any click on the text;
  a `MouseArea` **behind** the `TextEdit` (declared first, inside the Flickable)
  handles clicks on blank space/padding and enters source edit;
- reading `TextEdit.text` in MarkdownText mode returns `toMarkdown()` output, which
  normalizes the document (adds trailing newlines, may reflow soft breaks). **Never**
  compare `previewText.text !== noteText` to detect a checkbox toggle;
- keep a `baselineStates` snapshot (`taskStates(previewText.text)`) updated on every
  preview sync; after a click use `changedTaskIndex(baselineStates, taskStates(text))`
  to detect whether a checkbox flipped; if so, update the note with
  `toggleTaskAt(originalSource, index)` so only that one `[ ]`/`[x]` character changes.
  If source/preview task-marker counts disagree, fall back to the preview's toggled
  Markdown text;
- sync preview text + baseline when rendered becomes true and whenever the note text
  changes while rendered (stack: `onActiveIdChanged`/`onActiveTextChanged`/
  `onActiveRenderedChanged`; loose: `onRenderedChanged`/`onNoteTextChanged`);
- no checkbox state change on tap → `setRendered(id, false)` then
  `Qt.callLater(() => editor.forceActiveFocus())` (do not force focus before the
  bindings update).

**Why**: a separate preview never touches the stored source. The baseline diff is
needed because Qt's Markdown text round-trip is lossy/normalizing; the targeted
`toggleTaskAt` then preserves the user's original formatting.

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
- the preview `TextEdit` sits on top of the click-to-edit `MouseArea` inside the
  `DFlickable`; a `TapHandler` on the Flickable's parent missed taps when the
  Flickable handled the press (verified on Qt 5.15), while a `TapHandler` on the
  `TextEdit` itself fires for checkbox and text clicks (verified together with
  behind-`MouseArea` click, wheel and drag-flick scrolling);
- `Esc` returns to render mode and drops focus; in render mode `Esc` only drops focus;
- `onTextEdited` is ignored while rendered; programmatic text sync keeps the existing
  `syncing` guard;
- links do not navigate in rendered mode (click enters edit); task checkboxes are the
  exception and toggle without entering edit.

**Do not** auto-switch modes on focus loss: the desk layer's keyboard focus is
on-demand (and drops to `None` during screenshots), which would flip views
unexpectedly. Toggling is explicit (button / `Ctrl+M`), entering edit is clicking the
preview, and leaving edit is `Esc`.

## Note connections (red strings)

**Rule** (`src/StickyNotes.qml`; `cloneGraphNotes`, `pruneGraph`, `refreshLinkModels`,
`anchorPoint`, `nearestAnchor`, `cancelPendingAnchor`, `startAnchorDrag`,
`cancelAnchorDrag`, `commitAnchorDrag`, `handleDeskClick`, `commitLink`, `deleteAnchor`,
`kickSwings`, `stepSwing`, `ropeCurve`):

- Only detached notes host anchors/links. Data lives in optional per-note fields so
  `version: 1` and old readers keep it: `note.anchors = [{id, u, v}]` (u/v normalised
  0..1 in the note's unrotated rect) and `note.links = [{id, from, to, length}]`
  (stored on the note owning the `from` anchor; `length` is a rope length in desk
  pixels, created as `dist + max(24, 0.08 * dist)`). `from` and `to` are anchor ids.
- Anchors/links referenced by a note that is in the stack are hidden (dormant), not
  deleted; peeling it again restores the strings. `refreshLinkModels()` builds
  `linkModels` (only links whose both endpoint notes are detached) and `pinModels`
  (unique pins of visible links); a JSON signature guard prevents Repeater delegate
  churn on ordinary note text edits.
- Prune on load (`FileView.onLoaded` -> `pruneGraph`) and on endpoint deletion: drop
  links with missing anchors, drop anchors with zero links, delete empty optional
  fields. Every persisted anchor must have >=1 link. A transient pending anchor is
  never persisted. Deleting a note leaves dormant links so existing Undo restores the
  note and its strings; next load prunes leftovers.
- There is no connect/delete mode or top-band link button (`deskMode`,
  `toggleDeskMode`, `exitDeskMode`, `modeOverlay` removed; detached top band is stacks
  + eye only). Link progress is only the transient `pendingAnchor` (never persisted).
  `cancelPendingAnchor()` clears `pendingAnchor` and any `dragAnchor`; `Esc` calls it
  via `deskKeyCatcher` (`focus: root.pendingAnchor !== null`,
  `Keys.onEscapePressed`) and the `editorKeys`/`looseKeys` guards. Setting a new
  pending anchor requests `deskKeyCatcher.forceActiveFocus()` with `Qt.callLater`,
  guarded by pending still being set (same Esc support the old mode entry gave).
- Middle-click input: each detached Sheet has an invisible content-area `Item`
  (`middleOverlay`, `anchors.fill` with `topMargin: root.band`,
  `bottomMargin: root.band + Theme.spacingXS`) holding a
  `TapHandler { acceptedButtons: Qt.MiddleButton }`; `onTapped(point)` calls
  `handleDeskClick(noteId, point.position.x, point.position.y + root.band, width, height)`.
  A plain Item + TapHandler (not a MouseArea) is deliberate: Qt 6.12 offscreen probes
  confirmed left clicks pass through to the editor/preview/checkbox, middle clicks
  report overlay-local coordinates, the TapHandler sets no cursor (I-beam/checkbox
  pointing-hand preserved), and Flickable drag + wheel scrolling still work. Each pin
  Item also has `TapHandler { acceptedButtons: Qt.MiddleButton }` calling
  `handleDeskClick` at the anchor's own local point (`u * width`, `v * height`); the
  probe showed middle-clicking a pin fires only the pin TapHandler (no overlay
  double-fire) while left clicks still reach the pin MouseArea. Middle clicks on the
  top band/bottom toolbar do not create endpoints (overlay margins).
- `handleDeskClick(noteId, x, y, w, h)` is mode-free: if `!w || !h` return; if pending
  is on this note within 12px of the local point, cancel pending (clear and return);
  else `hit = nearestAnchor(noteId, x, y, w, h)` (12px local tolerance over `pinModels`
  only, so hidden dormant pins are not hit) and target is the existing pin descriptor
  or a transient `{id:"", noteId, u, v}` (u/v clamped 0..1); no pending → set pending
  + focus request; else `commitLink(pending, target)` (clears pending, rejects
  self/duplicate links either direction, appends the link once, updates the whole
  notes array and restarts saveTimer). Consecutive middle clicks form pairs: click A
  then B creates the link and clears pending; the next click starts a new pair.
- Pins are interactive (20x20 hit Item with the 12px dot centered; a `MouseArea` for
  left button drag/click/double-click plus a middle-button `TapHandler`;
  `DTooltipHost` "Drag to move · Click to connect · Double-click to delete";
  pointing-hand cursor on hover, closed hand while dragged):
  - drag: `onPressed` records `mapToItem(noteItem, mouse.x, mouse.y)`; `onPositionChanged`
    only while `pressed`, maps the pointer into the note item, and once movement > 4px
    calls `startAnchorDrag(anchorId, noteId, p.x / item.width, p.y / item.height)`
    (clamped 0..1). `onReleased` with `moved` calls `commitAnchorDrag()` and resets.
    `onCanceled` clears `moved` and calls `cancelAnchorDrag()`.
  - transient override: root `dragAnchor: {id, noteId, u, v}`; `anchorPoint(anchor)`
    checks `anchor.id || anchor.anchorId` and, when it matches `dragAnchor.id`, uses
    `dragAnchor.u/v` instead of the stored values. Reading `dragAnchor` in
    `anchorPoint` keeps pin/string/pending-ring bindings following the drag live; no
    notes array change or save happens while moving. Pin drags stay on their note.
  - commit: `commitAnchorDrag()` clears `dragAnchor`, clones notes, rounds the new
    `u/v` to 4 decimals, writes them into the matching anchor, updates
    `pendingAnchor` if it referenced that anchor, assigns `notes = next` and restarts
    the save timer; unchanged coordinates cause no notes write. `deleteAnchor` clears
    `dragAnchor`/`pendingAnchor` if they match the deleted id.
  - click vs double-click: `onReleased` without movement always (no mode check) calls
    `handleDeskClick` at the anchor's local point (`modelData.u * width`,
    `modelData.v * height`) — so left-click pin A then pin B selects/commits/cancels
    like clicking the same points, and on a pending pin it cancels. `onDoubleClicked`
    calls `deleteAnchor(modelData.id)` (removes the pin, all links referencing it
    across notes, prunes anchors left with zero links, one notes update). Qt emits
    first click pressed/released/clicked, then doubleClicked on the second press and a
    second release `released` without `clicked`; `handledDouble` in `onReleased`
    ignores that second release. A double-click's first click may briefly perform the
    normal single-click action before the deletion.
- Rendering: `anchorPoint(anchor)` maps normalised coords through the live note item's
  `x/y/width/height/rotation/scale` (scale then rotate about the item centre), reading
  `noteItems` (id→item map maintained by `registerNoteItem`/`unregisterNoteItem`, map
  reassigned to notify bindings). Strings are `Shape` delegates above notes
  (`ropeLayer z: topZ()+1`) with four `ShapePath` layers sharing `pts`:
  shadow `rgba(...,.22)`/3.6px, main `#b3261e`/2px round caps, highlight
  `rgba(1,.78,.72,.55)`/0.7px, braid dark dashed `dashPattern: [2, 3]`/1px. Pins are
  a `Repeater` of 20px hit Items at `anchorPoint` (`pinLayer z: topZ()+2`) with a
  centered 12px gradient/highlight dot and the interactive MouseArea; pending pin is
  a ring (z topZ()+3). No desk mask change (pins stay within note rects); strings are
  click-through, pins accept input.
- Curve math: `ropeCurve(link)` returns `Qt.point` samples (8–44) along the rope.
  `length <= dist + 0.5` -> straight. Otherwise solve the catenary parameter in a
  horizontal local coordinate: `S = sqrt(L^2 - dy^2)/2`, solve `sinh(u)/u = 2S/h`
  by bisection, `a = h/(2u)`, vertex offset `xA = -a*atanh(dy/L) - h/2`
  (screen y grows downward so the sag curve is `c - a*cosh((s+xA)/a)`). Near-vertical
  or non-solvable cases use a parabolic fallback with
  `sag = sqrt(3*d*slack/8)`. `sinh/cosh/atanh` are implemented via `Math.exp/log` to
  avoid relying on engine math extensions; endpoints are pinned exactly, and a swing
  term is added horizontally as `swing * sin(pi*t)` (zero at both endpoints).
- Light sway: per-link `swingStates[id] = {x, v}`; dragging a note calls
  `kickSwings(noteId, dx, dy)` with real scene deltas from the drag MouseArea mapped
  to `loose.parent` (not local mouse deltas, because the item follows the pointer);
  velocity is clamped +/-240; `swingTimer` runs at 33 ms only while `swingRunning`,
  `stepSwing()` integrates `v += (-110*x - 3.2*v)*0.033; x += v*0.033`, increments
  `swingTick` (the `pts` binding reads it via `void swingTick`) and stops when settled.
  `ropeCurve` reads `swingStates[link.id]`; no full Verlet rope.

**Why** the design avoids pitfalls: Qt's `ShapePath` has no stroke gradient, so layered
strokes + dash are used; storing per-note fields keeps old `main` builds able to
save without losing anchors/links; model caching avoids rebuilding shapes on text
edits. There are no connect/delete modes: middle-click and pin clicks feed the same
`handleDeskClick`, pending is transient, and an invisible TapHandler overlay leaves
left clicks, cursor feedback, and Flickable scrolling untouched (a MouseArea overlay
would interfere; Qt 6.12 probes: left click pass-through, middle position relative to
overlay, pin TapHandler exclusivity, Flickable drag/wheel under overlay). Middle-click
coordinates add `root.band` because the overlay starts below the top band. Pins are
interactive so endpoints can be re-positioned after source/render switches or content
changes alter note dimensions (normalised anchors inherently drift when the note
resizes); drag uses a transient override and one commit on release, with pointer
coords mapped through the note item so tilt/scale are handled. Qt 6.12
QQuickMouseArea source confirms the double-click second release emits `released`
without `clicked`, hence the `handledDouble` guard; double-click reuses `deleteAnchor`
so cascade/orphan pruning stays in one place. Offscreen Node harness (extracted actual
JS helpers) verifies catenary sag/taut/vertical fallback, prune cascade, link
create/reuse/duplicate/cancel, delete cascade with shared anchors, visible-model
filtering for stack vs detached notes, anchorPoint drag override (pin id / link
anchorId), drag clamping, commitAnchorDrag rounding/notes/pending update/no-op, cancel,
`cancelPendingAnchor`, no-mode `handleDeskClick`, and delete state cleanup; Qt 6.12
`ShapePath` enum/`Repeater` Shape test passed.

## Tooling and verification

- Format: `qmlformat -i src/StickyNotes.qml`; parse check:
  `qmlformat -n src/StickyNotes.qml >/dev/null`.
- Reload: `dms ipc call plugin-scan rescan stickyNotes`; force a real remount with
  `dms ipc call desktopWidget disable <instanceId>` then `enable <instanceId>` if
  needed. Check `journalctl --user -u dms` for `qml:` errors.
- New QML files require restarting the DMS shell (`systemctl --user restart dms`) —
  Dux caches plugin folders (per `AGENTS.md`).
- Offscreen checks used here: Qt 5.15 `qmltestrunner` (Flickable/MouseArea click,
  wheel, drag; readOnly focus + `Ctrl+M`; `opacity: 0` focus retention; MarkdownText
  `TextEdit` checkbox clicks: an unfocused editable `TextEdit` with
  `activeFocusOnPress: false` toggles checkboxes without taking focus, `TapHandler`
  fires, a behind `MouseArea` catches blank-space clicks, and `readOnly: true`
  disables checkbox clicks; `TextEdit.text` round-trip normalization confirmed) and
  Qt 6.12 `qml6` with `QT_QPA_PLATFORM=offscreen` (MarkdownText `implicitWidth` /
  `implicitHeight`, auto-size binding chain without loops). Run with
  `QT_FORCE_STDERR_LOGGING=1` so `console.log` appears.
- Locked desktop: `dms screenshot output ...` captures the lock screen only. Verify
  interactive behavior after unlocking instead of claiming a screenshot proves it.
