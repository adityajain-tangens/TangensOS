pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls

// The area that holds the components. They can go anywhere on it: it has no end in any direction,
// and is dragged to scroll in every direction. There's always some empty space around the
// components on every side. Its layout doesn't depend on the window's size.
// Pinching the trackpad or turning the mouse wheel zooms one step in or out around the pointer (see stepZoom()):
// each step zooms just far enough for one component to leave the screen or come onto it, then fits what's on screen.
// One step in past a single component shows it maximized.
// Two fingers on the trackpad drag it, like the mouse does.
Flickable {
    id: workspace

    required property WorkspaceModel components
    // Sent when a component is clicked, without dragging it. Main.qml shows it maximized
    // (MaximizedViewItem), which takes it off the workspace until it hands it back with takeBack().
    signal componentClicked(ComponentFrame frame)
    // Sent when a component is right-clicked on something to ask the AI about. Main.qml opens AskPopupItem.
    signal askAbout(var context, point scenePosition)
    // The component being dragged, or null when nothing is
    property ComponentFrame movingFrame: null
    // The components moving with it: its whole group (groupOf()), or just it when it was held still first (solo)
    property var dragGroup: []
    // The component the dragged one will join in a grid if let go now, or null
    property ComponentFrame mergeTarget: null
    // Where the dragged component started from
    property point dragStart

    // The items that can go in a grid, and so can be merged by dragging one onto another
    readonly property var mergeable: ["ImageItem", "VideoItem", "PDFItem", "GridItem"]

    // The empty space kept past the components on the left and right, and on the top and bottom
    readonly property real spareWidth: 961
    readonly property real spareHeight: 646

    // Where the components were when the drag started. While a component is dragged, the space
    // before the first components only grows: if it shrank, the view would snap over and the
    // components would slide out from under the pointer.
    property rect boundsAtDragStart

    // How big everything is drawn: 1 is full size, 0.5 half size, as if seen from farther back.
    // It glides from one level to the next (see fitRect()).
    property real zoom: 1
    // While zooming: the spot that stays put on screen, in the workspace at full size and in the window
    property point zoomSpot
    property point zoomSpotInWindow

    // How far the space reaches at full size: before (0, 0) on the left and top, and after it on the right and bottom.
    // The spare space past the components on every side. Before (0, 0), it's negative when the first components
    // are far enough after it.
    readonly property real spaceLeft: spareWidth - (movingFrame !== null ? Math.min(components.bounds.x, boundsAtDragStart.x) : components.bounds.x)
    readonly property real spaceTop: spareHeight - (movingFrame !== null ? Math.min(components.bounds.y, boundsAtDragStart.y) : components.bounds.y)
    readonly property real spaceRight: components.bounds.x + components.bounds.width + spareWidth
    readonly property real spaceBottom: components.bounds.y + components.bounds.height + spareHeight

    // The whole area to draw on, at full size: the space, or the window if that's bigger
    readonly property real areaX: -spaceLeft
    readonly property real areaY: -spaceTop
    readonly property real areaWidth: Math.max(width / zoom, spaceLeft + spaceRight)
    readonly property real areaHeight: Math.max(height / zoom, spaceTop + spaceBottom)

    // The other image, video, PDF or grid component under the pointer while this one is dragged, or null.
    // Only when it's dragged on its own: a whole group moving over one never merges.
    function mergeTargetFor(frame) {
        if (dragGroup.length !== 1 || !mergeable.includes(frame.item))
            return null
        for (const child of componentLayer.children) {
            const other = child as ComponentFrame
            if (other === null || other === frame || !mergeable.includes(other.item))
                continue
            const spot = other.mapFromItem(null, frame.dragPoint.x, frame.dragPoint.y)
            if (other.contains(spot))
                return other
        }
        return null
    }

    // How far each file in a component has played or is scrolled, by its URL, like a GridItem keeps them
    function scrollsOf(frame) {
        if (frame.item === "GridItem")
            return frame.scroll ?? {}
        const scrolls = {}
        if (frame.scroll !== undefined)
            scrolls[frame.file] = frame.scroll
        return scrolls
    }

    // Puts the files of both components in one grid, in place of the target, and removes the dragged one.
    // Videos and PDFs keep their positions. Those are set first, so the grid's files start from them.
    function merge(frame, target) {
        const files = target.file.split("\n").concat(frame.file.split("\n"))
        components.setScroll(target.index, Object.assign({}, scrollsOf(target), scrollsOf(frame)))
        components.replaceItem(target.index, "GridItem", files.join("\n"))
        components.removeComponent(frame.index)
    }

    // While a component is dragged: ask the model to move it and the rest of dragGroup as far as it's been
    // dragged, which pushes the components in their way aside.
    // Over a component it can merge with, everything goes back to where it started
    // instead, so that component stays put under the pointer.
    function followDrag(frame) {
        mergeTarget = mergeTargetFor(frame)
        const to = mergeTarget !== null ? dragStart : Qt.point(Math.round(frame.x), Math.round(frame.y))
        if (to.x !== frame.area.x || to.y !== frame.area.y)
            components.moveComponents(dragGroup.map(f => f.index), to.x - dragStart.x, to.y - dragStart.y)
    }

    // While a corner is dragged: move that corner as far as the pointer has moved, at full size.
    // The opposite corner stays where it is.
    function followResize(frame, atLeft, atTop, moved) {
        components.resizeComponent(frame.index, atLeft, atTop, Math.round(moved.x / zoom), Math.round(moved.y / zoom))
    }

    // How far apart two rectangles are: the larger of the space between them across and up and down,
    // or 0 when they touch or overlap
    function gap(a, b) {
        return Math.max(0, a.x - (b.x + b.width), b.x - (a.x + a.width),
                           a.y - (b.y + b.height), b.y - (a.y + a.height))
    }

    // The smallest rectangle holding both
    function unite(a, b) {
        const left = Math.min(a.x, b.x), top = Math.min(a.y, b.y)
        return Qt.rect(left, top, Math.max(a.x + a.width, b.x + b.width) - left, Math.max(a.y + a.height, b.y + b.height) - top)
    }

    // Components this close (edge to edge, at full size) are joined. A group is a component and everything joined
    // to it, and everything joined to those, and so on.
    readonly property int joinDistance: 60

    // This component and every component in its group
    function groupOf(frame) {
        const all = frames()
        const group = [frame]
        // The list grows while it's walked, so the ones joined to newly added ones are found too
        for (let i = 0; i < group.length; ++i)
            for (const other of all)
                if (!group.includes(other) && gap(group[i].area, other.area) <= joinDistance)
                    group.push(other)
        return group
    }

    // Every group on the workspace, each a list of its components. A component on its own is a group of one.
    function allGroups() {
        const groups = []
        const done = []
        for (const frame of frames()) {
            if (done.includes(frame))
                continue
            const group = groupOf(frame)
            groups.push(group)
            done.push(...group)
        }
        return groups
    }

    // Every group of two or more. Updates by itself whenever a component is added, removed, moved or resized,
    // as it reads them all.
    readonly property var groups: allGroups().filter(g => g.length > 1)

    // The zoom that shows this rectangle edge to edge in the window, `margin` pixels in from each side, never above 2.5 times full size
    function fitZoom(r, margin) {
        return Math.min(2.5, Math.max(1, width - 2 * margin) / Math.max(1, r.width), Math.max(1, height - 2 * margin) / Math.max(1, r.height))
    }

    // The component under this point in the window, or the nearest one to it, or null when there are none
    function frameNear(inWindow) {
        const spot = Qt.rect((contentX + inWindow.x) / zoom, (contentY + inWindow.y) / zoom, 0, 0)
        let best = null
        for (const f of frames())
            if (best === null || gap(f.area, spot) < gap(best.area, spot))
                best = f
        return best
    }

    // One step in or out around the spot under the fingers, in window coordinates.
    // Like a camera: zooming in shrinks what's on screen toward the fingers a little at a time, until a component
    // leaves it, and zooming out grows it until a component comes into it. Then whatever is on screen is fitted
    // edge to edge. Components far from the fingers leave first, so where the pinch is decides what stays.
    // A component counts as on screen when its middle is.
    // Zooming in with only one left shows it maximized, like clicking it. Zooming out with everything already
    // on screen shows the whole space that can be scrolled over.
    function stepZoom(inward, inWindow) {
        const fs = frames()
        if (fs.length === 0)
            return
        // What's on screen now, and the spot under the fingers, at full size
        const view = Qt.rect(contentX / zoom, contentY / zoom, width / zoom, height / zoom)
        const finger = Qt.point((contentX + inWindow.x) / zoom, (contentY + inWindow.y) / zoom)
        const inside = (r, f) => {
            const x = f.area.x + f.area.width / 2, y = f.area.y + f.area.height / 2
            return x >= r.x && x <= r.x + r.width && y >= r.y && y <= r.y + r.height
        }
        const shown = fs.filter(f => inside(view, f)).length

        // Shrink or grow the view around the fingers by 20% at a time, until a component leaves or comes in
        const step = inward ? 0.8 : 1.25
        for (let s = step; s > 0.01 && s < 100; s *= step) {
            const area = Qt.rect(finger.x - (finger.x - view.x) * s, finger.y - (finger.y - view.y) * s,
                                 view.width * s, view.height * s)
            let picks = fs.filter(f => inside(area, f))
            // Zoomed into empty space: the component nearest the fingers
            if (picks.length === 0)
                picks = [frameNear(inWindow)]
            if (picks.length !== shown) {
                const box = picks.map(f => f.area).reduce(unite)
                fitRect(box, fitZoom(box, 60))
                return
            }
        }
        if (inward)
            componentClicked(frameNear(inWindow))
        else {
            const all = Qt.rect(-spaceLeft, -spaceTop, spaceLeft + spaceRight, spaceTop + spaceBottom)
            fitRect(all, fitZoom(all, 0))
        }
    }

    // Glides to this zoom level with this rectangle (at full size) in the middle of the window.
    // The rectangle's middle starts where it's drawn now and slides to the window's middle while the zoom changes.
    function fitRect(r, level) {
        fitGlide.stop()
        zoomSpot = Qt.point(r.x + r.width / 2, r.y + r.height / 2)
        zoomSpotInWindow = Qt.point(zoomSpot.x * zoom - contentX, zoomSpot.y * zoom - contentY)
        zoomGlide.to = level
        spotGlide.to = Qt.point(width / 2, height / 2)
        fitGlide.start()
    }
    ParallelAnimation {
        id: fitGlide
        NumberAnimation {
            id: zoomGlide
            target: workspace
            property: "zoom"
            duration: 300
            easing.type: Easing.OutCubic
        }
        PropertyAnimation {
            id: spotGlide
            target: workspace
            property: "zoomSpotInWindow"
            duration: 300
            easing.type: Easing.OutCubic
        }
        onFinished: workspace.returnToBounds()
    }
    // Keeps zoomSpot at zoomSpotInWindow while either changes
    function applySpot() {
        contentX = zoomSpot.x * zoom - zoomSpotInWindow.x
        contentY = zoomSpot.y * zoom - zoomSpotInWindow.y
    }
    onZoomChanged: applySpot()
    onZoomSpotInWindowChanged: applySpot()

    // Pinching the trackpad: apart steps in, together steps out, around the fingers.
    // One step per pinch, however far it goes: the next needs the fingers lifted first.
    PinchHandler {
        target: null
        property bool stepped: false
        onActiveChanged: stepped = false
        onActiveScaleChanged: {
            if (stepped || (activeScale < 1.1 && activeScale > 0.9))
                return
            stepped = true
            const inWindow = workspace.mapFromItem(null, centroid.scenePosition.x, centroid.scenePosition.y)
            workspace.stepZoom(activeScale > 1, inWindow)
        }
    }

    // Scrolls over the space, at the zoom it's drawn at. The margins reach the space before (0, 0).
    leftMargin: spaceLeft * zoom
    topMargin: spaceTop * zoom
    contentWidth: spaceRight * zoom
    contentHeight: spaceBottom * zoom
    // Start with the first components near the top-left, the empty space before them scrolled out of view
    // The saved components arrive a moment after start (SaveManager reads them in the background), so do it again then
    function showFirstComponents() {
        contentX = components.bounds.x - 16
        contentY = components.bounds.y - 16
    }
    Component.onCompleted: showFirstComponents()
    Connections {
        target: SaveManager
        function onLoadedChanged() { workspace.showFirstComponents() }
    }
    flickableDirection: Flickable.HorizontalAndVerticalFlick
    boundsBehavior: Flickable.StopAtBounds
    clip: true
    ScrollBar.vertical: ScrollBar {}
    ScrollBar.horizontal: ScrollBar {}

    // A file dragged out of a grid and let go: if that's an empty spot, it becomes a component there
    // and leaves the grid. A grid left with one file becomes a component showing just that file.
    function takeOutOfGrid(frame, file, scenePosition) {
        const spot = componentLayer.mapFromItem(null, scenePosition.x, scenePosition.y)
        if (componentLayer.childAt(spot.x, spot.y) !== null)
            return
        // Videos and PDFs keep their positions
        const scrolls = scrollsOf(frame)
        const itemFor = (name) => dropArea.itemFor[name.split(".").pop().toLowerCase()]
        if (!components.addComponent(itemFor(file), file, spot.x, spot.y, "", scrolls[file]))
            return

        const left = frame.file.split("\n")
        left.splice(left.indexOf(file), 1)
        if (left.length === 1) {
            components.setScroll(frame.index, scrolls[left[0]])
            components.replaceItem(frame.index, itemFor(left[0]), left[0])
        } else
            components.replaceItem(frame.index, "GridItem", left.join("\n"))
    }

    // Gives what's inside a component this shape (width divided by height), keeping about the same size:
    // the same area inside, and the same top-left corner. Components in the way are pushed aside.
    function reshape(frame, aspect) {
        const size = (frame.area.width - frame.chrome.width) * (frame.area.height - frame.chrome.height)
        const width = Math.round(Math.sqrt(size * aspect) + frame.chrome.width)
        const height = Math.round(Math.sqrt(size / aspect) + frame.chrome.height)
        components.startChange()
        components.resizeComponent(frame.index, false, false, width - frame.area.width, height - frame.area.height)
    }

    // Where a component's place on the workspace is on screen, in `item`'s coordinates: smaller when zoomed out
    function areaIn(frame, item) {
        const topLeft = componentLayer.mapToItem(item, frame.area.x, frame.area.y)
        const bottomRight = componentLayer.mapToItem(item, frame.area.x + frame.area.width, frame.area.y + frame.area.height)
        return Qt.rect(topLeft.x, topLeft.y, bottomRight.x - topLeft.x, bottomRight.y - topLeft.y)
    }

    // Makes a component follow its place in the model again, after it was dragged or shown maximized
    function followArea(frame) {
        frame.x = Qt.binding(() => frame.area.x)
        frame.y = Qt.binding(() => frame.area.y)
        frame.width = Qt.binding(() => frame.area.width)
        frame.height = Qt.binding(() => frame.area.height)
    }

    // The components on the workspace. A maximized one isn't: it's in MaximizedViewItem.
    function frames() {
        return componentLayer.children.filter(child => (child as ComponentFrame) !== null)
    }

    // Adds a component holding this item next to `frame`, on its right, and returns the new one's frame.
    // If another component is already right there, it goes past the right edge of all of them instead.
    // It's the newest, so its frame is the last one.
    function addBeside(frame, item) {
        if (!components.addComponent(item, "", frame.area.x + frame.area.width + 12, frame.area.y))
            components.addComponent(item, "", components.bounds.x + components.bounds.width + 12, frame.area.y)
        return frameRepeater.itemAt(frameRepeater.count - 1) as ComponentFrame
    }

    // Puts a component back on the workspace, after MaximizedViewItem showed it maximized
    function takeBack(frame) {
        frame.parent = componentLayer
        followArea(frame)
        frame.maximized = false
    }

    // Everything in the workspace, drawn at the zoom. Inside it, positions are at full size.
    Item {
        id: zoomLayer
        scale: workspace.zoom
        transformOrigin: Item.TopLeft

        // The background, drawn behind everything
        Rectangle {
            x: workspace.areaX
            y: workspace.areaY
            width: workspace.areaWidth
            height: workspace.areaHeight
            color: "#f2f1ee"
        }

        // Dropping an image, video or PDF file on an empty spot adds a component that shows it
        DropArea {
            id: dropArea
            x: workspace.areaX
            y: workspace.areaY
            width: workspace.areaWidth
            height: workspace.areaHeight

            // Which item shows each kind of file, by the end of its name
            readonly property var itemFor: ({
                png: "ImageItem", jpg: "ImageItem", jpeg: "ImageItem", gif: "ImageItem", bmp: "ImageItem",
                svg: "ImageItem", tif: "ImageItem", tiff: "ImageItem", webp: "ImageItem", ico: "ImageItem",
                mp4: "VideoItem", mov: "VideoItem", m4v: "VideoItem", webm: "VideoItem", mkv: "VideoItem", avi: "VideoItem",
                pdf: "PDFItem"
            })

            // The dropped files the workspace can show
            function showable(urls) {
                return Array.from(urls).map(url => url.toString()).filter(name => itemFor[name.split(".").pop().toLowerCase()])
            }

            onEntered: (drag) => drag.accepted = showable(drag.urls).length > 0
            onDropped: (drop) => {
                // Several files go together in a GridItem, one URL per line
                const files = showable(drop.urls)
                const file = files.join("\n")
                const item = files.length > 1 ? "GridItem" : itemFor[file.split(".").pop().toLowerCase()]

                // On a DropZoneItem, the file takes its place
                const spot = dropArea.mapToItem(componentLayer, drop.x, drop.y)
                const frame = componentLayer.childAt(spot.x, spot.y) as ComponentFrame
                if (frame !== null && frame.item === "DropZoneItem") {
                    workspace.components.replaceItem(frame.index, item, file)
                    drop.accept(Qt.CopyAction)
                    return
                }

                if (workspace.components.addComponent(item, file, spot.x, spot.y))
                    drop.accept(Qt.CopyAction)
            }
        }

        // Clicking an empty spot adds a prompt there to start typing in
        MouseArea {
            id: clickArea
            x: workspace.areaX
            y: workspace.areaY
            width: workspace.areaWidth
            height: workspace.areaHeight
            onClicked: (mouse) => {
                const spot = clickArea.mapToItem(componentLayer, mouse.x, mouse.y)
                if (componentLayer.childAt(spot.x, spot.y) !== null)
                    return
                const prompt = promptMaker.createObject(promptLayer, { x: spot.x, y: spot.y }) as EmptySpacePromptItem
                // Put the line being typed on the spot that was clicked
                prompt.y -= prompt.textField.height / 2
                prompt.textField.forceActiveFocus()
            }
            // Turning the mouse wheel, anywhere, as components pass it on: up steps in, down steps out, around the
            // component under the pointer (stepZoom()). Turns while it's still gliding are ignored, so one flick
            // is one step. It no longer scrolls: drag the workspace for that.
            // Two fingers on the trackpad still drag the workspace: those come with a scroll phase (begin, update,
            // end), a mouse wheel doesn't. They're passed on to the Flickable, which scrolls by them.
            onWheel: (wheel) => {
                if (wheel.phase !== Qt.NoScrollPhase) {
                    wheel.accepted = false
                    return
                }
                if (wheel.angleDelta.y === 0 || fitGlide.running)
                    return
                const inWindow = clickArea.mapToItem(workspace, wheel.x, wheel.y)
                workspace.stepZoom(wheel.angleDelta.y > 0, inWindow)
            }
        }

        Component {
            id: promptMaker
            EmptySpacePromptItem {
                id: prompt

                // Adds a component holding this item where the prompt is, and the prompt goes away
                function addHere(item, text) {
                    if (workspace.components.addComponent(item, "", prompt.x, prompt.y, text))
                        prompt.destroy()
                }

                // A note: a TextFieldItem starting with what was typed. It holds rich text,
                // so the typed text is escaped to stay exactly as it is.
                onAddNote: (text) => addHere("TextFieldItem", text.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/\n/g, "<br>"))
                // A web page, searching for what was typed, if anything
                onSearchWeb: (text) => addHere("WebViewItem", text)
                // A chat with the AI, asking what was typed, if anything
                onAskAI: (text) => addHere("AIChatItem", text)
                // A spot to drop an image, video or PDF onto
                onAddDropZone: addHere("DropZoneItem", "")
                // A picture of an open app's window, once one is chosen
                onAddApp: addHere("AppSnapshotItem", "")
            }
        }

        // A faint box around each group, behind the components. It takes no clicks.
        Repeater {
            model: workspace.groups
            Rectangle {
                required property var modelData
                readonly property rect box: modelData.map(f => f.area).reduce(workspace.unite)
                x: box.x - 16
                y: box.y - 16
                width: box.width + 32
                height: box.height + 32
                radius: 16
                color: "#14000000"
            }
        }

        // The components, one frame for each entry in the model
        Item {
            id: componentLayer

            Repeater {
                id: frameRepeater
                model: workspace.components
                ComponentFrame {
                    id: frame
                    x: area.x
                    y: area.y
                    width: area.width
                    height: area.height

                    // Outlined while the dragged component would merge into it, or while it's solo (held still,
                    // so the next drag moves just it)
                    border.color: workspace.mergeTarget === frame || solo ? "#5b5bd6" : "#dddad3"
                    border.width: workspace.mergeTarget === frame || solo ? 3 : 1

                    onDraggingChanged: {
                        if (dragging) {
                            workspace.components.startChange()
                            workspace.boundsAtDragStart = workspace.components.bounds
                            workspace.movingFrame = frame
                            workspace.dragStart = Qt.point(area.x, area.y)
                            // Its whole group moves with it, unless it was held still first
                            workspace.dragGroup = solo ? [frame] : workspace.groupOf(frame)
                            return
                        }
                        workspace.dragGroup = []
                        solo = false
                        if (workspace.mergeTarget !== null) {
                            // Dropped on a component it can merge with: they become one grid
                            const target = workspace.mergeTarget
                            workspace.mergeTarget = null
                            workspace.movingFrame = null
                            workspace.merge(frame, target)
                        } else {
                            // Dropped: follow its place in the model again
                            workspace.followArea(frame)
                            workspace.movingFrame = null
                        }
                    }
                    onCloseClicked: workspace.components.removeComponent(index)
                    onTextEdited: (text) => workspace.components.setText(index, text)
                    onScrolled: (scroll) => workspace.components.setScroll(index, scroll)
                    onClicked: workspace.componentClicked(frame)
                    onAskAbout: (context, scenePosition) => workspace.askAbout(context, scenePosition)
                    onFileDraggedOut: (file, scenePosition) => workspace.takeOutOfGrid(frame, file, scenePosition)
                    // Reshaped while maximized, MaximizedViewItem reshapes it instead
                    onReshapeWanted: (aspect) => { if (!maximized) workspace.reshape(frame, aspect) }
                    // Resized while maximized, MaximizedViewItem resizes it instead
                    onResizeStarted: if (!maximized) workspace.components.startChange()
                    onResizeMoved: (atLeft, atTop, moved) => { if (!maximized) workspace.followResize(frame, atLeft, atTop, moved) }
                    onXChanged: if (dragging) workspace.followDrag(frame)
                    onYChanged: if (dragging) workspace.followDrag(frame)
                    // The frame glides behind the pointer, so also check each time the pointer moves
                    onDragPointChanged: if (dragging) workspace.followDrag(frame)
                }
            }
        }

        // The prompts typed onto empty spots, in front of the components
        Item {
            id: promptLayer
        }
    }
}
