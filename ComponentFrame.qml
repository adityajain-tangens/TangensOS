import QtQuick
import QtQuick.Window
import QtQuick.Effects
import "LiftKeyframes.js" as LiftKeyframes

// The frame every component sits in. Drag it from anywhere to move it, or a corner to resize it.
// What sits inside is a ComponentItem, named in the model (see WorkspaceModel.cpp). On the workspace it's only
// shown: hovering, clicks, typing and the scroll wheel never reach it, but it looks the same as when it can be used.
// Clicking it, or its tab (hoverBar), sends clicked(), and MaximizedViewItem shows it maximized, where it can be used
// (zoomed out, it zooms in first: Workspace.qml).
// Everything in it (its margins, what's inside) is laid out at the size it has when maximized on its own,
// whatever size it's shown at, and shrunk as one to fit (shrink). So it looks the same everywhere, just smaller, and
// maximizing it or zooming lays nothing out again: only how much it's shrunk changes.
Rectangle {
    id: frame

    // Filled in from this component's entry in the model
    required property int index
    // Its place on the workspace, at full size
    required property rect area
    required property string item
    required property string file
    required property string text
    // How far what's inside is scrolled, for items that scroll (like WebViewItem): a point, or undefined.
    // For a GridItem, a point for each of its files that has one, by the file's URL.
    required property var scroll
    // Its id: unlike index, it stays the same while it exists, and after the app is started again (WorkspaceModel.h)
    required property string componentId
    // The name typed for it, when it was on its own and its title was edited. Empty for none.
    required property string customName
    // The id of the component it's fanned behind, when it was dragged onto one (Workspace.qml arrangeFans()), and
    // where it is in that fan. Fanned, it's drawn inside that one, behind it, peeking out of its left side, with its glow
    // in that one's colour and its shadow hidden.
    required property string stackedOn
    required property int stackOrder
    readonly property bool fanned: stackedOn !== ""
    // For a copy (CopyItem), the one it's a copy of; null for the others (Workspace.qml fills it in)
    property ComponentFrame original: null
    // While maximized from a copy of it: that copy. Its place on the workspace is the copy's then.
    property ComponentFrame openedFrom: null
    readonly property ComponentFrame place: openedFrom ?? frame
    // What it holds, or for a copy, what the one it's a copy of holds
    readonly property string kind: original?.item ?? item
    // Its place among the others fanned behind the same one: the later ones over the earlier ones
    property real fanZ: -1
    // True while the ones fanned behind it are laid out one under the other next to it (Workspace.qml openFan), and the space
    // they're in then, gaps included, so they stay as the pointer goes from one to the next
    property bool fanOpen: false
    property rect fanSpace
    readonly property bool fanSpaceHovered: fanSpaceHover.hovered
    Item {
        // Maximized, they can be over it, so this is too, under them
        z: frame.maximized ? 1.5 : -2
        x: frame.fanSpace.x
        y: frame.fanSpace.y
        width: frame.fanSpace.width
        height: frame.fanSpace.height
        HoverHandler {
            id: fanSpaceHover
            enabled: frame.fanOpen
        }
    }
    // True for a moment while it's moved in or out of a fan: it goes straight to its new place, without gliding
    property bool jumping: false
    // What the item inside calls itself, for items that know it, like a web page's title. Empty for the others.
    readonly property string title: content.item !== null && "title" in content.item ? content.item.title : ""
    // The item inside, like a WebViewItem, once it's loaded; null before
    readonly property Item loadedItem: content.item
    // The colour of its tab when maximized: the one of ComponentColors nearest the overall colour of what's inside.
    // Looked at once after it loads, and again each time an item that changes says it has (contentShown), like a
    // VideoItem being paused or a WebViewItem loading a page.
    // White until it's been looked at, or when there's hardly any colour in it.
    property color tabColor: ComponentColors.white
    // How wide its tab's items need when maximized to all fit on one row, its X button aside
    // (ExpandedNavigationContainerItem oneRowWidth); 0 when none of them can go on a second row. Narrower, the ones
    // marked secondRow go on a second row under the tab, and it's moved down to make room (MaximizedViewItem).
    property real oneRowTabWidth: 0
    // Its tab when maximized (MaximizedViewItem fills it in), for the glass of the buttons there to bend
    property Item tabItem: null
    function updateTabColor() {
        if (content.item === null || content.width <= 0 || content.height <= 0)
            return
        content.grabToImage(result => frame.tabColor = ComponentColors.nearest(ContentColor.of(result.image)),
                            Qt.size(48, 48))
    }
    // A moment later, so what was shown has been drawn
    Timer {
        id: tabColorLater
        interval: 500
        onTriggered: frame.updateTabColor()
    }

    // True while it's shown big in MaximizedViewItem: what's inside can be used,
    // and it can't be dragged or deleted
    property bool maximized: false
    // While it's picture in picture (PictureInPictureItem holder): where what's inside it is drawn then, and can be used. The
    // frame stays where it is, on the workspace or maximized, like any other, with a marked picture of it in it (StandInItem).
    // What's inside goes by the holder's heldLayout, leaving, windowHidden and resizing then, not the frame's. Null when it isn't.
    property Item pipHolder: null
    readonly property bool pip: pipHolder !== null
    // True while what's inside can be used
    readonly property bool usable: maximized || pip
    // It, or the one it's a copy of, is picture in picture
    readonly property bool marked: (original ?? frame).pip
    // What's inside it, as it's laid out
    readonly property alias insideItem: inside
    // True from when it starts going back to the workspace, until it's there and no longer maximized
    property bool leaving: false
    // While maximized: true to keep a real app's window behind Tangens, with its picture showing instead
    // (AppSnapshotItem), as while it's scrolled (MaximizedViewItem hideWindows())
    property bool windowHidden: false
    // True when others are fanned behind it (Workspace.qml fills it in), and true to hide them, while it fills the window
    property bool hasFan: false
    property bool fanHidden: false
    // Fanned behind a maximized one: it's in there with it, and a click makes it the maximized one (MaximizedViewItem swapIn())
    readonly property bool inMaximized: fanned && (parent as ComponentFrame)?.maximized === true
    // True while it's dragged out of the fan of a maximized one, to be one of them (MaximizedViewItem pullOut())
    property bool pulledOut: false
    // There it follows the one it's behind exactly, as that moves and grows. When its own place changes, it glides over from
    // where it was: fanFrom, in that one's coordinates, with this much of the way left (Workspace.qml fanShown())
    property rect fanFrom
    property real fanLeft: 0
    function glideFan(from) {
        fanFrom = from
        fanLeft = 1
        fanGlide.restart()
    }
    NumberAnimation { id: fanGlide; target: frame; property: "fanLeft"; to: 0; duration: 300; easing.type: Easing.OutCubic }

    // True once it's been held still for a moment: the drag that follows moves its whole group, not just it.
    // Back to false when it's let go.
    property bool withGroup: false

    // True while it's held: moving with the pointer as part of what's dragged (Workspace.qml fills it in), or being
    // resized by a corner. Then it follows the pointer exactly, without gliding.
    property bool held: false
    property bool resizing: false

    // True while it's being dragged
    readonly property bool dragging: grab.active
    // False to keep it from being dragged (Workspace.qml dragOutOfFan)
    property bool dragAllowed: true
    // Where the pointer is in the window while it's dragged
    readonly property point dragPoint: grab.centroid.scenePosition
    // ... and where it was pressed
    readonly property point dragPressPoint: grab.centroid.scenePressPosition

    // Sent while a corner is dragged: which corner, and how far the pointer has moved on screen since it was pressed
    signal resizeStarted()
    signal resizeMoved(bool atLeft, bool atTop, point moved)
    // Sent to delete it, by the X button shown while it's hovered (hoverBar); Workspace.qml handles it.
    signal closeClicked()
    // Sent when it's clicked anywhere else, without dragging, with where in the window
    signal clicked(point scenePosition)
    // Sent when a file is dragged out of the item inside and let go, like from a GridItem
    signal fileDraggedOut(string file, point scenePosition)
    // Sent when the item inside wants another shape, like AppSnapshotItem for its picture: the shape
    // (width divided by height) of what's inside, not of the whole frame
    signal reshapeWanted(real aspect)
    // Sent when the item inside wants to be at a certain place on screen, like AppSnapshotItem over its
    // app's window: where the whole frame should be for it, in its parent's coordinates
    signal areaWanted(rect area)
    // Sent when the item inside changes its text (like typing in a TextFieldItem, or a WebViewItem going
    // to another page), or is scrolled, so the workspace can save it
    signal textEdited(string text)
    signal scrolled(var scroll)

    // The size what's inside is shown at: the frame's, or picture in picture, the one it has there
    readonly property real insideWidth: pipHolder?.width ?? width
    readonly property real insideHeight: pipHolder?.height ?? height
    // The size it's laid out at: the size it has when maximized on its own, not counting the tab above it
    // (MaximizedSize.qml). Before it's in a window, its own size. While its layout is held (heldLayout), that one.
    readonly property real layoutWidth: layoutHeld ? layoutGiven.width : layoutFor(insideWidth, insideHeight).width
    readonly property real layoutHeight: layoutHeld ? layoutGiven.height : layoutFor(insideWidth, insideHeight).height
    // The size it's laid out at when it's shown at this size
    function layoutFor(shownWidth, shownHeight) {
        const w = Window.width > 0
            ? Math.max(1, Math.round(MaximizedSize.single(Window.width, Window.height, shownWidth / Math.max(1, shownHeight)).width))
            : Math.max(1, shownWidth)
        return Qt.size(w, Math.max(1, Math.round(w * shownHeight / Math.max(1, shownWidth))))
    }
    // While it slides over to another place among the maximized ones (MaximizedViewItem), the size it's laid out at is
    // held at the one it'll have there: what's in it is laid out once, for where it's going, and only stretched to the
    // size it's shown at on the way, not laid out again at every step. Empty (0 × 0): not held.
    property size heldLayout: Qt.size(0, 0)
    readonly property size layoutGiven: pipHolder?.heldLayout ?? heldLayout
    readonly property bool layoutHeld: layoutGiven.width > 0 && layoutGiven.height > 0
    // How much it's shrunk to fit, across: 1 when it's shown at the size it's laid out at
    readonly property real shrink: Math.max(0.01, insideWidth / layoutWidth)
    // ... and down: the same, except while its layout is held, when what's in it may be stretched a little
    readonly property real shrinkDown: Math.max(0.01, insideHeight / layoutHeight)
    // Its shape: width divided by height. Everything in it keeps it, as it's shrunk as one.
    readonly property real aspect: width / Math.max(1, height)

    // The frame's area that puts what's inside at `area`, in screen points: its margins around it, shrunk
    function areaFor(area) {
        const topLeft = parent.mapFromGlobal(area.x, area.y)
        areaWanted(Qt.rect(topLeft.x - content.anchors.leftMargin * shrink, topLeft.y - content.anchors.topMargin * shrink,
                           area.width + (content.anchors.leftMargin + content.anchors.rightMargin) * shrink,
                           area.height + (content.anchors.topMargin + content.anchors.bottomMargin) * shrink))
    }

    // Sent when it's right-clicked to ask the AI about what's inside, with where it was clicked in the window.
    // context has the selected text, the text around it and an image, each only if there is one.
    signal askAbout(var context, point scenePosition)
    // Sent when the item inside wants a new web page next to it, like a WebViewItem's link Cmd+clicked
    signal openBeside(var request)
    // Sent when the keys for undo or redo are pressed in a note
    signal undoWanted(bool redo)
    // Sent when the item inside wants to be closed, like a WebViewItem's page closing itself
    signal closeWanted()

    // Its corners, like the prototype's (config.js CANVAS RADIUS and RADIUS_PIC, FOCUS R; renderer.js radiusOf()).
    // On the workspace, in workspace pixels, so they zoom with everything: 32, or 10 for a picture, so little of it is
    // cut away. Maximized, 24 screen pixels, pictures too. A component's corners grow with it as it's maximized, as
    // they look on the workspace at that size, until they reach 24, and stay there; shrinking back, the same the other
    // way. A picture's small corners ease over to 24 as it nears its full size, and back as it shrinks. So nothing
    // jumps: each starts maximizing exactly as it looked on the workspace, and comes back that way.
    readonly property bool isPicture: kind === "ImageItem"
    readonly property real workspaceRadius: isPicture ? 10 : 32
    readonly property real maximizedRadius: 24
    // While maximized (where it's sized in screen pixels): how many screen pixels each of its workspace pixels takes
    // now, by its size here against its size on the workspace
    readonly property real screenScale: Math.sqrt(width * height / Math.max(1, area.width * area.height))
    // ... and once it's fully grown. MaximizedViewItem sets it each time it starts growing it.
    property real grownScale: 1
    radius: {
        if (!maximized)
            return workspaceRadius
        const asOnWorkspace = workspaceRadius * screenScale
        if (!isPicture)
            return Math.min(asOnWorkspace, maximizedRadius)
        // How near its full size it is, 0..1, raised to the 4th power so the change comes mostly at the end
        const near = Math.pow(Math.min(1, screenScale / Math.max(0.01, grownScale)), 4)
        return asOnWorkspace + (maximizedRadius - asOnWorkspace) * near
    }
    // The prototype's card colour (style.css --card), and no border: a card is just its background
    color: "#f5f7f9"
    border.width: 0
    // In front of the others while it, or something in it, is dragged, or while it's held still to be dragged
    // with its group (withGroup). Hovered, it's in front too, so its tab isn't hidden behind the one above it; so is its open fan.
    z: fanned && !maximized ? fanZ : dragging || withGroup || (content.item?.dragging ?? false) ? 1 : fanOpen && maximized ? 1.5 : barShown || fanOpen ? 0.5 : 0

    // When the model moves it, like when it's pushed aside, glide there instead of jumping.
    // Not while it's held (dragged or resized): then it follows the pointer exactly.
    // A maximized one is moved by MaximizedViewItem's own animations instead.
    // Nor while it glides (glideBy()), which moves it itself.
    Behavior on x { enabled: !frame.maximized && !frame.inMaximized && !frame.jumping && !frame.held && !frame.resizing && !glideAnimation.running; NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
    Behavior on y { enabled: !frame.maximized && !frame.inMaximized && !frame.jumping && !frame.held && !frame.resizing && !glideAnimation.running; NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
    Behavior on width { enabled: !frame.maximized && !frame.inMaximized && !frame.jumping && !frame.held && !frame.resizing; NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
    Behavior on height { enabled: !frame.maximized && !frame.inMaximized && !frame.jumping && !frame.held && !frame.resizing; NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
    // Turned in its fan, and straight again as the fan opens
    Behavior on rotation { enabled: !frame.jumping; NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }

    // ---- How it moves as it's pressed, snapped and let go (LiftKeyframes.js; SnapManager.qml says when) ----------

    // The timeline it's playing (LiftKeyframes.js anim), and how far in (ms)
    property string timeline: "letGo"
    // At first, at its end: lying flat
    property real time: LiftKeyframes.durationOf("letGo")
    property real duration: LiftKeyframes.durationOf("letGo")
    // What it had when the timeline started, and how far that was from the timeline's start
    property var heldLook: LiftKeyframes.restLook()
    property var lookDiff: ({})
    // Every property now: how high its two sides are, its shadow and how its glow is changed
    readonly property var look: LiftKeyframes.lookOf(timeline, time, heldLook, lookDiff, duration)
    NumberAnimation on time {
        id: timeAnimation
        running: false
    }
    function playTo(to) {
        timeAnimation.stop()
        timeAnimation.to = to
        timeAnimation.duration = Math.abs(to - time)
        timeAnimation.start()
    }
    // Plays a timeline from its start, carrying on from how it looks now
    function play(name) {
        let now = Object.assign({}, look)
        // When which side is "near" changes (the touched one, or the snapped one), the same tilt, seen from there
        const along = Math.cos(liftTurnOf(name) - liftTurnOf(timeline))
        const middle = (now.liftNear + now.liftFar) / 2, tip = (now.liftNear - now.liftFar) / 2
        now.liftNear = middle + tip * along
        now.liftFar = middle - tip * along
        timeAnimation.stop()
        const begin = LiftKeyframes.evaluate(name, 0, now)
        const d = {}
        for (const key in begin)
            d[key] = now[key] - begin[key]
        heldLook = now
        lookDiff = d
        timeline = name
        duration = LiftKeyframes.durationOf(name)
        time = 0
        playTo(duration)
    }
    // Lying flat, at once
    function rest() {
        timeAnimation.stop()
        pressLater.stop()
        stopRipple()
        heldLook = LiftKeyframes.restLook()
        lookDiff = {}
        timeline = "letGo"
        duration = LiftKeyframes.durationOf("letGo")
        time = duration
    }
    onMaximizedChanged: {
        leaving = false
        rest()
    }

    // Plays Press, lifting from the side at this angle (the way from that side into it), after this long (ms)
    function press(angle, delay) {
        pressLater.stop()
        stopRipple()
        pressAngle = angle
        if (delay > 0) {
            pressLater.interval = delay
            pressLater.start()
        } else {
            play("press")
        }
    }
    Timer {
        id: pressLater
        onTriggered: frame.play("press")
    }
    // Plays Let go, or Let go snapped
    function letGo(snapped) {
        pressLater.stop()
        snappedNow = false
        play(snapped ? "letGoSnapped" : "letGo")
        // As each side comes down, its glow ripples out of that side: first the opposite one, then the touched one. In a
        // group, each lifted with it does the same, its "touched" side the one facing the one it lifted after.
        if (!snapped) {
            rippleDir = Qt.point(-Math.cos(pressAngle), -Math.sin(pressAngle))
            rippleAnimation.restart()
        }
        // Let go snapped, its snapped side is down already: only the opposite one comes down, and its glow ripples out
        // of that one, away from the one it's snapped to
        if (snapped) {
            rippleDir = Qt.point(Math.cos(snapAngle), Math.sin(snapAngle))
            snappedRippleAnimation.restart()
        }
    }
    // The ripples' progress (glow.frag ripple, rippleFar): 0 leaving the touched side (or the opposite one), 1 gone;
    // and the way the touched side's goes, out of that side (the opposite one's goes the other way). Let go snapped,
    // ripple is the one out of the side opposite the snapped one, and rippleDir its way.
    property real ripple: 1
    property real rippleFar: 1
    property point rippleDir
    ParallelAnimation {
        id: rippleAnimation
        SequentialAnimation {
            // Until Let go has put the opposite side down: the end of its first Lift line
            PauseAnimation { duration: LiftKeyframes.anim.letGo.sections[0].rows.lift[1].t }
            NumberAnimation { target: frame; property: "rippleFar"; from: 0; to: 1; duration: 750; easing.type: Easing.OutCubic }
        }
        SequentialAnimation {
            // Until Let go has put the touched side down
            PauseAnimation { duration: LiftKeyframes.durationOf("letGo") }
            NumberAnimation { target: frame; property: "ripple"; from: 0; to: 1; duration: 750; easing.type: Easing.OutCubic }
        }
    }
    SequentialAnimation {
        id: snappedRippleAnimation
        // Until Let go snapped has put the opposite side down: the end of its first Lift line
        PauseAnimation { duration: LiftKeyframes.anim.letGoSnapped.sections[0].rows.lift[1].t }
        NumberAnimation { target: frame; property: "ripple"; from: 0; to: 1; duration: 750; easing.type: Easing.OutCubic }
    }
    function stopRipple() {
        rippleAnimation.stop()
        snappedRippleAnimation.stop()
        ripple = 1
        rippleFar = 1
    }
    // Snapped by this edge (the way from it into it, as an angle): plays Snap. From one snapped edge to another, it
    // turns over to the new one the short way round.
    function snapTo(angle) {
        const turning = timeline === "snap"
        snappedNow = true
        angle += Math.round((snapAngle - angle) / (2 * Math.PI)) * 2 * Math.PI
        snapTurns = turning
        snapAngle = angle
        if (turning)
            playTo(duration)
        else
            play("snap")
    }
    // True from snapTo() till unsnap() or letGo(): the Snap timeline still plays a while after it's unsnapped
    property bool snappedNow: false
    // No longer snapped: plays Snap backwards
    function unsnap() {
        snappedNow = false
        if (timeline === "snap")
            playTo(0)
    }

    // The way from the side it was touched on into it, as an angle, and from the snapped edge into it
    property real pressAngle: 0
    property real snapAngle: 0
    property bool snapTurns: false
    Behavior on snapAngle {
        enabled: frame.snapTurns
        NumberAnimation { duration: LiftKeyframes.glideDuration }
    }
    readonly property real edgeX: Math.cos(snapAngle)
    readonly property real edgeY: Math.sin(snapAngle)

    // Lift: the touched (or snapped) side up liftNear px and the opposite side liftFar px, seen from straight above
    // its middle: it tips by the difference and is raised (bigger) by the average. So a side that stays down stays
    // where it is, and the other comes up toward you. "Near" is the touched side on Press and Let go, the snapped one
    // on Snap and Let go snapped.
    function liftTurnOf(name) {
        return name === "snap" || name === "letGoSnapped" ? snapAngle : pressAngle
    }
    readonly property real liftDirX: Math.cos(liftTurnOf(timeline))
    readonly property real liftDirY: Math.sin(liftTurnOf(timeline))
    readonly property real liftSpan: 2 * Math.min(width / 2 / Math.max(0.0001, Math.abs(liftDirX)),
                                                  height / 2 / Math.max(0.0001, Math.abs(liftDirY)))
    readonly property real liftAngle: Math.atan2(look.liftNear - look.liftFar, liftSpan) * 180 / Math.PI
    readonly property real liftScale: 1024 / (1024 - Math.max(-900, Math.min(900, (look.liftNear + look.liftFar) / 2)))
    // How far out its edge on this side (ex, ey: one of the four ways) is drawn while lifted, in px
    function edgeOut(ex, ey) {
        const h = (look.liftNear + look.liftFar) / 2 + (look.liftFar - look.liftNear) / 2 * (ex * liftDirX + ey * liftDirY)
        const half = Math.abs(ex) * width / 2 + Math.abs(ey) * height / 2
        return half * (1024 / (1024 - Math.max(-900, Math.min(900, h))) - 1)
    }

    // In a group, the ones lifted with it keep their gap from each other while their edges grow out as they lift:
    // each moves away from the one it's joined to (liftParent, that way: liftAxis) by how far both their edges between
    // them are out, and as far as that one has moved. Only while both were lifted by the same press (liftRound).
    property ComponentFrame liftParent: null
    property point liftAxis
    property int liftRound: -1
    readonly property point liftShift: {
        if (liftParent === null || liftParent.liftRound !== liftRound || liftRound < 0)
            return Qt.point(0, 0)
        const out = liftParent.edgeOut(liftAxis.x, liftAxis.y) + edgeOut(-liftAxis.x, -liftAxis.y)
        return Qt.point(liftParent.liftShift.x + liftAxis.x * out, liftParent.liftShift.y + liftAxis.y * out)
    }

    // Gliding: drawn this far from its place, less and less, following Snap's Glide row (Workspace.qml adds it to
    // x and y). glideBy() starts it from where it's drawn now, this much farther.
    readonly property real glideX: glideFrom.x * (1 - LiftKeyframes.glideAt(glideProgress))
    readonly property real glideY: glideFrom.y * (1 - LiftKeyframes.glideAt(glideProgress))
    // Dragged, how far from its place it's drawn: in a group, its place is the one kept for it there, and it's drawn at the
    // pointer (SnapManager.qml)
    property point dragShift
    property point glideFrom
    property real glideProgress: 1
    function glideBy(dx, dy) {
        if (dx === 0 && dy === 0)
            return
        glideFrom = Qt.point(glideX + dx, glideY + dy)
        glideAnimation.restart()
    }
    NumberAnimation {
        id: glideAnimation
        target: frame
        property: "glideProgress"
        from: 0
        to: 1
        duration: LiftKeyframes.glideDuration
    }

    // ---- Swing: dragged, it turns round the point it's held by, trailing behind like a card pulled by a pin --------
    // The faster it moves the more it turns, up to swingMax degrees, and springs back straight when it slows or is let
    // go. Turned by how its middle trails the held point: held near its top and moved sideways, its bottom swings back.
    readonly property real swingMax: 16
    // Degrees per (screen px per second) when held at an edge
    readonly property real swingPerSpeed: 0.018
    // A dragged group swings as one: the one held (swingLeader, Workspace.qml sets it on each of the group) works out
    // the turn for all of them (swingGroup), and each turns by it round the same point. While any of them is snapping,
    // it springs back straight.
    property ComponentFrame swingLeader: null
    property var swingGroup: []
    readonly property ComponentFrame swingBy: swingLeader ?? frame
    readonly property real swingShown: swingBy.swing
    // The held point, in its own coordinates
    readonly property point swingOrigin: Qt.point(swingBy.x + swingBy.swingPivot.x - x, swingBy.y + swingBy.swingPivot.y - y)
    property real swing: 0
    property real swingSpeed: 0
    property point swingPivot
    property real swingVx: 0
    property real swingVy: 0
    property point swingLast
    // True while MaximizedViewItem carries it to another column: it swings then too
    property bool carried: false
    readonly property bool swinging: dragging || carried
    // Starts it, held at swingPivot
    function startSwing() {
        swingLast = Qt.point(x + swingPivot.x, y + swingPivot.y)
        swingVx = 0
        swingVy = 0
    }
    FrameAnimation {
        running: frame.swinging || Math.abs(frame.swing) > 0.01 || Math.abs(frame.swingSpeed) > 0.01
        onTriggered: {
            const dt = Math.min(frameTime, 0.05)
            if (dt <= 0)
                return
            let target = 0
            const group = frame.swingGroup.length > 0 ? frame.swingGroup : [frame]
            if (frame.swinging && !group.some(f => f.snappedNow)) {
                // The held point's speed on screen, by where the frame is (not the pointer's: snapped, it stays put),
                // smoothed over a few frames. Maximized, it's in screen pixels already.
                const zoom = frame.maximized ? 1 : frame.workspaceZoom
                const heldX = frame.x + frame.swingPivot.x, heldY = frame.y + frame.swingPivot.y
                const k = 1 - Math.exp(-dt / 0.06)
                frame.swingVx += ((heldX - frame.swingLast.x) * zoom / dt - frame.swingVx) * k
                frame.swingVy += ((heldY - frame.swingLast.y) * zoom / dt - frame.swingVy) * k
                frame.swingLast = Qt.point(heldX, heldY)
                // From the held point to the middle of all that's dragged, as a share of half its size
                const left = Math.min(...group.map(f => f.x)), top = Math.min(...group.map(f => f.y))
                const w = Math.max(...group.map(f => f.x + f.width)) - left
                const h = Math.max(...group.map(f => f.y + f.height)) - top
                const px = frame.x + frame.swingPivot.x - left, py = frame.y + frame.swingPivot.y - top
                const lx = (w / 2 - px) / Math.max(1, w / 2)
                // Held near the middle it still turns, as if held a little below it: moved right, it tips left
                const ly = (h / 2 - py) / Math.max(1, h / 2) - 0.5
                target = (frame.swingVx * ly - frame.swingVy * lx) * frame.swingPerSpeed
                target = Math.max(-frame.swingMax, Math.min(frame.swingMax, target))
            }
            // A soft spring toward it: a little bouncy for one, settling without a bounce for a group
            const damping = group.length > 1 ? 34 : 18
            frame.swingSpeed += (300 * (target - frame.swing) - damping * frame.swingSpeed) * dt
            frame.swing += frame.swingSpeed * dt
        }
    }

    transform: [
        Rotation {
            origin.x: frame.swingOrigin.x
            origin.y: frame.swingOrigin.y
            angle: frame.swingShown
        },
        Rotation {
            origin.x: frame.width / 2
            origin.y: frame.height / 2
            axis { x: -frame.liftDirY; y: frame.liftDirX; z: 0 }
            angle: frame.liftAngle
        },
        Scale {
            origin.x: frame.width / 2
            origin.y: frame.height / 2
            xScale: frame.liftScale
            yScale: frame.liftScale
        },
        Translate {
            x: frame.liftShift.x
            y: frame.liftShift.y
        }
    ]

    // Sent when it's pressed (not on a corner), where in it, and when it's let go
    signal pointerPressed(point position)
    signal pointerReleased()

    // Where its shadow is drawn: the workspace's shadow layer, under every component (Workspace.qml fills it in), so
    // no shadow covers a neighbour. Null: no shadow.
    property Item shadowLayer: null

    // Its shadow: black, under it, as the timelines say (LiftKeyframes.js shadow rows), lifted and tipped with it
    Rectangle {
        id: shadow
        parent: frame.shadowLayer
        x: frame.x
        y: frame.y
        width: frame.width
        height: frame.height
        radius: frame.radius
        color: "black"
        opacity: Math.max(0, Math.min(1, frame.look.shadowAlpha))
        visible: frame.shadowLayer !== null && !frame.maximized && !frame.fanned && opacity > 0
        transform: [
            Rotation { origin.x: frame.swingOrigin.x; origin.y: frame.swingOrigin.y; angle: frame.swingShown },
            Translate { x: frame.look.shadowX; y: frame.look.shadowY },
            Rotation {
                origin.x: shadow.width / 2
                origin.y: shadow.height / 2
                axis { x: -frame.liftDirY; y: frame.liftDirX; z: 0 }
                angle: frame.liftAngle
            },
            Scale {
                origin.x: shadow.width / 2
                origin.y: shadow.height / 2
                xScale: frame.liftScale
                yScale: frame.liftScale
            },
            Translate { x: frame.liftShift.x; y: frame.liftShift.y }
        ]
        layer.enabled: visible
        layer.effect: MultiEffect {
            autoPaddingEnabled: true
            blurEnabled: true
            // Blurs up to 128 px; MultiEffect's own blur only goes from 0 to 1 of that
            blurMax: 128
            blur: Math.max(0, Math.min(1, frame.look.shadowBlur / 128))
        }
    }

    // Where its glow is drawn: the workspace's glow layer, under every component (Workspace.qml fills it in), so no
    // glow covers a neighbour. Null: no glow.
    property Item glowLayer: null
    // How big the workspace is drawn now (Workspace.qml zoom), for the glow never to reach too far on screen
    property real workspaceZoom: 1
    // How much its label (its icon and name) shows: 0 at full size, 1 zoomed out (Workspace.qml fills it in)
    property real labelAmount: 0
    // Its glow's colour: its group's (Workspace.qml gives it). White, the glow of a group with no colour, until then.
    property color glowColor: ComponentColors.whiteGlow

    // Hovering it wakes its glow, like the prototype's (renderer.js hoverTile()): stronger and reaching farther. Not
    // while it's maximized, nor while hovering is off (Workspace.qml: something is dragged, or the workspace is zooming).
    // Just dragged, it isn't, until the pointer has left it, like the prototype's.
    // (Hovered in the lens's large sphere, the lens draws its glow itself: LensItem.qml hoveredFrame.)
    property bool hoverAllowed: true
    property bool hoverBlocked: false
    // The pointer is on it, or in the space above it where its tab is (hoverBar)
    readonly property bool pointerOver: hoverDetector.hovered || barHovered
    onPointerOverChanged: if (!pointerOver) hoverBlocked = false
    readonly property bool hovered: pointerOver && hoverAllowed && !hoverBlocked && !maximized
    // How hovered its glow is: 0 not at all, 1 fully. Eased like the prototype's (config.js LIGHT): waking over
    // 0.4 seconds, a soft start then a long gentle settle; settling back over 0.47 seconds, easing in, landing softly.
    property real hoverAmount: 0
    onHoveredChanged: {
        hoverEase.stop()
        hoverEase.to = hovered ? 1 : 0
        hoverEase.duration = hovered ? 400 : 470
        hoverEase.easing.bezierCurve = hovered ? [0.3, 0.2, 0.1, 1, 1, 1] : [0.6, 0.2, 0.8, 1, 1, 1]
        hoverEase.start()
    }
    NumberAnimation {
        id: hoverEase
        target: frame
        property: "hoverAmount"
        easing.type: Easing.BezierSpline
    }
    // Held, picked up and carried by a drag (it, or its whole group with it), its glow is at its strongest and widest,
    // like the prototype's. How much: 0 not at all, 1 fully. It rises in 0.3 seconds as it's picked up, and settles
    // back as a hover does when it's let go.
    property real heldAmount: 0
    onHeldChanged: {
        heldEase.stop()
        heldEase.to = held ? 1 : 0
        heldEase.duration = held ? 300 : 470
        heldEase.easing.bezierCurve = held ? [0.33, 1, 0.68, 1, 1, 1] : [0.6, 0.2, 0.8, 1, 1, 1]
        heldEase.start()
    }
    NumberAnimation {
        id: heldEase
        target: frame
        property: "heldAmount"
        easing.type: Easing.BezierSpline
    }

    // Hovered on the workspace, the tab it has when maximized shows above it, with only its title on it, and an X button
    // at the right that deletes it. The tab can be dragged and clicked like the component itself (holdArea). They stay
    // while it's dragged, and once it's let go, as long as the pointer is still on it.
    // Its title, the way the workspace calls it (Workspace.qml fills it in)
    property string shownTitle
    readonly property bool barShown: (dragging || pointerOver && hoverAllowed) && !maximized && !fanned && !resizing
    // True while the pointer is in the space above it where they are, so they stay as it goes to them
    property bool barHovered: false
    // How tall that space is, in screen pixels: the tab's height. Smaller than when maximized (MaximizedSize closeSpace).
    readonly property real barSpace: 30
    // True while they're there at all, fading included
    readonly property alias barActive: hoverBar.active
    // What's under all the components (Workspace.qml fills it in), for the glass of the two buttons to bend
    property Item surfaceLayer: null
    Loader {
        id: hoverBar
        // Behind the component, which covers the tab's bottom, and in front of the ones fanned behind it
        z: -0.5
        // Laid out in screen pixels, so it's the same size at both zoom levels
        scale: 1 / frame.workspaceZoom
        transformOrigin: Item.TopLeft
        y: -frame.barSpace * scale
        width: frame.width / scale
        height: frame.height / scale + frame.barSpace
        active: !frame.maximized && (frame.barShown || opacity > 0)
        onActiveChanged: if (!active) frame.barHovered = false
        opacity: frame.barShown ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 150 } }

        sourceComponent: Item {
            id: bar
            readonly property bool hovered: space.hovered || tab.glass.pointerHovered || closeButton.pointerHovered
            onHoveredChanged: frame.barHovered = hovered
            // How wide the glass tab is, in screen pixels; 0 when there's none
            readonly property real tabWidth: tab.visible ? tab.glass.tabWidth * tab.scale : 0

            // The whole space above it, so going from the tab to the buttons doesn't hide them
            Item {
                width: bar.width
                height: frame.barSpace
                HoverHandler { id: space }
            }

            ExpandedNavigationContainerItem {
                id: tab
                // Laid out as tall as when maximized and shrunk as one, so its glass, corners and spacing shrink with it
                scale: frame.barSpace / topSpace
                transformOrigin: Item.TopLeft
                width: bar.width / scale
                height: bar.height / scale
                topSpace: MaximizedSize.closeSpace
                highlightHovered: false
                backdrop: bar.behindTab
                // How wide the title can be without reaching the X button, 5 pixels clear of it. No tab without a title, or room for one.
                readonly property real room: width - 2 * glass.tabPadding - (bar.width - closeButton.x + 5) / scale
                visible: frame.shownTitle !== "" && room > 24
                barColor: frame.tabColor

                Text {
                    // Never 0, as it is at first while this loads: cut short to nothing, it'd stay blank once there's room
                    width: Math.min(implicitWidth, Math.max(1, tab.room))
                    text: frame.shownTitle
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    // About 13 on screen, as it's shrunk with the tab
                    font.pixelSize: 21
                    font.bold: true
                    color: "#1d1d1f"
                }
            }

            // What's behind the tab, for its glass to bend: the surface, and the components it may lean over. Not the
            // workspace's own layers, which have the tab in them; nor a component with its own tab showing, as each would
            // be in the other's picture. The X button has the tab behind it too.
            readonly property list<Item> behindTab: {
                const room = 24 * hoverBar.scale, top = frame.y + hoverBar.y - room
                const near = Array.from(frame.parent.children).filter(f => f instanceof ComponentFrame && f !== frame && f.visible
                    && !f.fanned && !f.barActive && f.x < frame.x + frame.width + room && f.x + f.width > frame.x - room
                    && f.y < frame.y + room && f.y + f.height > top)
                return [frame.surfaceLayer, ...near]
            }

            GlassButton {
                id: closeButton
                backdrop: [...bar.behindTab, ...(tab.visible ? [tab] : [])]
                orbSize: MaximizedSize.buttonSize
                anchors.right: parent.right
                onClicked: frame.closeClicked()

                CloseIcon {}
            }
        }
    }

    // Its glow: soft light on the surface round it, following its rounded corners, like the prototype's (surface/glow.js,
    // config.js SURFACE GLOW_RING), drawn by shaders/glow.frag. Written here, so it's its own and goes with it, but drawn
    // in the glow layer, where it follows it: moved, glided, resized or dragged. Faint while it rests.
    // Gone at once when it's maximized, and fading in again when it's back on the workspace, or when it's new.
    // Fanned, it's drawn in the frame itself, behind it, so it's turned and moved with it, and shows on the cards under it.
    ShaderEffect {
        id: glow
        parent: frame.fanned ? frame : frame.glowLayer
        z: frame.fanned ? -1 : 0
        // How far it reaches out from its edge, in workspace pixels: 30, less for a small component and more for a big
        // one (by its shorter side against 420, from 0.35 to 1.5 times), and never more than 18 pixels on screen
        // The timelines make it reach farther or less far (LiftKeyframes.js glowBlur: 26 is as it is)
        readonly property real sizeReach: Math.min(18 / Math.max(0.01, frame.workspaceZoom),
                                                   30 * Math.min(1.5, Math.max(0.35, Math.min(frame.width, frame.height) / 420)))
        readonly property real glowReach: sizeReach * Math.max(0, frame.look.glowBlur) / 26
        // How far the timelines grow the box it glows round, on every side (LiftKeyframes.js glowSpread)
        readonly property real spread: Math.max(0, frame.look.glowSpread)
        // Room round the component for all of it: it's gone 8 reaches out
        readonly property real room: glowReach * 8 + spread
        x: (frame.fanned ? 0 : frame.x) - room
        y: (frame.fanned ? 0 : frame.y) - room
        width: frame.width + room * 2
        height: frame.height + room * 2
        visible: frame.glowLayer !== null && !frame.maximized
        onVisibleChanged: if (visible) glowFadeIn.restart()
        Component.onCompleted: glowFadeIn.restart()
        property real fadeIn: 1
        NumberAnimation { id: glowFadeIn; target: glow; property: "fadeIn"; from: 0; to: 1; duration: 400; easing.type: Easing.OutCubic }
        // How much of it shows: fading in, and as the timelines say (LiftKeyframes.js glowAlpha)
        opacity: fadeIn * Math.max(0, Math.min(1, frame.look.glowAlpha))

        // Moved as the timelines say (glowX, glowY): on Snap and Let go snapped, X is away from the snapped side and Y
        // along it, whichever side that is. Then tipped with the component (not while snapped), but not grown.
        readonly property bool snapped: frame.timeline === "snap" || frame.timeline === "letGoSnapped"
        readonly property real offsetX: snapped ? frame.edgeX : 1
        readonly property real offsetY: snapped ? frame.edgeY : 0
        // Glow X and Y are as far as they move a small component's glow (whose reach, for its size, is 30 * 0.35); a
        // bigger one's reaches farther, so it moves as much farther, the same share of its glow at every size
        readonly property real offsetScale: sizeReach / (30 * 0.35)
        // How much it tips with the component: not while snapped (it stays a flat rectangle), easing between the two
        property real tilt: snapped ? 0 : 1
        Behavior on tilt { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
        // Fanned, the frame it's in already swings, tips and shifts it
        transform: [
            Rotation { origin.x: glow.room + frame.swingOrigin.x; origin.y: glow.room + frame.swingOrigin.y; angle: frame.fanned ? 0 : frame.swingShown },
            Translate {
                x: (frame.look.glowX * glow.offsetX - frame.look.glowY * glow.offsetY) * glow.offsetScale
                y: (frame.look.glowX * glow.offsetY + frame.look.glowY * glow.offsetX) * glow.offsetScale
            },
            Rotation {
                origin.x: glow.width / 2
                origin.y: glow.height / 2
                axis { x: -frame.liftDirY; y: frame.liftDirX; z: 0 }
                angle: frame.fanned ? 0 : frame.liftAngle * glow.tilt
            },
            // Not grown with the lift: it stays the component's own size
            Translate { x: frame.fanned ? 0 : frame.liftShift.x; y: frame.fanned ? 0 : frame.liftShift.y }
        ]

        fragmentShader: "qrc:/shaders/glow.frag.qsb"
        // Each property here reaches the shader as the value with the same name
        property size itemSize: Qt.size(width, height)
        property size boxSize: Qt.size(frame.width + spread * 2, frame.height + spread * 2)
        property real corner: frame.radius + spread
        property real reach: glowReach
        // How strong: the prototype's at rest
        property real strength: 0.15
        // Its colour: its group's. When that changes (it joins another group, or what's shown in it changes), it eases
        // over to the new one, like the prototype's (surface/glow.js, about a quarter of a second)
        property color color: frame.glowColor
        Behavior on color { ColorAnimation { duration: 400; easing.type: Easing.OutCubic } }
        // How hovered it is (hoverAmount): stronger, and reaching farther
        property real hover: frame.hoverAmount
        // How held it is (heldAmount): at its strongest and widest
        property real held: frame.heldAmount
        // The ripples out of its sides once it's let go (ripple, rippleFar, rippleDir)
        property real ripple: frame.ripple
        property real rippleFar: frame.rippleFar
        property point rippleDir: frame.rippleDir
    }

    // Picked up: it takes the focus. Let go: its glow stays resting until the pointer has left it (hoverBlocked).
    // Picked up, it also starts swinging round where it's held (swing)
    onDraggingChanged: {
        if (dragging) {
            forceActiveFocus()
            swingPivot = holdArea.inFrame(grab.centroid.pressPosition)
            startSwing()
        } else {
            hoverBlocked = true
        }
    }

    // Hold anywhere on the frame, or on its glass tab (hoverBar), to drag it. Behind what's inside, so in a GridItem a
    // press on a file drags the file.
    Item {
        id: holdArea
        // As big as the frame and the space above it where the tab is: Qt only looks for presses inside an item
        readonly property real above: -hoverBar.y
        anchors.fill: parent
        anchors.topMargin: -above
        // Where presses count: the frame, and the tab above it, but not the empty space beside the tab
        containmentMask: QtObject {
            function contains(point: point): bool {
                const right = point.y >= holdArea.above ? frame.width
                            : frame.barShown ? (hoverBar.item?.tabWidth ?? 0) * hoverBar.scale : 0
                return point.x >= 0 && point.x < right && point.y >= 0 && point.y <= holdArea.height
            }
        }
        // A point in it, in the frame's coordinates
        function inFrame(p) { return Qt.point(p.x, p.y - above) }

        // It doesn't move it: SnapManager.qml does, following the pointer, snapping it to the others
        DragHandler {
            id: grab
            enabled: (!frame.maximized || frame.pulledOut) && frame.dragAllowed
            target: null
        }

        // Pressed and let go, wherever on it, even while it's dragged: it lifts and lies down again
        // (SnapManager.qml). Not on a corner, which resizes it without lifting it.
        PointHandler {
            enabled: !frame.maximized
            acceptedButtons: Qt.LeftButton
            onActiveChanged: {
                if (active) {
                    const p = holdArea.inFrame(point.pressPosition)
                    const atCorner = (p.x < 10 || p.x > frame.width - 10) && (Math.abs(p.y) < 10 || p.y > frame.height - 10)
                    if (!atCorner)
                        frame.pointerPressed(p)
                } else {
                    frame.pointerReleased()
                }
            }
        }

        // Taking the focus closes an empty "Start typing..." field (EmptySpacePromptItem).
        // Held still for half a second: withGroup. That's not a click, so it doesn't maximize it.
        TapHandler {
            enabled: !frame.maximized
            longPressThreshold: 0.5
            // Over a maximized one, which can be used: it keeps the press from what's under it
            gesturePolicy: frame.inMaximized ? TapHandler.ReleaseWithinBounds : TapHandler.DragThreshold
            onLongPressed: frame.withGroup = true
            // Let go without dragging: no longer withGroup. Checked a moment later, as a drag starting also
            // ends the press here, and then the drag is what ends it (Workspace.qml).
            onPressedChanged: if (!pressed) Qt.callLater(() => { if (!frame.dragging) frame.withGroup = false })
            onTapped: (eventPoint) => {
                frame.forceActiveFocus()
                frame.clicked(eventPoint.scenePosition)
            }
        }
    }

    // What's inside goes right to the frame's edges, so it's cut to the frame's rounded corners: drawn into a
    // layer the frame's size, and only the part inside a rounded rectangle like the frame is shown
    Item {
        id: rounded
        anchors.fill: parent
        layer.enabled: true
        layer.effect: MultiEffect {
            maskEnabled: true
            maskSource: roundedMask
            maskThresholdMin: 0.5
            maskSpreadAtMin: 1
        }

        // Everything in it but its corners, laid out at layoutWidth × layoutHeight and shrunk as one to fill it,
        // from the top left corner (stretched a little, while its layout is held). Clicks, typing and scrolling reach the
        // right spot through the shrinking.
        Item {
            id: inside
            parent: frame.pipHolder ?? rounded
            // Under the rest here, also once it's back
            z: -1
            width: frame.layoutWidth
            height: frame.layoutHeight
            transform: Scale { xScale: frame.shrink; yScale: frame.shrinkDown }

            SystemPalette { id: activeColors; colorGroup: SystemPalette.Active }

            // What's inside: loads the file the model names, like TextFieldItem.qml
            Loader {
                id: content
                // Right to the frame's edges: no margin around it
                anchors.fill: parent
                source: frame.item === "" ? "" : frame.item + ".qml"
                // Turned off, so it gets no clicks, typing or scrolling: a web page can't be used. Hovering is kept from it by
                // hoverDetector, as Qt still gives it to items that are turned off.
                // Items whose files can be dragged out, like GridItem, stay on so their files can be dragged.
                // They turn off everything else in them themselves.
                // When maximized, or picture in picture, it's on and can be used.
                // Fanned, nothing in it can be used or dragged out.
                enabled: frame.usable || !frame.fanned && item !== null && "draggedOut" in item
                // Turned off, it looks the same as on, not grayed out
                palette.disabled {
                    text: Qt.alpha(activeColors.text, 1)
                    buttonText: activeColors.buttonText
                    highlight: activeColors.highlight
                    highlightedText: Qt.alpha(activeColors.highlightedText, 1)
                }
                // Items that show a file, like ImageItem, follow this component's file. It's a binding, not a
                // one-time copy, because when a DropZoneItem is swapped for one (WorkspaceModel::replaceItem),
                // the new item loads before the file arrives.
                // Items that hold text, like TextFieldItem, start with this component's text, and say when it changes.
                // Items that scroll start scrolled to where they were, and say when they're scrolled.
                // A GridItem follows the positions of all its files, and says when one changes.
                // A GridItem's positions come before its files, which are shown as soon as it has them.
                onLoaded: {
                    if ("scrolls" in item) {
                        item.scrolls = Qt.binding(() => frame.scroll ?? {})
                        item.scrollsEdited.connect(frame.scrolled)
                    }
                    if ("file" in item) item.file = Qt.binding(() => frame.file)
                    if ("text" in item) {
                        item.text = frame.text
                        item.textChanged.connect(() => frame.textEdited(item.text))
                    }
                    if ("original" in item) item.original = Qt.binding(() => frame.original)
                    if ("scroll" in item) {
                        if (frame.scroll !== undefined)
                            item.scrollTo(frame.scroll)
                        item.scrollChanged.connect(() => frame.scrolled(item.scroll))
                    }
                    if ("draggedOut" in item) item.draggedOut.connect(frame.fileDraggedOut)
                    if ("shaped" in item) item.shaped.connect(frame.reshapeWanted)
                    if ("screenAreaWanted" in item) item.screenAreaWanted.connect(frame.areaFor)
                    if ("interactive" in item) item.interactive = Qt.binding(() => frame.usable)
                    if ("leaving" in item) item.leaving = Qt.binding(() => (frame.pipHolder ?? frame).leaving)
                    if ("windowHidden" in item) item.windowHidden = Qt.binding(() => (frame.pipHolder ?? frame).windowHidden)
                    if ("maximized" in item) item.maximized = Qt.binding(() => frame.usable)
                    if ("shrink" in item) item.shrink = Qt.binding(() => frame.shrink)
                    if ("resizing" in item) item.resizing = Qt.binding(() => (frame.pipHolder ?? frame).resizing)
                    if ("layoutHeld" in item) item.layoutHeld = Qt.binding(() => frame.layoutHeld)
                    if ("contentShown" in item) item.contentShown.connect(tabColorLater.restart)
                    if ("openBeside" in item) item.openBeside.connect(frame.openBeside)
                    if ("undoWanted" in item) item.undoWanted.connect(frame.undoWanted)
                    if ("closeWanted" in item) item.closeWanted.connect(frame.closeWanted)
                    tabColorLater.restart()
                }
            }

            // When it has nothing inside, a different pale colour per component, so they're easy to tell apart
            Rectangle {
                visible: frame.item === ""
                anchors.fill: parent
                radius: 12
                color: Qt.hsla((frame.index * 0.17) % 1, 0.5, 0.85, 1)
            }

            // Images dropped on it, from a web page or outside the app, go in what's inside, if that takes them with
            // dropImages(), like TextFieldItem. Out here, as what's inside is turned off when it isn't maximized.
            DropArea {
                anchors.fill: parent
                enabled: (!frame.fanned || frame.usable) && content.item !== null && "dropImages" in content.item

                // The addresses of the images being dragged. From a web page, that's a file with the image in it, or only
                // the page's HTML for it: the address it comes with can be of the page it links to.
                function imagesIn(drag) {
                    const isImage = /\.(png|jpe?g|gif|bmp|svg|tiff?|webp|ico|heic|avif)(\?.*)?$/i
                    const urls = Array.from(drag.urls).map(url => url.toString()).filter(url => isImage.test(url))
                    const files = urls.filter(url => url.startsWith("file:"))
                    const inPage = drag.html.match(/<img[^>]*\ssrc="([^"]+)"/i)
                    return files.length > 0 ? files : inPage ? [inPage[1].replace(/&amp;/g, "&")] : urls
                }

                onEntered: (drag) => drag.accepted = imagesIn(drag).length > 0
                onPositionChanged: (drag) => content.item.dragOver(mapToItem(content.item, drag.x, drag.y))
                onExited: content.item.dragLeft()
                onDropped: (drop) => {
                    content.item.dragOver(mapToItem(content.item, drop.x, drop.y))
                    content.item.dropImages(imagesIn(drop))
                    drop.accept(Qt.CopyAction)
                }
            }

            // A right click asks the AI about what's inside. Items that have something to ask about give it with
            // askContext(), like TextFieldItem, for the spot that was clicked in them.
            // In front of what's inside, so a note doesn't open its own menu instead: it takes the press for itself
            // (WithinBounds). Not for a web page, which opens its own menu, or the site's. A TapHandler rather than a
            // MouseArea, which would set an arrow cursor over everything inside, hiding a note's text cursor or a web
            // page's own.
            Item {
                id: rightClick
                anchors.fill: parent
                TapHandler {
                    enabled: (!frame.fanned || frame.usable) && frame.item !== "WebViewItem"
                    acceptedButtons: Qt.RightButton
                    gesturePolicy: TapHandler.WithinBounds
                    onPressedChanged: if (pressed) {
                        const at = point.position
                        const scenePosition = rightClick.mapToItem(null, at.x, at.y)
                        if (content.item !== null && "askContext" in content.item)
                            content.item.askContext(content.item.mapFromItem(rightClick, at.x, at.y), (found) => {
                                if (found.around || found.image)
                                    frame.askAbout(found, scenePosition)
                            })
                    }
                }
            }
        }

        // Picture in picture, what's inside is there: a marked picture of it here. In a copy of that one too.
        // Its icon and name grow and shrink with it, up to a size. Maximized, a click on it is sent too.
        Loader {
            anchors.fill: parent
            active: frame.marked
            sourceComponent: StandInItem {
                component: frame.original ?? frame
                picture: component.insideItem
                windowPixel: Math.min(width / 260, height / 180, frame.maximized ? 1.6 : Infinity)
                pip: true
                TapHandler {
                    enabled: frame.maximized
                    gesturePolicy: TapHandler.ReleaseWithinBounds
                    onTapped: (eventPoint) => frame.clicked(eventPoint.scenePosition)
                }
            }
        }

        // Zoomed out: its icon and name across the bottom, over what's inside, blurred and darkened there.
        // In workspace pixels, as a share of the component's size, so it grows and shrinks with it.
        Loader {
            anchors.bottom: parent.bottom
            width: parent.width
            height: Math.min(frame.width * 0.23, frame.height * 0.36)
            active: frame.labelAmount > 0 && !frame.maximized && !frame.marked
            opacity: frame.labelAmount

            sourceComponent: Item {
                id: label

                // What's inside, under the label. Taken small, as it's blurred anyway.
                ShaderEffectSource {
                    id: behindLabel
                    anchors.fill: parent
                    visible: false
                    sourceItem: inside
                    sourceRect: Qt.rect(0, inside.height - label.height / frame.shrinkDown,
                                        inside.width, label.height / frame.shrinkDown)
                    textureSize: Qt.size(Math.max(1, Math.ceil(label.width / 2)), Math.max(1, Math.ceil(label.height / 2)))
                }
                MultiEffect {
                    anchors.fill: parent
                    source: behindLabel
                    autoPaddingEnabled: false
                    blurEnabled: true
                    blurMax: 32
                    blur: 1
                }
                Rectangle {
                    anchors.fill: parent
                    color: "black"
                    opacity: 0.75
                }

                Row {
                    anchors.centerIn: parent
                    spacing: label.height * 0.2

                    Item {
                        id: labelIcon
                        width: label.height * 0.6
                        height: width
                        anchors.verticalCenter: parent.verticalCenter

                        // A web page's is its site's and an app window's is its app's, or the drawn one when there's none
                        Image {
                            id: ownIcon
                            anchors.fill: parent
                            source: frame.loadedItem?.ownIcon ?? ""
                            fillMode: Image.PreserveAspectFit
                            mipmap: true
                        }
                        ComponentIcon {
                            anchors.fill: parent
                            visible: ownIcon.status !== Image.Ready
                            item: frame.kind
                            color: "white"
                        }
                    }
                    Text {
                        visible: text !== ""
                        anchors.verticalCenter: parent.verticalCenter
                        // Cut short when there's no room
                        width: Math.min(implicitWidth, label.width * 0.9 - labelIcon.width - parent.spacing)
                        text: frame.shownTitle
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        font.pixelSize: Math.max(1, label.height * 0.33)
                        font.weight: Font.Medium
                        color: "white"
                    }
                }
            }
        }
    }

    // Notices the pointer, and keeps hovering from what's inside, which turning it off doesn't. Clicks and drags go through.
    Item {
        anchors.fill: parent
        HoverHandler {
            id: hoverDetector
            enabled: !frame.maximized
            blocking: true
            cursorShape: Qt.ArrowCursor
        }
    }

    // The shape what's inside is cut to: the frame's, rounded corners included. Only used as the mask above.
    Rectangle {
        id: roundedMask
        anchors.fill: parent
        radius: frame.radius
        visible: false
        layer.enabled: true
    }

    // The four corners: invisible squares, centred on each corner, above everything else
    Repeater {
        model: 4
        Item {
            id: corner
            required property int index
            // A fanned one's size is its fan's to give; one maximized in columns, its column's (MaximizedViewItem strip,
            // which holds its layout)
            enabled: !frame.fanned && !(frame.maximized && frame.heldLayout.width > 0)
            // 0 is top left, 1 top right, 2 bottom left, 3 bottom right
            readonly property bool atLeft: index % 2 === 0
            readonly property bool atTop: index < 2

            width: 16
            height: 16
            x: atLeft ? -width / 2 : frame.width - width / 2
            y: atTop ? -height / 2 : frame.height - height / 2

            // The diagonal resize arrow while the pointer is over it
            HoverHandler {
                cursorShape: corner.atLeft === corner.atTop ? Qt.SizeFDiagCursor : Qt.SizeBDiagCursor
            }

            DragHandler {
                target: null
                onActiveChanged: {
                    frame.resizing = active
                    if (active)
                        frame.resizeStarted()
                }
                onCentroidChanged: if (active) frame.resizeMoved(corner.atLeft, corner.atTop,
                    Qt.point(centroid.scenePosition.x - centroid.scenePressPosition.x, centroid.scenePosition.y - centroid.scenePressPosition.y))
            }
        }
    }
}