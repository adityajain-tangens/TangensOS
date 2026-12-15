pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Effects
import QtQuick.Shapes
import QtQuick.Dialogs
import "LiftKeyframes.js" as LiftKeyframes

// A tool for designing how a component moves when it's pressed, dragged, snapped to another one and let go.
// Opens instead of Tangens when the app is started with --snapping-tool. The rectangles stand in for components.
//
// Four timelines, one tab each: Press, Snap (dragged up against another card), Let go, and Let go snapped. Each has
// steps (like Lift, or Snap's Side down), and each step has a row for every property: position, scale, rotation,
// alpha of the card, and the offset, blur and alpha of its shadow and glow. A row's keyframes say what
// its value is when; the line between two keyframes has a curve for how it gets from one to the other.
//
// How the steps of a timeline add up: position, rotation, shadow and glow values add, scale and alpha multiply.
// A property no step of a timeline has keyframes for keeps the value it had when that timeline started. When a timeline
// starts from somewhere other than its own start (let go part way through the press, say), the difference fades out over
// the timeline, so nothing jumps.
//
// What stays automatic: rotation and scale turn around the point that was pressed (on Snap, moving over to the snapped
// edge; on Let go snapped, the snapped edge). Lift tips the card on the edges its lines hinge on. Snapping glides the card into place following Snap's Glide row; pulling it away
// plays Snap backwards.
ApplicationWindow {
    id: tool
    width: 1500
    height: 1000
    visible: true
    title: "Snapping tool"
    color: "#e9ebee"

    // ---- The rows every step has --------------------------------------------------------------------------------

    // add: the steps' values add up, from identity. mul: they multiply.
    readonly property var rowDefs: [
        { key: "x", label: "Position X", unit: "px", combine: "add", identity: 0 },
        { key: "y", label: "Position Y", unit: "px", combine: "add", identity: 0 },
        { key: "scaleX", label: "Scale X", unit: "", combine: "mul", identity: 1 },
        { key: "scaleY", label: "Scale Y", unit: "", combine: "mul", identity: 1 },
        { key: "rotX", label: "Rotation X", unit: "° (around the line from the touched or snapped point to the middle)", combine: "add", identity: 0 },
        { key: "rotY", label: "Rotation Y", unit: "° (around the line across that: tips that side down or up)", combine: "add", identity: 0 },
        { key: "rotZ", label: "Rotation Z", unit: "°", combine: "add", identity: 0 },
        { key: "lift", label: "Lift", unit: "px high: the side the line arriving here moves (the first keyframe: the side the first line moves)", combine: "add", identity: 0 },
        { key: "alpha", label: "Alpha", unit: "", combine: "mul", identity: 1 },
        { key: "shadowX", label: "Shadow offset X", unit: "px", combine: "add", identity: 0 },
        { key: "shadowY", label: "Shadow offset Y", unit: "px", combine: "add", identity: 0 },
        { key: "shadowBlur", label: "Shadow blur", unit: "px", combine: "add", identity: 0 },
        { key: "shadowAlpha", label: "Shadow alpha", unit: "", combine: "add", identity: 0 },
        { key: "glowX", label: "Glow offset X", unit: "px (when snapped: away from the snapped side)", combine: "add", identity: 0 },
        { key: "glowY", label: "Glow offset Y", unit: "px (when snapped: along the snapped side)", combine: "add", identity: 0 },
        { key: "glowBlur", label: "Glow blur", unit: "px", combine: "add", identity: 0 },
        { key: "glowSpread", label: "Glow spread", unit: "px", combine: "add", identity: 0 },
        { key: "glowAlpha", label: "Glow alpha", unit: "", combine: "add", identity: 0 }
    ]
    // Snap's Side down also has this one: how far the card has glided into its snapped place, 0 to 1
    readonly property var glideDef: ({ key: "glide", label: "Glide into place", unit: "(0 to 1)", combine: "add", identity: 0 })
    function rowDef(key) {
        return key === "glide" ? glideDef : rowDefs.find(d => d.key === key)
    }
    // The rows each step shows. Press, Snap and Let go have one Lift row instead of the position, scale and rotation
    // rows. Let go snapped has all of them.
    function rowKeysOf(timelineName, sectionIndex) {
        const all = rowDefs.map(d => d.key)
        if (timelineName === "press" || timelineName === "letGo" || timelineName === "snap") {
            const keys = all.filter(key => !["x", "y", "scaleX", "scaleY", "rotX", "rotY", "rotZ"].includes(key))
            return timelineName === "snap" && sectionIndex === 0 ? ["glide"].concat(keys) : keys
        }
        return timelineName === "snap" && sectionIndex === 0 ? ["glide"].concat(all) : all
    }
    // What a card's look has: every row's property, except Lift, which is how high each of two sides is: the touched
    // (or snapped) side and the opposite one
    readonly property var lookDefs: rowDefs.filter(d => d.key !== "lift").concat([
        { key: "liftNear", combine: "add", identity: 0 },
        { key: "liftFar", combine: "add", identity: 0 }
    ])
    function lookDef(key) {
        return lookDefs.find(d => d.key === key)
    }
    // Which side a Lift line moves: with its anchor (a) "far", it hinges on the opposite edge and the touched (or
    // snapped) side, near, moves; with "near", it hinges on that side's edge and the opposite side, far, moves
    function liftSideOf(kf) {
        return (kf.a ?? "far") === "far" ? "near" : "far"
    }
    // How high the two sides are at time t from a Lift row, starting from how high they were (held). A keyframe's value
    // is how high the line arriving at it takes the side it moves; each line starts from wherever its side is, so
    // nothing jumps. The first keyframe's value is where the first line's side starts only when nothing held it.
    function liftSides(keys, t, held) {
        let sides = { near: held.liftNear ?? 0, far: held.liftFar ?? 0 }
        const first = liftSideOf(keys[0])
        if ((first === "near" ? held.liftNear : held.liftFar) === undefined)
            sides[first] = keys[0].v
        for (let i = 0; i < keys.length - 1 && t > keys[i].t; i++) {
            const a = keys[i], b = keys[i + 1], side = liftSideOf(a), from = sides[side]
            sides[side] = t >= b.t ? b.v : from + (b.v - from) * LiftKeyframes.lineAt(a, b, t)
        }
        return sides
    }
    function anchorOptions(timelineName) {
        const side = timelineName === "press" || timelineName === "letGo" ? "touched" : "snapped"
        return [
            { text: "Hinge on the opposite edge: the " + side + " side moves", value: "far" },
            { text: "Hinge on the " + side + " edge: the opposite side moves", value: "near" }
        ]
    }

    readonly property var timelineNames: ["press", "snap", "letGo", "letGoSnapped"]
    readonly property var timelineTitles: ({ press: "Press", snap: "Snap", letGo: "Let go", letGoSnapped: "Let go snapped" })

    // ---- The keyframes -----------------------------------------------------------------------------------------

    // A keyframe: when (ms), its value, and the curve to the next one ([x1, y1, x2, y2], as in CSS's cubic-bezier()),
    // or a spring instead (s: stiffness, damping, mass and velocity, LiftKeyframes.springAt()).
    // On a Lift row, also the edge the line to the next one turns around (a, see liftSides()).
    function k(t, v, c, a) {
        let kf = { t: t, v: v, c: c ?? [0.25, 0.1, 0.25, 1] }
        if (a)
            kf.a = a
        return kf
    }
    // Every timeline: its steps, and each step's rows that have keyframes. Always replaced as a whole when changed
    // (editRow()), so everything showing it updates, and undo can keep the old one.
    // Starts as the app has it (LiftKeyframes.js); "Save to app" writes it back there (saveToApp()).
    property var anim: JSON.parse(JSON.stringify(LiftKeyframes.anim))

    // Changes the keyframes of one row through fn, which gets a copy of them and gives back the new ones
    function editRow(timelineName, sectionIndex, key, fn) {
        const copy = JSON.parse(JSON.stringify(anim))
        const rows = copy[timelineName].sections[sectionIndex].rows
        const keys = fn(rows[key] ?? [])
        if (keys.length > 0)
            rows[key] = keys
        else
            delete rows[key]
        anim = copy
    }
    function keysOf(timelineName, sectionIndex, key) {
        return anim[timelineName].sections[sectionIndex].rows[key] ?? []
    }

    // How far along the cubic Bézier curve [x1, y1, x2, y2] is at x (0 to 1)
    function ease(curve, x) {
        if (x <= 0)
            return 0
        if (x >= 1)
            return 1
        const bezier = (a, b, t) => 3 * a * (1 - t) * (1 - t) * t + 3 * b * (1 - t) * t * t + t * t * t
        let low = 0, high = 1, t = x
        for (let i = 0; i < 24; i++) {
            t = (low + high) / 2
            if (bezier(curve[0], curve[2], t) < x)
                low = t
            else
                high = t
        }
        return bezier(curve[1], curve[3], t)
    }
    // A row's value at time t: its first keyframe's before it starts, its last one's after it ends
    function rowValue(keys, t) {
        if (t <= keys[0].t)
            return keys[0].v
        for (let i = 0; i < keys.length - 1; i++) {
            const a = keys[i], b = keys[i + 1]
            if (t < b.t)
                return a.v + (b.v - a.v) * LiftKeyframes.lineAt(a, b, t)
        }
        return keys[keys.length - 1].v
    }
    // How far through a step is at time t, 0 to 1, from its first keyframe to its last
    function sectionProgress(section, t) {
        let start = Infinity, end = -Infinity
        for (const key in section.rows)
            for (const kf of section.rows[key]) {
                start = Math.min(start, kf.t)
                end = Math.max(end, kf.t)
            }
        if (start === Infinity)
            return 1
        return Math.max(0, Math.min(1, (t - start) / Math.max(1, end - start)))
    }
    // The values of the properties a timeline has keyframes for, at time t, its steps added up (or multiplied)
    function evaluate(timelineName, t, held) {
        const sections = anim[timelineName].sections
        const out = {}
        const add = (key, v) => {
            if (key in out)
                out[key] = lookDef(key).combine === "mul" ? out[key] * v : out[key] + v
            else
                out[key] = v
        }
        sections.forEach((section, i) => {
            for (const key in section.rows) {
                if (key === "glide")
                    continue
                const keys = section.rows[key]
                const v = rowValue(keys, t)
                if (key === "lift") {
                    const sides = liftSides(keys, t, held ?? {})
                    add("liftNear", sides.near)
                    add("liftFar", sides.far)
                } else {
                    add(key, v)
                }
            }
        })
        return out
    }
    // When a timeline's last keyframe is
    function durationOf(timelineName) {
        let end = 1
        for (const section of anim[timelineName].sections)
            for (const key in section.rows)
                for (const kf of section.rows[key])
                    end = Math.max(end, kf.t)
        return end
    }
    // Every property of a card at time t of a timeline: from the timeline where it has keyframes, plus what's left of
    // the difference it started from (diff), fading out over the timeline; else what it had when it started (held)
    function lookOf(timelineName, t, held, diff, duration) {
        const p = evaluate(timelineName, t, held)
        const fade = Math.max(0, 1 - t / Math.max(1, duration))
        const out = {}
        for (const def of lookDefs) {
            if (def.key in p)
                out[def.key] = p[def.key] + (diff[def.key] ?? 0) * fade
            else
                out[def.key] = def.key in held ? held[def.key] : def.identity
        }
        return out
    }
    // A card lying flat: where Let go ends
    function restLook() {
        return lookOf("letGo", durationOf("letGo"), {}, {}, 1)
    }
    // The Glide row: how far into its snapped place the card is, p of the way through the glide
    readonly property var glideKeys: anim.snap.sections[0].rows.glide ?? []
    readonly property real glideDuration: glideKeys.length > 1 ? Math.max(1, glideKeys[glideKeys.length - 1].t) : 150
    function glideAt(p) {
        return glideKeys.length > 0 ? rowValue(glideKeys, p * glideDuration) : p
    }

    // ---- Other settings ----------------------------------------------------------------------------------------

    property real timelineLength: 500
    property real snapDistance: LiftKeyframes.snapDistance      // px from the other card's edge (or corner) where it snaps
    property real snapRelease: LiftKeyframes.snapRelease        // px it has to be dragged away to let go again
    property real snapGap: LiftKeyframes.snapGap                // px between the two cards when snapped
    property string glowColor: "#ffffff"
    property bool slowMotion: false
    readonly property real slow: slowMotion ? 8 : 1

    // ---- What's shown ------------------------------------------------------------------------------------------

    property string currentTimeline: "press"
    // The steps folded shut, by "timeline/index"
    property var collapsed: ({})
    // What's selected in the timeline: { timeline, section, key, index, kind: "key" or "segment" }, or null
    property var selection: null
    readonly property var selectedKeys: selection ? keysOf(selection.timeline, selection.section, selection.key) : []
    readonly property var selectedKey: selection && selection.index < selectedKeys.length ? selectedKeys[selection.index] : null
    property real panelHeight: 420

    // The cards
    ListModel {
        id: cards
        Component.onCompleted: append({})
    }
    property Item activeCard: null
    property real topZ: 0
    readonly property real playTime: activeCard ? activeCard.time : 0
    readonly property string playTimeline: activeCard ? activeCard.timeline : ""

    readonly property real trackLeft: 170
    readonly property real trackRight: 12

    // ---- Undo and redo -----------------------------------------------------------------------------------------

    readonly property var settingNames: ["anim", "timelineLength", "snapDistance", "snapRelease", "snapGap",
        "glowColor"]
    property var undoStack: []
    property var redoStack: []
    function snapshot() {
        let values = {}
        for (const name of settingNames)
            values[name] = tool[name]
        return values
    }
    function restore(values) {
        for (const name in values)
            tool[name] = values[name]
    }
    // Call just before changing anything
    function remember() {
        undoStack = undoStack.concat([snapshot()])
        redoStack = []
    }
    function undo() {
        if (undoStack.length === 0)
            return
        redoStack = redoStack.concat([snapshot()])
        restore(undoStack[undoStack.length - 1])
        undoStack = undoStack.slice(0, -1)
    }
    function redo() {
        if (redoStack.length === 0)
            return
        undoStack = undoStack.concat([snapshot()])
        restore(redoStack[redoStack.length - 1])
        redoStack = redoStack.slice(0, -1)
    }
    Shortcut {
        sequences: [StandardKey.Undo]
        onActivated: tool.undo()
    }
    Shortcut {
        sequences: [StandardKey.Redo]
        onActivated: tool.redo()
    }
    Shortcut {
        sequences: [StandardKey.Delete, "Backspace"]
        enabled: tool.selection !== null && tool.selection.kind === "key" && !valueField.activeFocus
        onActivated: tool.deleteSelectedKey()
    }

    // ---- Keyframe editing --------------------------------------------------------------------------------------

    function select(timelineName, sectionIndex, key, index, kind) {
        selection = { timeline: timelineName, section: sectionIndex, key: key, index: index, kind: kind }
    }
    // Adds a keyframe at time t, with the row's value there (or the property's identity), and selects it
    function addKey(timelineName, sectionIndex, key, t) {
        remember()
        const keys = keysOf(timelineName, sectionIndex, key)
        let v = keys.length > 0 ? rowValue(keys, t) : rowDef(key).identity
        // On a Lift row: how high the side of the line it splits is there
        if (key === "lift" && keys.length > 0) {
            let line = 0
            while (line < keys.length - 2 && t >= keys[line + 1].t)
                line++
            v = liftSides(keys, t, {})[liftSideOf(keys[line])]
        }
        let index = keys.findIndex(kf => kf.t > t)
        if (index < 0)
            index = keys.length
        editRow(timelineName, sectionIndex, key, keys => {
            const anchor = key === "lift" && keys.length > 0 ? keys[Math.max(0, index - 1)].a ?? "far" : undefined
            keys.splice(index, 0, k(Math.round(t), Math.round(v * 1000) / 1000, null, anchor))
            return keys
        })
        select(timelineName, sectionIndex, key, index, "key")
    }
    // Moves keyframe index to time t, kept between the ones before and after it
    function moveKey(timelineName, sectionIndex, key, index, t) {
        editRow(timelineName, sectionIndex, key, keys => {
            const low = index > 0 ? keys[index - 1].t : 0
            const high = index < keys.length - 1 ? keys[index + 1].t : timelineLength
            keys[index].t = Math.round(Math.max(low, Math.min(high, t)))
            return keys
        })
    }
    // Moves keyframes index and index + 1 to start at startA and startB moved by shift, kept between their neighbours
    function moveSegment(timelineName, sectionIndex, key, index, startA, startB, shift) {
        editRow(timelineName, sectionIndex, key, keys => {
            const low = index > 0 ? keys[index - 1].t : 0
            const high = index + 2 < keys.length ? keys[index + 2].t : timelineLength
            const d = Math.max(low - startA, Math.min(high - startB, shift))
            keys[index].t = Math.round(startA + d)
            keys[index + 1].t = Math.round(startB + d)
            return keys
        })
    }
    function setSelectedValue(v) {
        const s = selection
        remember()
        editRow(s.timeline, s.section, s.key, keys => {
            keys[s.index].v = v
            return keys
        })
    }
    function setSelectedCurve(curve) {
        const s = selection
        editRow(s.timeline, s.section, s.key, keys => {
            keys[s.index].c = curve
            return keys
        })
    }
    // The selected line: a spring (these values), or its curve again (null)
    function setSelectedSpring(spring) {
        const s = selection
        remember()
        editRow(s.timeline, s.section, s.key, keys => {
            if (spring)
                keys[s.index].s = spring
            else
                delete keys[s.index].s
            return keys
        })
    }
    function setSelectedSpringValue(name, v) {
        const spring = Object.assign({}, selectedKey.s)
        spring[name] = v
        setSelectedSpring(spring)
    }
    function setSelectedAnchor(a) {
        const s = selection
        remember()
        editRow(s.timeline, s.section, s.key, keys => {
            keys[s.index].a = a
            return keys
        })
    }
    function deleteSelectedKey() {
        const s = selection
        remember()
        editRow(s.timeline, s.section, s.key, keys => {
            keys.splice(s.index, 1)
            return keys
        })
        selection = null
    }

    // ---- Saving to the app ----------------------------------------------------------------------------------------

    // Writes the keyframes, the snap distance, the snap release and the gap into LiftKeyframes.js, between its snapping-tool
    // lines, for the app to use once it's rebuilt. One row of keyframes per line. Gives back an error, or "".
    function saveToApp() {
        const timelines = timelineNames.map(name => {
            const sections = anim[name].sections.map(section => {
                const rows = Object.keys(section.rows).map(key =>
                    "            " + JSON.stringify(key) + ": " + JSON.stringify(section.rows[key]))
                return "        { \"name\": " + JSON.stringify(section.name) + ", \"color\": " + JSON.stringify(section.color)
                    + ", \"rows\": {\n" + rows.join(",\n") + "\n        } }"
            })
            return "    " + JSON.stringify(name) + ": { \"sections\": [\n" + sections.join(",\n") + "\n    ] }"
        })
        const lines = "const snapDistance = " + snapDistance + "\nconst snapRelease = " + snapRelease
            + "\nconst snapGap = " + snapGap
            + "\nconst anim = {\n" + timelines.join(",\n") + "\n}"
        return GlassToolFile.save("LiftKeyframes.js", lines, "snapping-tool")
    }

    // ---- Scrubbing and snapping --------------------------------------------------------------------------------

    // Shows the last pressed card at time t of a timeline, starting from how the timeline before it ends: lying flat
    // for Press, Press's end for Snap and Let go, Snap's for Let go snapped
    function scrub(timelineName, t) {
        const card = activeCard
        if (!card)
            return
        card.stopTime()
        const pressed = lookOf("press", durationOf("press"), restLook(), {}, 1)
        card.held = timelineName === "press" ? restLook()
            : timelineName === "letGoSnapped" ? lookOf("snap", durationOf("snap"), pressed, {}, 1) : pressed
        card.diff = {}
        card.timeline = timelineName
        card.duration = durationOf(timelineName)
        card.time = t
    }

    // Where card a snaps to while dragged, from where the pointer would put it: next to the nearest edge of another card
    // that's within snapDistance and side by side with it, plus its corners lined up with that card's when they're close
    function findSnap(a) {
        const w = a.width, h = a.height, fx = a.freeX, fy = a.freeY
        let best = null
        for (let i = 0; i < cardRepeater.count; i++) {
            const b = cardRepeater.itemAt(i)
            if (!b || b === a)
                continue
            let options = []
            if (fy < b.y + b.height && fy + h > b.y) {
                options.push({ edge: "left", x: b.x + b.width + snapGap, distance: Math.abs(fx - (b.x + b.width + snapGap)) })
                options.push({ edge: "right", x: b.x - snapGap - w, distance: Math.abs(fx + w - (b.x - snapGap)) })
            }
            if (fx < b.x + b.width && fx + w > b.x) {
                options.push({ edge: "top", y: b.y + b.height + snapGap, distance: Math.abs(fy - (b.y + b.height + snapGap)) })
                options.push({ edge: "bottom", y: b.y - snapGap - h, distance: Math.abs(fy + h - (b.y - snapGap)) })
            }
            for (const option of options) {
                // Once snapped, it holds on until dragged farther away
                const limit = a.snapEdge === option.edge && a.snapTarget === b ? snapRelease : snapDistance
                if (option.distance <= limit && (!best || option.distance < best.distance)) {
                    option.target = b
                    best = option
                }
            }
        }
        if (!best) {
            a.setSnap("", null, null, null, false)
            return
        }
        // The corners: the two ends of the snapped edge lined up with the other card's
        const b = best.target
        const across = best.x !== undefined
        const free = across ? fy : fx
        const ends = across ? [b.y, b.y + b.height - h] : [b.x, b.x + b.width - w]
        const cornerLimit = a.cornerSnapped && a.snapTarget === b ? snapRelease : snapDistance
        let corner = null
        for (const end of ends) {
            if (Math.abs(free - end) <= cornerLimit && (corner === null || Math.abs(free - end) < Math.abs(free - corner)))
                corner = end
        }
        if (across)
            a.setSnap(best.edge, b, best.x, corner, corner !== null)
        else
            a.setSnap(best.edge, b, corner, best.y, corner !== null)
    }

    // ---- Pieces of the side panel ------------------------------------------------------------------------------

    // A slider for one setting
    component Option: ColumnLayout {
        id: option
        required property string label
        required property string name
        property real from: 0
        property real to: 1
        property real step: 0.01
        spacing: 0
        Layout.fillWidth: true
        Label {
            text: option.label + ": " + +tool[option.name].toFixed(2)
        }
        Slider {
            Layout.fillWidth: true
            from: option.from
            to: option.to
            stepSize: option.step
            value: tool[option.name]
            onPressedChanged: if (pressed) tool.remember()
            onMoved: tool[option.name] = value
        }
    }

    // A colour setting: a swatch that opens the colour picker
    component ColorOption: RowLayout {
        id: colorOption
        required property string label
        required property string name
        Label { text: colorOption.label }
        Rectangle {
            width: 60
            height: 22
            radius: 4
            color: tool[colorOption.name]
            border.color: "#c4cad1"
            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: tool.pickColor(colorOption.name)
            }
        }
    }

    // A curve's velocity graph: how fast the value changes over the line, where 1 is its average speed (what a straight
    // linear change would have). Each handle sets how fast it leaves (left) or arrives (right), up and down, and how
    // long that speed holds sway, left and right. Same curve underneath: [x1, y1, x2, y2], as in CSS's cubic-bezier().
    component CurveGraph: Rectangle {
        id: plot
        required property var curve
        required property color lineColor
        signal edited(var curve)
        signal editStarted()
        color: "#f6f7f9"
        border.color: "#dde1e6"

        // Speeds shown, bottom to top
        readonly property real lowest: -1
        readonly property real highest: 5
        readonly property real margin: 12
        function toX(value) { return margin + value * (width - 2 * margin) }
        function toY(speed) {
            const s = Math.max(lowest, Math.min(highest, speed))
            return height - margin - (s - lowest) / (highest - lowest) * (height - 2 * margin)
        }
        // How fast it leaves and arrives
        readonly property real startSpeed: curve[0] > 0 ? curve[1] / curve[0] : (curve[1] > 0 ? highest : 0)
        readonly property real endSpeed: curve[2] < 1 ? (1 - curve[3]) / (1 - curve[2]) : (curve[3] < 1 ? highest : 0)
        // The speed along the line, as points on the graph
        readonly property var points: {
            const c = curve
            const slope = (a, b, t) => 3 * (1 - t) * (1 - t) * a + 6 * (1 - t) * t * (b - a) + 3 * t * t * (1 - b)
            const at = (a, b, t) => 3 * a * (1 - t) * (1 - t) * t + 3 * b * (1 - t) * t * t + t * t * t
            let out = []
            for (let i = 0; i <= 80; i++) {
                const t = i / 80
                const dx = slope(c[0], c[2], t)
                const dy = slope(c[1], c[3], t)
                const speed = dx > 0.0001 ? dy / dx : (dy > 0 ? highest : dy < 0 ? lowest : 0)
                out.push(Qt.point(toX(at(c[0], c[2], t)), toY(speed)))
            }
            return out
        }

        // 0 and 1× (the average speed)
        Repeater {
            model: [0, 1]
            Item {
                id: guide
                required property real modelData
                Rectangle {
                    x: plot.toX(0)
                    y: plot.toY(guide.modelData)
                    width: plot.toX(1) - x
                    height: 1
                    color: guide.modelData === 0 ? "#c4cad1" : "#e3e6ea"
                }
                Label {
                    x: plot.toX(0) + 4
                    y: plot.toY(guide.modelData) - height
                    text: guide.modelData === 0 ? "stopped" : "average speed"
                    font.pixelSize: 10
                    color: "#9aa1aa"
                }
            }
        }
        Shape {
            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer
            // The area under the speed: how far it's gone
            ShapePath {
                strokeColor: "transparent"
                fillColor: Qt.rgba(plot.lineColor.r, plot.lineColor.g, plot.lineColor.b, 0.12)
                PathPolyline {
                    path: plot.points.concat([Qt.point(plot.toX(1), plot.toY(0)), Qt.point(plot.toX(0), plot.toY(0))])
                }
            }
            // The handles' arms
            ShapePath {
                strokeColor: "#a0a7b0"
                strokeWidth: 1
                fillColor: "transparent"
                startX: plot.toX(0)
                startY: plot.toY(plot.startSpeed)
                PathLine { x: plot.toX(plot.curve[0]); y: plot.toY(plot.startSpeed) }
                PathMove { x: plot.toX(1); y: plot.toY(plot.endSpeed) }
                PathLine { x: plot.toX(plot.curve[2]); y: plot.toY(plot.endSpeed) }
            }
            ShapePath {
                strokeColor: plot.lineColor
                strokeWidth: 3
                fillColor: "transparent"
                PathPolyline { path: plot.points }
            }
        }
        Repeater {
            model: 2
            Rectangle {
                id: handle
                required property int index
                width: 14
                height: 14
                radius: 7
                color: plot.lineColor
                border.color: "white"
                border.width: 2
                x: plot.toX(plot.curve[index * 2]) - width / 2
                y: plot.toY(index === 0 ? plot.startSpeed : plot.endSpeed) - height / 2
                MouseArea {
                    anchors.fill: parent
                    anchors.margins: -6
                    preventStealing: true
                    cursorShape: Qt.SizeAllCursor
                    onPressed: plot.editStarted()
                    onPositionChanged: mouse => {
                        const p = mapToItem(plot, mouse.x, mouse.y)
                        const x = (p.x - plot.margin) / (plot.width - 2 * plot.margin)
                        const speed = plot.lowest + (plot.height - plot.margin - p.y) / (plot.height - 2 * plot.margin)
                            * (plot.highest - plot.lowest)
                        const s = Math.max(plot.lowest, Math.min(plot.highest, speed))
                        const round = v => Math.round(v * 100) / 100
                        let curve = plot.curve.slice()
                        if (handle.index === 0) {
                            curve[0] = round(Math.max(0.01, Math.min(1, x)))
                            curve[1] = round(s * curve[0])
                        } else {
                            curve[2] = round(Math.max(0, Math.min(0.99, x)))
                            curve[3] = round(1 - s * (1 - curve[2]))
                        }
                        plot.edited(curve)
                    }
                }
            }
        }
    }

    // ---- Pieces of the timeline --------------------------------------------------------------------------------

    // One row of a step: its name, then its keyframes along the track. Double-click the track to add a keyframe; drag
    // a keyframe, or the line between two, to move them; click a keyframe for its value, or a line for its curve.
    component KeyRow: Item {
        id: row
        required property string timelineName
        required property int sectionIndex
        required property string key
        required property color color
        readonly property var def: tool.rowDef(key)
        readonly property var keys: tool.keysOf(timelineName, sectionIndex, key)
        function isSelected(index, kind) {
            const s = tool.selection
            return s !== null && s.timeline === timelineName && s.section === sectionIndex && s.key === key
                && s.index === index && s.kind === kind
        }
        height: 22
        width: parent ? parent.width : 0

        Label {
            x: 22
            anchors.verticalCenter: parent.verticalCenter
            width: tool.trackLeft - 28
            elide: Text.ElideRight
            text: row.def.label
            font.pixelSize: 11
            color: row.keys.length > 0 ? "#2b3138" : "#9aa1aa"
        }
        Item {
            id: track
            anchors.fill: parent
            anchors.leftMargin: tool.trackLeft
            anchors.rightMargin: tool.trackRight
            function xOf(t) { return t / tool.timelineLength * width }
            function timeAt(x) { return Math.max(0, Math.min(tool.timelineLength, x / width * tool.timelineLength)) }

            Rectangle {
                width: parent.width
                height: 1
                anchors.verticalCenter: parent.verticalCenter
                color: "#e3e6ea"
            }
            MouseArea {
                anchors.fill: parent
                onDoubleClicked: mouse => tool.addKey(row.timelineName, row.sectionIndex, row.key, track.timeAt(mouse.x))
            }
            // The lines between keyframes
            Repeater {
                model: Math.max(0, row.keys.length - 1)
                Rectangle {
                    id: segment
                    required property int index
                    readonly property bool selected: row.isSelected(index, "segment")
                    x: track.xOf(row.keys[index]?.t ?? 0)
                    width: Math.max(1, track.xOf(row.keys[index + 1]?.t ?? 0) - x)
                    height: selected ? 6 : 4
                    radius: 2
                    anchors.verticalCenter: parent.verticalCenter
                    color: row.color
                    opacity: selected || segmentMouse.containsMouse ? 0.9 : 0.45
                    MouseArea {
                        id: segmentMouse
                        anchors.fill: parent
                        anchors.topMargin: -6
                        anchors.bottomMargin: -6
                        hoverEnabled: true
                        preventStealing: true
                        cursorShape: pressed ? Qt.ClosedHandCursor : Qt.PointingHandCursor
                        property real pressTime: 0
                        property real startA: 0
                        property real startB: 0
                        property bool moved: false
                        onPressed: mouse => {
                            pressTime = track.timeAt(mapToItem(track, mouse.x, 0).x)
                            startA = row.keys[segment.index].t
                            startB = row.keys[segment.index + 1].t
                            moved = false
                            tool.select(row.timelineName, row.sectionIndex, row.key, segment.index, "segment")
                        }
                        onPositionChanged: mouse => {
                            if (!pressed)
                                return
                            const shift = track.timeAt(mapToItem(track, mouse.x, 0).x) - pressTime
                            if (!moved && Math.abs(shift) < 2)
                                return
                            if (!moved)
                                tool.remember()
                            moved = true
                            tool.moveSegment(row.timelineName, row.sectionIndex, row.key, segment.index, startA, startB, shift)
                        }
                    }
                }
            }
            // The keyframes
            Repeater {
                model: row.keys.length
                Rectangle {
                    id: keyframe
                    required property int index
                    readonly property bool selected: row.isSelected(index, "key")
                    width: 10
                    height: 10
                    rotation: 45
                    x: track.xOf(row.keys[index]?.t ?? 0) - width / 2
                    anchors.verticalCenter: parent.verticalCenter
                    color: selected ? "#e0384b" : row.color
                    border.color: "white"
                    border.width: 1.5

                    MouseArea {
                        id: keyMouse
                        anchors.fill: parent
                        anchors.margins: -5
                        hoverEnabled: true
                        preventStealing: true
                        cursorShape: Qt.SizeHorCursor
                        // Its time and value while hovered
                        ToolTip.visible: containsMouse || pressed
                        ToolTip.delay: 300
                        ToolTip.text: Math.round(row.keys[keyframe.index]?.t ?? 0) + " ms: "
                            + +(row.keys[keyframe.index]?.v ?? 0).toFixed(3) + " " + row.def.unit
                        property bool moved: false
                        onPressed: {
                            moved = false
                            tool.select(row.timelineName, row.sectionIndex, row.key, keyframe.index, "key")
                        }
                        onPositionChanged: mouse => {
                            if (!pressed)
                                return
                            if (!moved)
                                tool.remember()
                            moved = true
                            tool.moveKey(row.timelineName, row.sectionIndex, row.key, keyframe.index,
                                         track.timeAt(mapToItem(track, mouse.x, 0).x))
                        }
                    }
                }
            }
            // Where the animation is
            Rectangle {
                visible: tool.playTimeline === row.timelineName
                x: track.xOf(tool.playTime)
                width: 1
                height: parent.height
                color: "#e0384b"
            }
        }
    }

    // One step of a timeline: its name, which folds it open and shut, then a row for each property
    component SectionView: Column {
        id: sectionView
        required property string timelineName
        required property int index
        readonly property var section: tool.anim[timelineName].sections[index]
        readonly property string foldKey: timelineName + "/" + index
        readonly property bool open: !tool.collapsed[foldKey]
        width: parent ? parent.width : 0

        Rectangle {
            width: parent.width
            height: 26
            color: "#f3f5f7"
            Rectangle {
                width: 4
                height: parent.height
                color: sectionView.section ? sectionView.section.color : "transparent"
            }
            Label {
                x: 12
                anchors.verticalCenter: parent.verticalCenter
                text: (sectionView.open ? "▾  " : "▸  ") + (sectionView.section ? sectionView.section.name : "")
                font.weight: Font.DemiBold
            }
            MouseArea {
                anchors.fill: parent
                onClicked: {
                    let c = Object.assign({}, tool.collapsed)
                    c[sectionView.foldKey] = sectionView.open
                    tool.collapsed = c
                }
            }
        }
        Repeater {
            model: sectionView.open ? tool.rowKeysOf(sectionView.timelineName, sectionView.index) : []
            KeyRow {
                required property string modelData
                timelineName: sectionView.timelineName
                sectionIndex: sectionView.index
                key: modelData
                color: sectionView.section ? sectionView.section.color : "black"
            }
        }
    }

    // ---- The card ----------------------------------------------------------------------------------------------

    // A component: a card that plays the timelines as it's pressed, dragged, snapped and let go
    component Card: Item {
        id: card
        required property int index
        width: 520
        height: 320
        // Starts in the middle, each one added after the first a little lower and to the right
        Component.onCompleted: {
            // The board has no size yet when the first card is made, so that one goes by the window's
            const boardWidth = parent.width > 0 ? parent.width : tool.width - 320
            const boardHeight = parent.height > 0 ? parent.height : tool.height - tool.panelHeight - 6
            freeX = (boardWidth - width) / 2 + index * 40
            freeY = (boardHeight - height) / 2 + index * 40
            startX = freeX
            startY = freeY
            rest()
            if (index === 0)
                tool.activeCard = card
        }

        // Where the pointer would put it, and where snapping puts it. Each time where it's headed on an axis changes
        // (snapping, letting go, or going from one snap to another), it glides there from where it was, following
        // Snap's Glide row. Once there, it follows its target, the pointer or the snap, exactly.
        property real freeX: 0
        property real freeY: 0
        property bool snappedX: false
        property bool snappedY: false
        property real snapX: 0
        property real snapY: 0
        property real startX: 0
        property real startY: 0
        property real blendX: 1
        property real blendY: 1
        x: startX + ((snappedX ? snapX : freeX) - startX) * tool.glideAt(blendX)
        y: startY + ((snappedY ? snapY : freeY) - startY) * tool.glideAt(blendY)
        NumberAnimation on blendX { id: blendAnimationX; running: false; from: 0; to: 1 }
        NumberAnimation on blendY { id: blendAnimationY; running: false; from: 0; to: 1 }
        function retargetX(snapped, value) {
            if (snapped === snappedX && (!snapped || value === snapX))
                return
            startX = x
            snappedX = snapped
            if (snapped)
                snapX = value
            blendAnimationX.stop()
            blendX = 0
            blendAnimationX.duration = tool.glideDuration * tool.slow
            blendAnimationX.start()
        }
        function retargetY(snapped, value) {
            if (snapped === snappedY && (!snapped || value === snapY))
                return
            startY = y
            snappedY = snapped
            if (snapped)
                snapY = value
            blendAnimationY.stop()
            blendY = 0
            blendAnimationY.duration = tool.glideDuration * tool.slow
            blendAnimationY.start()
        }
        // Stays where it is now, with nothing moving it toward a snap any more
        function settle() {
            const nowX = x, nowY = y
            blendAnimationX.stop()
            blendAnimationY.stop()
            freeX = nowX
            freeY = nowY
            startX = nowX
            startY = nowY
            snappedX = false
            snappedY = false
            blendX = 1
            blendY = 1
        }

        // Which of its edges is snapped to another card: "left", "right", "top", "bottom", or "" for none
        property string snapEdge: ""
        property Item snapTarget: null
        property bool cornerSnapped: false
        // The way from the snapped edge into the card, as an angle: turned smoothly from one snapped edge to another,
        // and set straight away when it snaps from not being snapped
        property real snapAngle: 0
        property bool snapTurns: false
        Behavior on snapAngle {
            enabled: card.snapTurns
            NumberAnimation { duration: tool.glideDuration * tool.slow }
        }
        readonly property real edgeX: Math.cos(snapAngle)
        readonly property real edgeY: Math.sin(snapAngle)
        // Snaps to this edge of target (or lets go, with ""), at x sx and y sy; null for an axis that's free.
        // Snapping plays Snap; letting go of it plays Snap backwards.
        function setSnap(edge, target, sx, sy, corner) {
            snapTarget = target
            cornerSnapped = corner
            retargetX(sx !== null, sx)
            retargetY(sy !== null, sy)
            const was = snapEdge
            snapEdge = edge
            if (edge !== "") {
                let angle = Math.atan2(edge === "top" ? 1 : edge === "bottom" ? -1 : 0,
                                       edge === "left" ? 1 : edge === "right" ? -1 : 0)
                // The short way round from where it was
                angle += Math.round((snapAngle - angle) / (2 * Math.PI)) * 2 * Math.PI
                snapTurns = was !== ""
                snapAngle = angle
            }
            if (was === "" && edge !== "") {
                if (timeline === "snap")
                    playTo(duration)
                else
                    start("snap")
            } else if (was !== "" && edge === "" && timeline === "snap") {
                playTo(0)
            }
        }

        // The timeline it's playing, and how far in (ms)
        property string timeline: "letGo"
        property real time: 0
        property real duration: 1
        // What it had when the timeline started, and how far that was from the timeline's start
        property var held: ({})
        property var diff: ({})
        // Every property now
        readonly property var look: tool.lookOf(timeline, time, held, diff, duration)

        NumberAnimation on time {
            id: timeAnimation
            running: false
        }
        function stopTime() {
            timeAnimation.stop()
        }
        function playTo(to) {
            timeAnimation.stop()
            timeAnimation.to = to
            timeAnimation.duration = Math.abs(to - time) * tool.slow
            timeAnimation.start()
        }
        // Where in the card the pointer grabbed it, in px
        property real grabX: 0
        property real grabY: 0
        // Plays a timeline from its start, carrying on from how it looks now
        function start(name) {
            let now = Object.assign({}, look)
            // When which side is "near" changes (the touched one, or the snapped one), the same tilt, seen from there
            const along = Math.cos(liftTurnOf(name) - liftTurnOf(timeline))
            const middle = (now.liftNear + now.liftFar) / 2, tip = (now.liftNear - now.liftFar) / 2
            now.liftNear = middle + tip * along
            now.liftFar = middle - tip * along
            timeAnimation.stop()
            const begin = tool.evaluate(name, 0, now)
            const d = {}
            for (const key in begin)
                d[key] = now[key] - begin[key]
            held = now
            diff = d
            timeline = name
            duration = tool.durationOf(name)
            time = 0
            playTo(duration)
        }
        // Lying flat
        function rest() {
            held = tool.restLook()
            diff = {}
            timeline = "letGo"
            duration = tool.durationOf("letGo")
            time = duration
        }

        // Where it was pressed, in px
        property real pressX: width / 2
        property real pressY: height / 2
        // What rotation and scale turn around: the pressed point; on Snap, moving over to the snapped edge; on
        // Let go snapped, the snapped edge
        readonly property real edgePivotX: width / 2 * (1 - edgeX)
        readonly property real edgePivotY: height / 2 * (1 - edgeY)
        readonly property real toEdge: timeline === "letGoSnapped" ? 1
            : timeline === "snap" ? Math.min(1, time / Math.max(1, duration)) : 0
        readonly property real pivotX: pressX + (edgePivotX - pressX) * toEdge
        readonly property real pivotY: pressY + (edgePivotY - pressY) * toEdge
        // Which way Rotation X and Y turn: as written when the pivot is on the left, turned to where it is. From the
        // pressed point to the middle; on Snap, turning to point from the snapped edge into the card; on Let go
        // snapped, from the snapped edge.
        readonly property real pressAngle: Math.hypot(width / 2 - pressX, height / 2 - pressY) < 1 ? 0
            : Math.atan2(height / 2 - pressY, width / 2 - pressX)
        readonly property real turn: {
            let d = snapAngle - pressAngle
            d -= Math.round(d / (2 * Math.PI)) * 2 * Math.PI
            return pressAngle + d * toEdge
        }
        readonly property real dirX: Math.cos(turn)
        readonly property real dirY: Math.sin(turn)
        // Lift: the touched (or snapped) side up liftNear px and the opposite side liftFar px, seen from straight above
        // the middle of the card: it tips by the difference and is raised (bigger) by the average. So a side that
        // stays at the same height stays where it is, and the other comes up toward you. Which side is "near": the
        // touched one on Press and Let go, the snapped one on Snap and Let go snapped, straight away.
        function liftTurnOf(name) {
            return name === "snap" || name === "letGoSnapped" ? snapAngle : pressAngle
        }
        readonly property real liftDirX: Math.cos(liftTurnOf(timeline))
        readonly property real liftDirY: Math.sin(liftTurnOf(timeline))
        readonly property real liftSpan: 2 * Math.min(width / 2 / Math.max(0.0001, Math.abs(liftDirX)),
                                                      height / 2 / Math.max(0.0001, Math.abs(liftDirY)))
        readonly property real liftAngle: Math.atan2(look.liftNear - look.liftFar, liftSpan) * 180 / Math.PI
        readonly property real liftScale: 1024 / (1024 - Math.max(-900, Math.min(900, (look.liftNear + look.liftFar) / 2)))

        opacity: Math.max(0, Math.min(1, look.alpha))
        // The lift's tip is on the face (and the glow tips on its own), so the glow can stay flat while snapped
        transform: [
            Scale {
                origin.x: card.width / 2
                origin.y: card.height / 2
                xScale: card.liftScale
                yScale: card.liftScale
            },
            Rotation {
                origin.x: card.pivotX
                origin.y: card.pivotY
                axis { x: card.dirX; y: card.dirY; z: 0 }
                angle: card.look.rotX
            },
            Rotation {
                origin.x: card.pivotX
                origin.y: card.pivotY
                axis { x: -card.dirY; y: card.dirX; z: 0 }
                angle: card.look.rotY
            },
            Rotation {
                origin.x: card.pivotX
                origin.y: card.pivotY
                angle: card.look.rotZ
            },
            Scale {
                origin.x: card.pivotX
                origin.y: card.pivotY
                xScale: card.look.scaleX
                yScale: card.look.scaleY
            },
            Translate {
                x: card.look.x
                y: card.look.y
            }
        ]

        // The glow, behind the card
        Rectangle {
            id: cardGlow
            readonly property real spread: Math.max(0, card.look.glowSpread)
            anchors.fill: parent
            anchors.margins: -spread
            radius: face.radius + spread
            color: tool.glowColor
            opacity: Math.max(0, Math.min(1, card.look.glowAlpha))
            visible: opacity > 0
            // On Snap and Let go snapped, X is away from the snapped side and Y along it, whichever side that is
            readonly property bool snapped: card.timeline === "snap" || card.timeline === "letGoSnapped"
            readonly property real dx: snapped ? card.edgeX : 1
            readonly property real dy: snapped ? card.edgeY : 0
            // How much it tips with the card: not while snapped (it stays a flat rectangle), easing between the two
            property real tilt: snapped ? 0 : 1
            Behavior on tilt { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
            transform: [
                Translate {
                    x: card.look.glowX * cardGlow.dx - card.look.glowY * cardGlow.dy
                    y: card.look.glowX * cardGlow.dy + card.look.glowY * cardGlow.dx
                },
                Rotation {
                    origin.x: cardGlow.width / 2
                    origin.y: cardGlow.height / 2
                    axis { x: -card.liftDirY; y: card.liftDirX; z: 0 }
                    angle: card.liftAngle * cardGlow.tilt
                },
                // Not grown with the lift (the card's Scale undoes this): it stays the card's own size
                Scale {
                    origin.x: cardGlow.width / 2
                    origin.y: cardGlow.height / 2
                    xScale: 1 / card.liftScale
                    yScale: 1 / card.liftScale
                }
            ]
            layer.enabled: true
            layer.effect: MultiEffect {
                autoPaddingEnabled: true
                blurEnabled: true
                // Blurs up to 128 px; MultiEffect's own blur only goes from 0 to 1 of that
                blurMax: 128
                blur: Math.max(0, Math.min(1, card.look.glowBlur / 128))
            }
        }

        Item {
            anchors.fill: parent
            transform: Rotation {
                origin.x: card.width / 2
                origin.y: card.height / 2
                axis { x: -card.liftDirY; y: card.liftDirX; z: 0 }
                angle: card.liftAngle
            }
            Rectangle {
                id: face
                anchors.fill: parent
                gradient: Gradient {
                    GradientStop { position: 0; color: "#ffffff" }
                    GradientStop { position: 1; color: "#dfe6ee" }
                }
                Text {
                    anchors.centerIn: parent
                    text: "Component"
                    font.pixelSize: 28
                    font.weight: Font.DemiBold
                    color: "#5a6470"
                }

                layer.enabled: true
                layer.effect: MultiEffect {
                    shadowEnabled: true
                    autoPaddingEnabled: true
                    shadowColor: "black"
                    shadowOpacity: Math.max(0, Math.min(1, card.look.shadowAlpha))
                    blurMax: 128
                    shadowBlur: Math.max(0, Math.min(1, card.look.shadowBlur / 128))
                    shadowHorizontalOffset: card.look.shadowX
                    shadowVerticalOffset: card.look.shadowY
                }
            }
        }

        MouseArea {
            anchors.fill: parent
            onPressed: mouse => {
                // On top of the others, and the one the timelines show
                card.z = ++tool.topZ
                tool.activeCard = card
                card.settle()
                const p = mapToItem(card.parent, mouse.x, mouse.y)
                card.grabX = p.x - card.x
                card.grabY = p.y - card.y
                card.pressX = mouse.x
                card.pressY = mouse.y
                // Starts unsnapped; snaps again as soon as it's dragged if it's next to another card
                card.snapEdge = ""
                card.snapTarget = null
                card.cornerSnapped = false
                card.start("press")
            }
            onPositionChanged: mouse => {
                if (!pressed)
                    return
                const p = mapToItem(card.parent, mouse.x, mouse.y)
                card.freeX = p.x - card.grabX
                card.freeY = p.y - card.grabY
                tool.findSnap(card)
            }
            onReleased: {
                const snapped = card.snapEdge !== ""
                card.settle()
                card.start(snapped ? "letGoSnapped" : "letGo")
            }
        }

        // Dragging the bottom-right corner resizes it, without lifting it
        Item {
            width: 24
            height: 24
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            Repeater {
                model: 2
                Rectangle {
                    required property int index
                    width: 12 - index * 6
                    height: 2
                    radius: 1
                    color: "#9aa3ad"
                    rotation: -45
                    x: 15 + index * 4 - width / 2
                    y: 15 + index * 4 - height / 2
                }
            }
            MouseArea {
                anchors.fill: parent
                preventStealing: true
                cursorShape: Qt.SizeFDiagCursor
                property point pressPoint
                property size pressSize
                onPressed: mouse => {
                    card.z = ++tool.topZ
                    pressPoint = mapToItem(card.parent, mouse.x, mouse.y)
                    pressSize = Qt.size(card.width, card.height)
                }
                onPositionChanged: mouse => {
                    if (!pressed)
                        return
                    const p = mapToItem(card.parent, mouse.x, mouse.y)
                    card.width = Math.max(120, Math.round(pressSize.width + p.x - pressPoint.x))
                    card.height = Math.max(80, Math.round(pressSize.height + p.y - pressPoint.y))
                }
            }
        }
        Label {
            visible: resizeLabelTimer.running
            anchors.right: parent.right
            anchors.bottom: parent.top
            anchors.bottomMargin: 4
            text: Math.round(card.width) + " × " + Math.round(card.height)
            font.pixelSize: 11
            color: "#5a6470"
        }
        Timer {
            id: resizeLabelTimer
            interval: 800
        }
        onWidthChanged: resizeLabelTimer.restart()
        onHeightChanged: resizeLabelTimer.restart()
    }

    // ---- The window --------------------------------------------------------------------------------------------

    RowLayout {
        anchors.fill: parent
        spacing: 0

        ColumnLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 0

            // Where the cards are
            Item {
                id: board
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                Repeater {
                    id: cardRepeater
                    model: cards
                    Card {}
                }
            }

            // Dragged up and down to give the timeline more or less room
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 6
                color: splitterMouse.containsMouse || splitterMouse.pressed ? "#c4cad1" : "#dde1e6"
                MouseArea {
                    id: splitterMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.SizeVerCursor
                    property real pressY: 0
                    property real pressHeight: 0
                    onPressed: mouse => {
                        pressY = mapToItem(null, 0, mouse.y).y
                        pressHeight = tool.panelHeight
                    }
                    onPositionChanged: mouse => {
                        if (pressed)
                            tool.panelHeight = Math.max(120, Math.min(tool.height - 150,
                                pressHeight - (mapToItem(null, 0, mouse.y).y - pressY)))
                    }
                }
            }

            // The timeline
            Pane {
                Layout.fillWidth: true
                Layout.preferredHeight: tool.panelHeight
                padding: 0
                background: Rectangle { color: "white" }

                ColumnLayout {
                    anchors.fill: parent
                    spacing: 0

                    RowLayout {
                        Layout.fillWidth: true
                        Layout.margins: 6
                        TabBar {
                            id: tabs
                            currentIndex: tool.timelineNames.indexOf(tool.currentTimeline)
                            Repeater {
                                model: tool.timelineNames
                                TabButton {
                                    required property string modelData
                                    text: tool.timelineTitles[modelData]
                                    width: implicitWidth + 20
                                    onClicked: tool.currentTimeline = modelData
                                }
                            }
                        }
                        Label {
                            Layout.fillWidth: true
                            Layout.leftMargin: 12
                            text: "Double-click a row to add a keyframe. Click a keyframe for its value, or the line between two for its curve. Delete removes the selected keyframe."
                            color: "#8a929c"
                            font.pixelSize: 11
                            elide: Text.ElideRight
                        }
                    }

                    // The ruler: dragged on to see any moment of this timeline
                    Item {
                        id: ruler
                        Layout.preferredWidth: rowsScroll.availableWidth
                        Layout.preferredHeight: 24
                        Label {
                            x: 12
                            anchors.verticalCenter: parent.verticalCenter
                            text: "ms (drag to scrub)"
                            color: "#8a929c"
                            font.pixelSize: 11
                        }
                        Item {
                            id: rulerTrack
                            anchors.fill: parent
                            anchors.leftMargin: tool.trackLeft
                            anchors.rightMargin: tool.trackRight
                            Repeater {
                                model: Math.floor(tool.timelineLength / 50) + 1
                                Item {
                                    id: tick
                                    required property int index
                                    readonly property int ms: index * 50
                                    readonly property bool numbered: ms % (tool.timelineLength > 1500 ? 500 : 100) === 0
                                    x: ms / tool.timelineLength * rulerTrack.width
                                    height: rulerTrack.height
                                    Rectangle {
                                        anchors.bottom: parent.bottom
                                        width: 1
                                        height: tick.numbered ? 8 : 4
                                        color: "#b4bac2"
                                    }
                                    Label {
                                        visible: tick.numbered
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        text: tick.ms
                                        font.pixelSize: 10
                                        color: "#6c747e"
                                    }
                                }
                            }
                            Rectangle {
                                visible: tool.playTimeline === tool.currentTimeline
                                x: tool.playTime / tool.timelineLength * rulerTrack.width - 1
                                width: 2
                                height: parent.height
                                color: "#e0384b"
                            }
                            MouseArea {
                                anchors.fill: parent
                                preventStealing: true
                                function scrubAt(x) {
                                    tool.scrub(tool.currentTimeline, Math.max(0, Math.min(tool.timelineLength,
                                                                                           x / width * tool.timelineLength)))
                                }
                                onPressed: mouse => scrubAt(mouse.x)
                                onPositionChanged: mouse => scrubAt(mouse.x)
                            }
                        }
                    }

                    ScrollView {
                        id: rowsScroll
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        contentWidth: availableWidth
                        clip: true
                        Column {
                            width: rowsScroll.availableWidth
                            Repeater {
                                model: tool.anim[tool.currentTimeline].sections.length
                                SectionView {
                                    timelineName: tool.currentTimeline
                                }
                            }
                        }
                    }
                }
            }
        }

        // The side panel
        Pane {
            Layout.preferredWidth: 320
            Layout.fillHeight: true
            background: Rectangle { color: "white" }

            ScrollView {
                id: scroll
                anchors.fill: parent
                contentWidth: availableWidth

                ColumnLayout {
                    width: scroll.availableWidth - 14
                    spacing: 6

                    RowLayout {
                        Button {
                            text: "Undo"
                            enabled: tool.undoStack.length > 0
                            onClicked: tool.undo()
                        }
                        Button {
                            text: "Redo"
                            enabled: tool.redoStack.length > 0
                            onClicked: tool.redo()
                        }
                        Button {
                            text: "Copy settings"
                            onClicked: GlassToolFile.copy(JSON.stringify(tool.snapshot(), null, 2))
                        }
                    }
                    // Writes the keyframes, the snap distances and the gap into the app (LiftKeyframes.js). Not the
                    // glow colour: the app has its own.
                    Button {
                        text: "Save to app"
                        onClicked: {
                            const error = tool.saveToApp()
                            saveStatus.text = error || "Saved to LiftKeyframes.js. Rebuild to see it in Tangens."
                        }
                    }
                    Label {
                        id: saveStatus
                        visible: text !== ""
                        Layout.fillWidth: true
                        wrapMode: Text.WordWrap
                        color: "#8a929c"
                    }
                    Button {
                        text: "Add component"
                        onClicked: cards.append({})
                    }
                    CheckBox {
                        text: "Slow motion (8×)"
                        checked: tool.slowMotion
                        onToggled: tool.slowMotion = checked
                    }

                    // What's selected in the timeline
                    Label { text: "Selected"; font.weight: Font.DemiBold; Layout.topMargin: 8 }
                    Label {
                        visible: tool.selectedKey === null
                        Layout.fillWidth: true
                        wrapMode: Text.WordWrap
                        color: "#8a929c"
                        text: "Nothing. Click a keyframe to set its value, or the line between two keyframes to shape its curve."
                    }
                    ColumnLayout {
                        id: inspector
                        visible: tool.selectedKey !== null
                        Layout.fillWidth: true
                        spacing: 6
                        readonly property var s: tool.selection
                        readonly property var section: s ? tool.anim[s.timeline].sections[s.section] : null
                        readonly property var def: s ? tool.rowDef(s.key) : null
                        readonly property bool isKey: s !== null && s.kind === "key"
                        readonly property bool isSegment: s !== null && s.kind === "segment" && tool.selectedKeys.length > s.index + 1
                        Label {
                            Layout.fillWidth: true
                            wrapMode: Text.WordWrap
                            text: inspector.s && inspector.section && inspector.def
                                ? tool.timelineTitles[inspector.s.timeline] + " › " + inspector.section.name + " › " + inspector.def.label
                                : ""
                        }
                        // A keyframe: its time and value
                        GridLayout {
                            visible: inspector.isKey
                            columns: 2
                            Label { text: "Time" }
                            Label { text: tool.selectedKey ? Math.round(tool.selectedKey.t) + " ms" : "" }
                            Label { text: "Value" }
                            RowLayout {
                                TextField {
                                    id: valueField
                                    Layout.preferredWidth: 100
                                    text: tool.selectedKey ? String(+tool.selectedKey.v.toFixed(4)) : ""
                                    validator: DoubleValidator {}
                                    onEditingFinished: {
                                        const v = parseFloat(text)
                                        if (!isNaN(v) && tool.selectedKey && v !== tool.selectedKey.v)
                                            tool.setSelectedValue(v)
                                    }
                                }
                                Label { text: inspector.def ? inspector.def.unit : "" }
                            }
                        }
                        Button {
                            visible: inspector.isKey
                            text: "Delete keyframe"
                            onClicked: tool.deleteSelectedKey()
                        }
                        // The line after a keyframe: its curve, or a spring
                        Label {
                            visible: inspector.isSegment
                            text: inspector.isSegment
                                ? Math.round(tool.selectedKey.t) + " → " + Math.round(tool.selectedKeys[inspector.s.index + 1].t) + " ms   "
                                  + (inspector.spring ? "spring" : tool.selectedKey.c.map(value => value.toFixed(2)).join(", "))
                                : ""
                        }
                        readonly property var spring: isSegment && tool.selectedKey.s ? tool.selectedKey.s : null
                        RowLayout {
                            visible: inspector.isSegment
                            Label { text: "Type" }
                            ComboBox {
                                Layout.fillWidth: true
                                model: ["Curve", "Spring"]
                                currentIndex: inspector.spring ? 1 : 0
                                onActivated: index => {
                                    if ((index === 1) !== (inspector.spring !== null))
                                        tool.setSelectedSpring(index === 1 ? Object.assign({}, LiftKeyframes.defaultSpring) : null)
                                }
                            }
                        }
                        // A spring: how it moves. It runs in real time from the keyframe, and is at the next keyframe's
                        // value from that keyframe on, settled or not.
                        Repeater {
                            model: inspector.spring ? [
                                { name: "stiffness", label: "Stiffness", hint: "pull toward the end" },
                                { name: "damping", label: "Damping", hint: "less: more bounce" },
                                { name: "mass", label: "Mass", hint: "more: slower, more bounce" },
                                { name: "velocity", label: "Initial velocity", hint: "the whole way per second" }
                            ] : []
                            delegate: RowLayout {
                                required property var modelData
                                Label { text: modelData.label; Layout.preferredWidth: 100 }
                                TextField {
                                    Layout.preferredWidth: 70
                                    text: inspector.spring ? String(+(inspector.spring[modelData.name] ?? 0).toFixed(3)) : ""
                                    validator: DoubleValidator {}
                                    onEditingFinished: {
                                        const v = parseFloat(text)
                                        if (!isNaN(v) && inspector.spring && v !== inspector.spring[modelData.name])
                                            tool.setSelectedSpringValue(modelData.name, v)
                                    }
                                }
                                Label { text: modelData.hint; color: "#8a929c" }
                            }
                        }
                        Label {
                            visible: inspector.spring !== null
                            Layout.fillWidth: true
                            wrapMode: Text.WordWrap
                            readonly property int settles: inspector.spring ? LiftKeyframes.springSettles(inspector.spring) : 0
                            readonly property int lineLength: inspector.isSegment
                                ? Math.round(tool.selectedKeys[inspector.s.index + 1].t - tool.selectedKey.t) : 0
                            color: settles > lineLength ? "#c0392b" : "#8a929c"
                            text: "Settles in " + settles + " ms" + (settles > lineLength
                                ? ": the line is " + lineLength + " ms, so it jumps to the end there. Move the next keyframe later."
                                : ".")
                        }
                        CurveGraph {
                            visible: inspector.isSegment && inspector.spring === null
                            Layout.fillWidth: true
                            Layout.preferredHeight: width * 0.8
                            curve: tool.selectedKey ? tool.selectedKey.c : [0, 0, 1, 1]
                            lineColor: inspector.section ? inspector.section.color : "black"
                            onEditStarted: tool.remember()
                            onEdited: curve => tool.setSelectedCurve(curve)
                        }
                        // A Lift line: the edge it turns around
                        Label {
                            visible: inspector.isSegment && inspector.s.key === "lift"
                            text: "Anchor"
                        }
                        ComboBox {
                            visible: inspector.isSegment && inspector.s.key === "lift"
                            Layout.fillWidth: true
                            model: inspector.s ? tool.anchorOptions(inspector.s.timeline) : []
                            textRole: "text"
                            valueRole: "value"
                            currentIndex: tool.selectedKey && tool.selectedKey.a === "near" ? 1 : 0
                            onActivated: index => tool.setSelectedAnchor(index === 1 ? "near" : "far")
                        }
                    }

                    Label { text: "Timeline"; font.weight: Font.DemiBold; Layout.topMargin: 8 }
                    Option { label: "Timeline length (ms)"; name: "timelineLength"; from: 200; to: 3000; step: 50 }

                    Label { text: "Snapping"; font.weight: Font.DemiBold; Layout.topMargin: 8 }
                    Option { label: "Snap distance (px)"; name: "snapDistance"; from: 0; to: 150; step: 1 }
                    Option { label: "Let go of snap at (px)"; name: "snapRelease"; from: 0; to: 250; step: 1 }
                    Option { label: "Gap (px)"; name: "snapGap"; from: 0; to: 80; step: 1 }

                    Label { text: "Glow"; font.weight: Font.DemiBold; Layout.topMargin: 8 }
                    ColorOption { label: "Colour"; name: "glowColor" }
                }
            }
        }
    }

    // Opens the colour picker for a colour setting
    function pickColor(name) {
        colorDialog.settingName = name
        colorDialog.selectedColor = tool[name]
        colorDialog.open()
    }
    ColorDialog {
        id: colorDialog
        property string settingName
        options: ColorDialog.ShowAlphaChannel
        onAccepted: {
            tool.remember()
            tool[settingName] = selectedColor.toString()
        }
    }
}
