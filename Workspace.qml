pragma ComponentBehavior: Bound

import QtQuick

// The area that holds the components. They can go anywhere on it: it has no end in any direction,
// and is dragged to scroll in every direction. There's always some empty space around the
// components on every side. Its layout doesn't depend on the window's size.
// There are two zoom levels: full size, and half size. Pinching the trackpad or turning the mouse wheel goes from one to
// the other around the pointer (see stepZoom()). Clicking an empty spot at full
// size goes to half size; a right click there adds a component instead. At either, clicking a component shows its whole
// group (or fan) maximized, where what's in them can be used.
// At half size, components can be fanned behind another. Going to full size, each fan spreads out into a group snapped
// together, where they can be pulled apart and snapped to other groups; going back, each group folds into a fan
// (spreadFans(), foldGroups()).
// Two fingers on the trackpad drag it, like the mouse does.
Flickable {
    id: workspace

    required property WorkspaceModel components
    // The components shown maximized (MaximizedViewItem), which have left the workspace meanwhile. A live picture of
    // each stands in its place (standInLayer), for the lens's picture of the workspace, so it has no gap there.
    property list<ComponentFrame> maximizedFrames
    // How many window pixels one of its pixels takes in the lens's large sphere (LensItem.qml camScale), for what's the same
    // size there however far it's zoomed: the marks on those pictures
    property real lensScale: 1
    // Sent when a component is clicked, without dragging it. Main.qml shows it maximized
    // (MaximizedViewItem), which takes it off the workspace until it hands it back with takeBack().
    signal componentClicked(ComponentFrame frame)
    // Sent when a component is right-clicked on something to ask the AI about. Main.qml opens AskPopupItem.
    signal askAbout(var context, point scenePosition)
    // Sent when a component wants a new web page next to it (ComponentFrame's openBeside). Main.qml adds it.
    signal openBeside(ComponentFrame frame, var request)
    // Sent when a component wants to be closed (ComponentFrame's closeWanted). Main.qml closes it.
    signal closeWanted(ComponentFrame frame)
    // Moves the components as they're dragged, snaps them together, and lifts them as they're pressed
    SnapManager {
        id: snapper
        workspace: workspace
    }
    // The component being dragged, or null when nothing is
    readonly property ComponentFrame movingFrame: snapper.movingFrame
    // The components moving with it: just it, or its whole group (groupOf()) when it was held still first (withGroup)
    readonly property var dragGroup: snapper.dragGroup
    // The component the dragged one will be fanned behind if let go now, or null
    readonly property ComponentFrame mergeTarget: snapper.mergeTarget

    // True to make components that are side by side a group (groupOf()): one title, one glow colour, moving together.
    // At full size. At half size each is on its own, and the groups are fans instead.
    property bool grouping: !onlyZoomedOut
    // True to let dragging change the groups: pulling a component out of its group, and snapping it to others. False: a drag always moves the whole group, and never joins it to another.
    readonly property bool manualGrouping: grouping
    // True to let a component be dropped on another, to fan it behind that one
    readonly property bool dropToFan: !grouping
    // True to let a fanned component be dragged out of its fan
    readonly property bool dragOutOfFan: true

    // The most components that can be fanned behind one
    readonly property int maxFanned: 10

    // The empty space kept past the components on the left and right, and on the top and bottom
    readonly property real spareWidth: 961
    readonly property real spareHeight: 646

    // Where the components were when the drag started. While a component is dragged, the space
    // before the first components only grows: if it shrank, the view would snap over and the
    // components would slide out from under the pointer.
    property rect boundsAtDragStart

    // True while the bar at the bottom is being typed in (SearchBarItem, Main.qml fills it in)
    property bool barTyping: false

    // How big everything is drawn: 1 is full size, 0.5 half size, as if seen from farther back.
    // It rests at one of these two, and glides between them (see fitRect()). Only showing a component maximized
    // (MaximizedViewItem) takes it elsewhere meanwhile.
    property real zoom: onlyZoomedOut ? zoomedOut : 1
    readonly property real zoomedOut: 0.5
    // True to always stay at half size, without the full size level
    readonly property bool onlyZoomedOut: false
    // While zooming: the spot that stays put on screen, in the workspace at full size and in the window
    property point zoomSpot
    property point zoomSpotInWindow

    // Everything in the workspace at full size (zoomLayer, below), for the lens (LensItem.qml) to take a picture of.
    // The zoom is its own scale, which a picture of it leaves out.
    readonly property Item contentLayer: zoomLayer
    // The pictures standing in for the maximized components, in their places (standIns, below). Only for the lens: it
    // takes a picture of them and hides them from the window, so nothing shows behind a maximized one made smaller.
    readonly property Item standInLayer: standIns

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

    // The other component under the pointer while this one is dragged, which it'll be fanned behind if let go now, or
    // null. Only when it's dragged on its own: a whole group moving over one never goes in. Nor when that one's fan
    // would then hold more than maxFanned, counting the ones fanned behind this one, which go with it.
    function mergeTargetFor(frame) {
        if (!dropToFan || dragGroup.length !== 1)
            return null
        for (const other of frames()) {
            if (other === frame || !other.contains(other.mapFromItem(null, frame.dragPoint.x, frame.dragPoint.y)))
                continue
            return fannedBehind(other).length + 1 + fannedBehind(frame).length <= maxFanned ? other : null
        }
        return null
    }

    // Every component, the maximized and fanned ones too
    function allFrames() {
        const out = []
        for (let i = 0; i < frameRepeater.count; i++)
            if (frameRepeater.itemAt(i) !== null)
                out.push(frameRepeater.itemAt(i) as ComponentFrame)
        return out
    }

    // The ones fanned behind this one, the first added first
    function fannedBehind(host) {
        return allFrames().filter(f => f.stackedOn === host.componentId).sort((a, b) => a.stackOrder - b.stackOrder)
    }

    // Puts a component in the fan behind another: it, and the ones fanned behind it
    function fan(frame, target) {
        components.setStackedOn(frame.index, target.componentId)
        arrangeFans()
    }

    // Takes a fanned component out of its fan as it starts being dragged: back to its own size, the spot it was pressed
    // on staying under the pointer. Returns the one it was fanned behind, to go back to if it's let go over others.
    function pullOut(frame) {
        const host = frame.parent as ComponentFrame
        const p = frame.mapFromItem(null, frame.dragPressPoint.x, frame.dragPressPoint.y)
        const at = componentLayer.mapFromItem(null, frame.dragPressPoint.x, frame.dragPressPoint.y)
        components.setStackedOn(frame.index, "", Math.round(at.x - p.x / frame.width * frame.area.width),
                                Math.round(at.y - p.y / frame.height * frame.area.height))
        arrangeFans()
        return host
    }

    // A fanned component clicked: it swaps places with the one it's behind, at its own size, its top-left corner where
    // that one's was. That one goes in the fan, and the groups now in the way are moved aside.
    function bringToFront(frame) {
        const host = frame.parent as ComponentFrame
        if (host === null || swappedBack !== null)
            return
        const starts = new Map(fannedBehind(host).map(f => [f, drawnAt(f)]))
        swapWait.reset()
        swappedBack = host
        components.bringToFront(frame.index)
        arrangeFans(starts)
        makeRoom(frame, host.area)
        // Its fan stays open while the pointer is on it
        if (openFan === host)
            openFan = frame
        if (pointedFan === null)
            fanCloser.restart()
        Qt.callLater(syncGroupNames)
    }

    // Where this one is drawn now, for arrangeFans() to glide it from: its middle on the workspace, and its size
    function drawnAt(frame) {
        return { middle: frame.mapToItem(componentLayer, frame.width / 2, frame.height / 2), width: frame.width, height: frame.height }
    }

    // The one just swapped to the back, until it's put in its fan, a frame or two later: the one that came to the front was
    // inside it, and Qt hangs drawing two items that swapped which is inside which since the last frame
    property ComponentFrame swappedBack: null
    FrameAnimation {
        id: swapWait
        running: workspace.swappedBack !== null
        onTriggered: {
            if (currentFrame < 2)
                return
            const frame = workspace.swappedBack
            workspace.swappedBack = null
            workspace.arrangeFans(new Map([[frame, workspace.drawnAt(frame)]]))
        }
    }

    // Moves the groups this component overlaps, or is less than a gap from, out of its way, after it took the place of one
    // that was at `old`, with the same top-left corner. Each moves as one: right if it was on the right of that one, down
    // if it was under it, so it stays on its side. Then the groups that those are now in the way of, right or down,
    // whichever is shorter, and so on. Each moves once, clear of all that moved before it, so it always ends.
    function makeRoom(frame, old) {
        const g = components.componentGap
        const plain = (a) => Qt.rect(a.x, a.y, a.width, a.height)
        const hits = (a, b) => gapX(a, b) < g && gapY(a, b) < g
        const settled = [plain(frame.area)]
        const waiting = allGroups(frames().filter(f => f !== frame)).map(group => ({ group: group, areas: group.map(f => plain(f.area)) }))
        // These areas moved right, or down, until they're clear of the settled ones: how far that is
        const distance = (areas, right) => {
            let d = 0
            for (let i = 0; i < areas.length * settled.length; ++i) {
                const a = areas[i % areas.length], s = settled[Math.floor(i / areas.length)]
                if (!hits(Qt.rect(a.x + (right ? d : 0), a.y + (right ? 0 : d), a.width, a.height), s))
                    continue
                d = right ? s.x + s.width + g - a.x : s.y + s.height + g - a.y
                // Farther on, it may hit one it was clear of: from the start again
                i = -1
            }
            return d
        }
        components.startChange()
        for (;;) {
            const at = waiting.findIndex(w => w.areas.some(a => settled.some(s => hits(a, s))))
            if (at < 0)
                return
            const next = waiting.splice(at, 1)[0]
            const inWay = next.areas.filter(a => hits(a, settled[0]))
            const wasRight = inWay.length > 0 && inWay.every(a => a.x >= old.x + old.width)
            const wasUnder = inWay.length > 0 && inWay.every(a => a.y >= old.y + old.height)
            const right = distance(next.areas, true), down = distance(next.areas, false)
            const goesRight = wasRight !== wasUnder ? wasRight : right <= down
            const dx = goesRight ? right : 0, dy = goesRight ? 0 : down
            components.moveComponents(next.group.map(f => f.index), dx, dy)
            settled.push(...next.areas.map(a => Qt.rect(a.x + dx, a.y + dy, a.width, a.height)))
        }
    }

    // The component whose fan is open: the ones behind it laid out side by side next to it, while the pointer is on
    // them or between them. Null when none is. It closes a moment after the pointer leaves.
    property ComponentFrame openFan: null
    readonly property ComponentFrame pointedFan: hoverQuiet ? null
        : (allFrames().find(f => f.fanned && f.pointerOver)?.parent as ComponentFrame)
          ?? (openFan !== null && openFan.fanSpaceHovered ? openFan : null)
    onPointedFanChanged: {
        if (pointedFan !== null) {
            fanCloser.stop()
            openFan = pointedFan
        } else {
            fanCloser.restart()
        }
    }
    Timer {
        id: fanCloser
        interval: 200
        onTriggered: workspace.openFan = null
    }

    // The side of this one its fan peeks out of: the top, unless another component is snapped there; then the left,
    // the right or the bottom, the first that's free. The top when none is.
    function fanSideOf(host) {
        const taken = []
        for (const other of frames()) {
            if (other === host || !touching(host.area, other.area))
                continue
            const a = host.area, b = other.area
            taken.push(gapX(a, b) >= gapY(a, b) ? (b.x < a.x ? "left" : "right") : (b.y < a.y ? "top" : "bottom"))
        }
        return ["top", "left", "right", "bottom"].find(side => !taken.includes(side)) ?? "top"
    }

    // Where a fanned component goes, in the one it's behind: smaller than it, keeping its own shape, spread along the
    // side it peeks out of so the fan reaches across 3/4 of that side, each turned a little more than the one before,
    // like cards fanned out in a hand. While its fan is open, straight and side by side instead (openFanPlaces()).
    // A fanned card's size: its own shape, fitted in half the side's length along it and 60% of the component the other
    // way. Smaller the more there are, so each one still shows at least a third of itself past the one after it: n cards
    // are 1 + (n - 1) / 3 cards long across the fan, which reaches across 3/4 of the side. The same open or closed.
    function fanCardSize(host, f) {
        const w = host.area.width, h = host.area.height
        const side = fanSideOf(host)
        const across = side === "top" || side === "bottom"
        const length = across ? w : h
        const most = Math.min(length * 0.5, length * 0.75 / (1 + (fannedBehind(host).length - 1) / 3))
        const aspect = f.area.width / Math.max(1, f.area.height)
        const width = Math.min(across ? most : w * 0.6, (across ? h * 0.6 : most) * aspect)
        return { width: width, height: width / aspect }
    }

    function fanPlace(frame, host = frame.parent as ComponentFrame) {
        const all = host !== null ? fannedBehind(host) : []
        // None, for a moment, as it's swapped with the one it's behind
        if (all.length === 0)
            return { x: 0, y: 0, width: 1, height: 1, angle: 0, z: -1 }
        const i = Math.max(0, all.indexOf(frame))
        const t = all.length > 1 ? i / (all.length - 1) : 0.5
        if (host.fanOpen)
            return Object.assign({ angle: 0, z: -1 + i * 0.01 }, openFanPlaces(host)[i])
        // Its size once it's there, so they go straight to their places while it glides to it
        const w = host.area.width, h = host.area.height
        const side = fanSideOf(host)
        const across = side === "top" || side === "bottom"
        const length = across ? w : h, span = length * 0.75
        const sizeOf = (f) => fanCardSize(host, f)
        const size = sizeOf(frame)
        const alongOf = (s) => across ? s.width : s.height
        // The first card's near edge at the start of the fan, the last one's far edge at its end, the middles of
        // the ones between spread evenly. One on its own sits in the middle.
        const first = alongOf(sizeOf(all[0] ?? frame)), last = alongOf(sizeOf(all[all.length - 1] ?? frame))
        const from = (length - span) / 2 + first / 2, to = (length + span) / 2 - last / 2
        const middle = all.length > 1 ? from + (to - from) * t : length / 2
        // How far it peeks out (never more than half of it), and how far it's turned (degrees)
        const peek = Math.min((across ? h : w) * 0.14, (across ? size.height : size.width) / 2)
        const angle = 4 - 12 * t
        const place = { width: size.width, height: size.height, z: -1 + i * 0.01 }
        switch (side) {
        case "left": return Object.assign(place, { x: -peek, y: middle - size.height / 2, angle: -angle })
        case "right": return Object.assign(place, { x: w + peek - size.width, y: middle - size.height / 2, angle: angle })
        case "bottom": return Object.assign(place, { x: middle - size.width / 2, y: h + peek - size.height, angle: -angle })
        default: return Object.assign(place, { x: middle - size.width / 2, y: -peek, angle: angle })
        }
    }

    // Where the ones fanned behind this one go while its fan is open, in order: in a row along the top or bottom, or a
    // column along the left or right, a gap apart and a gap from it, in the middle of that side. Each keeps the size it
    // has in the closed fan, so the row can be longer than the side.
    function openFanPlaces(host) {
        const w = host.area.width, h = host.area.height, g = components.componentGap
        const side = fanSideOf(host)
        const across = side === "top" || side === "bottom"
        const sizes = fannedBehind(host).map(f => fanCardSize(host, f))
        const total = sizes.reduce((sum, s) => sum + (across ? s.width : s.height), 0) + g * Math.max(0, sizes.length - 1)
        let at = ((across ? w : h) - total) / 2
        return sizes.map(s => {
            const start = at
            at += (across ? s.width : s.height) + g
            switch (side) {
            case "left": return { x: -g - s.width, y: start, width: s.width, height: s.height }
            case "right": return { x: w + g, y: start, width: s.width, height: s.height }
            case "bottom": return { x: start, y: h + g, width: s.width, height: s.height }
            default: return { x: start, y: -g - s.height, width: s.width, height: s.height }
            }
        })
    }

    // The space an open fan is in, from this component's edge to the far side of it, gaps included. It also covers where
    // they peek out while it's closed, so it doesn't close again as they move away from under the pointer.
    function fanSpaceOf(host) {
        const places = openFanPlaces(host)
        if (places.length === 0)
            return Qt.rect(0, 0, 0, 0)
        const w = host.area.width, h = host.area.height
        const side = fanSideOf(host)
        const space = places.map(p => Qt.rect(p.x, p.y, p.width, p.height)).reduce(unite)
        // As far out as a closed one reaches, its turned corners too
        const out = side === "top" || side === "bottom" ? h * 0.14 + w * 0.04 : w * 0.14 + h * 0.04
        switch (side) {
        case "left": return unite(space, Qt.rect(-out, h * 0.1, out, h * 0.8))
        case "right": return unite(space, Qt.rect(w, h * 0.1, out, h * 0.8))
        case "bottom": return unite(space, Qt.rect(w * 0.1, h, w * 0.8, out))
        default: return unite(space, Qt.rect(w * 0.1, -out, w * 0.8, out))
        }
    }

    // Puts each fanned component inside the one it's behind, drawn behind it (fanPlace()), and each one that's no longer
    // fanned back on the workspace. Called whenever which are fanned changes.
    // They go straight there, or glide from where they were drawn: `starts`, drawnAt() for each.
    function arrangeFans(starts = null) {
        // The fanned ones last, as they're placed in the others
        const all = allFrames().sort((a, b) => a.fanned - b.fanned)
        for (const frame of all) {
            if (frame.maximized || frame === swappedBack)
                continue
            const host = frame.fanned ? all.find(f => f.componentId === frame.stackedOn) ?? null : null
            const to = host ?? componentLayer
            if (frame.parent === to)
                continue
            frame.jumping = true
            frame.parent = to
            const start = starts?.get(frame)
            if (start !== undefined) {
                const middle = to.mapFromItem(componentLayer, start.middle.x, start.middle.y)
                frame.width = start.width
                frame.height = start.height
                frame.x = middle.x - start.width / 2
                frame.y = middle.y - start.height / 2
                frame.jumping = false
            }
            if (host !== null) {
                frame.x = Qt.binding(() => workspace.fanPlace(frame).x)
                frame.y = Qt.binding(() => workspace.fanPlace(frame).y)
                frame.width = Qt.binding(() => workspace.fanPlace(frame).width)
                frame.height = Qt.binding(() => workspace.fanPlace(frame).height)
                frame.rotation = Qt.binding(() => workspace.fanPlace(frame).angle)
                frame.fanZ = Qt.binding(() => workspace.fanPlace(frame, host).z)
                // Maximized with it, it's shown there (MaximizedViewItem)
                frame.visible = Qt.binding(() => frame.maximized || !host.maximized)
                frame.glowColor = Qt.binding(() => host.glowColor)
            } else {
                followArea(frame)
                frame.rotation = 0
                frame.visible = true
            }
            frame.jumping = false
        }
    }

    // Where a component is drawn on the workspace, at full size, and how it's turned: its place, or its place in its fan.
    // For one opened from a copy, the copy's.
    function homeOf(opened) {
        const frame = opened.place
        const host = frame.fanned ? allFrames().find(f => f.componentId === frame.stackedOn) ?? null : null
        if (host === null)
            return { area: frame.area, angle: 0 }
        const place = fanPlace(frame, host)
        return { area: Qt.rect(host.area.x + place.x, host.area.y + place.y, place.width, place.height), angle: place.angle }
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

    // While a corner is dragged: move that corner as far as the pointer has moved, at full size.
    // The opposite corner stays where it is.
    function followResize(frame, atLeft, atTop, moved) {
        const sideX = atLeft ? -1 : 1, sideY = atTop ? -1 : 1, start = resizeStart
        let width = start.width + sideX * moved.x / zoom, height = start.height + sideY * moved.y / zoom
        // A real app has a smallest size (AppSnapshotItem): it stops at the shapes the app still fits in when it's open.
        // The side being made longer stops first, then the one being made shorter.
        const smallest = frame.loadedItem?.smallest
        if (smallest?.width > 0) {
            const shapes = MaximizedSize.shapesFor(Window.width, Window.height, smallest)
            width = Math.max(1, width)
            height = Math.max(1, height)
            if (width / height < shapes.from) {
                height = Math.min(height, Math.max(start.height, width / shapes.from))
                width = Math.max(width, height * shapes.from)
            } else if (width / height > shapes.to) {
                width = Math.min(width, Math.max(start.width, height * shapes.to))
                height = Math.max(height, width / shapes.to)
            }
        }
        components.resizeComponent(frame.index, atLeft, atTop, Math.round(sideX * (width - start.width)),
                                   Math.round(sideY * (height - start.height)))
    }
    // How big the one being resized was when that started
    property size resizeStart

    // The space between two rectangles across, and up and down. Below 0 when they overlap that way, by that much.
    function gapX(a, b) {
        return Math.max(a.x - (b.x + b.width), b.x - (a.x + a.width))
    }
    function gapY(a, b) {
        return Math.max(a.y - (b.y + b.height), b.y - (a.y + a.height))
    }

    // Joined, like the prototype's "attached": one gap apart one way (the space the model keeps between components),
    // and side by side the other way, sharing more than 8 pixels of that side, not just meeting at a corner
    function touching(a, b) {
        const x = gapX(a, b), y = gapY(a, b)
        return Math.max(x, y) <= components.componentGap + 1 && Math.min(x, y) < -8
    }

    // The smallest rectangle holding both
    function unite(a, b) {
        const left = Math.min(a.x, b.x), top = Math.min(a.y, b.y)
        return Qt.rect(left, top, Math.max(a.x + a.width, b.x + b.width) - left, Math.max(a.y + a.height, b.y + b.height) - top)
    }

    // A group is a component and everything joined to it (touching()), and everything joined to those, and so on.
    // This component and every component in its group: among those on the workspace, or those given (`all`)
    // A fanned one is in no group: it's on its own. So is every one without `grouped`.
    function groupOf(frame, all = frames(), grouped = grouping) {
        const group = [frame]
        if (frame.fanned || !grouped)
            return group
        // The list grows while it's walked, so the ones joined to newly added ones are found too
        for (let i = 0; i < group.length; ++i)
            for (const other of all)
                if (!group.includes(other) && touching(group[i].area, other.area))
                    group.push(other)
        return group
    }

    // Every group on the workspace, each a list of its components. A component on its own is a group of one.
    // Among those on the workspace, or those given (`all`).
    function allGroups(all = frames(), grouped = grouping) {
        const groups = []
        const done = []
        for (const frame of all) {
            if (done.includes(frame))
                continue
            const group = groupOf(frame, all, grouped)
            groups.push(group)
            done.push(...group)
        }
        return groups
    }

    // Which were in front of a fan when the fans were last spread out (spreadFans()), by id: { cards: the ids of the ones
    // fanned behind it, from, to: where it was before, and where it was moved to, out of the others' way }
    property var spreadFronts: new Map()
    // True for a moment while the fans spread out or fold up: the components glide as long as the zoom takes
    property bool refolding: false

    // Going to full size: the ones in each fan come out and are snapped round the one in front (spreadPlaces()), as a
    // group. The fan nearest this spot on the workspace stays where it is, and the others move out of its way.
    function spreadFans(spot) {
        const at = Qt.rect(spot.x, spot.y, 0, 0)
        const away = (f) => Math.hypot(Math.max(0, gapX(at, f.area)), Math.max(0, gapY(at, f.area)))
        const starts = new Map(allFrames().filter(f => f.fanned).map(f => [f, drawnAt(f)]))
        const settled = []
        const fronts = new Map()
        refolding = true
        openFan = null
        for (const front of frames().sort((a, b) => away(a) - away(b))) {
            const cards = fannedBehind(front)
            const places = spreadPlaces(front, cards)
            const by = pushOff(places, settled)
            const from = Qt.point(front.area.x, front.area.y)
            fronts.set(front.componentId, { cards: cards.map(f => f.componentId), from: from, to: Qt.point(from.x + by.x, from.y + by.y) })
            cards.forEach((f, i) => components.setStackedOn(f.index, "", places[i + 1].x + by.x, places[i + 1].y + by.y))
            components.startChange()
            components.moveComponents([front.index], by.x, by.y)
            settled.push(...places.map(a => Qt.rect(a.x + by.x, a.y + by.y, a.width, a.height)))
        }
        spreadFronts = fronts
        grouping = true
        arrangeFans(starts)
        refolding = false
        Qt.callLater(syncGroupNames)
    }

    // Where a component and the ones fanned behind it go as a group, in that order. Each goes where it was the last time
    // they were one, if it still fits there. The others are snapped to those, a corner lined up, where the group stays
    // the most compact. Not where they'd join the ones in `avoid`, when given; with no room left, where it is.
    function spreadPlaces(front, cards, avoid = []) {
        const g = components.componentGap
        const placed = [Qt.rect(front.area.x, front.area.y, front.area.width, front.area.height)]
        const places = new Map()
        const put = (f, x, y) => {
            const place = Qt.rect(x, y, f.area.width, f.area.height)
            placed.push(place)
            places.set(f, place)
        }
        const fits = (a) => placed.every(p => gapX(a, p) >= g || gapY(a, p) >= g)
        for (;;) {
            const next = cards.find(f => !places.has(f) && fits(f.area) && placed.some(p => touching(f.area, p)))
            if (next === undefined)
                break
            put(next, next.area.x, next.area.y)
        }
        for (const f of cards.filter(f => !places.has(f))) {
            const w = f.area.width, h = f.area.height
            const whole = placed.reduce(unite)
            let best = null, bestSize = Infinity
            for (const p of placed) {
                const left = p.x - g - w, right = p.x + p.width + g, above = p.y - g - h, under = p.y + p.height + g
                const endX = p.x + p.width - w, endY = p.y + p.height - h
                for (const [x, y] of [[right, p.y], [right, endY], [p.x, under], [endX, under],
                                      [left, p.y], [left, endY], [p.x, above], [endX, above]]) {
                    const all = unite(whole, Qt.rect(x, y, w, h))
                    const size = all.width * all.width + all.height * all.height
                    if (size < bestSize && fits(Qt.rect(x, y, w, h))
                        && avoid.every(a => Math.max(gapX(a, Qt.rect(x, y, w, h)), gapY(a, Qt.rect(x, y, w, h))) >= g + 2)) {
                        best = [x, y]
                        bestSize = size
                    }
                }
            }
            put(f, best?.[0] ?? f.area.x, best?.[1] ?? f.area.y)
        }
        return [placed[0]].concat(cards.map(f => places.get(f)))
    }

    // How far these areas have to move together, the shortest way right, left, down or up, to not overlap the settled
    // ones or join their groups. Not at all if they don't.
    function pushOff(areas, settled) {
        const joined = components.componentGap + 2, apart = 48
        let best = null
        for (const [dx, dy] of [[1, 0], [-1, 0], [0, 1], [0, -1]]) {
            let d = 0
            // Farther on, they may hit one they were clear of: again, until they hit none
            for (let hit = true; hit;) {
                hit = false
                for (const a of areas)
                    for (const s of settled) {
                        const now = Qt.rect(a.x + dx * d, a.y + dy * d, a.width, a.height)
                        if (gapX(now, s) >= joined || gapY(now, s) >= joined)
                            continue
                        d = apart + (dx > 0 ? s.x + s.width - a.x : dx < 0 ? a.x + a.width - s.x
                                   : dy > 0 ? s.y + s.height - a.y : a.y + a.height - s.y)
                        hit = true
                    }
            }
            if (best === null || d < best.d)
                best = { d: d, x: dx * d, y: dy * d }
        }
        return Qt.point(best.x, best.y)
    }

    // A group in the order it's fanned: the one that goes in front, then the others. In front is the one that was before,
    // if most of its fan is still with it, else the biggest.
    function fanOrder(group) {
        const size = (f) => f.area.width * f.area.height
        const asRead = (a, b) => a.area.y - b.area.y || a.area.x - b.area.x
        const kept = (f) => {
            const cards = spreadFronts.get(f.componentId)?.cards ?? []
            return group.filter(other => cards.includes(other.componentId)).length
        }
        const front = group.slice().sort((a, b) => kept(b) - kept(a) || size(b) - size(a) || asRead(a, b))[0]
        return [front].concat(group.filter(f => f !== front).sort((a, b) => a.stackOrder - b.stackOrder || asRead(a, b)))
    }

    // What's maximized with this component, it included, in order: its group at full size, its fan at half size
    function shownWith(frame) {
        return grouping ? fanOrder(groupOf(frame)) : [frame].concat(fannedBehind(frame))
    }

    // Going to half size: each group is fanned behind one of it (fanOrder()). A group too big for one fan (maxFanned) becomes a few.
    function foldGroups() {
        const starts = new Map(frames().map(f => [f, drawnAt(f)]))
        const fronts = []
        const all = allGroups(frames(), true)
        refolding = true
        grouping = false
        for (const group of all) {
            for (const [i, f] of fanOrder(group).entries()) {
                if (i % (maxFanned + 1) === 0)
                    fronts.push(f)
                else
                    components.setStackedOn(f.index, fronts[fronts.length - 1].componentId)
            }
        }
        // The ones moved out of the way as the fans spread out, and not moved since, go back, if there's room for all
        const g = components.componentGap
        const back = fronts.map(f => {
            const was = spreadFronts.get(f.componentId)
            const still = was !== undefined && was.to.x === f.area.x && was.to.y === f.area.y
            return Qt.rect(still ? was.from.x : f.area.x, still ? was.from.y : f.area.y, f.area.width, f.area.height)
        })
        if (back.every((a, i) => back.every((b, j) => i === j || gapX(a, b) >= g || gapY(a, b) >= g))) {
            const by = fronts.map((f, i) => Qt.point(back[i].x - f.area.x, back[i].y - f.area.y))
            components.startChange()
            fronts.forEach((f, i) => components.moveComponents([f.index], by[i].x, by[i].y))
        }
        arrangeFans(starts)
        refolding = false
    }

    // Every group, a component on its own included. Updates by itself whenever a component is added, removed,
    // moved or resized, as it reads them all.
    readonly property var groups: allGroups()
    // True while hovering a component doesn't wake its glow: while something is dragged, or the workspace is zooming
    // (ComponentFrame.qml hoverAllowed), like the prototype's, or a component is maximized in front of it
    readonly property bool hoverQuiet: movingFrame !== null || fitGlide.running || maximizedFrames.length > 0

    // The same, the maximized ones counted in their places, for the groups' glow colours: a group keeps its colour
    // while one of it is maximized
    readonly property var glowGroups: allGroups(frames().concat(Array.from(maximizedFrames)))

    // What a component is called: the name typed for it, else what its item calls itself (a web page's title, an
    // app's name), else its file's name (the first, for a grid), else a web page's site until its title has loaded,
    // else the first line of its text (a note). Empty when it has none yet, like an empty drop zone.
    function componentTitle(frame) {
        if (frame.customName !== "")
            return frame.customName
        if (frame.item === "CopyItem")
            return frame.original !== null ? componentTitle(frame.original) : ""
        if (frame.title !== "")
            return frame.title
        if (frame.file !== "")
            return decodeURIComponent(frame.file.split("\n")[0].split("/").pop()).replace(/\.[^.]+$/, "")
        if (frame.item === "WebViewItem") {
            const site = frame.text.match(/^\w+:\/\/([^\/?#]+)/)
            return site ? site[1].replace(/^www\./, "") : frame.text
        }
        // The first line that has something
        return plainText(frame.text).split("\n").map(line => line.trim()).find(line => line !== "") ?? ""
    }
    // A note's rich text without its formatting: its head and styles left out, then the tags
    function plainText(text) {
        return text.replace(/<head>[\s\S]*?<\/head>/i, "").replace(/<br\s*\/?>|<\/p>/gi, "\n")
                   .replace(/<[^>]*>/g, "").replace(/&nbsp;/g, " ").replace(/&lt;/g, "<")
                   .replace(/&gt;/g, ">").replace(/&quot;/g, "\"").replace(/&#39;/g, "'").replace(/&amp;/g, "&")
    }

    // What each kind of component can be found by, besides its name (findComponents())
    readonly property var kindWords: ({
        TextFieldItem: ["notes"], WebViewItem: ["web pages", "websites", "pages"], ImageItem: ["images", "pictures", "photos"],
        GridItem: ["images", "pictures", "photos"], VideoItem: ["videos"], PDFItem: ["pdfs", "documents"], AppSnapshotItem: ["apps"]
    })
    // The components that match what's typed in the bar at the bottom (SearchBarItem), four at most, as things to pick like
    // addActions: each with its name, its own icon if it has one (`picture`), and itself (`frame`). The best first: the
    // name begins with it, a word in the name does, its kind does, then it's in a note's text or a web page's address.
    // Of those, the newest first. Not the ones shown maximized already.
    function findComponents(typed) {
        const words = typed.trim().toLowerCase()
        if (words.length < 2)
            return []
        const score = (frame) => {
            const name = componentTitle(frame).toLowerCase()
            if (frame.maximized || !(frame.item in kindWords) || name === "")
                return 0
            if (name.startsWith(words))
                return 4
            if (name.includes(" " + words))
                return 3
            if (kindWords[frame.item].some(kind => kind.startsWith(words)))
                return 2
            const inside = frame.item === "TextFieldItem" ? plainText(frame.text) : frame.item === "WebViewItem" ? frame.text : ""
            return words.length > 2 && inside.toLowerCase().includes(words) ? 1 : 0
        }
        return allFrames().map(frame => ({ frame: frame, score: score(frame) })).filter(found => found.score > 0)
            .sort((a, b) => b.score - a.score || b.frame.index - a.frame.index).slice(0, 4)
            .map(found => ({ frame: found.frame, title: componentTitle(found.frame), item: found.frame.item,
                             picture: (found.frame.loadedItem?.ownIcon ?? "").toString() }))
    }

    // Words too common to say what a group is about
    readonly property var fillerWords: ["the", "and", "are", "for", "from", "how", "this", "that", "with", "your", "you",
        "new", "home", "page", "official", "site", "welcome", "com", "www", "note", "notes", "image", "images", "picture",
        "pictures", "video", "videos", "untitled", "google", "search", "maps", "claude", "web", "app", "pdf"]

    // A short title, at most 28 letters, made at once from the titles of what's in a group, like the prototype's:
    // with one title, that one. With a word at least half of them share, that word. Else the two shortest, "A & B",
    // or just the shortest when both don't fit. A title loses what comes after a " | ", " – " or " - " (a site's name).
    function autoTitle(titles) {
        const most = 28
        const plain = (t) => t.replace(/[“”"«»]/g, "").replace(/\s*[|·•—–].*$|\s+-\s+.*$/, "").replace(/\s+/g, " ").trim()
        const cut = (t, n) => {
            if (t.length <= n)
                return t
            const space = t.slice(0, n + 1).lastIndexOf(" ")
            return (space > n * 0.5 ? t.slice(0, space) : t.slice(0, n)).replace(/[\s,&-]+$/, "")
        }
        const words = (t) => (t.toLowerCase().match(/[a-z0-9\u00c0-\u024f]{3,}/g) ?? []).filter(w => !fillerWords.includes(w))

        const all = [...new Set(titles.map(plain).filter(t => t !== ""))]
        if (all.length === 0)
            return ""
        if (all.length === 1)
            return cut(all[0], most)

        const count = {}
        for (const t of all)
            for (const w of new Set(words(t)))
                count[w] = (count[w] ?? 0) + 1
        const shared = Object.keys(count).sort((a, b) => count[b] - count[a] || b.length - a.length)[0]
        if (shared !== undefined && count[shared] >= Math.max(2, all.length / 2))
            return cut(shared[0].toUpperCase() + shared.slice(1), most)

        const meaningful = all.filter(t => words(t).length > 0)
        const shortest = (meaningful.length > 0 ? meaningful : all).sort((a, b) => a.length - b.length)
        const first = cut(shortest[0], Math.floor(most * 0.6))
        const second = shortest.length > 1 ? cut(shortest[1], most - first.length - 3) : ""
        return second !== "" && first.length + second.length + 3 <= most ? first + " & " + second : first
    }

    // The name typed for this group, from these (components.groupNames), or null: of the names given to at least two
    // of its components, the one the biggest share of whose components are in it, then the one with the most in it
    function groupNameOf(group, entries) {
        const ids = group.map(f => f.componentId)
        let best = null
        for (const entry of entries) {
            const inIt = entry.ids.filter(id => ids.includes(id)).length
            const share = inIt / entry.ids.length
            if (inIt >= 2 && (best === null || share > best.share || (share === best.share && inIt > best.inIt)))
                best = { entry: entry, share: share, inIt: inIt }
        }
        return best !== null ? best.entry : null
    }

    // A group's title: the name typed for it, else made from the titles of what's in it.
    // For one on its own, its own title (with the name typed for it), shortened.
    function titleOf(group) {
        const named = group.length > 1 ? groupNameOf(group, components.groupNames) : null
        return named !== null ? named.name : autoTitle(group.map(componentTitle))
    }

    // Gives a group the name typed for it, in place of the one it had. Empty: none, so its title is made again.
    function nameGroup(group, name) {
        const entries = components.groupNames
        const had = groupNameOf(group, entries)
        const names = entries.filter(e => e !== had)
        if (name.trim() !== "")
            names.push({ name: name.trim(), ids: group.map(f => f.componentId) })
        components.groupNames = names
    }

    // Keeps the names typed for groups with their groups, after anything that can change which components are
    // together (a drop, a component taken away, two merged in a grid): a name goes on meaning the group it names
    // now, those that joined it included and those that left not. A name whose group was merged with another named
    // one is kept as it was, to name its part again once they're apart. Once no two of a name's components are
    // together any more, the group is gone, and so is its name.
    function syncGroupNames() {
        // At half size, the names are kept for when the groups are back
        if (!grouping)
            return
        const entries = components.groupNames
        if (entries.length === 0)
            return
        const groups = allGroups().filter(g => g.length > 1)
        const names = []
        const used = []
        for (const group of groups) {
            const entry = groupNameOf(group, entries)
            if (entry === null || used.includes(entry))
                continue
            used.push(entry)
            names.push({ name: entry.name, ids: group.map(f => f.componentId) })
        }
        for (const entry of entries) {
            if (!used.includes(entry) && groups.some(g => g.filter(f => entry.ids.includes(f.componentId)).length >= 2))
                names.push(entry)
        }
        if (JSON.stringify(names) !== JSON.stringify(entries))
            components.groupNames = names
    }

    // One step in or out around the spot under the fingers (in window coordinates): to full size, or to half size.
    // Nothing when it's already there.
    function stepZoom(inward, inWindow) {
        if (onlyZoomedOut || movingFrame !== null)
            return
        // Where the view is, or is gliding to
        const now = fitGlide.running ? zoomGlide.to : zoom
        const level = inward ? 1 : zoomedOut
        if (level === now)
            return
        // The spot stays under the fingers, except where that would show past the edges of the space
        const spot = Qt.point((contentX + inWindow.x) / zoom, (contentY + inWindow.y) / zoom)
        // The space changes with the components, which can scroll the view: put it back, to glide from there
        const view = Qt.point(contentX, contentY)
        if (inward)
            spreadFans(spot)
        else
            foldGroups()
        contentX = view.x
        contentY = view.y
        const scroll = (at, before, after, size) => Math.max(-before * level, Math.min(at, after * level - size))
        const x = scroll(spot.x * level - inWindow.x, spaceLeft, spaceRight, width)
        const y = scroll(spot.y * level - inWindow.y, spaceTop, spaceBottom, height)
        fitRect(Qt.rect(spot.x, spot.y, 0, 0), level, Qt.point(spot.x * level - x, spot.y * level - y))
    }

    // Glides to this zoom level with this rectangle's (at full size) middle at `inWindow`: in the middle of the window
    // when not given. The rectangle's middle starts where it's drawn now and slides there while the zoom changes.
    // In 0.3 seconds, slowing down to the end; or as long as `duration` (milliseconds) along `curve`, a Bézier curve
    // like [0.55, 0, 0.3, 1], when given (MaximizedViewItem switchTo(), the prototype's camera flight).
    function fitRect(r, level, inWindow, duration, curve) {
        fitGlide.stop()
        for (const glide of [zoomGlide, spotGlide]) {
            glide.duration = duration ?? 300
            if (curve === undefined) {
                glide.easing.type = Easing.OutCubic
            } else {
                glide.easing.type = Easing.BezierSpline
                glide.easing.bezierCurve = curve.concat([1, 1])
            }
        }
        zoomSpot = Qt.point(r.x + r.width / 2, r.y + r.height / 2)
        zoomSpotInWindow = Qt.point(zoomSpot.x * zoom - contentX, zoomSpot.y * zoom - contentY)
        zoomGlide.to = level
        spotGlide.to = inWindow ?? Qt.point(width / 2, height / 2)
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

    // Pinching the trackpad: apart steps in, together steps out, around the fingers, after a small pinch (10%).
    // Turning back steps the other way after a small pinch again.
    PinchHandler {
        target: null
        // Not the mouse: the first click after a pinch would wake it, with a scale that makes no sense
        acceptedDevices: PointerDevice.TouchPad | PointerDevice.TouchScreen
        // How far the pinch was at its last step (1 before any), and which way that went: 1 in, -1 out, 0 before any
        property real stepScale: 1
        property int lastStep: 0
        onActiveChanged: {
            stepScale = 1
            lastStep = 0
        }
        onActiveScaleChanged: {
            const moved = Math.log(activeScale / stepScale)
            const step = Math.sign(moved)
            // Still going the same way: turning back counts from the farthest it went
            if (step === lastStep) {
                stepScale = activeScale
                return
            }
            // Written this way round so a scale that makes no sense (NaN here) does nothing
            if (!(Math.abs(moved) >= 0.1))
                return
            const inWindow = workspace.mapFromItem(null, centroid.scenePosition.x, centroid.scenePosition.y)
            workspace.stepZoom(step > 0, inWindow)
            stepScale = activeScale
            lastStep = step
        }
    }

    // Scrolls over the space, at the zoom it's drawn at. The margins reach the space before (0, 0).
    leftMargin: spaceLeft * zoom
    topMargin: spaceTop * zoom
    contentWidth: spaceRight * zoom
    contentHeight: spaceBottom * zoom
    // Start with the first components near the top-left, the empty space before them scrolled out of view, except room
    // for the tab shown above them while they're hovered (ComponentFrame hoverBar)
    // The saved components arrive a moment after start (SaveManager reads them in the background), so do it again then
    function showFirstComponents() {
        contentX = components.bounds.x * zoom - 16
        contentY = components.bounds.y * zoom - 46
    }
    Component.onCompleted: showFirstComponents()
    Connections {
        target: SaveManager
        function onLoadedChanged() {
            // Saved at half size, with its fans: it starts at full size
            if (workspace.grouping && workspace.allFrames().some(f => f.fanned))
                workspace.spreadFans(Qt.point(workspace.components.bounds.x, workspace.components.bounds.y))
            workspace.showFirstComponents()
        }
    }
    flickableDirection: Flickable.HorizontalAndVerticalFlick
    boundsBehavior: Flickable.StopAtBounds
    clip: true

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

    // Gives a component this shape (width divided by height), keeping about the same size: the same area, and the
    // same top-left corner. Components in the way are pushed aside, and its group stays together. (Its margins and top bar
    // are shrunk with what's inside it, ComponentFrame, so the shape of what's inside, like an app's picture, is close
    // enough to its own.)
    function reshape(frame, aspect) {
        const size = frame.area.width * frame.area.height
        const width = Math.round(Math.sqrt(size * aspect))
        const height = Math.round(Math.sqrt(size / aspect))
        const all = allFrames().filter(f => !f.fanned), group = groupOf(frame, all)
        components.startChange()
        components.resizeComponent(frame.index, false, false, width - frame.area.width, height - frame.area.height)
        // Smaller on a side, it may have come apart from its group: those are snapped to it again
        for (const other of group) {
            const joined = groupOf(frame, all)
            if (!joined.includes(other))
                join(other, joined)
        }
    }

    // Where a component's place on the workspace is on screen, in `item`'s coordinates: smaller when zoomed out
    function areaIn(frame, item) {
        const topLeft = componentLayer.mapToItem(item, frame.area.x, frame.area.y)
        const bottomRight = componentLayer.mapToItem(item, frame.area.x + frame.area.width, frame.area.y + frame.area.height)
        return Qt.rect(topLeft.x, topLeft.y, bottomRight.x - topLeft.x, bottomRight.y - topLeft.y)
    }

    // Makes a component follow its place in the model again, after it was dragged or shown maximized
    function followArea(frame) {
        frame.x = Qt.binding(() => frame.area.x + frame.glideX)
        frame.y = Qt.binding(() => frame.area.y + frame.glideY)
        frame.width = Qt.binding(() => frame.area.width)
        frame.height = Qt.binding(() => frame.area.height)
    }

    // The components on the workspace. A maximized one isn't: it's in MaximizedViewItem. Nor a fanned one.
    function frames() {
        return componentLayer.children.filter(child => (child as ComponentFrame) !== null && !child.fanned)
    }

    // What can be added from what's typed, on an empty spot (EmptySpacePromptItem) or in the bar (SearchBarItem): each
    // one's button, the item the new component holds, and for those that use what was typed, the text that item starts with
    // (`start`). With `asks`, what was typed is also asked to the AI, and its answer goes under it.
    readonly property var addActions: [
        // A note with the question in bold
        { icon: "✨", title: "Ask AI", item: "TextFieldItem", start: (typed) => "<b>" + escaped(typed.trim()) + "</b>", asks: true },
        // Searching for what was typed, or opening it if it's an address
        { icon: "🔍", title: "Web search", item: "WebViewItem", start: (typed) => typed },
        { icon: "📝", title: "New note", item: "TextFieldItem", start: (typed) => escaped(typed) },
        // A spot to drop an image, video or PDF onto
        { icon: "🖼️", title: "Image or video", item: "DropZoneItem" },
        // A picture of an open app's window, once one is chosen
        { icon: "🧩", title: "App", item: "AppSnapshotItem" }
    ]
    // The same for one of the windows open on this Mac (AppWindows openWindows()), with its app's icon (`picture`): the
    // component starts with that window chosen, as it's saved (AppSnapshotItem text)
    function windowAction(window) {
        return { picture: window.icon, title: window.title, item: "AppSnapshotItem",
                 start: () => JSON.stringify({ pid: window.pid, id: window.windowId, app: window.app }) }
    }

    // Notes hold rich text, so what was typed is escaped to stay exactly as it is
    function escaped(text) {
        return text.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/\n/g, "<br>")
    }

    // Does one of addActions with what was typed, at this spot or the nearest free one to it. Returns the new component's
    // frame, or null if nothing was added: the spot is on a component, or there's no question to ask.
    // `context`: what the question is about, if anything (AIClient.h)
    function add(action, typed, x, y, context = {}) {
        const question = typed.trim()
        if (action.asks && question === "" || !components.addComponent(action.item, "", x, y, action.start?.(typed) ?? ""))
            return null
        const frame = newestFrame()
        if (action.asks)
            answerMaker.createObject(workspace, { noteId: frame.componentId }).ask(question, context)
        return frame
    }

    // The same, but when this spot is on a component, in a row to the right of it. The maximized ones count too: their
    // places on the workspace are kept for them.
    function addInRow(action, typed, x, y, context) {
        const placed = allFrames().filter(f => !f.fanned)
        let under
        while (under = placed.find(f => x >= f.area.x && x < f.area.x + f.area.width && y >= f.area.y && y < f.area.y + f.area.height)) {
            x = under.area.x + under.area.width + components.componentGap
            y = under.area.y
        }
        return add(action, typed, x, y, context)
    }

    // The same, in the middle of the view, and the view glides to it
    function addInView(action, typed) {
        const spot = componentLayer.mapFromItem(workspace, width / 2, height / 2)
        const frame = addInRow(action, typed, Math.round(spot.x), Math.round(spot.y))
        if (frame !== null)
            fitRect(frame.area, fitGlide.running ? zoomGlide.to : zoom)
        return frame
    }

    // What's in the group (at full size) or fan (at half size) of one shown maximized: the one in front of the fan first
    function membersWith(shown) {
        const host = allFrames().find(f => f.componentId === shown.place.stackedOn) ?? shown.place
        return grouping ? groupOf(host, allFrames().filter(f => !f.fanned)) : [host].concat(fannedBehind(host))
    }
    // Puts a component just added in there with them (`members`): snapped to the group, clear of the others; or in the fan,
    // unless that's full
    function join(added, members) {
        if (!grouping) {
            if (members.length <= maxFanned)
                fan(added, members[0])
            return
        }
        const others = allFrames().filter(f => !f.fanned && f !== added && !members.includes(f)).map(f => f.area)
        const place = spreadPlaces(members[0], members.slice(1).concat([added]), others).pop()
        components.startChange()
        components.moveComponents([added.index], place.x - added.area.x, place.y - added.area.y)
        Qt.callLater(syncGroupNames)
    }

    // Puts a copy (CopyItem) of a component in the group or fan of one shown maximized (`shown`), and returns the copy, to
    // show it from. If the component or a copy of it is in there already, returns that; if the fan is full, the component
    // itself, not added to it.
    function copyInto(frame, shown) {
        const members = membersWith(shown)
        const there = members.find(f => f === frame || f.original === frame)
        if (there)
            return there
        // Added past the right edge of everything, where it can take the size of the one it's a copy of, then moved
        if (!grouping && members.length > maxFanned || !components.addComponent("CopyItem", "", components.bounds.x + components.bounds.width
                                                                   + components.componentGap, components.bounds.y, frame.componentId))
            return frame
        const copy = newestFrame()
        components.startChange()
        components.resizeComponent(copy.index, false, false, frame.area.width - copy.area.width, frame.area.height - copy.area.height)
        join(copy, members)
        return copy
    }

    // The component added last: its frame is the last one. Its item is already loaded (ComponentFrame loadedItem).
    function newestFrame() {
        return frameRepeater.itemAt(frameRepeater.count - 1) as ComponentFrame
    }

    // Does one of addActions (see add()) from a component: the new one goes in its group (at full size) or fan (at half
    // size). Everything a component opens or that's asked about it is added with this. Returns the new one's frame, or
    // null if nothing was added.
    function addBeside(frame, action, typed = "", context) {
        const members = membersWith(frame), area = frame.place.area
        const added = addInRow(action, typed, area.x, area.y, context)
        if (added !== null)
            join(added, members)
        return added
    }

    // Deletes a component. For one opened from a copy, only the copy: it goes back to its own place. One with copies goes
    // to the place of one of them instead (WorkspaceModel removeComponent()).
    function remove(opened) {
        const frame = opened.place, wasMaximized = opened.maximized
        if (wasMaximized)
            takeBack(opened)
        for (let i = 0; i < frameRepeater.count; i++) {
            if (frameRepeater.itemAt(i) !== frame)
                continue
            // Maximized with the ones fanned behind it: the first of them takes its place, so they stay a fan
            const next = wasMaximized ? fannedBehind(frame)[0] : undefined
            if (next !== undefined) {
                const old = Qt.rect(frame.area.x, frame.area.y, frame.area.width, frame.area.height)
                components.bringToFront(next.index)
                makeRoom(next, old)
            }
            Qt.callLater(workspace.syncGroupNames)
            components.removeComponent(i)
            return
        }
    }

    // Puts a component back on the workspace, after MaximizedViewItem showed it maximized
    function takeBack(frame) {
        frame.parent = componentLayer
        followArea(frame)
        frame.maximized = false
        frame.openedFrom = null
        frame.betweenFan = false
        frame.opacity = 1
        // Into its fan again; or out of one it was in, if it took the place of the one it was behind meanwhile
        if (frame.fanned) {
            arrangeFans()
        } else {
            frame.visible = true
            frame.rotation = 0
        }
    }

    // Everything in the workspace, drawn at the zoom. Inside it, positions are at full size.
    Item {
        id: zoomLayer
        scale: workspace.zoom
        transformOrigin: Item.TopLeft
        // Reaching to the far edges of the space, from (0, 0). Nothing in it depends on this: everything in it is placed
        // by its own position, and the zoom is from the top left. It's only so the lens (LensItem.qml) can take a
        // picture of it: Qt takes none of an item with no size.
        width: Math.max(1, workspace.areaX + workspace.areaWidth)
        height: Math.max(1, workspace.areaY + workspace.areaHeight)

        // Everything under the components. As one, so the glass of the buttons above a component can bend it
        // (ComponentFrame.qml surfaceLayer). As big as the zoom layer: Qt takes no picture of an item with no size.
        Item {
            id: surface
            width: zoomLayer.width
            height: zoomLayer.height

            // The background, drawn behind everything: the prototype's cool light grey (style.css --base)
            Rectangle {
                x: workspace.areaX
                y: workspace.areaY
                width: workspace.areaWidth
                height: workspace.areaHeight
                color: "#ebeef0"
            }

            // The glows under the components (ComponentFrame.qml): on the surface, under all of them, so no component's glow
            // covers a neighbour. Each component puts its own here.
            Item {
                id: glows

                // Each group's glow colour, given to each of its components: like the prototype's (renderer.js toneOf()),
                // the colour the group shows the most of, as a glow (ComponentColors glowOf()). Here, the tab colour
                // (ComponentFrame tabColor) its components have the most of, by area: white only when none has a colour.
                // Worked out again whenever the groups change, or a component's colour does.
                Repeater {
                    model: workspace.glowGroups
                    Item {
                        id: glowGroup
                        required property var modelData
                        readonly property color glowColor: {
                            let best = ComponentColors.white
                            let bestArea = 0
                            const areas = {}
                            for (const frame of modelData) {
                                if (Qt.colorEqual(frame.tabColor, ComponentColors.white))
                                    continue
                                const key = frame.tabColor.toString()
                                areas[key] = (areas[key] ?? 0) + frame.area.width * frame.area.height
                                if (areas[key] > bestArea) {
                                    bestArea = areas[key]
                                    best = frame.tabColor
                                }
                            }
                            return ComponentColors.glowOf(best)
                        }
                        function giveColor() {
                            for (const frame of modelData)
                                frame.glowColor = glowColor
                        }
                        onGlowColorChanged: giveColor()
                        Component.onCompleted: giveColor()
                    }
                }
            }

            // The black shadows under the components as they lift (ComponentFrame.qml): above the glows, under all the
            // components, so no component's shadow covers a neighbour. Each component puts its own here.
            Item {
                id: shadows
            }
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

        // Clicking an empty spot steps out to half size, around the pointer. Right-clicking one adds a prompt there to
        // start typing in; the next click only leaves that, or the bar at the bottom.
        MouseArea {
            id: clickArea
            x: workspace.areaX
            y: workspace.areaY
            width: workspace.areaWidth
            height: workspace.areaHeight
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            onClicked: (mouse) => {
                const spot = clickArea.mapToItem(componentLayer, mouse.x, mouse.y)
                if (componentLayer.childAt(spot.x, spot.y) !== null)
                    return
                if (mouse.button === Qt.LeftButton) {
                    if (workspace.barTyping || promptLayer.children.some(prompt => prompt.textField?.activeFocus))
                        clickArea.forceActiveFocus()
                    else
                        workspace.stepZoom(false, clickArea.mapToItem(workspace, mouse.x, mouse.y))
                    return
                }
                const prompt = promptMaker.createObject(promptLayer, { x: spot.x, y: spot.y }) as EmptySpacePromptItem
                // Put the line being typed on the spot that was clicked
                prompt.y -= prompt.textField.height / 2
                prompt.textField.forceActiveFocus()
            }
            // Turning the mouse wheel, anywhere, as components pass it on: up steps in, down steps out, around the
            // pointer (stepZoom()). Turns while it's still gliding are ignored, so one flick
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
                actions: workspace.addActions
                // It's added where the prompt is, and the prompt goes away
                onPicked: (action, typed) => {
                    if (workspace.add(action, typed, prompt.x, prompt.y) !== null)
                        prompt.destroy()
                }
            }
        }

        // Asks the AI one question, and adds its answer (or why there's none) to the end of the note with this id, unless
        // that has been deleted meanwhile. One is made for each question, so several can be waiting at once, and goes away after.
        Component {
            id: answerMaker
            AIClient {
                id: client
                required property string noteId
                formatted: true
                function addAnswer(text) {
                    const note = workspace.allFrames().find(f => f.componentId === noteId)
                    if (note) {
                        TextFormatter.addAnswer(note.loadedItem.editor.textDocument, text)
                        NoteImages.keepCopies(note.loadedItem.editor.textDocument)
                    }
                    client.destroy()
                }
                onReplyReady: (text) => addAnswer(text)
                onFailed: (error) => addAnswer(error)
            }
        }

        // Each group's title above it. No box around a group: like the prototype, its members' glows will show they
        // belong together. Clicking a title edits it (in front of clickArea, so it doesn't zoom out).
        // In front of the components, so the ones fanned behind another don't cover it.
        Repeater {
            model: workspace.groups
            Item {
                id: groupView
                z: 1
                required property var modelData
                // What it covers, and how far past that its title reaches on the left and right, and sits above it: for
                // a group of two or more, where its box used to reach, so the titles stay where they were
                readonly property rect box: modelData.map(f => f.area).reduce(workspace.unite)
                readonly property real pad: modelData.length > 1 ? 16 : 0

                // Its size follows how wide the group is, at full size, so it zooms with everything:
                // 6% of the width, from 22 to 120 pixels. A little space under it.
                // Click it to type a name. Enter or clicking away keeps it: for one on its own, its own name; for a
                // group, the group's (nameGroup()). Emptied, it's made again. Esc leaves it as it was.
                TextInput {
                    id: title
                    readonly property real size: Math.max(22, Math.min(120, groupView.box.width * 0.06))
                    x: groupView.box.x - groupView.pad
                    y: groupView.box.y - groupView.pad - height - size * 0.3
                    width: groupView.box.width + groupView.pad * 2
                    text: workspace.titleOf(groupView.modelData)
                    font.pixelSize: size
                    font.bold: true
                    color: "#5b5bd6"
                    clip: true
                    selectByMouse: true
                    // Out of the way while the tab of a hovered component of its group reaches it (ComponentFrame hoverBar)
                    opacity: !activeFocus && groupView.modelData.some(f => f.barShown
                             && f.area.y - f.barSpace / workspace.zoom < y + height) ? 0 : 1
                    Behavior on opacity { NumberAnimation { duration: 150 } }
                    // Hidden, it leaves clicks to that tab
                    enabled: opacity === 1
                    // Only its text takes clicks, not the empty space after it, which may be over a component
                    containmentMask: QtObject {
                        function contains(point: point): bool {
                            const right = title.activeFocus ? title.width : Math.min(title.width, title.contentWidth)
                            return point.x >= 0 && point.x < right && point.y >= 0 && point.y < title.height
                        }
                    }
                    // It swings with its components, round the same point (ComponentFrame.qml swing)
                    readonly property ComponentFrame swingBy: groupView.modelData[0].swingBy
                    // Pressed, it lifts with them, from its bottom once the top side of the one under it lifts
                    // (SnapManager.qml titleLift), keeping its gap from it as that one's edge grows out
                    property LiftTimeline lift: LiftTimeline {}
                    readonly property bool lifted: snapper.titleLift !== null && groupView.modelData.includes(snapper.titleLift.base)
                                                   && groupView.modelData.every(f => snapper.titleLift.members.includes(f))
                    // The one it's lifted from, kept while it lies down again
                    property ComponentFrame base: null
                    onLiftedChanged: {
                        if (lifted) {
                            base = snapper.titleLift.base
                            lift.press(snapper.titleLift.delay)
                        } else {
                            lift.letGo()
                        }
                    }
                    // Made again while its group is lifted, as the groups are worked out again each time a component
                    // moves (allGroups()), like every step of a drag: it's lifted already
                    Component.onCompleted: {
                        if (lifted) {
                            base = snapper.titleLift.base
                            lift.hold()
                        }
                    }
                    transform: [
                        Rotation {
                            origin.x: title.swingBy.x + title.swingBy.swingPivot.x - title.x
                            origin.y: title.swingBy.y + title.swingBy.swingPivot.y - title.y
                            angle: title.swingBy.swing
                        },
                        Scale {
                            origin.x: title.width / 2
                            origin.y: title.height / 2
                            xScale: title.lift.scale
                            yScale: title.lift.scale
                        },
                        Translate {
                            x: title.base ? title.base.liftShift.x : 0
                            y: (title.base ? title.base.liftShift.y - title.base.edgeOut(0, -1) : 0)
                               - title.height / 2 * (title.lift.scale - 1)
                        }
                    ]

                    // Typing breaks its link to the title: this puts it back
                    function showTitle() {
                        text = Qt.binding(() => workspace.titleOf(groupView.modelData))
                    }
                    onEditingFinished: {
                        const typed = text.trim()
                        // Left as it was: nothing to keep, so a made title isn't kept as a name
                        if (typed !== workspace.titleOf(groupView.modelData)) {
                            if (groupView.modelData.length === 1)
                                workspace.components.setName(groupView.modelData[0].index, typed)
                            else
                                workspace.nameGroup(groupView.modelData, typed)
                        }
                        showTitle()
                    }
                    Keys.onEscapePressed: {
                        showTitle()
                        focus = false
                    }
                }
            }
        }

        // While components are maximized: a live picture of each in its place, standing in for it, as it has left the
        // workspace (maximizedFrames). Only for the lens (standInLayer), which hides them from the window. Not
        // components, so they take no clicks and aren't found as ones. As big as the zoom layer: Qt takes no picture of
        // an item with no size.
        Item {
            id: standIns
            width: zoomLayer.width
            height: zoomLayer.height

            Repeater {
                model: workspace.maximizedFrames
                Item {
                    id: standIn
                    required property ComponentFrame modelData
                    x: modelData.area.x
                    y: modelData.area.y
                    width: modelData.area.width
                    height: modelData.area.height
                    // How many workspace pixels one window pixel takes in the lens
                    readonly property real windowPixel: 1 / workspace.lensScale

                    // Marked as one you're on, like the prototype's: always glowing in its group's colour, what's in it
                    // blurred and greyed, its icon and name over it (shaders/mark.frag). Its corners are the ones it has on
                    // the workspace, like its neighbours', and as the lens's glow follows.
                    ComponentSnapshotItem {
                        id: standInPicture
                        anchors.fill: parent
                        component: standIn.modelData
                        visible: false
                    }
                    // Each property here reaches the shader as the value with the same name
                    ShaderEffect {
                        anchors.fill: parent
                        // Room for the glow: it's gone about 45 window pixels out
                        anchors.margins: -45 * standIn.windowPixel
                        fragmentShader: "qrc:/shaders/mark.frag.qsb"
                        property var source: standInPicture
                        property size itemSize: Qt.size(width, height)
                        property size boxSize: Qt.size(standIn.width, standIn.height)
                        property real corner: standIn.modelData.workspaceRadius
                        property real windowPixel: standIn.windowPixel
                        property real pictureScale: standIn.modelData.width * Screen.devicePixelRatio / Math.max(1, standIn.width)
                        property color card: standIn.modelData.color
                        property color glowColor: standIn.modelData.glowColor
                        property var label: standInLabel
                        property size labelSize: Qt.size(standInLabel.width, standInLabel.height)
                        property real labelShown: standInLabel.shown ? 1 : 0
                    }
                    // Its icon, and its name under it: laid out in window pixels, so they're the same size however far the
                    // lens is zoomed. Only a picture of their shape, for the shader, which puts it in the middle and picks
                    // its colour. Seen too small, the name is left out, then the icon.
                    Item {
                        id: standInLabel
                        // The component's size in the lens, in window pixels
                        readonly property real seenWidth: standIn.width / standIn.windowPixel
                        readonly property real seenHeight: standIn.height / standIn.windowPixel
                        readonly property bool shown: seenWidth >= 34 && seenHeight >= 30
                        readonly property bool named: seenWidth >= 60 && seenHeight >= 66 && standInName.text !== ""
                        // Room round them for the soft edge the shader puts round their shape
                        readonly property real margin: 5
                        width: (named ? Math.max(standInIcon.width, standInName.width) : standInIcon.width) + 2 * margin
                        height: standInIcon.height + (named ? 8 + standInName.height : 0) + 2 * margin
                        visible: false
                        layer.enabled: true

                        ComponentIcon {
                            id: standInIcon
                            item: standIn.modelData.item
                            width: 30
                            height: 30
                            anchors.horizontalCenter: parent.horizontalCenter
                            y: standInLabel.margin
                        }
                        Text {
                            id: standInName
                            visible: standInLabel.named
                            anchors.horizontalCenter: parent.horizontalCenter
                            anchors.top: standInIcon.bottom
                            anchors.topMargin: 8
                            // Cut short when there's no room
                            width: Math.min(implicitWidth, 0.86 * standInLabel.seenWidth)
                            text: workspace.componentTitle(standIn.modelData)
                            elide: Text.ElideRight
                            font.pixelSize: 16
                            font.bold: true
                        }
                    }
                }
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
                    // Where the model puts it, and as far from there as it's still gliding into place (SnapManager)
                    x: area.x + glideX
                    y: area.y + glideY
                    width: area.width
                    height: area.height

                    // Its glow and shadow go in their layers, under all the components; its glow knows the zoom
                    glowLayer: glows
                    shadowLayer: shadows
                    surfaceLayer: surface
                    workspaceZoom: workspace.zoom
                    // Its label fades in as it's zoomed out, and away as it's zoomed in
                    labelAmount: (1 - workspace.zoom) / (1 - workspace.zoomedOut)
                    hoverAllowed: !workspace.hoverQuiet
                    moveTime: workspace.refolding ? 300 : 150
                    shownTitle: workspace.componentTitle(frame)
                    original: item === "CopyItem" ? workspace.allFrames().find(f => f.componentId === text) ?? null : null

                    dragAllowed: workspace.dragOutOfFan || !fanned
                    // Part of what's being dragged: follows the pointer exactly, without gliding
                    held: workspace.dragGroup.includes(frame)
                    // Pressed, dragged and let go: SnapManager lifts it, moves it and snaps it
                    onPointerPressed: (position) => snapper.pressed(frame, position)
                    onPointerReleased: snapper.released()
                    onWithGroupChanged: if (withGroup) snapper.groupHeld(frame)
                    onDraggingChanged: {
                        if (dragging) {
                            snapper.dragStarted(frame)
                            // What's dragged swings as one, turned by this one (ComponentFrame.qml swing)
                            for (const f of workspace.frames())
                                f.swingLeader = null
                            for (const f of snapper.dragGroup)
                                f.swingLeader = frame
                            frame.swingGroup = snapper.dragGroup
                        } else {
                            withGroup = false
                            snapper.dropped(frame)
                        }
                    }
                    onDragPointChanged: if (dragging) snapper.dragMoved(frame)
                    onCloseClicked: {
                        Qt.callLater(workspace.syncGroupNames)
                        workspace.components.removeComponent(index)
                    }
                    onTextEdited: (text) => workspace.components.setText(index, text)
                    onScrolled: (scroll) => workspace.components.setScroll(index, scroll)
                    // A fanned one swaps places with the one it's behind. Another is maximized, with its whole group.
                    onClicked: (scenePosition) => {
                        if (frame.fanned)
                            workspace.bringToFront(frame)
                        // Not while gliding to a zoom level: going back out would return to a zoom between the two
                        else if (!fitGlide.running)
                            workspace.componentClicked(frame)
                    }
                    // The ones fanned behind it, side by side while the pointer is on them (openFan)
                    fanOpen: workspace.openFan === frame
                    fanSpace: fanOpen ? workspace.fanSpaceOf(frame) : Qt.rect(0, 0, 0, 0)
                    // Into its fan, or out of it (arrangeFans()), once the model has changed
                    onStackedOnChanged: Qt.callLater(workspace.arrangeFans)
                    Component.onCompleted: if (fanned) Qt.callLater(workspace.arrangeFans)
                    onAskAbout: (context, scenePosition) => workspace.askAbout(context, scenePosition)
                    onOpenBeside: (request) => workspace.openBeside(frame, request)
                    onCloseWanted: workspace.closeWanted(frame)
                    onFileDraggedOut: (file, scenePosition) => workspace.takeOutOfGrid(frame, file, scenePosition)
                    // Reshaped while maximized, MaximizedViewItem reshapes it instead
                    onReshapeWanted: (aspect) => { if (!maximized) workspace.reshape(frame, aspect) }
                    // Resized while maximized, MaximizedViewItem resizes it instead
                    onResizeStarted: {
                        if (maximized)
                            return
                        workspace.components.startChange()
                        workspace.resizeStart = Qt.size(area.width, area.height)
                    }
                    onResizeMoved: (atLeft, atTop, moved) => { if (!maximized) workspace.followResize(frame, atLeft, atTop, moved) }
                }
            }
        }

        // The prompts typed onto empty spots, in front of the components
        Item {
            id: promptLayer
            // In front of the titles too
            z: 1
        }
    }
}
