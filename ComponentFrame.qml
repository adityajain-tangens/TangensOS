import QtQuick
import QtQuick.Window
import QtQuick.Effects

// The frame every component sits in. Drag it from anywhere to move it, or a corner to resize it.
// What sits inside is a ComponentItem, named in the model (see WorkspaceModel.cpp). It's only shown:
// it's turned off, so clicks, typing and the scroll wheel never reach it, and a web page can't be used.
// Clicking it sends clicked(), and MaximizedViewItem shows it maximized, where it can be used.
// Everything in it (its margins, what's inside) is laid out at the size it has when maximized on its own,
// whatever size it's shown at, and shrunk as one to fit (shrink). So it looks the same everywhere, just smaller, and
// maximizing it or zooming lays nothing out again: only how much it's shrunk changes. Like the prototype.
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
    // What the item inside calls itself, for items that know it, like a web page's title. Empty for the others.
    readonly property string title: content.item !== null && "title" in content.item ? content.item.title : ""
    // The item inside, like a WebViewItem, once it's loaded; null before
    readonly property Item loadedItem: content.item
    // The colour of its tab when maximized: the one of ComponentColors nearest the overall colour of what's inside.
    // Looked at once after it loads, and again each time an item that changes says it has (contentShown), like a
    // VideoItem being paused or a WebViewItem loading a page.
    // White until it's been looked at, or when there's hardly any colour in it.
    property color tabColor: ComponentColors.white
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

    // True once it's been held still for a moment: the drag that follows moves just it, not its whole group.
    // Back to false when it's let go.
    property bool solo: false

    // True while it's held: moving with the pointer as part of what's dragged (Workspace.qml fills it in), or being
    // resized by a corner. Then it follows the pointer exactly, without gliding.
    property bool held: false
    property bool resizing: false

    // True while it's being dragged
    readonly property bool dragging: grab.active
    // Where the pointer is in the window while it's dragged
    readonly property point dragPoint: grab.centroid.scenePosition

    // Sent while a corner is dragged: which corner, and how far the pointer has moved on screen since it was pressed
    signal resizeStarted()
    signal resizeMoved(bool atLeft, bool atTop, point moved)
    // Sent to delete it. Nothing in the frame sends it now that the top bar is gone; Workspace.qml handles it.
    signal closeClicked()
    // Sent when it's clicked anywhere else, without dragging
    signal clicked()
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

    // The size it's laid out at: the size it has when maximized on its own, not counting the tab above it
    // (MaximizedSize.qml). Before it's in a window, its own size.
    readonly property real layoutWidth: Window.width > 0
        ? Math.max(1, Math.round(MaximizedSize.single(Window.width, Window.height, width / Math.max(1, height)).width))
        : Math.max(1, width)
    readonly property real layoutHeight: Math.max(1, Math.round(layoutWidth * height / Math.max(1, width)))
    // How much it's shrunk to fit: 1 when it's shown at the size it's laid out at
    readonly property real shrink: Math.max(0.01, width / layoutWidth)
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

    // Its corners, like the prototype's (config.js CANVAS RADIUS and RADIUS_PIC, FOCUS R; renderer.js radiusOf()).
    // On the workspace, in workspace pixels, so they zoom with everything: 32, or 10 for a picture, so little of it is
    // cut away. Maximized, 24 screen pixels, pictures too. A component's corners grow with it as it's maximized, as
    // they look on the workspace at that size, until they reach 24, and stay there; shrinking back, the same the other
    // way. A picture's small corners ease over to 24 as it nears its full size, and back as it shrinks. So nothing
    // jumps: each starts maximizing exactly as it looked on the workspace, and comes back that way.
    readonly property bool isPicture: item === "ImageItem"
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
    // In front of the others while it, or something in it, is dragged
    z: dragging || (content.item?.dragging ?? false) ? 1 : 0

    // When the model moves it, like when it's pushed aside, glide there instead of jumping.
    // Not while it's held (dragged or resized): then it follows the pointer exactly.
    // A maximized one is moved by MaximizedViewItem's own animations instead.
    Behavior on x { enabled: !frame.maximized && !frame.held && !frame.resizing; NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
    Behavior on y { enabled: !frame.maximized && !frame.held && !frame.resizing; NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
    Behavior on width { enabled: !frame.maximized && !frame.held && !frame.resizing; NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
    Behavior on height { enabled: !frame.maximized && !frame.held && !frame.resizing; NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }

    // Where its glow is drawn: the workspace's glow layer, under every component (Workspace.qml fills it in), so no
    // glow covers a neighbour. Null: no glow.
    property Item glowLayer: null
    // How big the workspace is drawn now (Workspace.qml zoom), for the glow never to reach too far on screen
    property real workspaceZoom: 1
    // Its glow's colour: its group's (Workspace.qml gives it). White, the glow of a group with no colour, until then.
    property color glowColor: ComponentColors.whiteGlow

    // Hovering it wakes its glow, like the prototype's (renderer.js hoverTile()): stronger and reaching farther. Not
    // while it's maximized, nor while hovering is off (Workspace.qml: something is dragged, or the workspace is zooming).
    // Just dragged, it isn't, until the pointer has left it, like the prototype's.
    // (Hovered in the lens's large sphere, the lens draws its glow itself: LensItem.qml hoveredFrame.)
    property bool hoverAllowed: true
    property bool hoverBlocked: false
    readonly property bool hovered: hoverDetector.hovered && hoverAllowed && !hoverBlocked && !maximized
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

    // Only notices the pointer: clicks, drags and hovering still reach everything in it
    HoverHandler {
        id: hoverDetector
        onHoveredChanged: if (!hovered) frame.hoverBlocked = false
    }

    // Its glow: soft light on the surface round it, following its rounded corners, like the prototype's (surface/glow.js,
    // config.js SURFACE GLOW_RING), drawn by shaders/glow.frag. Written here, so it's its own and goes with it, but drawn
    // in the glow layer, where it follows it: moved, glided, resized or dragged. Faint while it rests.
    // Gone at once when it's maximized, and fading in again when it's back on the workspace, or when it's new.
    ShaderEffect {
        id: glow
        parent: frame.glowLayer
        // How far it reaches out from its edge, in workspace pixels: 30, less for a small component and more for a big
        // one (by its shorter side against 420, from 0.35 to 1.5 times), and never more than 18 pixels on screen
        readonly property real glowReach: Math.min(18 / Math.max(0.01, frame.workspaceZoom),
                                                   30 * Math.min(1.5, Math.max(0.35, Math.min(frame.width, frame.height) / 420)))
        // Room round the component for all of it: it's gone 8 reaches out
        readonly property real room: glowReach * 8
        x: frame.x - room
        y: frame.y - room
        width: frame.width + room * 2
        height: frame.height + room * 2
        visible: frame.glowLayer !== null && !frame.maximized
        onVisibleChanged: if (visible) glowFadeIn.restart()
        Component.onCompleted: glowFadeIn.restart()
        NumberAnimation { id: glowFadeIn; target: glow; property: "opacity"; from: 0; to: 1; duration: 400; easing.type: Easing.OutCubic }

        fragmentShader: "qrc:/shaders/glow.frag.qsb"
        // Each property here reaches the shader as the value with the same name
        property size itemSize: Qt.size(width, height)
        property size boxSize: Qt.size(frame.width, frame.height)
        property real corner: frame.radius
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
    }

    // Picked up: it takes the focus. Let go: its glow stays resting until the pointer has left it (hoverBlocked).
    onDraggingChanged: {
        if (dragging)
            forceActiveFocus()
        else
            hoverBlocked = true
    }

    // Hold anywhere on the frame to drag it. Behind what's inside, so in a GridItem a press on a file drags the file.
    Item {
        anchors.fill: parent

        DragHandler {
            id: grab
            enabled: !frame.maximized
            target: frame
        }

        // Taking the focus closes an empty "Start typing..." field (EmptySpacePromptItem).
        // Held still for half a second: solo. That's not a click, so it doesn't maximize it.
        TapHandler {
            enabled: !frame.maximized
            longPressThreshold: 0.5
            onLongPressed: frame.solo = true
            // Let go without dragging: no longer solo. Checked a moment later, as a drag starting also
            // ends the press here, and then the drag is what ends it (Workspace.qml).
            onPressedChanged: if (!pressed) Qt.callLater(() => { if (!frame.dragging) frame.solo = false })
            onTapped: {
                frame.forceActiveFocus()
                frame.clicked()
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
        // from the top left corner. Clicks, typing and scrolling reach the right spot through the shrinking.
        Item {
            id: inside
            width: frame.layoutWidth
            height: frame.layoutHeight
            scale: frame.shrink
            transformOrigin: Item.TopLeft

            // What's inside: loads the file the model names, like TextFieldItem.qml
            Loader {
                id: content
                // Right to the frame's edges: no margin around it
                anchors.fill: parent
                source: frame.item === "" ? "" : frame.item + ".qml"
                // Turned off, so it gets no clicks, typing, hovering or scrolling: a web page can't be used.
                // Items whose files can be dragged out, like GridItem, stay on so their files can be dragged.
                // They turn off everything else in them themselves.
                // When maximized, it's on and can be used.
                enabled: frame.maximized || item !== null && "draggedOut" in item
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
                    if ("scroll" in item) {
                        if (frame.scroll !== undefined)
                            item.scrollTo(frame.scroll)
                        item.scrollChanged.connect(() => frame.scrolled(item.scroll))
                    }
                    if ("draggedOut" in item) item.draggedOut.connect(frame.fileDraggedOut)
                    if ("shaped" in item) item.shaped.connect(frame.reshapeWanted)
                    if ("screenAreaWanted" in item) item.screenAreaWanted.connect(frame.areaFor)
                    if ("interactive" in item) item.interactive = Qt.binding(() => frame.maximized)
                    if ("shrink" in item) item.shrink = Qt.binding(() => frame.shrink)
                    if ("contentShown" in item) item.contentShown.connect(tabColorLater.restart)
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

            // A right click asks the AI about what's inside. Items that have something to ask about give it with
            // askContext(), like TextFieldItem, for the spot that was clicked in them.
            // In front of what's inside, so a note or web page doesn't open its own menu instead.
            MouseArea {
                id: rightClick
                anchors.fill: parent
                acceptedButtons: Qt.RightButton
                onPressed: (mouse) => {
                    const scenePosition = mapToItem(null, mouse.x, mouse.y)
                    if (content.item !== null && "askContext" in content.item)
                        content.item.askContext(content.item.mapFromItem(rightClick, mouse.x, mouse.y), (found) => {
                            if (found.around || found.image)
                                frame.askAbout(found, scenePosition)
                        })
                }
            }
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