pragma ComponentBehavior: Bound

import QtQuick

// The area that holds the components. They can go anywhere on it: it has no end in any direction,
// and is dragged to scroll in every direction. There's always some empty space around the
// components on every side. Its layout doesn't depend on the window's size.
// There are two zoom levels: full size, and half size. Pinching the trackpad or turning the mouse wheel goes from one to
// the other around the pointer (see stepZoom()). Clicking an empty spot at full
// size goes to half size; a right click there adds a component instead. At either, clicking a component shows its whole
// group maximized, where what's in them can be used, with their fans behind them.
// Both levels show the same layout, and the same can be done at both. Components snapped side by side are a group: one
// row, their tops lined up, in the order they're maximized in (MaximizedViewItem.qml columns). One dropped on another is
// fanned behind it, peeking out of its left side. Any of a group can have a fan: there's extra space for it before that one.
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
    // Sent when one fanned behind a maximized one is clicked. Main.qml puts it in that one's place there.
    signal fannedClicked(ComponentFrame frame)
    // Sent when one is dragged out from there. Main.qml puts it among them.
    signal fannedDragged(ComponentFrame frame)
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
    readonly property bool grouping: true
    // True to let dragging change the groups: pulling a component out of its group, and snapping it to others. False: a drag always moves the whole group, and never joins it to another.
    readonly property bool manualGrouping: true
    // True to let a component be dropped on another, to fan it behind that one
    readonly property bool dropToFan: true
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

    // Whether this one can be fanned behind that one: not when that one's fan would then hold more than maxFanned, counting
    // the ones fanned behind this one, which go with it
    function canFan(frame, target) {
        return dropToFan && fannedBehind(target).length + 1 + fannedBehind(frame).length <= maxFanned
    }

    // Every component, the maximized and fanned ones too
    function allFrames() {
        const out = []
        for (let i = 0; i < frameRepeater.count; i++)
            if (frameRepeater.itemAt(i) !== null)
                out.push(frameRepeater.itemAt(i) as ComponentFrame)
        return out
    }

    // The ones with a place of their own on the workspace, the maximized ones too: all but the fanned ones
    function laidOut() {
        return allFrames().filter(f => !f.fanned)
    }

    // The ones fanned behind this one, the first added first
    function fannedBehind(host) {
        return allFrames().filter(f => f.stackedOn === host.componentId).sort((a, b) => a.stackOrder - b.stackOrder)
    }

    // Puts a component in the fan behind another: it, and the ones fanned behind it. That one's group makes room for the fan.
    function fan(frame, target) {
        const row = rowOf(target).filter(f => f !== frame)
        components.setStackedOn(frame.index, target.componentId)
        arrangeFans()
        layRow(row)
    }

    // Takes a fanned component out of its fan as it starts being dragged: back to its own size, the spot it was pressed
    // on staying under the pointer. Returns the one it was fanned behind, to go back to if it's let go over others.
    function pullOut(frame) {
        const host = frame.parent as ComponentFrame, row = rowOf(host)
        const p = frame.mapFromItem(null, frame.dragPressPoint.x, frame.dragPressPoint.y)
        const at = componentLayer.mapFromItem(null, frame.dragPressPoint.x, frame.dragPressPoint.y)
        components.setStackedOn(frame.index, "", Math.round(at.x - p.x / frame.width * frame.area.width),
                                Math.round(at.y - p.y / frame.height * frame.area.height))
        arrangeFans()
        // With no fan left, its group closes up. Nothing gets in the way of others by that.
        layRow(row, row[0], [])
        return host
    }

    // A fanned component clicked: it swaps places with the one it's behind, at its own size, its top-left corner where
    // that one's was. That one goes in the fan, and its group and the others make room. Then it's maximized (swapWait).
    // Among the maximized ones, `lift` puts it there in that one's place (MaximizedViewItem swapIn()).
    function bringToFront(frame, lift = null) {
        // That one, and what shows it: another one, when it's a copy that's maximized
        const shown = frame.parent as ComponentFrame, host = shown?.place ?? null
        if (host === null || swappedBack !== null)
            return
        const starts = new Map(fannedBehind(host).map(f => [f, drawnAt(f)]))
        const row = rowOf(host)
        swapWait.reset()
        swapStart = shown !== host ? drawnAt(shown) : null
        swappedBack = host
        // In its column when they're maximized too
        const swapped = (id) => id === host.componentId ? frame.componentId : id === frame.componentId ? host.componentId : id
        components.maximizedColumns = Array.from(components.maximizedColumns).map(col => Object.assign({}, col, { ids: Array.from(col.ids).map(swapped) }))
        // Its own from now on, no longer that one's, which follows it instead
        frame.glowColor = Qt.color(host.glowColor.toString())
        components.bringToFront(frame.index)
        lift?.()
        arrangeFans(starts)
        layRow(row.map(f => f === host ? frame : f))
        // Its fan stays open while the pointer is on it; not among the maximized ones, where it grows from under the pointer
        if (openFan === shown)
            openFan = lift === null ? frame : null
        if (pointedFan === null)
            fanCloser.restart()
    }

    // Where this one is drawn now, for arrangeFans() to glide it from: its middle on the workspace, and its size
    function drawnAt(frame) {
        return { middle: frame.mapToItem(componentLayer, frame.width / 2, frame.height / 2), width: frame.width, height: frame.height }
    }

    // The one just swapped to the back, until it's put in its fan, a frame or two later: the one that came to the front was
    // inside it, and Qt hangs drawing two items that swapped which is inside which since the last frame
    property ComponentFrame swappedBack: null
    // Where it was drawn, when another one showed it
    property var swapStart: null
    FrameAnimation {
        id: swapWait
        running: workspace.swappedBack !== null
        onTriggered: {
            if (currentFrame < 2)
                return
            const frame = workspace.swappedBack
            workspace.swappedBack = null
            workspace.arrangeFans(new Map([[frame, workspace.swapStart ?? workspace.drawnAt(frame)]]))
            // On the workspace, the one that came to the front is maximized, like one that's clicked there (onClicked)
            const front = workspace.allFrames().find(f => f.componentId === frame.stackedOn)
            if (front !== undefined && !fitGlide.running && workspace.maximizedFrames.length === 0)
                workspace.componentClicked(front)
        }
    }

    // The areas of these components side by side, one gap apart, their tops lined up, the first one at (x, y). One with a
    // fan has the space for it before it too, unless it's the first.
    function rowAreas(row, x, y) {
        return row.map((f, i) => {
            if (i > 0)
                x += fanRoom(f)
            const area = Qt.rect(x, y, f.area.width, f.area.height)
            x += f.area.width + components.componentGap
            return area
        })
    }
    // The groups these components are in, as rows: { frames: from the left, areas: where they are }
    function rowsOf(all) {
        return allGroups(all).map(group => {
            const row = group.sort((a, b) => a.area.x - b.area.x)
            return { frames: row, areas: row.map(f => Qt.rect(f.area.x, f.area.y, f.area.width, f.area.height)) }
        })
    }
    function putRows(rows) {
        const frames = rows.reduce((all, row) => all.concat(row.frames), [])
        components.moveTo(frames.map(f => f.index), rows.reduce((all, row) => all.concat(row.areas.map(a => Qt.point(a.x, a.y))), []))
    }
    // Makes these components a group, in this order. This one of them stays where it is, and the others go beside it. Other
    // groups in the way are moved aside: from where they are, or from where they were (`others`), when given.
    function layRow(row, still = row[0], others = rowsOf(laidOut().filter(f => !row.includes(f)))) {
        const before = rowAreas(row, 0, 0)[row.indexOf(still)].x
        const areas = rowAreas(row, still.area.x - before, still.area.y)
        putRows([{ frames: row, areas: areas }].concat(clearOf(areas, others)))
        Qt.callLater(syncGroupNames)
    }
    // These rows, with those that overlap these areas, or are less than a gap from them, moved out of the way; then those
    // that these are now in the way of, and so on. Each moves as one, the shortest way, and only once, clear of all that
    // moved before it, so it always ends.
    function clearOf(areas, rows) {
        const g = components.componentGap, apart = 48
        const hits = (a, b) => gapX(a, b) < g && gapY(a, b) < g
        const settled = areas.slice(), out = rows.slice(), waiting = rows.map((row, i) => i)
        for (;;) {
            const at = waiting.findIndex(i => rows[i].areas.some(a => settled.some(s => hits(a, s))))
            if (at < 0)
                return out
            const i = waiting.splice(at, 1)[0]
            let best = null
            for (const [dx, dy] of [[1, 0], [-1, 0], [0, 1], [0, -1]]) {
                let d = 0
                // Farther on, they may hit one they were clear of: again, until they hit none
                for (let hit = true; hit;) {
                    hit = false
                    for (const a of rows[i].areas)
                        for (const s of settled) {
                            if (!hits(Qt.rect(a.x + dx * d, a.y + dy * d, a.width, a.height), s))
                                continue
                            d = apart + (dx > 0 ? s.x + s.width - a.x : dx < 0 ? a.x + a.width - s.x
                                       : dy > 0 ? s.y + s.height - a.y : a.y + a.height - s.y)
                            hit = true
                        }
                }
                if (best === null || d < best.d)
                    best = { d: d, x: dx * d, y: dy * d }
            }
            out[i] = { frames: rows[i].frames, areas: rows[i].areas.map(a => Qt.rect(a.x + best.x, a.y + best.y, a.width, a.height)) }
            settled.push(...out[i].areas)
        }
    }

    // Puts the components of each group in the order they have here (`order`), after they were moved while maximized
    // (MaximizedViewItem saveColumns()). The ones that aren't in it keep their places in their group.
    function orderRows(order) {
        for (const { frames: row } of rowsOf(laidOut())) {
            const wanted = order.filter(f => row.includes(f))
            const ordered = row.map(f => wanted.includes(f) ? wanted[row.filter(o => wanted.includes(o)).indexOf(f)] : f)
            if (ordered.every((f, i) => f === row[i]))
                continue
            const areas = rowAreas(ordered, row[0].area.x, row[0].area.y)
            putRows([{ frames: ordered, areas: areas }])
        }
    }

    // For a workspace saved when groups could go up and down too: makes each one a row, in the order it was maximized in,
    // or else as it's read
    function makeRows() {
        const saved = Array.from(components.maximizedColumns).reduce((all, col) => all.concat(Array.from(col.ids)), [])
        const placeOf = (f) => saved.includes(f.componentId) ? saved.indexOf(f.componentId) : saved.length
        const all = laidOut(), done = []
        const groups = []
        for (const frame of all) {
            if (done.includes(frame))
                continue
            const group = [frame]
            for (let i = 0; i < group.length; ++i)
                for (const other of all)
                    if (!group.includes(other) && beside(group[i].area, other.area))
                        group.push(other)
            done.push(...group)
            groups.push(group)
        }
        for (const group of groups.filter(group => group.length > 1)) {
            const corner = Qt.point(Math.min(...group.map(f => f.area.x)), Math.min(...group.map(f => f.area.y)))
            group.sort((a, b) => placeOf(a) - placeOf(b) || a.area.y - b.area.y || a.area.x - b.area.x)
            components.moveTo([group[0].index], [corner])
            layRow(group)
        }
    }

    // Takes a component out of the fan of a maximized one (`shown`), as it's dragged out from there: it goes right after it in
    // its group. `lift` puts it among the maximized ones (MaximizedViewItem pullOut()).
    function takeFromFan(frame, shown, lift) {
        const host = shown.place, rest = fannedBehind(host).filter(f => f !== frame), row = rowOf(host)
        frame.glowColor = Qt.color(host.glowColor.toString())
        glideFans(rest, () => {
            components.setStackedOn(frame.index, "", host.area.x, host.area.y)
            lift()
        })
        arrangeFans()
        row.splice(row.indexOf(host) + 1, 0, frame)
        layRow(row)
    }

    // The other way: puts a maximized one's component (`frame`) in the fan of another maximized one (`shown`), gliding from
    // where it's drawn (`start`, drawnAt()). `lift` takes it from among them (MaximizedViewItem fanCarried()).
    function putInFan(frame, shown, start, lift) {
        const host = shown.place, row = rowOf(host).filter(f => f !== frame)
        const starts = new Map(fannedBehind(frame).map(f => [f, drawnAt(f)]))
        starts.set(frame, start)
        glideFans(fannedBehind(host), () => {
            components.setStackedOn(frame.index, host.componentId)
            lift()
        })
        arrangeFans(starts)
        layRow(row)
    }

    // Changes where these are in the fan of a maximized one, by calling `change`: each glides from where it is now
    function glideFans(fan, change) {
        const starts = fan.map(f => Qt.rect(f.x, f.y, f.width, f.height))
        change()
        fan.forEach((f, i) => f.glideFan(starts[i]))
    }

    // The component whose fan is open: the ones behind it laid out one under the other next to it, while the pointer is on
    // them or between them. Null when none is. It closes a moment after the pointer leaves.
    property ComponentFrame openFan: null
    function setOpenFan(frame) {
        const fans = [openFan, frame].filter(host => host !== null && host !== undefined && host.maximized)
            .reduce((all, host) => all.concat(fannedBehind(host.place).filter(f => f.parent === host)), [])
        glideFans(fans, () => openFan = frame)
    }
    // True while none opens among the maximized ones, as they're moving (Main.qml fills it in)
    property bool fansHeld: false
    readonly property ComponentFrame pointedFan: movingFrame !== null || fitGlide.running || fansHeld ? null
        : (allFrames().find(f => f.fanned && f.pointerOver && (f.inMaximized || maximizedFrames.length === 0))?.parent as ComponentFrame)
          ?? (openFan !== null && openFan.fanSpaceHovered ? openFan : null)
    onPointedFanChanged: {
        if (pointedFan !== null) {
            fanCloser.stop()
            if (openFan !== pointedFan)
                setOpenFan(pointedFan)
        } else {
            fanCloser.restart()
        }
    }
    Timer {
        id: fanCloser
        interval: 200
        onTriggered: workspace.setOpenFan(null)
    }

    // How far a closed fan peeks out behind a component this wide: less of it on a maximized one, to leave it the room
    function fanPeek(width, maximized) {
        return maximized ? Math.min(width * 0.14, 64) : width * 0.14
    }
    // How far it reaches past its left side, its turned corners too
    function fanReach(width, height, maximized = false) {
        return Math.round(fanPeek(width, maximized) + height * 0.04)
    }
    // The extra space a component needs on its left for its fan: none without one
    function fanRoom(host) {
        return allFrames().some(f => f.stackedOn === host.componentId) ? fanReach(host.area.width, host.area.height) : 0
    }
    // How big the one a fan is behind is: its size on the workspace, even as it glides to it; maximized, the one it's drawn at
    function fanHostSize(host) {
        return host.maximized ? Qt.size(host.width, host.height) : Qt.size(host.area.width, host.area.height)
    }

    // A fanned card's size: its own shape, fitted in half the height of the one it's behind and 60% of its width.
    // Smaller the more there are, so each one still shows at least a third of itself past the one after it: n cards
    // are 1 + (n - 1) / 3 cards long down the fan, which reaches down 3/4 of the side. The same open or closed.
    function fanCardSize(host, f) {
        const { width: w, height: h } = fanHostSize(host)
        const most = Math.min(h * 0.5, h * 0.75 / (1 + (fannedBehind(host.place).length - 1) / 3))
        const aspect = f.area.width / Math.max(1, f.area.height)
        const width = Math.min(w * 0.6, most * aspect)
        return { width: width, height: width / aspect }
    }

    // Where a fanned component goes, in the one it's behind: smaller than it, keeping its own shape, peeking out of its
    // left side, spread down it so the fan reaches down 3/4 of that side, each turned a little more than the one before,
    // like cards fanned out in a hand. While its fan is open, straight and one under the other instead (openFanPlaces()).
    function fanPlace(frame, host = frame.parent as ComponentFrame) {
        const all = host !== null ? fannedBehind(host.place) : []
        // None, for a moment, as it's swapped with the one it's behind
        if (all.length === 0)
            return { x: 0, y: 0, width: 1, height: 1, angle: 0, z: -1 }
        const i = Math.max(0, all.indexOf(frame))
        const t = all.length > 1 ? i / (all.length - 1) : 0.5
        if (host.fanOpen)
            // Maximized, in front of it, as they can be over it
            return Object.assign({ angle: 0, z: (host.maximized ? 2 : -1) + i * 0.01 }, openFanPlaces(host)[i])
        const { width: w, height: h } = fanHostSize(host), span = h * 0.75
        const size = fanCardSize(host, frame)
        // The first card's top at the start of the fan, the last one's bottom at its end, the middles of
        // the ones between spread evenly. One on its own sits in the middle.
        const first = fanCardSize(host, all[0]).height, last = fanCardSize(host, all[all.length - 1]).height
        const from = (h - span) / 2 + first / 2, to = (h + span) / 2 - last / 2
        const middle = all.length > 1 ? from + (to - from) * t : h / 2
        // It peeks out never more than half of it
        return { x: -Math.min(fanPeek(w, host.maximized), size.width / 2), y: middle - size.height / 2, width: size.width, height: size.height,
                 angle: 12 * t - 4, z: -1 + i * 0.01 }
    }

    // Where it's drawn: there, or on its way there (ComponentFrame.qml glideFan())
    function fanShown(frame) {
        const to = fanPlace(frame), from = frame.fanFrom, left = frame.fanLeft
        const between = (a, b) => b + (a - b) * left
        return left === 0 ? to : { x: between(from.x, to.x), y: between(from.y, to.y),
                                   width: between(from.width, to.width), height: between(from.height, to.height) }
    }

    // Where the ones fanned behind this one go while its fan is open, in order: in a column along its left side, a gap
    // apart and a gap from it, in the middle of that side, over what's there. Each keeps the size it has in the closed
    // fan, so the column can be longer than the side.
    // Maximized, they stay in the window: further to the right, over it, when there's no room on its left, and smaller when
    // they'd be too tall together.
    function openFanPlaces(host) {
        const g = components.componentGap
        const sizes = fannedBehind(host.place).map(f => fanCardSize(host, f))
        const gaps = g * Math.max(0, sizes.length - 1), height = sizes.reduce((sum, s) => sum + s.height, 0)
        let scale = 1, right = -g, y = (fanHostSize(host).height - height - gaps) / 2
        if (host.maximized) {
            const room = MaximizedSize.area(host.parent.width, host.parent.height)
            scale = Math.min(1, (room.height - gaps) / Math.max(1, height))
            const tall = height * scale + gaps
            y = Math.max(room.y - host.y, Math.min((host.height - tall) / 2, room.y + room.height - host.y - tall))
            right += Math.max(0, g - (host.x - g - Math.max(0, ...sizes.map(s => s.width)) * scale))
        }
        return sizes.map(s => {
            const place = { x: right - s.width * scale, y: y, width: s.width * scale, height: s.height * scale }
            y += place.height + g
            return place
        })
    }

    // The space an open fan is in, from this component's edge to the far side of it, gaps included. It also covers where
    // they peek out while it's closed, so it doesn't close again as they move away from under the pointer.
    function fanSpaceOf(host) {
        const places = openFanPlaces(host)
        if (places.length === 0)
            return Qt.rect(0, 0, 0, 0)
        const { width: w, height: h } = fanHostSize(host), out = fanReach(w, h, host.maximized)
        return unite(places.map(p => Qt.rect(p.x, p.y, p.width, p.height)).reduce(unite), Qt.rect(-out, h * 0.1, out, h * 0.8))
    }

    // Puts each fanned component inside the one it's behind, drawn behind it (fanPlace()), and each one that's no longer
    // fanned back on the workspace. Called whenever which are fanned changes.
    // They go straight there, or glide from where they were drawn: `starts`, drawnAt() for each.
    function arrangeFans(starts = null) {
        // The fanned ones last, as they're placed in the others
        const all = allFrames().sort((a, b) => a.fanned - b.fanned)
        for (const frame of all) {
            if (frame.maximized || frame.pulledOut || frame === swappedBack)
                continue
            const host = frame.fanned ? all.find(f => f.componentId === frame.stackedOn) ?? null : null
            // In the one that shows it, when it's a copy that's maximized
            const to = host === null ? componentLayer : all.find(f => f.maximized && f.openedFrom === host) ?? host
            if (frame.parent === to)
                continue
            frame.jumping = true
            frame.parent = to
            const start = starts?.get(frame)
            if (start !== undefined) {
                const middle = to.mapFromItem(componentLayer, start.middle.x, start.middle.y)
                const from = Qt.rect(middle.x - start.width / 2, middle.y - start.height / 2, start.width, start.height)
                if (host !== null && to.maximized) {
                    frame.glideFan(from)
                } else {
                    frame.width = from.width
                    frame.height = from.height
                    frame.x = from.x
                    frame.y = from.y
                    frame.jumping = false
                }
            }
            if (host !== null) {
                frame.x = Qt.binding(() => workspace.fanShown(frame).x)
                frame.y = Qt.binding(() => workspace.fanShown(frame).y)
                frame.width = Qt.binding(() => workspace.fanShown(frame).width)
                frame.height = Qt.binding(() => workspace.fanShown(frame).height)
                frame.rotation = Qt.binding(() => workspace.fanPlace(frame).angle)
                frame.fanZ = Qt.binding(() => workspace.fanPlace(frame).z)
                // Not while that one is maximized from a copy of it, elsewhere
                frame.visible = Qt.binding(() => frame.maximized || to.place === host && !to.fanHidden)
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
        // Its group stays beside it, and the others go back as it shrinks again
        layRow(resizeRow, frame, resizeOthers)
    }
    // How big the one being resized was when that started, its group, and the other groups, where they were
    property size resizeStart
    property var resizeRow: []
    property var resizeOthers: []
    function startResize(frame) {
        components.startResize(frame.index)
        resizeStart = Qt.size(frame.area.width, frame.area.height)
        resizeRow = rowOf(frame)
        resizeOthers = rowsOf(laidOut().filter(f => !resizeRow.includes(f)))
    }

    // The space between two rectangles across, and up and down. Below 0 when they overlap that way, by that much.
    function gapX(a, b) {
        return Math.max(a.x - (b.x + b.width), b.x - (a.x + a.width))
    }
    function gapY(a, b) {
        return Math.max(a.y - (b.y + b.height), b.y - (a.y + a.height))
    }

    // Joined: these two components are side by side, one gap apart (the space the model keeps between components), their
    // tops lined up. (A pixel off either way still counts.) The right one's fan can be between them, with its space.
    function touching(a, b) {
        const over = gapX(a.area, b.area) - components.componentGap
        return Math.abs(a.area.y - b.area.y) <= 1 && over >= -1 && (over <= 1 || over <= fanRoom(a.area.x < b.area.x ? b : a) + 1)
    }
    // Next to each other on any side: one gap apart one way, sharing more than 8 pixels of that side
    function beside(a, b) {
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
    // A fanned one is in no group: it's on its own. So is every one without `grouping`.
    function groupOf(frame, all = frames()) {
        const group = [frame]
        if (frame.fanned || !grouping)
            return group
        // The list grows while it's walked, so the ones joined to newly added ones are found too
        for (let i = 0; i < group.length; ++i)
            for (const other of all)
                if (!other.fanned && !group.includes(other) && touching(group[i], other))
                    group.push(other)
        return group
    }

    // This component's group, from the left, the maximized ones too
    function rowOf(frame) {
        return groupOf(frame, laidOut()).sort((a, b) => a.area.x - b.area.x)
    }

    // Every group on the workspace, each a list of its components. A component on its own is a group of one.
    // Among those on the workspace, or those given (`all`).
    function allGroups(all = frames()) {
        const groups = []
        const done = []
        for (const frame of all) {
            if (done.includes(frame))
                continue
            const group = groupOf(frame, all)
            groups.push(group)
            done.push(...group)
        }
        return groups
    }

    // These, each followed by the ones fanned behind it
    function withFans(group) {
        return group.reduce((all, f) => all.concat(f, fannedBehind(f)), [])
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
        // As a list of its own, so each entry stays the same object, to compare
        const entries = Array.from(components.groupNames)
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
        // Without groups, the names are kept for when they're back
        if (!grouping)
            return
        // As a list of its own, so each entry stays the same object, to compare
        const entries = Array.from(components.groupNames)
        if (entries.length === 0)
            return
        // The maximized ones too, which are still in their groups
        const groups = allGroups(allFrames()).filter(g => g.length > 1)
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
            if (!SaveManager.rowsSaved())
                workspace.makeRows()
            // Saved before there was space for the fans in a group
            for (const row of workspace.rowsOf(workspace.laidOut()))
                if (row.frames.some((f, i) => i > 0 && workspace.fanRoom(f) > 0))
                    workspace.layRow(row.frames)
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
    // same top-left corner. Its group stays together, and others in the way are moved aside. (Its margins and top bar are
    // shrunk with what's inside it, ComponentFrame, so the shape of what's inside, like an app's picture, is close enough to
    // its own.)
    function reshape(frame, aspect) {
        const size = frame.area.width * frame.area.height
        const width = Math.round(Math.sqrt(size * aspect))
        const height = Math.round(Math.sqrt(size / aspect))
        const row = rowOf(frame)
        components.startResize(frame.index)
        components.resizeComponent(frame.index, false, false, width - frame.area.width, height - frame.area.height)
        layRow(row, frame)
    }

    // Where a component's place on the workspace is on screen, in `item`'s coordinates: smaller when zoomed out
    function areaIn(frame, item) {
        const topLeft = componentLayer.mapToItem(item, frame.area.x, frame.area.y)
        const bottomRight = componentLayer.mapToItem(item, frame.area.x + frame.area.width, frame.area.y + frame.area.height)
        return Qt.rect(topLeft.x, topLeft.y, bottomRight.x - topLeft.x, bottomRight.y - topLeft.y)
    }

    // Makes a component follow its place in the model again, after it was dragged or shown maximized
    function followArea(frame) {
        frame.x = Qt.binding(() => frame.area.x + frame.glideX + frame.dragShift.x)
        frame.y = Qt.binding(() => frame.area.y + frame.glideY + frame.dragShift.y)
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

    // The group of one shown maximized, or of the one it's fanned behind, from the left
    function membersWith(shown) {
        return rowOf(allFrames().find(f => f.componentId === shown.place.stackedOn) ?? shown.place)
    }
    // Puts a component at the right end of a group (`members`)
    function join(added, members) {
        layRow(members.concat([added]))
    }

    // Puts a copy (CopyItem) of a component in the group of one shown maximized (`shown`), and returns the copy, to show it
    // from. If the component or a copy of it is in there already, or in a fan there, returns that.
    function copyInto(frame, shown) {
        const members = membersWith(shown)
        const there = withFans(members).find(f => f === frame || f.original === frame)
        if (there)
            return there
        // Added past the right edge of everything, where it can take the size of the one it's a copy of, then moved
        if (!components.addComponent("CopyItem", "", components.bounds.x + components.bounds.width + components.componentGap,
                                     components.bounds.y, frame.componentId))
            return frame
        const copy = newestFrame()
        components.startResize(copy.index)
        components.resizeComponent(copy.index, false, false, frame.area.width - copy.area.width, frame.area.height - copy.area.height)
        join(copy, members)
        return copy
    }

    // The component added last: its frame is the last one. Its item is already loaded (ComponentFrame loadedItem).
    function newestFrame() {
        return frameRepeater.itemAt(frameRepeater.count - 1) as ComponentFrame
    }

    // Does one of addActions (see add()) from a component: the new one goes in its group. Everything a component opens or
    // that's asked about it is added with this. Returns the new one's frame, or null if nothing was added.
    function addBeside(frame, action, typed = "", context) {
        const members = membersWith(frame), area = members[0].area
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
        const id = frame.componentId
        // Its group, or the one of the one it's fanned behind, which needs no space for a fan any more if it was the last there
        let ids = membersWith(frame).map(f => f.componentId)
        // Maximized with the ones fanned behind it: the first of them takes its place, so they stay a fan
        const next = wasMaximized ? fannedBehind(frame)[0] : undefined
        if (next !== undefined) {
            ids = ids.map(other => other === id ? next.componentId : other)
            components.bringToFront(next.index)
        }
        components.removeComponent(frame.index)
        // The rest of its group closes up. If it took the place of a copy of it there, it's in it again.
        const left = laidOut(), row = []
        for (const other of ids.filter(other => other !== id)) {
            const there = left.find(f => f.componentId === other) ?? left.find(f => f.componentId === id)
            if (there !== undefined)
                row.push(there)
        }
        if (row.length > 0)
            layRow(row)
        Qt.callLater(syncGroupNames)
    }

    // Puts a component back on the workspace, after MaximizedViewItem showed it maximized
    function takeBack(frame) {
        // Its fan with it, at once
        const fan = fannedBehind(frame.place)
        for (const f of fan)
            f.jumping = true
        frame.parent = componentLayer
        followArea(frame)
        frame.maximized = false
        frame.openedFrom = null
        frame.fanHidden = false
        frame.opacity = 1
        arrangeFans()
        for (const f of fan)
            f.jumping = false
        // Out of a fan it was in, if it took the place of the one it was behind meanwhile
        if (!frame.fanned) {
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
                    // Where the model puts it, and as far from there as it's dragged, or still gliding into place (SnapManager)
                    x: area.x + glideX + dragShift.x
                    y: area.y + glideY + dragShift.y
                    width: area.width
                    height: area.height

                    // Its glow and shadow go in their layers, under all the components; its glow knows the zoom
                    glowLayer: glows
                    shadowLayer: shadows
                    surfaceLayer: surface
                    workspaceZoom: inMaximized ? 1 : workspace.zoom
                    // Its label fades in as it's zoomed out, and away as it's zoomed in
                    labelAmount: inMaximized ? 0 : (1 - workspace.zoom) / (1 - workspace.zoomedOut)
                    hoverAllowed: !workspace.hoverQuiet
                    shownTitle: workspace.componentTitle(frame)
                    original: item === "CopyItem" ? workspace.allFrames().find(f => f.componentId === text) ?? null : null

                    dragAllowed: !fanned || workspace.dragOutOfFan
                    hasFan: workspace.fannedBehind(frame).length > 0
                    // Part of what's being dragged: follows the pointer exactly, without gliding
                    held: workspace.dragGroup.includes(frame)
                    // Pressed, dragged and let go: SnapManager lifts it, moves it and snaps it
                    onPointerPressed: (position) => snapper.pressed(frame, position)
                    onPointerReleased: snapper.released()
                    onWithGroupChanged: if (withGroup) snapper.groupHeld(frame)
                    onDraggingChanged: {
                        if (dragging && inMaximized) {
                            workspace.fannedDragged(frame)
                        } else if (dragging) {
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
                    onCloseClicked: workspace.remove(frame)
                    onTextEdited: (text) => workspace.components.setText(index, text)
                    onScrolled: (scroll) => workspace.components.setScroll(index, scroll)
                    // It's maximized, with its whole group. A fanned one swaps places with the one it's behind first.
                    onClicked: (scenePosition) => {
                        if (inMaximized)
                            workspace.fannedClicked(frame)
                        else if (frame.fanned)
                            workspace.bringToFront(frame)
                        // Not while gliding to a zoom level: going back out would return to a zoom between the two
                        else if (!fitGlide.running)
                            workspace.componentClicked(frame)
                    }
                    // The ones fanned behind it, laid out while the pointer is on them (openFan)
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
                        if (!maximized)
                            workspace.startResize(frame)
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
