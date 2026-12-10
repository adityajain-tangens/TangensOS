import QtQuick

// The lens: a small glass ball at the bottom left of the window, like the prototype's (its lens/ folder).
// It's there while components are maximized (MaximizedViewItem), once the first one has finished growing, and gone
// as soon as they start shrinking back. Clicking it goes back out to the workspace, like clicking outside them.
// It's drawn by its own shader (shaders/lens.frag): the whole workspace (capture) seen as through a lit crystal ball.
// Later the ball grows into a large sphere when the pointer rests on it.
// It fills the window, like TopMostViewItem. Where it has nothing, clicks go through to what's underneath.
Item {
    id: lens

    // The maximized components it goes back out from
    required property MaximizedViewItem maximizedView
    // The workspace it shows
    required property Workspace workspace

    // True while the pointer is on the glass: then it's the large sphere (for now at once, without growing)
    readonly property bool open: hover.hovered

    // The small glass ball's size and place, like the prototype's (config.js GLASS): 82 pixels across,
    // 24 pixels in from the left, its middle 48 pixels above the bottom
    readonly property real smallRadius: 41
    readonly property point smallCenter: Qt.point(24 + smallRadius, height - 48)
    // The large sphere's, like the prototype's (config.js BIG): its middle one small radius up and to the right of the
    // small one's (SHIFT), and its top a quarter of the way down the window (TOP), so it's about three quarters of the
    // window tall, past the window's left and bottom edges
    readonly property point bigCenter: Qt.point(smallCenter.x + smallRadius, smallCenter.y - smallRadius)
    readonly property real bigRadius: Math.max(smallRadius * 2, bigCenter.y - height * 0.25)
    // The glass as it is now: small, or the large sphere while the pointer is on it
    readonly property real radius: open ? bigRadius : smallRadius
    readonly property point center: open ? bigCenter : smallCenter
    // Room kept around it on every side for the shadow the glass will cast
    readonly property real shadowRoom: 44
    // Where the ball is in the window. The edge thumbnails (MaximizedComponentsViewItem) stay hidden while the
    // pointer is on it.
    readonly property rect area: Qt.rect(center.x - radius, center.y - radius, radius * 2, radius * 2)

    // True while it's shown: once the first one has grown, and while there's still one maximized (deleting the last
    // one with its X button leaves none)
    readonly property bool shown: maximizedView.arrived && maximizedView.frames.length > 0
    // Each time it comes, a new picture of the workspace
    onShownChanged: if (shown) capture.scheduleUpdate()

    // The part of the workspace it takes a picture of, at full size: the area around all its components, with some
    // background past them on every side
    readonly property rect mapArea: {
        const b = workspace.components.bounds, margin = 120
        return Qt.rect(b.x - margin, b.y - margin, b.width + 2 * margin, b.height + 2 * margin)
    }
    // Where the glass looks, on the workspace at full size: the spot at its middle, and how far from it its rim would
    // reach with no bending (the shader's viewCenter and viewRadius).
    // Small: the middle of all the components, its rim at 40% of the picture's longer side, so it shows them all.
    readonly property point smallViewCenter: Qt.point(mapArea.x + mapArea.width / 2, mapArea.y + mapArea.height / 2)
    readonly property real smallViewRadius: 0.4 * Math.max(mapArea.width, mapArea.height)
    // Large: the group of the component you're on (Workspace.qml groupOf()), or of each when two are maximized, with
    // 40 pixels around it, fitted in the clearest part of the sphere (seeBox), like the prototype's (lens.js fitVL)
    readonly property rect groupArea: {
        let all = null
        for (const frame of maximizedView.frames)
            for (const member of workspace.groupOf(frame))
                all = all === null ? member.area : workspace.unite(all, member.area)
        if (all === null)
            return mapArea
        return Qt.rect(all.x - 40, all.y - 40, all.width + 80, all.height + 80)
    }
    // The clearest part of the large sphere, in the window: around its middle, mostly up and to the right of it, where
    // it's least bent, and inside the window (the prototype's BIG.SEE)
    readonly property rect seeBox: {
        const left = Math.max(16, bigCenter.x - 0.7 * bigRadius), right = Math.min(width - 16, bigCenter.x + 0.78 * bigRadius)
        const top = Math.max(16, bigCenter.y - 0.8 * bigRadius), bottom = Math.min(height - 16, bigCenter.y + 0.16 * bigRadius)
        return Qt.rect(left, top, right - left, bottom - top)
    }
    // How many window pixels a workspace pixel takes in the sphere so the group fits the clearest part, at most 1.2
    readonly property real bigScale: Math.min(seeBox.width / Math.max(1, groupArea.width),
                                              seeBox.height / Math.max(1, groupArea.height), 1.2)
    // The group's middle lands on the clearest part's middle
    readonly property point bigViewCenter: Qt.point(
        groupArea.x + groupArea.width / 2 - (seeBox.x + seeBox.width / 2 - bigCenter.x) / bigScale,
        groupArea.y + groupArea.height / 2 - (seeBox.y + seeBox.height / 2 - bigCenter.y) / bigScale)
    readonly property real bigViewRadius: bigRadius / bigScale

    // The size of the pictures of it: at most 1536 pixels across or down, keeping its shape
    readonly property size mapTextureSize: {
        const k = 1536 / Math.max(1, mapArea.width, mapArea.height)
        return Qt.size(Math.max(1, Math.round(mapArea.width * k)), Math.max(1, Math.round(mapArea.height * k)))
    }

    // The ball, with its shadow room around it. Only the ball itself takes the pointer (containmentMask).
    Item {
        id: orb
        width: (lens.radius + lens.shadowRoom) * 2
        height: width
        x: lens.center.x - width / 2
        y: lens.center.y - height / 2
        // Gone at once when it's no longer shown; fades in when it is
        visible: lens.shown
        opacity: lens.shown ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }

        // Only the round ball counts as being on it, not the corners of its square, nor the shadow room
        containmentMask: QtObject {
            function contains(point: point): bool {
                return Math.hypot(point.x - orb.width / 2, point.y - orb.height / 2) < lens.radius
            }
        }

        // The glass, drawn pixel by pixel by shaders/lens.frag, over the whole item: the ball, and the room around it
        // for its shadow. Each property here reaches the shader as the value with the same name.
        ShaderEffect {
            anchors.fill: parent
            fragmentShader: "qrc:/shaders/lens.frag.qsb"
            // The ball's radius, in pixels
            property real radius: lens.radius
            // The item's size, in pixels
            property size itemSize: Qt.size(width, height)
            // What's seen through it: the picture of the workspace, and where on the workspace that is, at full size
            property var map: capture
            // ... and the maximized components in their places, laid over it
            property var standIns: standInCapture
            property rect mapRect: lens.mapArea
            // Where the glass looks, on the workspace at full size: the spot at its middle, and how far from it its rim
            // would reach with no bending. The bend enlarges the middle of that and gathers what's farther out toward the
            // rim. Small: all the components; large: your group (for now at once, without moving there).
            property point viewCenter: lens.open ? lens.bigViewCenter : lens.smallViewCenter
            property real viewRadius: lens.open ? lens.bigViewRadius : lens.smallViewRadius
            // The workspace's background (Workspace.qml), seen past the picture's edges
            property color ground: "#ebeef0"
            // 1 while the pointer is on it, below 0 while it's pressed. For now always 0: not on it.
            property real hover: 0
            // How lit it is: its shadow, rim, glint and the light it gathers. All of it; later it fades in as it arrives.
            property real lit: 1
        }

        // The pointer on the glass: it's the large sphere while it is (open)
        HoverHandler {
            id: hover
            cursorShape: Qt.PointingHandCursor
        }

        // Takes the press, so the click doesn't also land behind it on the maximized view's outside area
        TapHandler {
            gesturePolicy: TapHandler.ReleaseWithinBounds
            onTapped: lens.maximizedView.hide()
        }
    }

    // What's seen in the glass: a picture of the whole workspace, the area around all its components, as it is at full
    // size (its zoom left out). Taken each time the lens comes (shown), as nothing on the workspace can change while
    // components are maximized; the maximized ones are out of it, so their places are empty. The workspace itself
    // stays as it is: it's only drawn once more, into the picture.
    // Shown in the window too, flat at the top left with a frame round it, while showCapture is on: to check what it took.
    Rectangle {
        visible: lens.showCapture
        x: capture.x - 4
        y: capture.y - 4
        width: capture.width + 8
        height: capture.height + 8
        color: "white"
        border.color: "#e5484d"
        border.width: 2
    }
    ShaderEffectSource {
        id: capture
        sourceItem: lens.workspace.contentLayer
        // Where on the workspace, at full size, and at most 1536 pixels across or down, keeping its shape (mapTextureSize).
        // Smaller copies of it are kept too (mipmap), so it stays smooth and doesn't shimmer squeezed into the ball.
        sourceRect: lens.mapArea
        textureSize: lens.mapTextureSize
        hideSource: false
        live: false
        mipmap: true
        visible: lens.showCapture
        x: 16
        y: 16
        width: 420
        height: width * lens.mapArea.height / Math.max(1, lens.mapArea.width)
    }

    // The maximized components, in their places on the workspace (Workspace.qml standInLayer), as a picture on its own,
    // laid over the workspace's in the glass. The same part of the workspace, at the same size. Hidden from the window:
    // only the glass shows them. Live, so the glass follows what's done in them (resizing, scrolling, typing); only
    // they are drawn again, not the whole workspace.
    ShaderEffectSource {
        id: standInCapture
        sourceItem: lens.workspace.standInLayer
        sourceRect: lens.mapArea
        textureSize: lens.mapTextureSize
        hideSource: true
        live: true
        mipmap: true
        visible: false
    }

    // To check the picture: Cmd+Shift+L shows it flat at the top left of the window, and hides it again.
    // Only while the lens is being built; it goes once the workspace in the ball is done.
    property bool showCapture: false
    Shortcut {
        sequence: "Ctrl+Shift+L"
        // Even while a web page or a note has the keys
        context: Qt.ApplicationShortcut
        onActivated: {
            lens.showCapture = !lens.showCapture
            if (lens.showCapture)
                capture.scheduleUpdate()
        }
    }
}
