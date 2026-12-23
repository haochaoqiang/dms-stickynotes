import QtQuick
import QtQuick.Effects
import QtQuick.Shapes
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Common
import qs.DCommon.Widgets

Item {
    id: root

    property var pluginService: null
    property string pluginId: ""
    property string instanceId: ""
    property var instanceData: null
    property var screen: null
    property bool acceptsKeyboardFocus: true
    property real widgetWidth: 300
    property real widgetHeight: 320
    property real defaultWidth: 300
    property real defaultHeight: 320
    property real minWidth: 220
    property real minHeight: 220
    property real minDetachedWidth: 180
    property real minDetachedHeight: 160
    property real maxAutoWidth: 420
    property var notes: []
    property var renderedNotes: ({
    })
    property int current: 0
    property bool ready: false
    property string problem: ""
    property string lastWritten: ""
    property var trash: null
    property var deskIds: []
    property var hitRegions: []
    property var noteItems: ({
    })
    property string deskMode: ""
    property var pendingAnchor: null
    property var dragAnchor: null
    property var linkModels: []
    property var pinModels: []
    property string linkSignature: ""
    property var swingStates: ({
    })
    property int swingTick: 0
    property bool swingRunning: false
    property int settingsRevision: 0
    // Pointer gestures that start on the stack surface. The stack itself never
    // moves mid-gesture, so its local coordinates stay stable; the desk surface
    // draws the moving preview and the result is applied on release.
    property bool movingStack: false
    property point stackDelta: Qt.point(0, 0)
    property bool tearing: false
    property point tearPos: Qt.point(0, 0)
    property bool dropHover: false
    readonly property var colors: ["#fff1a8", "#ffd1d3", "#cfeccf", "#cfe7f6", "#e4d8f5", "#fbe1c3"]
    readonly property var fonts: ["Gochi Hand", "Sans Serif", "Monospace"]
    readonly property var fontLabels: ["Handwriting", "Shell font", "Mono"]
    readonly property string handFont: setting("handwritingFont", "Gochi Hand") || "Gochi Hand"
    readonly property real textScale: setting("textSize", 100) / 100
    readonly property string customFolder: (setting("notesFolder", "") || "").trim()
    readonly property string notesFolder: resolveFolder(customFolder)
    readonly property color ink: "#3f3528"
    readonly property real band: Theme.iconSize + Theme.spacingXS
    readonly property real buttonSize: Theme.iconSize + Theme.spacingXXS
    readonly property real margin: Theme.spacingM
    readonly property real edgeGap: 6
    readonly property var stackNotes: notes.filter((n) => {
        return !n.detached;
    })
    readonly property var activeNote: stackNotes.length ? stackNotes[Math.max(0, Math.min(current, stackNotes.length - 1))] : null
    readonly property string activeId: activeNote ? activeNote.id : ""
    readonly property string activeText: activeNote ? activeNote.text : ""
    readonly property bool activeRendered: noteRendered(activeId)
    readonly property bool chrome: hover.hovered || editor.editing
    // Dux's content loader is our parent and carries the widget geometry, which
    // gives the stack's on-screen origin and Dux's own position saving.
    readonly property var hostGeometry: parent && parent.geometry !== undefined ? parent.geometry : null
    readonly property point stackOrigin: hostGeometry ? Qt.point(hostGeometry.widgetX, hostGeometry.widgetY) : Qt.point(0, 0)
    // The part of the screen left after panels (Dux's bar, docks, or any other
    // layer-shell client) reserve their exclusive zones. A probe surface that
    // honours those zones reports the size; Dux's bar and dock settings tell
    // which edge the space came from.
    readonly property rect workArea: {
        const sw = screen ? screen.width : 1920;
        const sh = screen ? screen.height : 1080;
        const w = probe.width > 0 ? Math.min(probe.width, sw) : sw;
        const h = probe.height > 0 ? Math.min(probe.height, sh) : sh;
        const edges = reservedEdges();
        return Qt.rect(startInset(sw - w, edges.left, edges.right), startInset(sh - h, edges.top, edges.bottom), w, h);
    }
    readonly property real maxDetachedWidth: Math.min(maxAutoWidth, Math.max(minDetachedWidth, workArea.width - 2 * edgeGap))
    readonly property real maxDetachedHeight: Math.max(minDetachedHeight, workArea.height - 2 * edgeGap)
    readonly property real activeAutoWidth: Math.max(minDetachedWidth, Math.min(Math.ceil(activeNatural.implicitWidth) + 2 * editor.horizontalPadding, maxDetachedWidth))
    readonly property real activeAutoHeight: Math.max(minDetachedHeight, Math.min(Math.ceil(activeWrapped.implicitHeight + editor.topPadding + editor.bottomPadding) + 2 * band + Theme.spacingXS, maxDetachedHeight))

    function noteById(id) {
        return notes.find((n) => {
            return n.id === id;
        }) || null;
    }

    function noteRendered(id) {
        return !!renderedNotes[id];
    }

    function setRendered(id, value) {
        if (!id || !!renderedNotes[id] === !!value)
            return ;

        const next = Object.assign({
        }, renderedNotes);
        if (value)
            next[id] = true;
        else
            delete next[id];
        renderedNotes = next;
    }

    function toggleStackRender() {
        const next = !activeRendered;
        setRendered(activeId, next);
        if (!next)
            Qt.callLater(() => {
            return editor.forceActiveFocus();
        });

    }

    function taskStates(text) {
        const states = [];
        const re = /^[ \t]*[-*+][ \t]+\[([ xX])\]/gm;
        let match;
        while ((match = re.exec(text || "")) !== null)states.push(match[1] !== " ")
        return states;
    }

    function changedTaskIndex(before, after) {
        if (before.length !== after.length)
            return -1;

        for (let i = 0; i < before.length; i++) {
            if (before[i] !== after[i])
                return i;

        }
        return -1;
    }

    function toggleTaskAt(text, index) {
        let count = 0;
        return (text || "").replace(/^([ \t]*[-*+][ \t]+)\[([ xX])\]/gm, (match, prefix, mark) => {
            if (count++ !== index)
                return match;

            return prefix + "[" + (mark === " " ? "x" : " ") + "]";
        });
    }

    function syncStackPreview() {
        stackPreviewText.text = activeText;
        stackPreviewText.baselineStates = taskStates(stackPreviewText.text);
    }

    function newGraphId() {
        return Date.now().toString(36) + Math.random().toString(36).slice(2);
    }

    function cloneGraphNotes() {
        return notes.map((n) => {
            const copy = Object.assign({
            }, n);
            if (Array.isArray(n.anchors))
                copy.anchors = n.anchors.map((a) => {
                return Object.assign({
                }, a);
            });

            if (Array.isArray(n.links))
                copy.links = n.links.map((l) => {
                return Object.assign({
                }, l);
            });

            return copy;
        });
    }

    function pruneGraph(nextNotes) {
        const anchorIds = {
        };
        for (const n of nextNotes) {
            if (!Array.isArray(n.anchors))
                continue;

            n.anchors = n.anchors.filter((a) => {
                return a && typeof a.id === "string" && Number.isFinite(a.u) && Number.isFinite(a.v);
            });
            for (const a of n.anchors) anchorIds[a.id] = true
        }
        for (const n of nextNotes) {
            if (!Array.isArray(n.links))
                continue;

            n.links = n.links.filter((l) => {
                return l && typeof l.id === "string" && anchorIds[l.from] && anchorIds[l.to];
            });
            if (!n.links.length)
                delete n.links;

        }
        const degree = {
        };
        for (const n of nextNotes) {
            for (const l of (n.links || [])) {
                degree[l.from] = (degree[l.from] || 0) + 1;
                degree[l.to] = (degree[l.to] || 0) + 1;
            }
        }
        for (const n of nextNotes) {
            if (Array.isArray(n.anchors)) {
                const kept = n.anchors.filter((a) => {
                    return degree[a.id] > 0;
                });
                if (kept.length)
                    n.anchors = kept;
                else
                    delete n.anchors;
            }
        }
        return nextNotes;
    }

    function refreshLinkModels() {
        const byId = {
        };
        const anchorsById = {
        };
        const anchorNoteId = {
        };
        for (const n of notes) {
            byId[n.id] = n;
            if (!Array.isArray(n.anchors))
                continue;

            for (const a of n.anchors) {
                anchorsById[a.id] = a;
                anchorNoteId[a.id] = n.id;
            }
        }
        const models = [];
        const pins = {
        };
        for (const n of notes) {
            if (!Array.isArray(n.links))
                continue;

            for (const l of n.links) {
                const fromAnchor = anchorsById[l.from];
                const toAnchor = anchorsById[l.to];
                if (!fromAnchor || !toAnchor)
                    continue;

                const fromNote = byId[anchorNoteId[l.from]];
                const toNote = byId[anchorNoteId[l.to]];
                if (!fromNote || !toNote || !fromNote.detached || !toNote.detached)
                    continue;

                models.push({
                    "id": l.id,
                    "length": Number.isFinite(l.length) ? l.length : 0,
                    "from": {
                        "anchorId": l.from,
                        "noteId": fromNote.id,
                        "u": fromAnchor.u,
                        "v": fromAnchor.v
                    },
                    "to": {
                        "anchorId": l.to,
                        "noteId": toNote.id,
                        "u": toAnchor.u,
                        "v": toAnchor.v
                    }
                });
                pins[l.from] = {
                    "id": l.from,
                    "noteId": fromNote.id,
                    "u": fromAnchor.u,
                    "v": fromAnchor.v
                };
                pins[l.to] = {
                    "id": l.to,
                    "noteId": toNote.id,
                    "u": toAnchor.u,
                    "v": toAnchor.v
                };
            }
        }
        const pinList = Object.keys(pins).map((id) => {
            return pins[id];
        });
        const signature = JSON.stringify([models, pinList]);
        if (signature === linkSignature)
            return ;

        linkSignature = signature;
        linkModels = models;
        pinModels = pinList;
    }

    function registerNoteItem(id, item) {
        const next = Object.assign({
        }, noteItems);
        next[id] = item;
        noteItems = next;
    }

    function unregisterNoteItem(id, item) {
        if (noteItems[id] !== item)
            return ;

        const next = Object.assign({
        }, noteItems);
        delete next[id];
        noteItems = next;
    }

    function anchorPoint(anchor) {
        if (!anchor)
            return null;

        const item = noteItems[anchor.noteId];
        if (!item)
            return null;

        const w = item.width;
        const h = item.height;
        const cx = item.x + w / 2;
        const cy = item.y + h / 2;
        const s = item.scale || 1;
        const r = (item.rotation || 0) * Math.PI / 180;
        const anchorId = anchor.id || anchor.anchorId || "";
        const dragged = dragAnchor && anchorId && dragAnchor.id === anchorId;
        const u = dragged ? dragAnchor.u : anchor.u;
        const v = dragged ? dragAnchor.v : anchor.v;
        const lx = (u * w - w / 2) * s;
        const ly = (v * h - h / 2) * s;
        return {
            "x": cx + lx * Math.cos(r) - ly * Math.sin(r),
            "y": cy + lx * Math.sin(r) + ly * Math.cos(r)
        };
    }

    function nearestAnchor(noteId, x, y, w, h) {
        if (!w || !h)
            return null;

        let best = null;
        let bestDist = 12;
        for (const a of pinModels) {
            if (a.noteId !== noteId)
                continue;

            const d = Math.hypot(a.u * w - x, a.v * h - y);
            if (d <= bestDist) {
                best = a;
                bestDist = d;
            }
        }
        return best;
    }

    function toggleDeskMode(mode) {
        const next = deskMode === mode ? "" : mode;
        deskMode = next;
        pendingAnchor = null;
        dragAnchor = null;
        if (next)
            Qt.callLater(() => {
            return deskKeyCatcher.forceActiveFocus();
        });

    }

    function exitDeskMode() {
        if (deskMode === "" && !pendingAnchor && !dragAnchor)
            return ;

        deskMode = "";
        pendingAnchor = null;
        dragAnchor = null;
    }

    function startAnchorDrag(anchorId, noteId, u, v) {
        if (!anchorId || !noteId)
            return ;

        dragAnchor = {
            "id": anchorId,
            "noteId": noteId,
            "u": Math.max(0, Math.min(1, u)),
            "v": Math.max(0, Math.min(1, v))
        };
    }

    function cancelAnchorDrag() {
        dragAnchor = null;
    }

    function commitAnchorDrag() {
        if (!dragAnchor)
            return ;

        const dragged = dragAnchor;
        dragAnchor = null;
        const next = cloneGraphNotes();
        let changed = false;
        let movedU = 0;
        let movedV = 0;
        for (const n of next) {
            if (!Array.isArray(n.anchors))
                continue;

            const anchor = n.anchors.find((a) => {
                return a.id === dragged.id;
            });
            if (!anchor)
                continue;

            const u = Math.round(dragged.u * 10000) / 10000;
            const v = Math.round(dragged.v * 10000) / 10000;
            if (anchor.u !== u || anchor.v !== v) {
                anchor.u = u;
                anchor.v = v;
                changed = true;
                movedU = u;
                movedV = v;
            }
            break;
        }
        if (!changed)
            return ;

        notes = next;
        saveTimer.restart();
        if (pendingAnchor && pendingAnchor.id === dragged.id)
            pendingAnchor = {
            "id": dragged.id,
            "noteId": dragged.noteId,
            "u": movedU,
            "v": movedV
        };

    }

    function handleDeskClick(noteId, x, y, w, h) {
        if (deskMode !== "link" || !w || !h)
            return ;

        const u = Math.max(0, Math.min(1, x / w));
        const v = Math.max(0, Math.min(1, y / h));
        if (pendingAnchor && pendingAnchor.noteId === noteId) {
            const px = pendingAnchor.u * w;
            const py = pendingAnchor.v * h;
            if (Math.hypot(px - x, py - y) <= 12) {
                pendingAnchor = null;
                return ;
            }
        }
        const hit = nearestAnchor(noteId, x, y, w, h);
        const target = hit ? {
            "id": hit.id,
            "noteId": noteId,
            "u": hit.u,
            "v": hit.v
        } : {
            "id": "",
            "noteId": noteId,
            "u": u,
            "v": v
        };
        if (!pendingAnchor) {
            pendingAnchor = target;
            return ;
        }
        commitLink(pendingAnchor, target);
    }

    function commitLink(from, to) {
        if (!from || !to) {
            pendingAnchor = null;
            return ;
        }
        if (from.id && to.id && from.id === to.id) {
            pendingAnchor = null;
            return ;
        }
        if (from.id && to.id) {
            let duplicate = false;
            for (const n of notes) {
                for (const l of (n.links || [])) {
                    if ((l.from === from.id && l.to === to.id) || (l.from === to.id && l.to === from.id)) {
                        duplicate = true;
                        break;
                    }
                }
                if (duplicate)
                    break;

            }
            if (duplicate) {
                pendingAnchor = null;
                return ;
            }
        }
        const next = cloneGraphNotes();
        const src = next.find((n) => {
            return n.id === from.noteId;
        });
        const dst = next.find((n) => {
            return n.id === to.noteId;
        });
        if (!src || !dst) {
            pendingAnchor = null;
            return ;
        }
        let fromAnchor = null;
        if (from.id)
            fromAnchor = (src.anchors || []).find((a) => {
            return a.id === from.id;
        });

        if (!fromAnchor) {
            fromAnchor = {
                "id": newGraphId(),
                "u": from.u,
                "v": from.v
            };
            if (!Array.isArray(src.anchors))
                src.anchors = [];

            src.anchors.push(fromAnchor);
        }
        let toAnchor = null;
        if (to.id)
            toAnchor = (dst.anchors || []).find((a) => {
            return a.id === to.id;
        });

        if (!toAnchor) {
            toAnchor = {
                "id": newGraphId(),
                "u": to.u,
                "v": to.v
            };
            if (!Array.isArray(dst.anchors))
                dst.anchors = [];

            dst.anchors.push(toAnchor);
        }
        if (fromAnchor.id === toAnchor.id) {
            pendingAnchor = null;
            return ;
        }
        const pa = anchorPoint({
            "noteId": from.noteId,
            "u": fromAnchor.u,
            "v": fromAnchor.v
        });
        const pb = anchorPoint({
            "noteId": to.noteId,
            "u": toAnchor.u,
            "v": toAnchor.v
        });
        const d = pa && pb ? Math.hypot(pb.x - pa.x, pb.y - pa.y) : 100;
        const length = Math.round(d + Math.max(24, d * 0.08));
        if (!Array.isArray(src.links))
            src.links = [];

        src.links.push({
            "id": newGraphId(),
            "from": fromAnchor.id,
            "to": toAnchor.id,
            "length": length
        });
        notes = next;
        saveTimer.restart();
        pendingAnchor = null;
    }

    function deleteAnchor(anchorId) {
        if (!anchorId)
            return ;

        const next = cloneGraphNotes();
        for (const n of next) {
            if (Array.isArray(n.anchors))
                n.anchors = n.anchors.filter((a) => {
                return a.id !== anchorId;
            });

            if (Array.isArray(n.links))
                n.links = n.links.filter((l) => {
                return l.from !== anchorId && l.to !== anchorId;
            });

        }
        pruneGraph(next);
        notes = next;
        saveTimer.restart();
        if (pendingAnchor && pendingAnchor.id === anchorId)
            pendingAnchor = null;

        if (dragAnchor && dragAnchor.id === anchorId)
            dragAnchor = null;

    }

    function kickSwings(noteId, dx, dy) {
        if (!Number.isFinite(dx) || !Number.isFinite(dy) || (Math.abs(dx) < 0.01 && Math.abs(dy) < 0.01))
            return ;

        let touched = false;
        for (const l of linkModels) {
            if (l.from.noteId !== noteId && l.to.noteId !== noteId)
                continue;

            let st = swingStates[l.id];
            if (!st) {
                st = {
                    "x": 0,
                    "v": 0
                };
                swingStates[l.id] = st;
            }
            st.v = Math.max(-240, Math.min(240, st.v + dx * 3 + dy * 0.5));
            touched = true;
        }
        if (touched)
            swingRunning = true;

    }

    function stepSwing() {
        let active = false;
        for (const id of Object.keys(swingStates)) {
            const st = swingStates[id];
            if (!st)
                continue;

            const a = -110 * st.x - 3.2 * st.v;
            st.v += a * 0.033;
            st.x += st.v * 0.033;
            if (Math.abs(st.x) < 0.06 && Math.abs(st.v) < 0.4) {
                st.x = 0;
                st.v = 0;
            } else {
                active = true;
            }
        }
        swingTick++;
        if (!active)
            swingRunning = false;

    }

    function sinhSafe(x) {
        const e = Math.exp(x);
        return (e - 1 / e) / 2;
    }

    function coshSafe(x) {
        const e = Math.exp(x);
        return (e + 1 / e) / 2;
    }

    function atanhSafe(x) {
        const z = Math.max(-0.999999, Math.min(0.999999, x));
        return 0.5 * Math.log((1 + z) / (1 - z));
    }

    function ropeCurve(link) {
        void swingTick;
        const a = anchorPoint(link.from);
        const b = anchorPoint(link.to);
        if (!a || !b)
            return [];

        const dx = b.x - a.x;
        const dy = b.y - a.y;
        const dist = Math.hypot(dx, dy);
        if (dist < 0.5)
            return [];

        const rope = Math.max(Number.isFinite(link.length) ? link.length : 0, dist);
        const slack = rope - dist;
        const count = Math.max(8, Math.min(44, Math.ceil(dist / 18)));
        const sign = dx < 0 ? -1 : 1;
        const h = Math.abs(dx);
        let aParam = 0;
        let xA = 0;
        let catenary = false;
        if (slack > 0.5 && h > 1) {
            const S = Math.sqrt(Math.max(0, rope * rope - dy * dy)) / 2;
            const R = 2 * S / h;
            if (R >= 1) {
                let lo = 1e-06;
                let hi = 1;
                let guard = 0;
                while (sinhSafe(hi) / hi < R && hi < 80 && guard++ < 40)hi *= 2
                if (hi < 80 && sinhSafe(hi) / hi >= R) {
                    for (let k = 0; k < 40; k++) {
                        const mid = (lo + hi) / 2;
                        if (sinhSafe(mid) / mid < R)
                            lo = mid;
                        else
                            hi = mid;
                    }
                    const u = (lo + hi) / 2;
                    aParam = h / (2 * u);
                    xA = -aParam * atanhSafe(dy / rope) - h / 2;
                    catenary = true;
                }
            }
        }
        const c = catenary ? aParam * coshSafe(xA / aParam) : 0;
        const sag = catenary ? 0 : Math.sqrt(Math.max(0, 3 * dist * slack / 8));
        const st = swingStates[link.id];
        const swing = st ? st.x : 0;
        const pts = [];
        for (let i = 0; i <= count; i++) {
            const t = i / count;
            let x = a.x + dx * t;
            let y;
            if (catenary) {
                const s = t * h;
                const yRel = c - aParam * coshSafe((s + xA) / aParam);
                x = a.x + sign * s;
                y = a.y + yRel;
            } else {
                y = a.y + dy * t + sag * 4 * t * (1 - t);
            }
            pts.push(Qt.point(x + swing * Math.sin(Math.PI * t), y));
        }
        return pts;
    }

    // Per-instance settings, falling back to the plugin-wide ones.
    function setting(key, fallback) {
        void instanceData;
        void settingsRevision;
        return pluginService ? pluginService.loadPluginData(pluginId, key, fallback) : fallback;
    }

    function resolveFolder(path) {
        const home = Quickshell.env("HOME");
        if (!path)
            return (Quickshell.env("XDG_DATA_HOME") || home + "/.local/share") + "/sticky-notes";

        return path.trim().replace(/^~(?=\/|$)/, home).replace(/(.)\/+$/, "$1");
    }

    // The default folder is created on demand; a folder chosen in the settings
    // must already exist, so a typo can't silently start an empty stack.
    function folderCommand() {
        if (!customFolder)
            return ["mkdir", "-p", notesFolder];

        return ["test", "-d", notesFolder, "-a", "-w", notesFolder];
    }

    function openStore() {
        if (saveTimer.running)
            persist();

        ready = false;
        notes = [];
        lastWritten = "";
        problem = "";
        store.path = "";
        makeFolder.running = false;
        if (!notesFolder.startsWith("/")) {
            problem = "Notes folder must be an absolute path or start with ~";
            return ;
        }
        makeFolder.running = true;
    }

    function fontFamily(name) {
        if (name === "Sans Serif")
            return Theme.fontFamily;

        if (name === "Monospace")
            return Theme.monoFontFamily;

        return handFont;
    }

    function fontSize(name) {
        const base = name === "Sans Serif" || name === "Monospace" ? Theme.fontSizeLarge : Theme.fontSizeXLarge;
        return Math.round(base * textScale);
    }

    function nextFont(name) {
        return fonts[(Math.max(0, fonts.indexOf(name)) + 1) % fonts.length];
    }

    function tiltFor(id) {
        let hash = 0;
        for (let i = 0; i < id.length; i++) hash = (hash * 31 + id.charCodeAt(i)) % 997
        return (hash % 5 - 2) * 0.7;
    }

    function topZ() {
        return notes.reduce((z, n) => {
            return Math.max(z, n.z || 0);
        }, 0);
    }

    function update(id, changes) {
        const index = notes.findIndex((n) => {
            return n.id === id;
        });
        if (index < 0)
            return ;

        const copy = notes.slice();
        copy[index] = Object.assign({
        }, copy[index], changes);
        notes = copy;
        saveTimer.restart();
    }

    function persist() {
        if (!ready)
            return ;

        saveTimer.stop();
        // Nothing was loaded and nothing has been written yet, so an empty
        // save could only overwrite a file this stack never saw.
        if (!lastWritten && !notes.length)
            return ;

        lastWritten = JSON.stringify({
            "version": 1,
            "notes": notes
        }, null, 2) + "\n";
        store.setText(lastWritten);
    }

    function addNote(text) {
        if (!ready)
            return ;

        // A blank sheet is already waiting; don't pile up empty ones.
        if (activeNote && !activeNote.text.trim() && !text) {
            editor.forceActiveFocus();
            return ;
        }
        const copy = notes.slice();
        copy.push({
            "id": Date.now().toString(36) + Math.random().toString(36).slice(2),
            "text": text || "",
            "color": activeNote ? colors[(colors.indexOf(activeNote.color) + 1) % colors.length] : colors[0],
            "font": activeNote ? activeNote.font : fonts[0]
        });
        notes = copy;
        current = stackNotes.length - 1;
        persist();
        editor.forceActiveFocus();
        if (text)
            editor.cursorPosition = text.length;

    }

    function deleteNote(id) {
        const index = notes.findIndex((n) => {
            return n.id === id;
        });
        if (index < 0)
            return ;

        trash = {
            "note": notes[index],
            "index": index
        };
        const copy = notes.slice();
        copy.splice(index, 1);
        notes = copy;
        current = Math.max(0, Math.min(current, stackNotes.length - 1));
        persist();
        undoTimer.restart();
    }

    function undoDelete() {
        if (!trash)
            return ;

        const copy = notes.slice();
        copy.splice(Math.min(trash.index, copy.length), 0, trash.note);
        notes = copy;
        if (!trash.note.detached)
            current = stackNotes.findIndex((n) => {
            return n.id === trash.note.id;
        });

        trash = null;
        undoTimer.stop();
        persist();
    }

    function navigate(offset) {
        const target = Math.max(0, Math.min(stackNotes.length - 1, current + offset));
        if (target === current)
            return ;

        if (saveTimer.running)
            persist();

        current = target;
        pageIn.offset = offset * 14;
        pageIn.restart();
    }

    // Which edges Dux's own bars and docks reserve, and how much where known.
    function reservedEdges() {
        const edges = ["top", "bottom", "left", "right"];
        const found = {
        };
        edges.forEach((e) => {
            return found[e] = {
                "bar": false,
                "dock": 0
            };
        });
        try {
            for (const bar of SettingsData.barConfigs) {
                if (bar.enabled && (bar.visible ?? true) && !bar.autoHide && SettingsData.barConfigCoversScreen(bar, screen))
                    found[edges[[0, 1, 2, 3, 0, 1][bar.position] ?? 0]].bar = true;

            }
            edges.forEach((e) => {
                return found[e].dock = SettingsData.dockReservationForEdge(screen, e) || 0;
            });
        } catch (error) {
        }
        return found;
    }

    // How much of an axis's reserved space sits at its start (top or left) edge.
    function startInset(total, start, end) {
        const atStart = start.bar || start.dock > 0;
        const atEnd = end.bar || end.dock > 0;
        if (total <= 0 || (atEnd && !atStart))
            return 0;

        if (!atEnd)
            return total;

        if (!end.bar)
            return Math.max(0, total - end.dock);

        if (!start.bar)
            return Math.min(total, start.dock);

        return total / 2;
    }

    // Keep a w×h box inside the work area.
    function clampToArea(x, y, w, h) {
        // A small gap so a tilted sheet's corner doesn't touch a panel.
        const gap = edgeGap;
        const a = workArea;
        return Qt.point(Math.max(a.x + gap, Math.min(x, a.x + a.width - w - gap)), Math.max(a.y + gap, Math.min(y, a.y + a.height - h - gap)));
    }

    function detachAt(id, x, y) {
        if (!screen)
            return ;

        const index = stackNotes.findIndex((n) => {
            return n.id === id;
        });
        const size = Qt.size(root.activeAutoWidth, root.activeAutoHeight);
        update(id, {
            "detached": true,
            "x": Math.round(clampToArea(x, y, size.width, size.height).x),
            "y": Math.round(clampToArea(x, y, size.width, size.height).y),
            "z": topZ() + 1
        });
        current = Math.max(0, Math.min(index, stackNotes.length - 1));
        persist();
    }

    function peelBeside(id) {
        // Place the sheet next to the stack, on whichever side has room.
        const right = stackOrigin.x + width + 8;
        const x = right + root.activeAutoWidth <= workArea.x + workArea.width ? right : stackOrigin.x - root.activeAutoWidth - 8;
        detachAt(id, x, stackOrigin.y + margin);
    }

    function returnToStack(id) {
        update(id, {
            "detached": false
        });
        current = Math.max(0, stackNotes.findIndex((n) => {
            return n.id === id;
        }));
        persist();
    }

    function stackDrop() {
        const g = hostGeometry;
        const p = g.dragMoveTo(g.widgetX, g.widgetY, stackDelta.x, stackDelta.y);
        // The transparent shadow margin may overlap a panel; the paper may not.
        const c = clampToArea(p.x + margin, p.y + margin, width - 2 * margin, height - 2 * margin);
        return Qt.point(c.x - margin, c.y - margin);
    }

    function overStack(cx, cy) {
        return cx >= stackOrigin.x && cx <= stackOrigin.x + width && cy >= stackOrigin.y && cy <= stackOrigin.y + height;
    }

    function syncEditor() {
        editor.syncing = true;
        editor.text = activeText;
        editor.syncing = false;
    }

    onActiveIdChanged: {
        syncEditor();
        if (activeRendered)
            syncStackPreview();

    }
    onActiveRenderedChanged: {
        if (activeRendered)
            syncStackPreview();

    }
    onNotesFolderChanged: openStore()
    onActiveTextChanged: {
        if (!editor.editing && editor.text !== activeText)
            syncEditor();

        if (activeRendered)
            syncStackPreview();

    }
    onNotesChanged: {
        const ids = notes.filter((n) => {
            return n.detached;
        }).map((n) => {
            return n.id;
        });
        if (ids.join() !== deskIds.join())
            deskIds = ids;

        refreshLinkModels();
    }
    Component.onDestruction: {
        if (saveTimer.running)
            persist();

    }

    Timer {
        id: saveTimer

        interval: 600
        onTriggered: root.persist()
    }

    Timer {
        id: swingTimer

        interval: 33
        repeat: true
        running: root.swingRunning
        onTriggered: root.stepSwing()
    }

    Timer {
        id: undoTimer

        interval: 6000
        onTriggered: root.trash = null
    }

    Connections {
        function onPluginDataChanged(changedPluginId) {
            if (changedPluginId === root.pluginId)
                root.settingsRevision++;

        }

        target: root.pluginService
        enabled: root.pluginService !== null
    }

    Process {
        id: makeFolder

        command: root.folderCommand()
        running: true
        onExited: (code) => {
            if (code === 0)
                store.path = root.notesFolder + "/notes.json";
            else if (root.customFolder)
                root.problem = "Notes folder doesn't exist or isn't writable: " + root.customFolder;
            else
                root.problem = "Couldn't create the notes folder";
        }
    }

    FileView {
        id: store

        path: ""
        blockWrites: true
        atomicWrites: true
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            const raw = text();
            // Our own write echoing back, or another stack's change arriving
            // while we still have unsaved edits (ours win on the next save).
            if (raw === root.lastWritten || (root.ready && saveTimer.running))
                return ;

            try {
                const data = JSON.parse(raw);
                if (data.version !== 1 || !Array.isArray(data.notes) || !data.notes.every((n) => {
                    return n && typeof n.id === "string" && typeof n.text === "string" && typeof n.color === "string" && typeof n.font === "string";
                }))
                    throw new Error("Invalid notes format");

                root.lastWritten = raw;
                root.notes = root.pruneGraph(data.notes);
                root.current = Math.max(0, Math.min(root.current, root.stackNotes.length - 1));
                root.ready = true;
                root.problem = "";
            } catch (error) {
                root.problem = "Couldn't read notes.json — left it untouched";
                console.warn("Sticky Notes: " + error);
            }
        }
        onLoadFailed: (error) => {
            // A missing file is a fresh start; the first save creates it.
            if (error === FileViewError.FileNotFound) {
                root.ready = true;
                root.problem = "";
            } else {
                root.problem = "Couldn't read notes.json";
            }
        }
        onSaved: root.problem = ""
        onSaveFailed: root.problem = "Couldn't save — check folder permissions"
    }

    HoverHandler {
        id: hover
    }

    // Measures the active note's peeled-sheet size (natural width and height
    // when wrapped at that width) without depending on the stack's geometry.
    Text {
        id: activeNatural

        visible: false
        text: root.activeText
        textFormat: root.activeRendered ? Text.MarkdownText : Text.PlainText
        wrapMode: Text.NoWrap
        font: editor.font
    }

    Text {
        id: activeWrapped

        visible: false
        text: root.activeText
        textFormat: root.activeRendered ? Text.MarkdownText : Text.PlainText
        wrapMode: Text.Wrap
        width: Math.max(1, root.activeAutoWidth - 2 * editor.horizontalPadding)
        font: editor.font
    }

    Item {
        id: stack

        anchors.fill: parent
        anchors.margins: root.margin
        opacity: root.movingStack ? 0.3 : 1

        // Sheets underneath, tinted with the notes that are actually below.
        Repeater {
            model: Math.max(0, Math.min(2, root.stackNotes.length - 1))

            Sheet {
                required property int index

                anchors.fill: parent
                z: -index - 1
                band: false
                rotation: index === 0 ? 1.4 : -2
                paper: root.stackNotes[(root.current + index + 1) % root.stackNotes.length].color
            }

        }

        Sheet {
            id: top

            anchors.fill: parent
            paper: root.activeNote ? root.activeNote.color : root.colors[0]

            NumberAnimation {
                id: pageIn

                property real offset: 0

                target: pageShift
                property: "x"
                from: offset
                to: 0
                duration: 170
                easing.type: Easing.OutCubic
            }

            Rectangle {
                anchors.fill: parent
                radius: Theme.cornerRadiusXXS
                color: "transparent"
                border.width: 2
                border.color: Qt.rgba(0.25, 0.2, 0.1, 0.35)
                visible: root.dropHover
            }

            // Adhesive band: drag to move the stack, scroll to flip sheets.
            MouseArea {
                id: grip

                property point pressAt

                width: parent.width
                height: root.band
                cursorShape: pressed && root.movingStack ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                onPressed: (mouse) => {
                    return pressAt = Qt.point(mouse.x, mouse.y);
                }
                onPositionChanged: (mouse) => {
                    const dx = mouse.x - pressAt.x;
                    const dy = mouse.y - pressAt.y;
                    if (!root.movingStack && Math.hypot(dx, dy) > 6)
                        root.movingStack = !!root.hostGeometry;

                    if (root.movingStack)
                        root.stackDelta = Qt.point(dx, dy);

                }
                onReleased: {
                    if (root.movingStack) {
                        const g = root.hostGeometry;
                        const p = root.stackDrop();
                        g.savePosition(p.x, p.y);
                    }
                    root.movingStack = false;
                }
                onCanceled: root.movingStack = false
                onWheel: (wheel) => {
                    return root.navigate(wheel.angleDelta.y > 0 ? -1 : 1);
                }
            }

            Row {
                anchors.right: parent.right
                anchors.rightMargin: Theme.spacingXS
                y: (root.band - root.buttonSize) / 2
                spacing: 0

                IconButton {
                    icon: "chevron_left"
                    tip: "Previous note"
                    visible: root.chrome && root.stackNotes.length > 1
                    enabled: root.current > 0
                    onClicked: root.navigate(-1)
                }

                Text {
                    height: root.buttonSize
                    leftPadding: Theme.spacingXXS
                    rightPadding: Theme.spacingXXS
                    verticalAlignment: Text.AlignVCenter
                    visible: root.stackNotes.length > 1
                    text: (root.current + 1) + " / " + root.stackNotes.length
                    font.pixelSize: Theme.fontSizeSmall
                    font.family: Theme.fontFamily
                    color: root.ink
                    opacity: 0.55
                }

                IconButton {
                    icon: "chevron_right"
                    tip: "Next note"
                    visible: root.chrome && root.stackNotes.length > 1
                    enabled: root.current < root.stackNotes.length - 1
                    onClicked: root.navigate(1)
                }

                IconButton {
                    icon: "add"
                    tip: "New note (Ctrl+N)"
                    visible: root.chrome
                    enabled: root.ready
                    onClicked: root.addNote("")
                }

                IconButton {
                    icon: root.activeRendered ? "edit" : "visibility"
                    tip: root.activeRendered ? "Edit source (Ctrl+M)" : "Render Markdown (Ctrl+M)"
                    visible: root.chrome && !!root.activeNote
                    enabled: root.ready
                    onClicked: root.toggleStackRender()
                }

            }

            DTextEdit {
                id: editor

                property bool syncing: false
                property bool focused: false
                readonly property bool editing: focused && !root.activeRendered

                enabled: root.ready
                readOnly: root.activeRendered
                opacity: root.activeRendered ? 0 : 1
                backgroundColor: "transparent"
                borderWidth: 0
                focusedBorderWidth: 0
                topPadding: Theme.spacingXS
                textColor: root.ink
                placeholderColor: Qt.rgba(0.25, 0.2, 0.15, 0.45)
                hidePlaceholderOnFocus: false
                font.family: root.fontFamily(root.activeNote ? root.activeNote.font : root.fonts[0])
                font.pixelSize: root.fontSize(root.activeNote ? root.activeNote.font : root.fonts[0])
                placeholderText: !root.ready ? (root.problem || "Opening notes…") : root.activeNote ? "Write something…" : "Start typing to add a note"
                keyForwardTargets: [editorKeys]
                onFocusStateChanged: (hasFocus) => {
                    return focused = hasFocus;
                }
                onTextEdited: {
                    if (syncing || !editing)
                        return ;

                    if (root.activeNote)
                        root.update(root.activeId, {
                        "text": text
                    });
                    else if (text.length)
                        root.addNote(text);
                }

                anchors {
                    fill: parent
                    topMargin: root.band
                    bottomMargin: root.band + Theme.spacingS
                }

            }

            Item {
                id: stackPreviewArea

                visible: root.activeRendered

                anchors {
                    fill: parent
                    topMargin: root.band
                    bottomMargin: root.band + Theme.spacingS
                }

                DFlickable {
                    id: stackPreviewFlick

                    anchors.fill: parent
                    clip: true
                    contentWidth: width
                    contentHeight: Math.max(height, stackPreviewText.contentHeight + editor.topPadding + editor.bottomPadding)

                    MouseArea {
                        anchors.fill: parent
                        acceptedButtons: Qt.LeftButton
                        cursorShape: Qt.IBeamCursor
                        onClicked: {
                            root.setRendered(root.activeId, false);
                            Qt.callLater(() => {
                                return editor.forceActiveFocus();
                            });
                        }
                    }

                    TextEdit {
                        id: stackPreviewText

                        property var baselineStates: []

                        x: editor.horizontalPadding
                        y: editor.topPadding
                        width: Math.max(1, stackPreviewFlick.width - 2 * editor.horizontalPadding)
                        textFormat: TextEdit.MarkdownText
                        wrapMode: TextEdit.Wrap
                        font: editor.font
                        color: root.ink
                        activeFocusOnPress: false
                        activeFocusOnTab: false
                        selectByMouse: false
                        // Qt only forwards hover events to its text control when
                        // linkHovered has a handler; that is what enables the
                        // pointer cursor over task-list checkboxes.
                        onLinkHovered: (link) => {
                        }

                        TapHandler {
                            onTapped: Qt.callLater(() => {
                                const states = root.taskStates(stackPreviewText.text);
                                const index = root.changedTaskIndex(stackPreviewText.baselineStates, states);
                                if (index >= 0) {
                                    const sourceStates = root.taskStates(root.activeText);
                                    if (sourceStates.length === stackPreviewText.baselineStates.length)
                                        root.update(root.activeId, {
                                        "text": root.toggleTaskAt(root.activeText, index)
                                    });
                                    else
                                        root.update(root.activeId, {
                                        "text": stackPreviewText.text
                                    });
                                } else {
                                    root.setRendered(root.activeId, false);
                                    Qt.callLater(() => {
                                        return editor.forceActiveFocus();
                                    });
                                }
                            })
                        }

                    }

                }

            }

            Item {
                id: editorKeys

                Keys.onPressed: (event) => {
                    if (root.deskMode !== "" || root.pendingAnchor) {
                        root.exitDeskMode();
                        event.accepted = true;
                        return ;
                    }
                    const ctrl = event.modifiers & Qt.ControlModifier;
                    if (event.key === Qt.Key_Escape) {
                        if (!root.activeRendered)
                            root.setRendered(root.activeId, true);

                        editor.setFocus(false);
                    } else if (ctrl && event.key === Qt.Key_M)
                        root.toggleStackRender();
                    else if (ctrl && event.key === Qt.Key_N)
                        root.addNote("");
                    else if (ctrl && event.key === Qt.Key_PageUp)
                        root.navigate(-1);
                    else if (ctrl && event.key === Qt.Key_PageDown)
                        root.navigate(1);
                    else if (ctrl && event.key === Qt.Key_S)
                        root.persist();
                    else
                        return ;
                    event.accepted = true;
                }
            }

            Row {
                height: root.buttonSize
                spacing: Theme.spacingXXS
                visible: root.chrome && !!root.activeNote && !root.trash

                anchors {
                    left: parent.left
                    leftMargin: Theme.spacingS
                    bottom: parent.bottom
                    bottomMargin: Theme.spacingXS
                }

                Swatches {
                    anchors.verticalCenter: parent.verticalCenter
                    selected: root.activeNote ? root.activeNote.color : ""
                    onPicked: (color) => {
                        return root.update(root.activeId, {
                            "color": color
                        });
                    }
                }

                Item {
                    width: Theme.spacingXS
                    height: 1
                }

                IconButton {
                    icon: "text_fields"
                    tip: root.activeNote ? "Font: " + root.fontLabels[root.fonts.indexOf(root.nextFont(root.activeNote.font))] : ""
                    onClicked: root.update(root.activeId, {
                        "font": root.nextFont(root.activeNote.font)
                    })
                }

                IconButton {
                    icon: "delete"
                    tip: "Delete note"
                    onClicked: root.deleteNote(root.activeId)
                }

            }

            // Undo / problem banner, in place of the toolbar.
            Rectangle {
                height: root.buttonSize
                radius: height / 2
                color: Theme.inverseSurface
                visible: !!root.trash || (root.problem !== "" && root.ready)

                anchors {
                    left: parent.left
                    right: parent.right
                    bottom: parent.bottom
                    margins: Theme.spacingXS
                }

                Text {
                    anchors.left: parent.left
                    anchors.leftMargin: Theme.spacingM
                    anchors.right: undo.left
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.trash ? "Note deleted" : root.problem
                    elide: Text.ElideRight
                    color: Theme.inverseOnSurface
                    font.pixelSize: Theme.fontSizeSmall
                    font.family: Theme.fontFamily
                }

                Text {
                    id: undo

                    anchors.right: parent.right
                    anchors.rightMargin: Theme.spacingM
                    anchors.verticalCenter: parent.verticalCenter
                    visible: !!root.trash
                    text: "Undo"
                    color: Theme.inversePrimary
                    font.pixelSize: Theme.fontSizeSmall
                    font.weight: Font.Medium
                    font.family: Theme.fontFamily

                    MouseArea {
                        anchors.fill: parent
                        anchors.margins: -Theme.spacingS
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.undoDelete()
                    }

                }

            }

            // Dog-ear: drag it to tear the sheet off; click to peel it beside the stack.
            Item {
                id: corner

                property real extent: peel.containsMouse || peel.pressed ? 45 : 27

                anchors.right: parent.right
                anchors.bottom: parent.bottom
                width: extent
                height: extent
                visible: !!root.activeNote && !root.trash

                Canvas {
                    id: fold

                    property color paper: top.paper
                    property color under: root.stackNotes.length > 1 ? root.stackNotes[(root.current + 1) % root.stackNotes.length].color : Qt.darker(top.paper, 1.18)

                    anchors.fill: parent
                    onPaperChanged: requestPaint()
                    onUnderChanged: requestPaint()
                    onWidthChanged: requestPaint()
                    onPaint: {
                        const c = getContext("2d");
                        const s = width;
                        c.reset();
                        // What's revealed beneath the lifted corner.
                        c.fillStyle = under;
                        c.beginPath();
                        c.moveTo(s, 0);
                        c.lineTo(s, s);
                        c.lineTo(0, s);
                        c.closePath();
                        c.fill();
                        // The back of the folded flap.
                        const g = c.createLinearGradient(0, 0, s, s);
                        g.addColorStop(0, Qt.darker(paper, 1.04));
                        g.addColorStop(1, Qt.darker(paper, 1.16));
                        c.fillStyle = g;
                        c.beginPath();
                        c.moveTo(0, 0);
                        c.lineTo(s, 0);
                        c.lineTo(0, s);
                        c.closePath();
                        c.fill();
                        c.strokeStyle = Qt.rgba(0.2, 0.15, 0.05, 0.18);
                        c.lineWidth = 1;
                        c.beginPath();
                        c.moveTo(s, 0);
                        c.lineTo(0, s);
                        c.stroke();
                    }
                }

                MouseArea {
                    id: peel

                    property point pressAt

                    anchors.fill: parent
                    anchors.margins: -12
                    hoverEnabled: true
                    cursorShape: root.tearing ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                    onPressed: (mouse) => {
                        return pressAt = Qt.point(mouse.x, mouse.y);
                    }
                    onPositionChanged: (mouse) => {
                        if (!pressed)
                            return ;

                        if (!root.tearing && Math.hypot(mouse.x - pressAt.x, mouse.y - pressAt.y) > 6)
                            root.tearing = true;

                        if (root.tearing) {
                            const p = mapToItem(root, mouse.x, mouse.y);
                            // Hold the torn sheet by its corner, as you'd peel it.
                            root.tearPos = root.clampToArea(root.stackOrigin.x + p.x - root.activeAutoWidth + 20, root.stackOrigin.y + p.y - root.activeAutoHeight + 20, root.activeAutoWidth, root.activeAutoHeight);
                        }
                    }
                    onReleased: {
                        const id = root.activeId;
                        if (root.tearing)
                            root.detachAt(id, root.tearPos.x, root.tearPos.y);
                        else
                            root.peelBeside(id);
                        root.tearing = false;
                    }
                    onCanceled: root.tearing = false
                }

                DTooltipHost {
                    text: "Drag to peel off"
                    target: corner
                    hoverArea: peel
                }

                Behavior on extent {
                    NumberAnimation {
                        duration: 120
                        easing.type: Easing.OutCubic
                    }

                }

            }

            transform: Translate {
                id: pageShift
            }

        }

        Behavior on opacity {
            NumberAnimation {
                duration: 120
            }

        }

    }

    PanelWindow {
        id: probe

        screen: root.screen
        visible: !!root.screen
        color: "transparent"
        WlrLayershell.namespace: "dms:sticky-notes-workarea"
        WlrLayershell.layer: WlrLayer.Background
        WlrLayershell.exclusionMode: ExclusionMode.Normal
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

        anchors {
            left: true
            right: true
            top: true
            bottom: true
        }

        mask: Region {
        }

    }

    // Peeled sheets are ordinary items on one stationary, full-screen surface,
    // so dragging one never moves a Wayland surface. The input mask covers only
    // the sheets; clicks anywhere else reach the desktop.
    PanelWindow {
        id: desk

        screen: root.screen
        visible: !!root.screen && root.ready
        color: "transparent"
        WlrLayershell.namespace: "dms:sticky-notes-desk"
        WlrLayershell.layer: WlrLayer.Bottom
        WlrLayershell.exclusionMode: ExclusionMode.Ignore
        WlrLayershell.keyboardFocus: PopoutManager.screenshotActive ? WlrKeyboardFocus.None : WlrKeyboardFocus.OnDemand

        anchors {
            left: true
            right: true
            top: true
            bottom: true
        }

        Repeater {
            model: root.deskIds

            Item {
                id: loose

                required property string modelData
                readonly property var note: root.noteById(modelData)
                readonly property string noteText: note ? note.text : ""
                readonly property bool rendered: root.noteRendered(modelData)
                readonly property bool active: looseHover.hovered || looseEditor.editing || dragging
                property bool dragging: false
                property Region hit

                function raise() {
                    if ((note.z || 0) < root.topZ())
                        root.update(modelData, {
                        "z": root.topZ() + 1
                    });

                }

                function rebind() {
                    x = Qt.binding(() => {
                        return root.clampToArea(note ? note.x : 100, note ? note.y : 100, width, height).x;
                    });
                    y = Qt.binding(() => {
                        return root.clampToArea(note ? note.x : 100, note ? note.y : 100, width, height).y;
                    });
                }

                function syncPreview() {
                    loosePreviewText.text = loose.noteText;
                    loosePreviewText.baselineStates = root.taskStates(loosePreviewText.text);
                }

                x: root.clampToArea(note ? note.x : 100, note ? note.y : 100, width, height).x
                y: root.clampToArea(note ? note.x : 100, note ? note.y : 100, width, height).y
                width: Math.max(root.minDetachedWidth, Math.min(Math.ceil(naturalMeasure.implicitWidth) + 2 * looseEditor.horizontalPadding, root.maxDetachedWidth))
                height: Math.max(root.minDetachedHeight, Math.min(Math.ceil(loose.rendered ? loosePreviewText.contentHeight + looseEditor.topPadding + looseEditor.bottomPadding : looseEditor.contentHeight + looseEditor.topPadding + looseEditor.bottomPadding) + 2 * root.band + Theme.spacingXS, root.maxDetachedHeight))
                z: note ? (note.z || 0) : 0
                rotation: looseEditor.editing || dragging ? 0 : root.tiltFor(modelData)
                scale: dragging ? 1.02 : 1
                onRenderedChanged: {
                    if (rendered)
                        syncPreview();

                }
                onNoteTextChanged: {
                    if (!looseEditor.editing && looseEditor.text !== noteText) {
                        looseEditor.syncing = true;
                        looseEditor.text = noteText;
                        looseEditor.syncing = false;
                    }
                    if (rendered)
                        syncPreview();

                }
                Component.onCompleted: {
                    looseEditor.syncing = true;
                    looseEditor.text = noteText;
                    looseEditor.syncing = false;
                    if (rendered)
                        syncPreview();

                    root.hitRegions = root.hitRegions.concat([hit]);
                    root.registerNoteItem(modelData, loose);
                }
                Component.onDestruction: {
                    root.hitRegions = root.hitRegions.filter((r) => {
                        return r !== hit;
                    });
                    root.unregisterNoteItem(modelData, loose);
                }

                HoverHandler {
                    id: looseHover
                }

                Text {
                    id: naturalMeasure

                    visible: false
                    text: loose.noteText
                    textFormat: loose.rendered ? Text.MarkdownText : Text.PlainText
                    wrapMode: Text.NoWrap
                    font: looseEditor.font
                }

                Sheet {
                    anchors.fill: parent
                    paper: loose.note ? loose.note.color : root.colors[0]
                    lifted: loose.dragging

                    MouseArea {
                        property point lastScene: Qt.point(0, 0)

                        width: parent.width
                        height: root.band
                        cursorShape: loose.dragging ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                        drag.target: loose
                        drag.threshold: 4
                        drag.minimumX: root.clampToArea(-1e+06, -1e+06, loose.width, loose.height).x
                        drag.minimumY: root.clampToArea(-1e+06, -1e+06, loose.width, loose.height).y
                        drag.maximumX: root.clampToArea(1e+06, 1e+06, loose.width, loose.height).x
                        drag.maximumY: root.clampToArea(1e+06, 1e+06, loose.width, loose.height).y
                        onPressed: (mouse) => {
                            loose.raise();
                            lastScene = mapToItem(loose.parent, mouse.x, mouse.y);
                        }
                        onPositionChanged: (mouse) => {
                            if (drag.active) {
                                loose.dragging = true;
                                const scenePos = mapToItem(loose.parent, mouse.x, mouse.y);
                                root.kickSwings(loose.modelData, scenePos.x - lastScene.x, scenePos.y - lastScene.y);
                                lastScene = scenePos;
                                root.dropHover = root.overStack(loose.x + loose.width / 2, loose.y + loose.height / 2);
                            }
                        }
                        onReleased: {
                            if (!loose.dragging)
                                return ;

                            loose.dragging = false;
                            if (root.dropHover) {
                                root.dropHover = false;
                                root.returnToStack(loose.modelData);
                                return ;
                            }
                            root.update(loose.modelData, {
                                "x": Math.round(loose.x),
                                "y": Math.round(loose.y)
                            });
                            loose.rebind();
                        }
                    }

                    Row {
                        anchors.right: parent.right
                        anchors.rightMargin: Theme.spacingXS
                        y: (root.band - root.buttonSize) / 2
                        spacing: 0

                        IconButton {
                            icon: "stacks"
                            tip: "Put back on the stack (or drag it there)"
                            visible: loose.active
                            onClicked: root.returnToStack(loose.modelData)
                        }

                        IconButton {
                            icon: loose.rendered ? "edit" : "visibility"
                            tip: loose.rendered ? "Edit source (Ctrl+M)" : "Render Markdown (Ctrl+M)"
                            visible: loose.active
                            onClicked: {
                                const next = !loose.rendered;
                                root.setRendered(loose.modelData, next);
                                if (!next)
                                    Qt.callLater(() => {
                                    return looseEditor.forceActiveFocus();
                                });

                            }
                        }

                        IconButton {
                            icon: "link"
                            tip: root.deskMode === "link" ? "Exit connect mode (Esc)" : "Connect notes (click two points)"
                            visible: loose.active
                            checked: root.deskMode === "link"
                            onClicked: root.toggleDeskMode("link")
                        }

                    }

                    DTextEdit {
                        id: looseEditor

                        property bool syncing: false
                        property bool focused: false
                        readonly property bool editing: focused && !loose.rendered

                        readOnly: loose.rendered
                        opacity: loose.rendered ? 0 : 1
                        backgroundColor: "transparent"
                        borderWidth: 0
                        focusedBorderWidth: 0
                        topPadding: Theme.spacingXS
                        textColor: root.ink
                        placeholderColor: Qt.rgba(0.25, 0.2, 0.15, 0.45)
                        hidePlaceholderOnFocus: false
                        font.family: root.fontFamily(loose.note ? loose.note.font : root.fonts[0])
                        font.pixelSize: root.fontSize(loose.note ? loose.note.font : root.fonts[0])
                        placeholderText: "Write something…"
                        keyForwardTargets: [looseKeys]
                        onFocusStateChanged: (hasFocus) => {
                            focused = hasFocus;
                            if (hasFocus)
                                loose.raise();

                        }
                        onTextEdited: {
                            if (!syncing && editing)
                                root.update(loose.modelData, {
                                "text": text
                            });

                        }

                        anchors {
                            fill: parent
                            topMargin: root.band
                            bottomMargin: root.band + Theme.spacingXS
                        }

                    }

                    Item {
                        id: loosePreviewArea

                        visible: loose.rendered

                        anchors {
                            fill: parent
                            topMargin: root.band
                            bottomMargin: root.band + Theme.spacingXS
                        }

                        DFlickable {
                            id: loosePreviewFlick

                            anchors.fill: parent
                            clip: true
                            contentWidth: width
                            contentHeight: Math.max(height, loosePreviewText.contentHeight + looseEditor.topPadding + looseEditor.bottomPadding)

                            MouseArea {
                                anchors.fill: parent
                                acceptedButtons: Qt.LeftButton
                                cursorShape: Qt.IBeamCursor
                                onClicked: {
                                    root.setRendered(loose.modelData, false);
                                    Qt.callLater(() => {
                                        return looseEditor.forceActiveFocus();
                                    });
                                }
                            }

                            TextEdit {
                                id: loosePreviewText

                                property var baselineStates: []

                                x: looseEditor.horizontalPadding
                                y: looseEditor.topPadding
                                width: Math.max(1, loosePreviewFlick.width - 2 * looseEditor.horizontalPadding)
                                textFormat: TextEdit.MarkdownText
                                wrapMode: TextEdit.Wrap
                                font: looseEditor.font
                                color: root.ink
                                activeFocusOnPress: false
                                activeFocusOnTab: false
                                selectByMouse: false
                                // Qt only forwards hover events to its text control when
                                // linkHovered has a handler; that is what enables the
                                // pointer cursor over task-list checkboxes.
                                onLinkHovered: (link) => {
                                }

                                TapHandler {
                                    onTapped: Qt.callLater(() => {
                                        const states = root.taskStates(loosePreviewText.text);
                                        const index = root.changedTaskIndex(loosePreviewText.baselineStates, states);
                                        if (index >= 0) {
                                            const sourceStates = root.taskStates(loose.noteText);
                                            if (sourceStates.length === loosePreviewText.baselineStates.length)
                                                root.update(loose.modelData, {
                                                "text": root.toggleTaskAt(loose.noteText, index)
                                            });
                                            else
                                                root.update(loose.modelData, {
                                                "text": loosePreviewText.text
                                            });
                                        } else {
                                            root.setRendered(loose.modelData, false);
                                            Qt.callLater(() => {
                                                return looseEditor.forceActiveFocus();
                                            });
                                        }
                                    })
                                }

                            }

                        }

                    }

                    Item {
                        id: looseKeys

                        Keys.onPressed: (event) => {
                            if (root.deskMode !== "" || root.pendingAnchor) {
                                root.exitDeskMode();
                                event.accepted = true;
                                return ;
                            }
                            const ctrl = event.modifiers & Qt.ControlModifier;
                            if (event.key === Qt.Key_Escape) {
                                if (!loose.rendered)
                                    root.setRendered(loose.modelData, true);

                                looseEditor.setFocus(false);
                            } else if (ctrl && event.key === Qt.Key_M) {
                                const next = !loose.rendered;
                                root.setRendered(loose.modelData, next);
                                if (!next)
                                    Qt.callLater(() => {
                                    return looseEditor.forceActiveFocus();
                                });

                            } else {
                                return ;
                            }
                            event.accepted = true;
                        }
                    }

                    MouseArea {
                        id: modeOverlay

                        visible: root.deskMode === "link"
                        enabled: visible
                        acceptedButtons: Qt.LeftButton
                        hoverEnabled: true
                        cursorShape: Qt.CrossCursor
                        onClicked: (mouse) => {
                            root.handleDeskClick(loose.modelData, mouse.x, mouse.y + root.band, loose.width, loose.height);
                        }

                        anchors {
                            fill: parent
                            topMargin: root.band
                        }

                    }

                    Row {
                        height: root.buttonSize
                        spacing: Theme.spacingXXS
                        visible: loose.active

                        anchors {
                            left: parent.left
                            leftMargin: Theme.spacingS
                            bottom: parent.bottom
                            bottomMargin: Theme.spacingXS
                        }

                        Swatches {
                            anchors.verticalCenter: parent.verticalCenter
                            selected: loose.note ? loose.note.color : ""
                            onPicked: (color) => {
                                return root.update(loose.modelData, {
                                    "color": color
                                });
                            }
                        }

                        Item {
                            width: Theme.spacingXS
                            height: 1
                        }

                        IconButton {
                            icon: "text_fields"
                            tip: loose.note ? "Font: " + root.fontLabels[root.fonts.indexOf(root.nextFont(loose.note.font))] : ""
                            onClicked: root.update(loose.modelData, {
                                "font": root.nextFont(loose.note.font)
                            })
                        }

                        IconButton {
                            icon: "delete"
                            tip: "Delete note (undo on the stack)"
                            onClicked: root.deleteNote(loose.modelData)
                        }

                    }

                }

                hit: Region {
                    item: loose
                }

                Behavior on rotation {
                    NumberAnimation {
                        duration: 160
                        easing.type: Easing.OutCubic
                    }

                }

                Behavior on scale {
                    NumberAnimation {
                        duration: 120
                    }

                }

            }

        }

        Item {
            id: deskKeyCatcher

            anchors.fill: parent
            focus: root.deskMode !== ""
            Keys.onEscapePressed: root.exitDeskMode()
        }

        Item {
            id: ropeLayer

            anchors.fill: parent
            z: root.topZ() + 1

            Repeater {
                model: root.linkModels

                Shape {
                    id: ropeShape

                    required property var modelData
                    readonly property var pts: root.ropeCurve(modelData)

                    anchors.fill: parent

                    ShapePath {
                        strokeColor: Qt.rgba(0.25, 0.12, 0.08, 0.22)
                        strokeWidth: 3.6
                        fillColor: "transparent"
                        capStyle: ShapePath.RoundCap
                        joinStyle: ShapePath.RoundJoin

                        PathPolyline {
                            path: ropeShape.pts
                        }

                    }

                    ShapePath {
                        strokeColor: "#b3261e"
                        strokeWidth: 2
                        fillColor: "transparent"
                        capStyle: ShapePath.RoundCap
                        joinStyle: ShapePath.RoundJoin

                        PathPolyline {
                            path: ropeShape.pts
                        }

                    }

                    ShapePath {
                        strokeColor: Qt.rgba(1, 0.78, 0.72, 0.55)
                        strokeWidth: 0.7
                        fillColor: "transparent"
                        capStyle: ShapePath.RoundCap
                        joinStyle: ShapePath.RoundJoin

                        PathPolyline {
                            path: ropeShape.pts
                        }

                    }

                    ShapePath {
                        strokeColor: Qt.rgba(0.35, 0.08, 0.05, 0.55)
                        strokeWidth: 1
                        strokeStyle: ShapePath.DashLine
                        dashPattern: [2, 3]
                        fillColor: "transparent"
                        capStyle: ShapePath.RoundCap
                        joinStyle: ShapePath.RoundJoin

                        PathPolyline {
                            path: ropeShape.pts
                        }

                    }

                }

            }

        }

        Item {
            id: pinLayer

            anchors.fill: parent
            z: root.topZ() + 2

            Repeater {
                model: root.pinModels

                Item {
                    id: pin

                    required property var modelData
                    readonly property var pt: root.anchorPoint(modelData)

                    width: 20
                    height: 20
                    x: pt ? pt.x - width / 2 : -100
                    y: pt ? pt.y - height / 2 : -100
                    visible: !!pt

                    Rectangle {
                        x: 4
                        y: 5
                        width: 12
                        height: 12
                        radius: 6
                        color: Qt.rgba(0, 0, 0, 0.28)
                    }

                    Rectangle {
                        x: 4
                        y: 4
                        width: 12
                        height: 12
                        radius: 6
                        border.width: 1
                        border.color: Qt.rgba(0.3, 0.06, 0.03, 0.7)

                        gradient: Gradient {
                            GradientStop {
                                position: 0
                                color: "#ff9d8a"
                            }

                            GradientStop {
                                position: 1
                                color: "#9b2015"
                            }

                        }

                    }

                    Rectangle {
                        x: 7
                        y: 6
                        width: 3
                        height: 3
                        radius: 1.5
                        color: "#ffe9e2"
                    }

                    MouseArea {
                        id: pinMouse

                        property point pressPoint: Qt.point(0, 0)
                        property bool moved: false
                        property bool handledDouble: false

                        anchors.fill: parent
                        hoverEnabled: true
                        acceptedButtons: Qt.LeftButton
                        cursorShape: root.dragAnchor && root.dragAnchor.id === pin.modelData.id ? Qt.ClosedHandCursor : root.deskMode === "link" ? Qt.PointingHandCursor : Qt.OpenHandCursor
                        onPressed: (mouse) => {
                            const item = root.noteItems[pin.modelData.noteId];
                            if (!item)
                                return ;

                            pressPoint = mapToItem(item, mouse.x, mouse.y);
                            moved = false;
                            handledDouble = false;
                        }
                        onPositionChanged: (mouse) => {
                            if (!pressed)
                                return ;

                            const item = root.noteItems[pin.modelData.noteId];
                            if (!item)
                                return ;

                            const p = mapToItem(item, mouse.x, mouse.y);
                            if (!moved) {
                                if (Math.hypot(p.x - pressPoint.x, p.y - pressPoint.y) <= 4)
                                    return ;

                                moved = true;
                            }
                            root.startAnchorDrag(pin.modelData.id, pin.modelData.noteId, p.x / item.width, p.y / item.height);
                        }
                        onReleased: (mouse) => {
                            if (handledDouble) {
                                handledDouble = false;
                                return ;
                            }
                            if (moved) {
                                root.commitAnchorDrag();
                                moved = false;
                                return ;
                            }
                            if (root.deskMode === "link") {
                                const item = root.noteItems[pin.modelData.noteId];
                                if (item)
                                    root.handleDeskClick(pin.modelData.noteId, pin.modelData.u * item.width, pin.modelData.v * item.height, item.width, item.height);

                            }
                        }
                        onDoubleClicked: (mouse) => {
                            if (moved)
                                return ;

                            handledDouble = true;
                            root.deleteAnchor(pin.modelData.id);
                        }
                        onCanceled: {
                            moved = false;
                            root.cancelAnchorDrag();
                        }
                    }

                    DTooltipHost {
                        text: "Drag to move · Double-click to delete"
                        target: pin
                        hoverArea: pinMouse
                    }

                }

            }

        }

        Item {
            id: pendingPin

            readonly property var pt: root.anchorPoint(root.pendingAnchor)

            width: 22
            height: 22
            x: pt ? pt.x - width / 2 : -100
            y: pt ? pt.y - height / 2 : -100
            z: root.topZ() + 3
            visible: root.pendingAnchor !== null && !!pt

            Rectangle {
                anchors.fill: parent
                radius: width / 2
                color: "transparent"
                border.width: 2
                border.color: "#c62828"
            }

            Rectangle {
                anchors.centerIn: parent
                width: 8
                height: 8
                radius: 4
                color: "#b3261e"
            }

        }

        // Preview of a sheet being torn off the stack.
        Sheet {
            visible: root.tearing
            x: root.tearPos.x
            y: root.tearPos.y
            z: 100000
            width: root.activeAutoWidth
            height: root.activeAutoHeight
            rotation: -1.5
            lifted: true
            paper: root.activeNote ? root.activeNote.color : root.colors[0]

            Text {
                anchors.fill: parent
                anchors.topMargin: root.band + Theme.spacingXS
                anchors.margins: Theme.spacingM
                text: root.activeText
                wrapMode: Text.Wrap
                elide: Text.ElideRight
                color: root.ink
                font.family: root.fontFamily(root.activeNote ? root.activeNote.font : root.fonts[0])
                font.pixelSize: root.fontSize(root.activeNote ? root.activeNote.font : root.fonts[0])
            }

        }

        // Preview of the whole stack while it is being moved.
        Rectangle {
            visible: root.movingStack
            x: root.movingStack ? root.stackDrop().x + root.margin : 0
            y: root.movingStack ? root.stackDrop().y + root.margin : 0
            z: 100000
            width: root.width - 2 * root.margin
            height: root.height - 2 * root.margin
            radius: Theme.cornerRadiusXXS
            color: Qt.rgba(1, 1, 1, 0.12)
            border.width: 2
            border.color: Qt.rgba(0.25, 0.2, 0.12, 0.55)
        }

        mask: Region {
            regions: root.hitRegions
        }

    }

    component IconButton: Item {
        id: button

        property string icon
        property string tip
        property bool checked: false

        signal clicked()

        width: root.buttonSize
        height: root.buttonSize
        opacity: enabled ? 1 : 0.3

        Rectangle {
            anchors.fill: parent
            radius: width / 2
            color: root.ink
            opacity: area.pressed ? 0.18 : area.containsMouse ? 0.09 : button.checked ? 0.12 : 0
        }

        DIcon {
            anchors.centerIn: parent
            name: button.icon
            size: Theme.iconSizeSmall
            color: root.ink
        }

        MouseArea {
            id: area

            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: button.clicked()
        }

        DTooltipHost {
            text: button.tip
            target: button
            hoverArea: area
        }

    }

    component Swatches: Row {
        id: swatches

        property string selected

        signal picked(string color)

        spacing: Theme.spacingXS

        Repeater {
            model: root.colors

            Rectangle {
                required property string modelData

                width: Theme.iconSizeSmall
                height: width
                radius: width / 2
                anchors.verticalCenter: parent.verticalCenter
                color: modelData
                border.width: swatches.selected === modelData ? 2 : 1
                border.color: Qt.rgba(0.25, 0.2, 0.15, swatches.selected === modelData ? 0.75 : 0.3)

                MouseArea {
                    anchors.fill: parent
                    anchors.margins: -2
                    cursorShape: Qt.PointingHandCursor
                    onClicked: swatches.picked(parent.modelData)
                }

            }

        }

    }

    // A sheet of paper: soft shadow, a faint top-to-bottom tone, and the
    // slightly darker adhesive band that doubles as the grab handle.
    component Sheet: Item {
        id: sheet

        property color paper: root.colors[0]
        property bool lifted: false
        property bool band: true
        default property alias content: face.data

        RectangularShadow {
            anchors.fill: face
            offset.y: sheet.lifted ? 14 : 5
            blur: sheet.lifted ? 30 : 14
            spread: 0
            radius: face.radius
            color: Qt.rgba(0.1, 0.07, 0.02, sheet.lifted ? 0.45 : 0.38)

            Behavior on offset.y {
                NumberAnimation {
                    duration: 140
                }

            }

            Behavior on blur {
                NumberAnimation {
                    duration: 140
                }

            }

        }

        Rectangle {
            id: face

            anchors.fill: parent
            radius: Theme.cornerRadiusXXS

            Rectangle {
                visible: sheet.band
                width: parent.width
                height: root.band
                color: Qt.rgba(0.35, 0.25, 0.05, 0.06)
            }

            gradient: Gradient {
                GradientStop {
                    position: 0
                    color: sheet.paper
                }

                GradientStop {
                    position: 0.85
                    color: Qt.darker(sheet.paper, 1.015)
                }

                GradientStop {
                    position: 1
                    color: Qt.darker(sheet.paper, 1.05)
                }

            }

        }

    }

}
