pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Effects
import QtQuick.Shapes
import QtQuick.Dialogs

// A tool for tuning how a component lifts off and goes back down when it's pressed and dragged: like a magnet taken
// off a fridge, it shifts a little, then the sides nearest the pointer come up (the first lift) and the rest follow
// (the second lift). Let go, the two sides go back down with timings of their own, where the card is now. Opens instead
// of Tangens when the app is started with --snapping-tool. The rectangle stands in for a component. The timelines below
// it, one for the press, one for letting go and one for letting go while snapped, set when each step starts and ends; the
// curves on the right set how each one moves. Dragged near another card, a card snaps to it: the edge that touches goes
// back down while the far side stays up, and its corners line up with the other card's when they're close.
ApplicationWindow {
    id: tool
    width: 1400
    height: 1000
    visible: true
    title: "Snapping tool"
    color: "#e9ebee"

    // The options, with what they start at. Times are in ms from the press, or from letting go for the drops.
    property real timelineLength: 500
    property real moveStart: 0
    property real moveEnd: 90
    property real moveDistance: 6       // px it moves before lifting, toward the pointer (away from it when below 0); the first lift moves it back
    property var moveCurve: [0.3, 0, 0.2, 1]
    property real lift1Start: 30        // the sides nearest the pointer
    property real lift1End: 160
    property var lift1Curve: [0.2, 0.8, 0.3, 1]
    property real lift2Start: 80        // the sides farthest from it
    property real lift2End: 240
    property var lift2Curve: [0.4, 0, 0.2, 1]
    property real drop1Start: 50        // letting go: the sides nearest the pointer going back down
    property real drop1End: 200
    property var drop1Curve: [0.4, 0, 0.2, 1]
    property real drop2Start: 0         // and the sides farthest from it
    property real drop2End: 120
    property var drop2Curve: [0.4, 0, 0.2, 1]
    property real tilt: 9               // degrees the card tips when one side is all the way up and the other is down
    property real liftedScale: 1.04
    property real restingRadius: 0
    property real liftedRadius: 18
    property real shadowBlur: 26        // px
    property real shadowOffset: 14
    property real shadowOpacity: 0.35
    // The soft edge the card has when it lies flat, fading out as it lifts
    property real restingGlow: 0.9      // its opacity
    property string glowColor: "#ffffff"
    property real glowBlur: 26          // px
    property real glowSpread: 0         // px it reaches past the card's edge before blurring, to make it stronger
    // Snapping to another card while dragged
    property real snapDistance: 30      // px from the other card's edge (or corner) where it snaps
    property real snapRelease: 60       // px it has to be dragged away to let go again
    property real snapGap: 0            // px between the two cards when snapped
    property real snapDuration: 150     // ms to snap in, or to let go of the snap
    property var snapCurve: [0.2, 0.8, 0.3, 1]
    property real snapTilt: 6           // degrees it tips up away from the snapped edge
    // The glow while snapped, moved toward the side that's still up so the snapped edge has less of it
    property real snapGlowOpacity: 0.9
    property string snapGlowColor: "#ffffff"
    property real snapGlowBlur: 30      // px
    property real snapGlowSpread: 6     // px
    property real snapGlowOffset: 12    // px toward the side that's still up
    // Letting go while snapped: the side that's still up comes down, then the glow fades
    property real snapDropStart: 0
    property real snapDropEnd: 180
    property var snapDropCurve: [0.4, 0, 0.2, 1]
    property real snapGlowFadeStart: 150
    property real snapGlowFadeEnd: 450
    property var snapGlowFadeCurve: [0.4, 0, 0.2, 1]
    property bool slowMotion: false

    // When the last step ends, pressed and let go
    readonly property real liftDuration: Math.max(moveEnd, lift1End, lift2End)
    readonly property real dropDuration: Math.max(drop1End, drop2End)
    readonly property real snapDropDuration: Math.max(snapDropEnd, snapGlowFadeEnd)
    // One row for each component. A list rather than a count, so adding one makes only that one and keeps the
    // others where they are.
    ListModel {
        id: cards
        Component.onCompleted: append({})
    }
    // The one last pressed, which the timelines show and scrub
    property Item activeCard: null
    // The highest z so far, so the one pressed goes on top
    property real topZ: 0
    // Where its animation is, for the timelines
    readonly property real playTime: activeCard ? activeCard.time : 0
    readonly property string playMode: activeCard ? activeCard.mode : "lift"
    // Where the timeline's tracks start and end, inside the timeline
    readonly property real trackLeft: 120
    readonly property real trackRight: 16

    // The settings undo, redo and Copy settings work on (not slow motion, which is only for watching)
    readonly property var settingNames: ["timelineLength", "moveStart", "moveEnd", "moveDistance", "moveCurve",
        "lift1Start", "lift1End", "lift1Curve", "lift2Start", "lift2End", "lift2Curve", "drop1Start", "drop1End",
        "drop1Curve", "drop2Start", "drop2End", "drop2Curve", "tilt", "liftedScale", "restingRadius", "liftedRadius",
        "shadowBlur", "shadowOffset", "shadowOpacity", "restingGlow", "glowColor", "glowBlur",
        "glowSpread", "snapDistance", "snapRelease", "snapGap", "snapDuration", "snapCurve", "snapTilt",
        "snapGlowOpacity", "snapGlowColor", "snapGlowBlur", "snapGlowSpread", "snapGlowOffset",
        "snapDropStart", "snapDropEnd", "snapDropCurve", "snapGlowFadeStart", "snapGlowFadeEnd", "snapGlowFadeCurve"]

    // How far along the cubic Bézier curve [x1, y1, x2, y2] is at x (0 to 1), as in CSS's cubic-bezier()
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
    // How far a step is at this time: 0 before it starts, 1 after it ends
    function progress(time, start, end, curve) {
        return ease(curve, (time - start) / Math.max(1, end - start))
    }

    // Undo and redo: each change saves all the settings as they were just before it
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
    // Call just before changing a setting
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

    // A point on the timeline, dragged left and right to change when a step starts or ends. Sits in a lane's track.
    component TimePoint: Rectangle {
        id: point
        required property string name
        property real minimum: 0
        property real maximum: tool.timelineLength
        width: 16
        height: 16
        radius: 8
        border.color: "white"
        border.width: 2
        x: tool[name] / tool.timelineLength * parent.width - width / 2
        anchors.verticalCenter: parent.verticalCenter

        Label {
            visible: pointMouse.pressed || pointMouse.containsMouse
            anchors.bottom: parent.top
            anchors.horizontalCenter: parent.horizontalCenter
            text: Math.round(tool[point.name]) + " ms"
            font.pixelSize: 11
        }
        MouseArea {
            id: pointMouse
            anchors.fill: parent
            anchors.margins: -6
            hoverEnabled: true
            preventStealing: true
            cursorShape: Qt.SizeHorCursor
            onPressed: tool.remember()
            onPositionChanged: mouse => {
                if (!pressed)
                    return
                const x = mapToItem(point.parent, mouse.x, 0).x
                const time = Math.round(x / point.parent.width * tool.timelineLength)
                tool[point.name] = Math.max(point.minimum, Math.min(point.maximum, time))
            }
        }
    }

    // One step's row on the timeline: its name, a bar from its start to its end, and a point at each end
    component Lane: Item {
        id: lane
        required property string label
        required property string startName
        required property string endName
        required property color color
        Layout.fillWidth: true
        Layout.preferredHeight: 34

        Label {
            anchors.verticalCenter: parent.verticalCenter
            x: 8
            text: lane.label
        }
        Item {
            id: track
            anchors.fill: parent
            anchors.leftMargin: tool.trackLeft
            anchors.rightMargin: tool.trackRight

            Rectangle {
                width: parent.width
                height: 2
                anchors.verticalCenter: parent.verticalCenter
                color: "#dde1e6"
            }
            Rectangle {
                x: tool[lane.startName] / tool.timelineLength * track.width
                width: (tool[lane.endName] - tool[lane.startName]) / tool.timelineLength * track.width
                height: 8
                radius: 4
                anchors.verticalCenter: parent.verticalCenter
                color: lane.color
                opacity: barMouse.pressed || barMouse.containsMouse ? 0.7 : 0.4

                // Dragging the bar moves its start and end together
                MouseArea {
                    id: barMouse
                    anchors.fill: parent
                    anchors.topMargin: -8
                    anchors.bottomMargin: -8
                    hoverEnabled: true
                    preventStealing: true
                    cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                    // Where it was pressed, in ms, and the start and end then
                    property real pressTime: 0
                    property real pressStart: 0
                    property real pressEnd: 0
                    function timeAt(mouseX) {
                        return mapToItem(track, mouseX, 0).x / track.width * tool.timelineLength
                    }
                    onPressed: mouse => {
                        tool.remember()
                        pressTime = timeAt(mouse.x)
                        pressStart = tool[lane.startName]
                        pressEnd = tool[lane.endName]
                    }
                    onPositionChanged: mouse => {
                        if (!pressed)
                            return
                        // Kept inside the timeline
                        const shift = Math.max(-pressStart, Math.min(tool.timelineLength - pressEnd,
                                                                     Math.round(timeAt(mouse.x) - pressTime)))
                        tool[lane.startName] = pressStart + shift
                        tool[lane.endName] = pressEnd + shift
                    }
                }
            }
            TimePoint {
                name: lane.startName
                maximum: tool[lane.endName]
                color: lane.color
            }
            TimePoint {
                name: lane.endName
                minimum: tool[lane.startName]
                color: lane.color
            }
        }
    }

    // A timeline: a ruler along the top that can be dragged on to see any moment, then a lane for each step
    component Timeline: Pane {
        id: timelinePane
        required property string title
        // Which the timeline is for: "lift" (the press), "drop" (letting go) or "snapDrop" (letting go while snapped)
        required property string mode
        default property alias lanes: laneColumn.data
        Layout.fillWidth: true
        background: Rectangle { color: "white" }

        Item {
            anchors.left: parent.left
            anchors.right: parent.right
            implicitHeight: laneColumn.implicitHeight

            ColumnLayout {
                id: laneColumn
                anchors.left: parent.left
                anchors.right: parent.right
                spacing: 0

                Item {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 26

                    Label {
                        anchors.verticalCenter: parent.verticalCenter
                        x: 8
                        text: timelinePane.title
                        font.weight: Font.DemiBold
                    }
                    Item {
                        id: rulerTrack
                        anchors.fill: parent
                        anchors.leftMargin: tool.trackLeft
                        anchors.rightMargin: tool.trackRight

                        // A tick every 50 ms, with a number every 100 ms (every 500 ms on a long timeline)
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
                        MouseArea {
                            anchors.fill: parent
                            preventStealing: true
                            function scrub(x) {
                                tool.scrub(Math.max(0, Math.min(tool.timelineLength, x / width * tool.timelineLength)),
                                           timelinePane.mode)
                            }
                            onPressed: mouse => scrub(mouse.x)
                            onPositionChanged: mouse => scrub(mouse.x)
                        }
                    }
                }
            }

            // Where the animation is, on the timeline that's playing
            Rectangle {
                visible: tool.playMode === timelinePane.mode
                x: tool.trackLeft + tool.playTime / tool.timelineLength * (laneColumn.width - tool.trackLeft - tool.trackRight) - 1
                width: 2
                height: laneColumn.height
                color: "#e0384b"
            }
        }
    }

    // Shows the last pressed card at this moment of the press (lifting from flat), of letting go (dropping from all the
    // way up) or of letting go while snapped (from snapped, along its last snapped edge)
    function scrub(time, mode) {
        const card = activeCard
        if (!card)
            return
        card.stop()
        card.fromNear = mode === "lift" ? 0 : 1
        card.fromFar = mode === "lift" ? 0 : 1
        card.fromMove = 0
        if (mode === "snapDrop")
            card.setLook(card.lastLookX, card.lastLookY, true)
        else
            card.setLook(0, 0, true)
        card.mode = mode
        card.time = time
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
            // Side by side, up and down: a's left edge to b's right edge, or a's right edge to b's left edge
            if (fy < b.y + b.height && fy + h > b.y) {
                options.push({ edge: "left", x: b.x + b.width + snapGap, distance: Math.abs(fx - (b.x + b.width + snapGap)) })
                options.push({ edge: "right", x: b.x - snapGap - w, distance: Math.abs(fx + w - (b.x - snapGap)) })
            }
            // Side by side, left and right: a's top edge to b's bottom edge, or a's bottom edge to b's top edge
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

    // A graph of one step's curve, with its two control points dragged to change it
    component CurveEditor: ColumnLayout {
        id: editor
        required property string label
        required property string name
        required property color color
        readonly property var curve: tool[name]
        Layout.fillWidth: true
        spacing: 4

        Label {
            text: editor.label + "   " + editor.curve.map(value => value.toFixed(2)).join(", ")
        }
        Rectangle {
            id: plot
            Layout.fillWidth: true
            Layout.preferredHeight: width
            color: "#f6f7f9"
            border.color: "#dde1e6"

            // The curve's 0-to-1 square, with room above and below it for curves that go past the ends
            readonly property real margin: 12
            readonly property real roomY: height * 0.2
            function toX(value) { return margin + value * (width - 2 * margin) }
            function toY(value) { return height - roomY - value * (height - 2 * roomY) }

            Rectangle {
                x: plot.toX(0)
                y: plot.toY(1)
                width: plot.toX(1) - x
                height: plot.toY(0) - y
                color: "transparent"
                border.color: "#e3e6ea"
            }
            Shape {
                anchors.fill: parent
                preferredRendererType: Shape.CurveRenderer
                // The handles' lines
                ShapePath {
                    strokeColor: "#a0a7b0"
                    strokeWidth: 1
                    fillColor: "transparent"
                    startX: plot.toX(0)
                    startY: plot.toY(0)
                    PathLine { x: plot.toX(editor.curve[0]); y: plot.toY(editor.curve[1]) }
                    PathMove { x: plot.toX(1); y: plot.toY(1) }
                    PathLine { x: plot.toX(editor.curve[2]); y: plot.toY(editor.curve[3]) }
                }
                // The curve
                ShapePath {
                    strokeColor: editor.color
                    strokeWidth: 3
                    fillColor: "transparent"
                    startX: plot.toX(0)
                    startY: plot.toY(0)
                    PathCubic {
                        x: plot.toX(1)
                        y: plot.toY(1)
                        control1X: plot.toX(editor.curve[0])
                        control1Y: plot.toY(editor.curve[1])
                        control2X: plot.toX(editor.curve[2])
                        control2Y: plot.toY(editor.curve[3])
                    }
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
                    color: editor.color
                    border.color: "white"
                    border.width: 2
                    x: plot.toX(editor.curve[index * 2]) - width / 2
                    y: plot.toY(editor.curve[index * 2 + 1]) - height / 2

                    MouseArea {
                        anchors.fill: parent
                        anchors.margins: -6
                        preventStealing: true
                        cursorShape: Qt.SizeAllCursor
                        onPressed: tool.remember()
                        onPositionChanged: mouse => {
                            const p = mapToItem(plot, mouse.x, mouse.y)
                            const x = (p.x - plot.margin) / (plot.width - 2 * plot.margin)
                            const y = (plot.height - plot.roomY - p.y) / (plot.height - 2 * plot.roomY)
                            const lowest = -plot.roomY / (plot.height - 2 * plot.roomY)
                            let curve = editor.curve.slice()
                            curve[handle.index * 2] = Math.round(Math.max(0, Math.min(1, x)) * 100) / 100
                            curve[handle.index * 2 + 1] = Math.round(Math.max(lowest, Math.min(1 - lowest, y)) * 100) / 100
                            tool[editor.name] = curve
                        }
                    }
                }
            }
        }
    }

    // A component: a card that lifts when pressed, can be dragged, and drops when let go
    component Card: Item {
        id: card
        // Which one it is, counting from 0 in the order they were added
        required property int index
        width: 520
        height: 320
        // Starts in the middle, each one added after the first a little lower and to the right
        Component.onCompleted: {
            freeX = (parent.width - width) / 2 + index * 40
            freeY = (parent.height - height) / 2 + index * 40
            if (index === 0)
                tool.activeCard = card
        }

        // Where the pointer would put it, and where snapping puts it. Each time where it's headed on an axis changes
        // (snapping, letting go, or going from one snap to another), it glides there from where it was: from start, as
        // blend goes from 0 to 1. Once there, it follows its target, the pointer or the snap, exactly.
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
        x: startX + ((snappedX ? snapX : freeX) - startX) * tool.ease(tool.snapCurve, blendX)
        y: startY + ((snappedY ? snapY : freeY) - startY) * tool.ease(tool.snapCurve, blendY)
        NumberAnimation on blendX { id: blendAnimationX; running: false; from: 0; to: 1 }
        NumberAnimation on blendY { id: blendAnimationY; running: false; from: 0; to: 1 }

        // Which of its edges is snapped to another card: "left", "right", "top", "bottom", or "" for none
        property string snapEdge: ""
        property Item snapTarget: null
        property bool cornerSnapped: false
        // How it tips: the way from the snapped edge to the side that's still up, as long as it's snapped (0 when
        // not). Animated, so going from one edge to another turns smoothly.
        property real lookX: 0
        property real lookY: 0
        // The last way, for showing letting go while snapped
        property real lastLookX: 1
        property real lastLookY: 0
        // Set while lookX and lookY are changed at once, without animating
        property bool lookInstantly: false
        Behavior on lookX {
            enabled: !card.lookInstantly
            NumberAnimation {
                duration: tool.snapDuration * (tool.slowMotion ? 8 : 1)
                easing.type: Easing.BezierSpline
                easing.bezierCurve: tool.snapCurve.concat([1, 1])
            }
        }
        Behavior on lookY {
            enabled: !card.lookInstantly
            NumberAnimation {
                duration: tool.snapDuration * (tool.slowMotion ? 8 : 1)
                easing.type: Easing.BezierSpline
                easing.bezierCurve: tool.snapCurve.concat([1, 1])
            }
        }
        function setLook(lx, ly, instantly) {
            lookInstantly = instantly
            lookX = lx
            lookY = ly
            lookInstantly = false
        }
        // How snapped it looks, 0 to 1: the snapped edge back down and the far side up
        readonly property real snapLook: Math.min(1, Math.hypot(lookX, lookY))
        // Which way it tips, as a direction
        readonly property real edgeX: snapLook > 0 ? lookX / snapLook : lastLookX
        readonly property real edgeY: snapLook > 0 ? lookY / snapLook : lastLookY

        // Heads for this target on one axis, gliding there from where it is, unless it's headed there already
        function retargetX(snapped, value) {
            if (snapped === snappedX && (!snapped || value === snapX))
                return
            startX = x
            snappedX = snapped
            if (snapped)
                snapX = value
            blendAnimationX.stop()
            blendX = 0
            blendAnimationX.duration = tool.snapDuration * (tool.slowMotion ? 8 : 1)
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
            blendAnimationY.duration = tool.snapDuration * (tool.slowMotion ? 8 : 1)
            blendAnimationY.start()
        }
        // Snaps to this edge of target (or lets go, with ""), at x sx and y sy; null for an axis that's free
        function setSnap(edge, target, sx, sy, corner) {
            snapTarget = target
            cornerSnapped = corner
            retargetX(sx !== null, sx)
            retargetY(sy !== null, sy)
            snapEdge = edge
            const lx = edge === "left" ? 1 : edge === "right" ? -1 : 0
            const ly = edge === "top" ? 1 : edge === "bottom" ? -1 : 0
            if (edge !== "") {
                lastLookX = lx
                lastLookY = ly
            }
            if (lx !== lookX || ly !== lookY)
                setLook(lx, ly, false)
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

        // ms since the press, or since letting go
        property real time: 0
        // "lift" while pressed, "drop" after letting go, "snapDrop" after letting go while snapped
        property string mode: "lift"
        // Where each side was, and how far it had shifted, when pressed or let go, so it carries on from
        // there even when that's part way
        property real fromNear: 0
        property real fromFar: 0
        property real fromMove: 0
        // Where it was pressed, from its centre, -1 to 1 on each side
        property real pressX: 0
        property real pressY: 0
        // The way to the pointer, in px, as a direction
        readonly property real towardX: pressX * width / 2 / Math.max(1, Math.hypot(pressX * width / 2, pressY * height / 2))
        readonly property real towardY: pressY * height / 2 / Math.max(1, Math.hypot(pressX * width / 2, pressY * height / 2))

        readonly property real lift1: tool.progress(time, tool.lift1Start, tool.lift1End, tool.lift1Curve)
        readonly property real drop1: tool.progress(time, tool.drop1Start, tool.drop1End, tool.drop1Curve)
        readonly property real snapDown: tool.progress(time, tool.snapDropStart, tool.snapDropEnd, tool.snapDropCurve)
        readonly property real snapGlowFade: tool.progress(time, tool.snapGlowFadeStart, tool.snapGlowFadeEnd, tool.snapGlowFadeCurve)
        // How far up each side is, 0 to 1
        readonly property real nearSide: mode === "lift" ? fromNear + (1 - fromNear) * lift1
            : mode === "drop" ? fromNear * (1 - drop1)
            : fromNear * (1 - snapDown)
        readonly property real farSide: mode === "lift"
            ? fromFar + (1 - fromFar) * tool.progress(time, tool.lift2Start, tool.lift2End, tool.lift2Curve)
            : mode === "drop" ? fromFar * (1 - tool.progress(time, tool.drop2Start, tool.drop2End, tool.drop2Curve))
            : fromFar * (1 - snapDown)
        // How far it has shifted: out with the move, then back with the first lift, so the point that was
        // pressed is under the pointer again once it's up. Let go, there's no move: it lands where it is.
        readonly property real move: mode === "lift"
            ? tool.progress(time, tool.moveStart, tool.moveEnd, tool.moveCurve) * (1 - lift1)
            : fromMove * (1 - (mode === "drop" ? drop1 : snapDown))
        // 0 lying flat, 1 lifted all the way
        readonly property real lift: (nearSide + farSide) / 2
        readonly property real tipping: nearSide - farSide
        // Snapped, half of it is up: for the shadow and the corners
        readonly property real raise: lift * (1 - snapLook / 2)
        // How far it tips up away from the snapped edge; let go while snapped, it comes down
        readonly property real snapped: snapLook * (mode === "snapDrop" ? 1 - snapDown : 1)
        // The snapped glow; let go while snapped, it fades after landing
        readonly property real snapGlow: snapLook * (mode === "snapDrop" ? 1 - snapGlowFade : 1)

        NumberAnimation on time {
            id: timeAnimation
            running: false
        }
        function stop() {
            timeAnimation.stop()
        }
        // Plays the press ("lift"), letting go ("drop") or letting go while snapped ("snapDrop") from the start,
        // carrying on from where it is
        function play(newMode) {
            const near = nearSide, far = farSide, moved = move
            timeAnimation.stop()
            fromNear = near
            fromFar = far
            fromMove = moved
            if (newMode === "lift") {
                // Starts unsnapped; snaps again as soon as it's dragged if it's next to another card
                setLook(0, 0, true)
                snapEdge = ""
                snapTarget = null
                cornerSnapped = false
            }
            mode = newMode
            time = 0
            timeAnimation.to = newMode === "lift" ? tool.liftDuration
                : newMode === "drop" ? tool.dropDuration : tool.snapDropDuration
            timeAnimation.duration = timeAnimation.to * (tool.slowMotion ? 8 : 1)
            timeAnimation.start()
        }

        transform: [
            Rotation {
                origin.x: card.width / 2
                origin.y: card.height / 2
                // Around the line at right angles to the pointer, so the side toward the pointer comes up
                axis { x: card.pressY; y: -card.pressX; z: 0 }
                angle: tool.tilt * card.tipping * Math.min(1, Math.hypot(card.pressX, card.pressY)) * (1 - card.snapLook)
            },
            // Snapped: around the snapped edge, so that edge stays against the other card and the far side comes up
            Rotation {
                // On the snapped edge: the side opposite the way it tips
                origin.x: card.width / 2 * (1 - card.edgeX)
                origin.y: card.height / 2 * (1 - card.edgeY)
                axis { x: card.edgeY; y: -card.edgeX; z: 0 }
                angle: tool.snapTilt * card.snapped
            },
            // Grows out from where it was pressed, so that point stays under the pointer. Snapped, it's back to its
            // own size, so the snapped edge meets the other card.
            Scale {
                origin.x: (1 + card.pressX) * card.width / 2
                origin.y: (1 + card.pressY) * card.height / 2
                xScale: 1 + (tool.liftedScale - 1) * card.lift * (1 - card.snapLook)
                yScale: xScale
            },
            Translate {
                x: tool.moveDistance * card.move * card.towardX * (1 - card.snapLook)
                y: tool.moveDistance * card.move * card.towardY * (1 - card.snapLook)
            }
        ]

        // The resting glow, behind the card
        Rectangle {
            anchors.fill: parent
            anchors.margins: -tool.glowSpread
            radius: face.radius + tool.glowSpread
            color: tool.glowColor
            opacity: tool.restingGlow * (1 - Math.max(0, Math.min(1, card.lift)))
            visible: opacity > 0
            layer.enabled: true
            layer.effect: MultiEffect {
                autoPaddingEnabled: true
                blurEnabled: true
                // Blurs up to 128 px; MultiEffect's own blur only goes from 0 to 1 of that
                blurMax: 128
                blur: tool.glowBlur / 128
            }
        }

        // The snapped glow, behind the card, moved toward the side that's still up
        Rectangle {
            anchors.fill: parent
            anchors.margins: -tool.snapGlowSpread
            radius: face.radius + tool.snapGlowSpread
            color: tool.snapGlowColor
            opacity: tool.snapGlowOpacity * Math.max(0, Math.min(1, card.snapGlow))
            visible: opacity > 0
            transform: Translate {
                x: tool.snapGlowOffset * card.edgeX
                y: tool.snapGlowOffset * card.edgeY
            }
            layer.enabled: true
            layer.effect: MultiEffect {
                autoPaddingEnabled: true
                blurEnabled: true
                blurMax: 128
                blur: tool.snapGlowBlur / 128
            }
        }

        Rectangle {
            id: face
            anchors.fill: parent
            radius: Math.max(0, tool.restingRadius + (tool.liftedRadius - tool.restingRadius) * card.raise)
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
                readonly property real raise: Math.max(0, Math.min(1, card.raise))
                shadowEnabled: true
                autoPaddingEnabled: true
                // The shadow underneath, there only as it lifts. Snapped, it fades out and only the glow shows.
                shadowColor: "black"
                shadowOpacity: tool.shadowOpacity * raise * (1 - card.snapLook)
                // Blurs up to 128 px; MultiEffect's own blur only goes from 0 to 1 of that
                blurMax: 128
                shadowBlur: tool.shadowBlur / 128
                shadowVerticalOffset: tool.shadowOffset * raise
            }
        }

        MouseArea {
            anchors.fill: parent
            // Where in the card the pointer grabbed it, in px
            property real grabX: 0
            property real grabY: 0
            onPressed: mouse => {
                // On top of the others, and the one the timelines show
                card.z = ++tool.topZ
                tool.activeCard = card
                card.settle()
                const p = mapToItem(card.parent, mouse.x, mouse.y)
                grabX = p.x - card.x
                grabY = p.y - card.y
                card.pressX = (mouse.x - width / 2) / (width / 2)
                card.pressY = (mouse.y - height / 2) / (height / 2)
                card.play("lift")
            }
            onPositionChanged: mouse => {
                if (!pressed)
                    return
                const p = mapToItem(card.parent, mouse.x, mouse.y)
                card.freeX = p.x - grabX
                card.freeY = p.y - grabY
                tool.findSnap(card)
            }
            onReleased: {
                const snappedNow = card.snapEdge !== ""
                card.settle()
                card.play(snappedNow ? "snapDrop" : "drop")
            }
        }

        // Dragging the bottom-right corner resizes it, without lifting it
        Item {
            width: 24
            height: 24
            anchors.right: parent.right
            anchors.bottom: parent.bottom

            // Two short diagonal lines, a grip
            Repeater {
                model: 2
                Rectangle {
                    required property int index
                    width: 12 - index * 6
                    height: 2
                    radius: 1
                    color: "#9aa3ad"
                    rotation: -45
                    // Centred along the corner's diagonal, the shorter one nearer the corner
                    x: 15 + index * 4 - width / 2
                    y: 15 + index * 4 - height / 2
                }
            }
            MouseArea {
                anchors.fill: parent
                preventStealing: true
                cursorShape: Qt.SizeFDiagCursor
                // Where it was pressed, in the board, and the size then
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

        // Its size while resizing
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

            Timeline {
                title: "Press"
                mode: "lift"
                Lane { label: "Move"; startName: "moveStart"; endName: "moveEnd"; color: "#2f9e6e" }
                Lane { label: "First lift"; startName: "lift1Start"; endName: "lift1End"; color: "#2f6fde" }
                Lane { label: "Second lift"; startName: "lift2Start"; endName: "lift2End"; color: "#d9672b" }
            }
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 1
                color: "#e3e6ea"
            }
            Timeline {
                title: "Let go"
                mode: "drop"
                Lane { label: "First lift"; startName: "drop1Start"; endName: "drop1End"; color: "#2f6fde" }
                Lane { label: "Second lift"; startName: "drop2Start"; endName: "drop2End"; color: "#d9672b" }
            }
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 1
                color: "#e3e6ea"
            }
            Timeline {
                title: "Let go snapped"
                mode: "snapDrop"
                Lane { label: "Side down"; startName: "snapDropStart"; endName: "snapDropEnd"; color: "#8a4fd6" }
                Lane { label: "Glow fade"; startName: "snapGlowFadeStart"; endName: "snapGlowFadeEnd"; color: "#c9a227" }
            }
        }

        // The options
        Pane {
            Layout.preferredWidth: 320
            Layout.fillHeight: true
            background: Rectangle { color: "white" }

            ScrollView {
                id: scroll
                anchors.fill: parent
                contentWidth: availableWidth

                ColumnLayout {
                    // Room on the right for the scroll bar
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
                            onClicked: GlassToolFile.copy(tool.settingNames.map(name => {
                                const value = tool[name]
                                const type = Array.isArray(value) ? "var" : typeof value === "string" ? "color" : "real"
                                return "property " + type + " " + name + ": " + JSON.stringify(value)
                            }).join("\n"))
                        }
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

                    Option { label: "Timeline length (ms)"; name: "timelineLength"; from: 200; to: 3000; step: 50 }
                    Option { label: "Move distance (px)"; name: "moveDistance"; from: -40; to: 40; step: 0.5 }
                    Option { label: "Tilt (degrees)"; name: "tilt"; from: 0; to: 40; step: 0.5 }
                    Option { label: "Lifted scale"; name: "liftedScale"; from: 1; to: 1.3; step: 0.005 }
                    Option { label: "Resting corner radius"; name: "restingRadius"; from: 0; to: 60; step: 1 }
                    Option { label: "Lifted corner radius"; name: "liftedRadius"; from: 0; to: 60; step: 1 }
                    Option { label: "Shadow blur (px)"; name: "shadowBlur"; from: 0; to: 128; step: 1 }
                    Option { label: "Shadow offset"; name: "shadowOffset"; from: 0; to: 60; step: 1 }
                    Option { label: "Shadow opacity"; name: "shadowOpacity"; from: 0; to: 1 }
                    Option { label: "Resting glow opacity"; name: "restingGlow"; from: 0; to: 1 }
                    Option { label: "Resting glow blur (px)"; name: "glowBlur"; from: 0; to: 128; step: 1 }
                    Option { label: "Resting glow spread (px)"; name: "glowSpread"; from: 0; to: 60; step: 0.5 }
                    ColorOption { label: "Resting glow colour"; name: "glowColor" }

                    Label { text: "Snapping"; font.weight: Font.DemiBold; Layout.topMargin: 8 }
                    Option { label: "Snap distance (px)"; name: "snapDistance"; from: 0; to: 150; step: 1 }
                    Option { label: "Let go of snap at (px)"; name: "snapRelease"; from: 0; to: 250; step: 1 }
                    Option { label: "Gap (px)"; name: "snapGap"; from: 0; to: 80; step: 1 }
                    Option { label: "Snap duration (ms)"; name: "snapDuration"; from: 0; to: 1000; step: 10 }
                    Option { label: "Snapped tilt (degrees)"; name: "snapTilt"; from: 0; to: 40; step: 0.5 }
                    Option { label: "Snapped glow opacity"; name: "snapGlowOpacity"; from: 0; to: 1 }
                    Option { label: "Snapped glow blur (px)"; name: "snapGlowBlur"; from: 0; to: 128; step: 1 }
                    Option { label: "Snapped glow spread (px)"; name: "snapGlowSpread"; from: 0; to: 60; step: 0.5 }
                    Option { label: "Snapped glow offset (px)"; name: "snapGlowOffset"; from: -60; to: 60; step: 0.5 }
                    ColorOption { label: "Snapped glow colour"; name: "snapGlowColor" }

                    Label { text: "Press"; font.weight: Font.DemiBold; Layout.topMargin: 8 }
                    CurveEditor { label: "Move"; name: "moveCurve"; color: "#2f9e6e" }
                    CurveEditor { label: "First lift"; name: "lift1Curve"; color: "#2f6fde" }
                    CurveEditor { label: "Second lift"; name: "lift2Curve"; color: "#d9672b" }
                    Label { text: "Let go (how far down)"; font.weight: Font.DemiBold; Layout.topMargin: 8 }
                    CurveEditor { label: "First lift"; name: "drop1Curve"; color: "#2f6fde" }
                    CurveEditor { label: "Second lift"; name: "drop2Curve"; color: "#d9672b" }
                    Label { text: "Snapping"; font.weight: Font.DemiBold; Layout.topMargin: 8 }
                    CurveEditor { label: "Snap in and out"; name: "snapCurve"; color: "#2f9e6e" }
                    Label { text: "Let go snapped (how far)"; font.weight: Font.DemiBold; Layout.topMargin: 8 }
                    CurveEditor { label: "Side down"; name: "snapDropCurve"; color: "#8a4fd6" }
                    CurveEditor { label: "Glow fade"; name: "snapGlowFadeCurve"; color: "#c9a227" }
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
        // The setting it's picking for
        property string settingName
        options: ColorDialog.ShowAlphaChannel
        onAccepted: {
            tool.remember()
            tool[settingName] = selectedColor.toString()
        }
    }
}
