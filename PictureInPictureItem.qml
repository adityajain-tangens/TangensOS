import QtQuick
import QtQuick.Effects

// One component kept small in a corner of the window, in front of everything, where it can still be used: picture in picture.
// The orange button on a maximized component puts it here (MaximizedViewItem.qml toPip()), and the one here puts it back
// (fromPip()). That one is on its tab, which only shows while the mouse is on it.
// Only what's inside the component is here (ComponentFrame pipHolder), not a copy of it. Its frame stays where it is, on the
// workspace or maximized, like any other, with a marked picture in it; deleted there, it's gone from here too. The ones fanned behind it stay there.
// Dragged, by its tab or anywhere that doesn't use the drag itself, it goes to the nearest corner. The corner of it that
// points into the window resizes it, keeping its shape.
// It fills the window. Where it has nothing, clicks go through to what's underneath.
Item {
    id: view

    // What's behind it, for the glass of its tab and button to bend
    property Item backdrop: null
    // The one shown, or null
    property ComponentFrame frame: null
    // Where it was opened from, and goes back to: itself, or a copy of it
    property ComponentFrame origin: null
    // True while the mouse is pressed on it
    readonly property alias pressed: guard.pressed
    // What keeps the mouse from the real apps under it (WindowBehind): all of it, or just its tab when it's an app itself
    readonly property Item overApps: frame?.item === "AppSnapshotItem" ? bar : reach
    // What its tab says
    property string title
    // Its button was clicked
    signal backClicked()
    // It has gone where leave() sent it
    signal gone()

    // Whether the mouse is on it: the component, and its tab once that shows. Asked for now and then rather than with a
    // HoverHandler, which what's in it can keep the hovering from, or a real app under it (WindowBehind).
    property bool pointed: false
    readonly property bool barShown: frame !== null && !leaving && (pointed || drag.active || corner.active)
    Timer {
        interval: 50
        repeat: true
        running: view.frame !== null
        onRunningChanged: if (!running) view.pointed = false
        onTriggered: {
            const mouse = MousePosition.position(), at = card.mapFromGlobal(mouse.x, mouse.y)
            // A little past its edges once the tab shows, for the corner that resizes it
            const around = view.barShown ? 8 : 0, top = view.barShown ? -around : view.barSpace
            view.pointed = at.x >= -around && at.x <= card.width + around && at.y >= top && at.y <= card.height + around
        }
    }

    // The corner it's in
    property bool atRight: true
    property bool atBottom: true
    // How big the component is, without its tab
    property size size: Qt.size(1, 1)
    readonly property real barSpace: 36
    readonly property real sideMargin: 24
    readonly property real topMargin: 16
    // Above everything at the bottom: undo and redo, the bar, the scrollbar and the small lens
    readonly property real bottomMargin: 100
    // Where the component goes in that corner, made smaller when the window has no room for it
    readonly property rect home: {
        const most = Qt.size(width - 2 * sideMargin, height - topMargin - barSpace - bottomMargin)
        const scale = Math.max(0.01, Math.min(1, most.width / size.width, most.height / size.height))
        const w = Math.round(size.width * scale), h = Math.round(size.height * scale)
        return Qt.rect(atRight ? width - sideMargin - w : sideMargin, atBottom ? height - bottomMargin - h : topMargin + barSpace, w, h)
    }
    // True while it's going away (leave()), and where to
    property bool leaving: false
    property rect leavingTo
    readonly property rect goal: leaving ? leavingTo : home
    // Where it is: on its way there from `from`, and as far from that as it's dragged
    property rect from
    property real glided: 1
    property point draggedBy
    readonly property rect shown: Qt.rect(from.x + (goal.x - from.x) * glided + draggedBy.x, from.y + (goal.y - from.y) * glided + draggedBy.y,
                                          from.width + (goal.width - from.width) * glided, from.height + (goal.height - from.height) * glided)
    function glideFrom(start) {
        from = start
        draggedBy = Qt.point(0, 0)
        glide.restart()
    }
    NumberAnimation {
        id: glide
        target: view
        property: "glided"
        from: 0
        to: 1
        duration: 420
        easing.type: Easing.OutCubic
        // A real app's window takes the size it has here, so it can be used through it (AppSnapshotItem)
        onFinished: {
            if (view.leaving) {
                view.gone()
            } else if (view.frame?.item === "AppSnapshotItem") {
                holder.heldLayout = Qt.size(0, 0)
                view.frame.loadedItem.sizedThere = true
            }
        }
    }

    // How round its corners are: as on the workspace at this size, like a maximized one's (ComponentFrame radius)
    readonly property real radius: frame !== null ? Math.min(frame.maximizedRadius, frame.workspaceRadius * shown.width / Math.max(1, frame.area.width)) : 0

    // Shows this one, coming from where it was in the window
    function take(taken, start) {
        const shape = taken.place.area.width / Math.max(1, taken.place.area.height)
        const w = Math.min(width * 0.3, height * 0.4 * shape)
        size = Qt.size(w, w / shape)
        atRight = true
        atBottom = true
        frame = taken
        origin = taken.place
        leaving = false
        glideFrom(start)
        // Laid out once, and only shrunk from then on
        holder.heldLayout = taken.layoutFor(size.width, size.height)
        taken.pipHolder = holder
    }
    // What's inside it goes back in its frame. Returns where it was.
    function release() {
        const released = frame, at = shown
        glide.stop()
        frame = null
        leaving = false
        // No longer followed: it can be deleted
        leavingTo = Qt.rect(0, 0, 0, 0)
        released.pipHolder = null
        return at
    }
    // Sends it to a place in the window, which `where` gives, followed as it moves; or with none, it shrinks away and fades
    // where it is. Then gone() says it's there.
    function leave(where) {
        const at = shown, w = at.width * 0.4, h = at.height * 0.4
        leavingTo = where !== null ? Qt.binding(where) : Qt.rect(at.x + (at.width - w) / 2, at.y + (at.height - h) / 2, w, h)
        fades = where === null
        // Laid out for its column at once, when it goes to one
        holder.heldLayout = frame.heldLayout.width > 0 ? frame.heldLayout : Qt.size(frame.layoutWidth, frame.layoutHeight)
        leaving = true
        glideFrom(at)
    }
    property bool fades: false
    // Whether this item is in it, like the one being typed in
    function holds(item) {
        while (item && item !== card)
            item = item.parent
        return item === card
    }

    Connections {
        target: view.frame
        // A real app that doesn't get this small, or another size
        function onAreaWanted(area) { view.size = Qt.size(area.width, area.height) }
        function onReshapeWanted(aspect) { view.size = Qt.size(view.size.width, view.size.width / aspect) }
    }

    // The component, and the space above it for its tab
    Item {
        id: card
        visible: view.frame !== null
        enabled: !view.leaving
        opacity: view.leaving && view.fades ? 1 - view.glided : 1
        x: view.shown.x
        y: view.shown.y - view.barSpace
        width: view.shown.width
        height: view.shown.height + view.barSpace

        // Behind the rest of it: keeps clicks, hovering and scrolling from what's under it. Without its tab, that's just the
        // component.
        Item {
            id: reach
            anchors.fill: parent
            anchors.topMargin: view.barShown ? 0 : view.barSpace
            PressGuard {
                id: guard
                anchors.fill: parent
            }
            TapHandler {
                acceptedButtons: Qt.AllButtons
                gesturePolicy: TapHandler.ReleaseWithinBounds
            }
            HoverHandler {
                blocking: true
                cursorShape: Qt.ArrowCursor
            }
            WheelHandler { orientation: Qt.Vertical | Qt.Horizontal }
        }
        DragHandler {
            id: drag
            target: null
            // Only from where it is: not from the empty space where its tab would be
            enabled: view.barShown
            // Not from what uses the drag itself, like a page's text being selected
            grabPermissions: PointerHandler.CanTakeOverFromHandlersOfDifferentType | PointerHandler.ApprovesTakeOverByAnything
            onActiveChanged: {
                if (active) {
                    glide.stop()
                    view.from = view.shown
                    view.glided = 0
                } else {
                    // To the nearest corner
                    const at = view.shown
                    view.atRight = at.x + at.width / 2 > view.width / 2
                    view.atBottom = at.y + at.height / 2 > view.height / 2
                    view.glideFrom(at)
                }
            }
            onCentroidChanged: if (active) view.draggedBy = Qt.point(centroid.scenePosition.x - centroid.scenePressPosition.x,
                                                                     centroid.scenePosition.y - centroid.scenePressPosition.y)
        }

        RectangularShadow {
            y: view.barSpace
            width: view.shown.width
            height: view.shown.height
            radius: view.radius
            offset.y: 8
            blur: 40
            color: Qt.rgba(0, 0, 0, 0.3)
            opacity: view.leaving ? 1 - view.glided : 1
        }

        Item {
            id: bar
            width: card.width
            height: view.barSpace
            opacity: view.barShown ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: 150 } }
            visible: opacity > 0
            enabled: view.barShown

            // Laid out as tall as when maximized and shrunk as one, like the one over a hovered component (ComponentFrame hoverBar)
            ExpandedNavigationContainerItem {
                id: tab
                scale: view.barSpace / topSpace
                transformOrigin: Item.TopLeft
                width: card.width / scale
                height: card.height / scale
                topSpace: MaximizedSize.closeSpace
                highlightHovered: false
                backdrop: [view.backdrop]
                visible: view.title !== ""
                barColor: view.frame?.tabColor ?? "white"

                Text {
                    width: Math.min(implicitWidth, Math.max(1, tab.width - 2 * tab.glass.tabPadding - (MaximizedSize.buttonSize + 16) / tab.scale))
                    text: view.title
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    font.pixelSize: 18
                    font.bold: true
                    color: "#1d1d1f"
                }
            }

            // Back where it came from
            GlassButton {
                orbSize: MaximizedSize.buttonSize
                backdrop: [view.backdrop, tab]
                anchors.right: parent.right
                // Clear of the corner that resizes it
                anchors.rightMargin: 6
                y: (view.barSpace - height) / 2
                // Not while it's still on its way here, and the workspace behind on its own
                onClicked: if (!glide.running) view.backClicked()

                PipIcon {}
            }
        }

        // What's inside the component, on its background, cut to its rounded corners like in its frame
        Rectangle {
            y: view.barSpace
            width: view.shown.width
            height: view.shown.height
            radius: view.radius
            color: view.frame?.color ?? "white"
        }
        Item {
            id: holder
            // What's inside goes by these (ComponentFrame pipHolder)
            property size heldLayout: Qt.size(0, 0)
            readonly property bool leaving: view.leaving
            readonly property bool windowHidden: glide.running || drag.active
            readonly property bool resizing: corner.active
            y: view.barSpace
            width: view.shown.width
            height: view.shown.height
            layer.enabled: true
            layer.effect: MultiEffect {
                maskEnabled: true
                maskSource: roundedMask
                maskThresholdMin: 0.5
                maskSpreadAtMin: 1
            }
        }
        Rectangle {
            id: roundedMask
            width: holder.width
            height: holder.height
            radius: view.radius
            visible: false
            layer.enabled: true
        }

        // The corner that resizes it: the one across from the window's corner it's in. At the top, from the component's corner up
        // to its tab's, so it doesn't move away as the tab shows.
        Item {
            z: 2
            readonly property real tabHeight: view.atBottom && view.barShown ? view.barSpace : 0
            width: 14
            height: 14 + tabHeight
            x: (view.atRight ? 0 : card.width) - width / 2
            y: (view.atBottom ? view.barSpace - tabHeight : card.height) - 7

            HoverHandler { cursorShape: view.atRight === view.atBottom ? Qt.SizeFDiagCursor : Qt.SizeBDiagCursor }
            DragHandler {
                id: corner
                target: null
                // Never given up to the drag that moves it
                grabPermissions: PointerHandler.CanTakeOverFromItems | PointerHandler.CanTakeOverFromHandlersOfDifferentType
                property size start
                onActiveChanged: {
                    if (active) {
                        glide.stop()
                        view.glided = 1
                        start = Qt.size(view.home.width, view.home.height)
                    }
                }
                onCentroidChanged: {
                    if (!active)
                        return
                    const dx = (centroid.scenePosition.x - centroid.scenePressPosition.x) * (view.atRight ? -1 : 1)
                    const dy = (centroid.scenePosition.y - centroid.scenePressPosition.y) * (view.atBottom ? -1 : 1)
                    const shape = start.width / start.height, smallest = view.frame.loadedItem?.smallest ?? Qt.size(0, 0)
                    const least = Math.max(160, 90 * shape, smallest.width, smallest.height * shape)
                    const w = Math.max(least, start.width + Math.max(dx, dy * shape))
                    view.size = Qt.size(w, w / shape)
                }
            }
        }
    }
}
