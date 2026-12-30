import QtQuick
import "LiftKeyframes.js" as LiftKeyframes

// Moves the components on the workspace as they're dragged, snaps them to the others, and says when each lifts and
// lies down again (ComponentFrame.qml plays how, LiftKeyframes.js). Workspace.qml has one, and passes on what the
// components send it: pressed, dragged, let go.
//
// Pressed, a component lifts. Held still, so does the rest of its group (the components joined to it), one after another:
// each starts as the side of the one before it that faces it starts lifting, lifting from that side. As their
// edges grow out, they move apart to keep the same gap between them (ComponentFrame liftShift).
// Dragged, it moves with the pointer, just it (its group with it once held still, withGroup).
// In its own group, it changes places with the others as it goes past them: they make room for it where it'd go if let go,
// and it slides in there. Once the pointer has left the group, it's out of it, and the others close up.
// Out of a group, brought beside one so an edge comes within snapDistance of its left or right end, it snaps there, one gap
// away, its top lined up, gliding into place, and plays Snap. It lets go of the snap again once dragged snapRelease away.
// On top of a component, in its own group or not, it's fanned behind it (Workspace.qml dropToFan). Only between two of
// another group, over the sides of them that face each other, they make room for it there instead. Let go over others
// otherwise, it goes back to where it was picked up.
// Where everything goes is always worked out from where it was when the drag started, so others go back as it moves on.
// All this only with Workspace.qml manualGrouping. Without it, a drag always moves the whole group, snaps to nothing, and
// goes back if let go where it would join another group.
QtObject {
    id: manager

    // The workspace it moves the components on (Workspace.qml)
    required property Item workspace
    // On screen, in px: how near an edge has to come to snap, and how far it's dragged away to let go of it again
    // (LiftKeyframes.js, from the snapping tool)
    property real snapDistance: LiftKeyframes.snapDistance
    property real snapRelease: LiftKeyframes.snapRelease
    // How much of a component's width, at each side, is for going beside it: past the rest of it, the dragged one changes
    // places with it, or goes between it and the next. On the rest, it's fanned behind it.
    readonly property real sideShare: 0.25

    // The component being dragged, or null when nothing is
    property ComponentFrame movingFrame: null
    // The components moving with it: just it, or its whole group when it was held still first (withGroup)
    property var dragGroup: []
    // Where each of them was when the drag started
    property var dragStarts: []
    // The other groups, where they were then (Workspace.qml rowsOf()), without the dragged one: its own group closed up
    property var rows: []
    // Where everything was then, to go back to
    property var startRows: []
    // While it's in its own group: which of `rows` that is (null when it's in none, or has left it), and which it was, still
    // known once it has left
    property var home: null
    property var leftRow: null
    // Where in the dragged one the pointer picked it up, at full size
    property point grabOffset
    // How far they're drawn from where they started
    property point moved
    // The component the dragged one will be fanned behind if let go now, or null
    property ComponentFrame mergeTarget: null
    // The one the dragged one was fanned behind before this drag pulled it out, or null. Let go over others, it goes
    // back into that one's fan.
    property ComponentFrame pulledFrom: null
    // Where it goes if let go now: { kind: "home" (in its own group), "in" (in another), "edge" (snapped to an end of one)
    // or "fan", row: which of `rows`, index: before which of it, target: the one it's fanned behind, or null }. Null: where it is.
    // "home" can have a target too: its place in its group is kept until it's let go.
    property var spot: null
    // The one of dragGroup that's snapped, by its left or right edge, or null
    readonly property ComponentFrame snapped: spot === null || spot.kind !== "edge" ? null : dragGroup[spot.index > 0 ? 0 : dragGroup.length - 1]

    // Each press lifts its own components: those with the same liftRound (ComponentFrame.qml)
    property int round: 0
    // The ones the last press lifted
    property var lifted: []
    // Their group's title lifts too, like one more component joined above the topmost of them, once that one's top
    // side lifts: { base: that topmost one, delay: when (ms), members: the lifted ones }, or null (Workspace.qml). Only
    // the title of a group of just those lifts.
    property var titleLift: null

    // The way from one component to the other it's joined to: across or up and down, whichever they're apart
    function axisBetween(a, b) {
        const ax = a.area.x + a.area.width / 2, ay = a.area.y + a.area.height / 2
        const bx = b.area.x + b.area.width / 2, by = b.area.y + b.area.height / 2
        return workspace.gapX(a.area, b.area) >= workspace.gapY(a.area, b.area)
            ? Qt.point(bx >= ax ? 1 : -1, 0) : Qt.point(0, by >= ay ? 1 : -1)
    }

    // Pressed at this point in it: just it lifts, from there
    function pressed(frame, position) {
        ++round
        spot = null
        const angle = Math.hypot(frame.width / 2 - position.x, frame.height / 2 - position.y) < 1 ? 0
            : Math.atan2(frame.height / 2 - position.y, frame.width / 2 - position.x)
        frame.liftRound = round
        frame.liftParent = null
        frame.press(angle, 0)
        lifted = [frame]
        // Its own title: when it's on its own, or once it's dragged out of its group
        liftTitle([frame], new Map([[frame, { t: 0, angle: angle }]]))
    }

    // The title of these, joined to the top side of the topmost one, so it starts when that side does.
    // starts: when each of them starts lifting (ms), and the way it lifts
    function liftTitle(group, starts) {
        const base = group.reduce((a, b) => b.area.y < a.area.y || b.area.y === a.area.y && b.area.x < a.area.x ? b : a)
        const from = starts.get(base)
        const side = -Math.sin(from.angle) >= 0 ? "far" : "near"
        titleLift = { base: base, delay: from.t + LiftKeyframes.pressSideStart(side), members: group }
    }

    // Held still, so the drag moves its whole group: the rest of it lifts too, one after another, each from the side
    // facing the one it's joined to that lifted first
    function groupHeld(frame) {
        // Not lifted: held on a corner, which resizes it
        const group = workspace.groupOf(frame)
        if (!lifted.includes(frame) || group.length === 1)
            return
        const was = group.map(f => f.liftShift)
        // When each starts, and the way it lifts: the next is always the one that can start soonest
        const starts = new Map([[frame, { t: 0, angle: frame.pressAngle }]])
        for (;;) {
            let next = null
            for (const [a, from] of starts)
                for (const b of group) {
                    if (starts.has(b) || !workspace.touching(a, b))
                        continue
                    const n = axisBetween(a, b)
                    // The side of a that faces b: the far one if that's the way a lifts, else the touched one
                    const side = n.x * Math.cos(from.angle) + n.y * Math.sin(from.angle) >= 0 ? "far" : "near"
                    const t = from.t + LiftKeyframes.pressSideStart(side)
                    if (next === null || t < next.t)
                        next = { frame: b, parent: a, axis: n, t: t }
                }
            if (next === null)
                break
            const b = next.frame
            starts.set(b, { t: next.t, angle: Math.atan2(next.axis.y, next.axis.x) })
            b.liftRound = round
            b.liftParent = next.parent
            b.liftAxis = next.axis
            b.press(Math.atan2(next.axis.y, next.axis.x), next.t)
        }
        lifted = group
        // It's lifted already, so the others glide apart to keep their gaps from it
        group.forEach((f, i) => f.glideBy(was[i].x - f.liftShift.x, was[i].y - f.liftShift.y))
        liftTitle(group, starts)
    }

    // Let go: everything the press lifted lies down again; the snapped one, from its snapped edge
    function released() {
        for (const f of lifted)
            f.letGo(snapped === f)
        lifted = []
        titleLift = null
    }

    // Keeps the gaps from `root` out: the others in the drag move away from it as they lift (liftShift), each from
    // the one it's joined to on the way to root. Where each is drawn stays where it was, gliding over to its new place.
    function relink(root) {
        const was = dragGroup.map(f => f.liftShift)
        const done = [root]
        root.liftParent = null
        for (let i = 0; i < done.length; ++i)
            for (const b of dragGroup)
                if (!done.includes(b) && workspace.touching(done[i], b)) {
                    b.liftParent = done[i]
                    b.liftAxis = axisBetween(done[i], b)
                    done.push(b)
                }
        dragGroup.forEach((f, i) => f.glideBy(was[i].x - f.liftShift.x, was[i].y - f.liftShift.y))
    }

    function dragStarted(frame) {
        // Its whole group goes with it, as if it was held still first: the rest of it lifts too (groupHeld())
        if (!workspace.manualGrouping)
            frame.withGroup = true
        const components = workspace.components
        // A fanned one is pulled out of its fan, and dragged on its own
        pulledFrom = frame.fanned ? workspace.pullOut(frame) : null
        workspace.boundsAtDragStart = components.bounds
        const all = workspace.laidOut(), row = pulledFrom === null ? workspace.rowOf(frame) : [frame]
        startRows = workspace.rowsOf(all)
        dragGroup = frame.withGroup ? row : [frame]
        dragStarts = dragGroup.map(f => Qt.rect(f.area.x, f.area.y, f.area.width, f.area.height))
        rows = workspace.rowsOf(all.filter(f => !row.includes(f)))
        home = null
        const rest = row.filter(f => !dragGroup.includes(f))
        if (rest.length > 0) {
            home = { frames: rest, areas: workspace.rowAreas(rest, rest[0].area.x, rest[0].area.y),
                     index: row.indexOf(frame), x: row[0].area.x, right: row[row.length - 1].area.x + row[row.length - 1].area.width }
            rows.push(home)
        }
        leftRow = home
        const p = frame.parent.mapFromItem(null, frame.dragPressPoint.x, frame.dragPressPoint.y)
        grabOffset = Qt.point(p.x - frame.area.x, p.y - frame.area.y)
        moved = Qt.point(0, 0)
        spot = null
        movingFrame = frame
    }

    // The pointer moved: everything dragged goes where it puts it, or to its place in a group, or snapped to one
    function dragMoved(frame) {
        if (movingFrame !== frame)
            return
        const start = dragStarts[dragGroup.indexOf(frame)]
        const p = frame.parent.mapFromItem(null, frame.dragPoint.x, frame.dragPoint.y)
        // Where the pointer puts it: how far from where it started
        const by = Qt.point(Math.round(p.x - grabOffset.x - start.x), Math.round(p.y - grabOffset.y - start.y))
        const was = spot, wasSnapped = snapped
        const next = workspace.manualGrouping ? findSpot(p, by) : null
        const same = was === null ? next === null : next !== null && was.kind === next.kind && was.row === next.row
            && was.target === next.target && (was.index === next.index || next.kind !== "edge")

        // Its place, and the others'
        const areas = placesAt(next, by), others = rows.filter(row => row !== next?.row)
        const placed = [{ frames: dragGroup, areas: areas.dragged }]
        if (next === null || next.kind === "fan")
            placed.push(...others.concat(next !== null ? [next.row] : []))
        else
            placed.push({ frames: next.row.frames, areas: areas.row }, ...workspace.clearOf(areas.dragged.concat(areas.row), others))
        // Snapped, it's drawn there; else at the pointer
        const to = next?.kind === "edge" ? Qt.point(areas.dragged[0].x - dragStarts[0].x, areas.dragged[0].y - dragStarts[0].y) : by
        const shift = Qt.point(dragStarts[0].x + to.x - areas.dragged[0].x, dragStarts[0].y + to.y - areas.dragged[0].y)

        spot = next
        mergeTarget = next?.target ?? null
        if (!same && (was?.kind === "edge" || next?.kind === "edge")) {
            // Snapped, let go of the snap, or snapped elsewhere: glide there from where it's drawn now
            for (const f of dragGroup)
                f.glideBy(moved.x - to.x, moved.y - to.y)
            if (wasSnapped !== null && snapped !== wasSnapped)
                wasSnapped.unsnap()
            if (snapped !== null)
                snapped.snapTo(next.index > 0 ? 0 : Math.PI)
            // The snapped one keeps its place; the others keep their gaps from it
            relink(snapped ?? frame)
        }
        moved = to
        for (const f of dragGroup)
            f.dragShift = shift
        workspace.putRows(placed)
    }

    // Where what's dragged goes at this spot, and the group it's in there: { dragged, row }, each a list of areas. With no
    // spot, or to be fanned: where the pointer puts it.
    function placesAt(at, by) {
        if (at === null || at.kind === "fan")
            return { dragged: dragStarts.map(a => Qt.rect(a.x + by.x, a.y + by.y, a.width, a.height)), row: [] }
        const n = dragGroup.length, first = at.row.areas[0]
        const order = at.row.frames.slice(0, at.index).concat(dragGroup, at.row.frames.slice(at.index))
        // Its own group stays where it starts. Before the first one of another, that one stays where it is.
        const x = at.kind === "home" ? home.x : at.index > 0 ? first.x : first.x - blockWidth() - workspace.components.componentGap - workspace.fanRoom(at.row.frames[0])
        const areas = workspace.rowAreas(order, x, first.y)
        return { dragged: areas.slice(at.index, at.index + n), row: areas.slice(0, at.index).concat(areas.slice(at.index + n)) }
    }
    // How wide what's dragged is
    function blockWidth() {
        const last = dragStarts[dragStarts.length - 1]
        return last.x + last.width - dragStarts[0].x
    }

    // The spot (`spot`) for what's dragged, with the pointer at p on the workspace, moved this far from where it started
    function findSpot(p, by) {
        const g = workspace.components.componentGap
        const near = snapDistance / workspace.zoom, release = snapRelease / workspace.zoom
        const x = dragStarts[0].x + by.x, y = dragStarts[0].y + by.y, w = blockWidth()
        const h = Math.max(...dragStarts.map(a => a.height))
        const heightOf = (row) => Math.max(...row.areas.map(a => a.height))

        // Still in its own group: past another one of it, in its place; on top of it, behind it
        if (home !== null) {
            const top = home.areas[0].y, height = Math.max(h, heightOf(home))
            if (p.x >= home.x - release && p.x <= home.right + release && p.y >= top - release && p.y <= top + height + release) {
                // Where the others are now, with room for it where it was last
                const spotAt = (index, target) => ({ kind: "home", row: home, index: index, target: target })
                const areas = placesAt(spotAt(home.index, null), by).row
                while (home.index < areas.length && p.x > areas[home.index].x + areas[home.index].width * (1 - sideShare))
                    ++home.index
                while (home.index > 0 && p.x < areas[home.index - 1].x + areas[home.index - 1].width * sideShare)
                    --home.index
                const over = placesAt(spotAt(home.index, null), by).row.findIndex(a => p.x >= a.x + a.width * sideShare && p.x <= a.x + a.width * (1 - sideShare))
                return spotAt(home.index, over >= 0 && workspace.canFan(dragGroup[0], home.frames[over]) ? home.frames[over] : null)
            }
            home = null
        }

        // On its own, over a component: behind it, or between it and the one beside it. The space between is the right one's.
        if (dragGroup.length === 1)
            for (const row of rows)
                for (const [i, a] of row.areas.entries()) {
                    const left = i > 0 ? row.areas[i - 1].x + row.areas[i - 1].width : a.x
                    if (p.x < left || p.x > a.x + a.width || p.y < a.y || p.y > a.y + a.height)
                        continue
                    const across = (p.x - a.x) / a.width, fans = workspace.canFan(dragGroup[0], row.frames[i])
                    if (i > 0 && across < sideShare || !fans && across < 0.5)
                        return { kind: "in", row: row, index: i, target: null }
                    if (i < row.areas.length - 1 && across > 1 - sideShare || !fans)
                        return { kind: "in", row: row, index: i + 1, target: null }
                    return { kind: "fan", row: row, index: i, target: row.frames[i] }
                }

        // Beside an end of a group. Its own one that it left only takes it back with its top about level, so it can be
        // pulled up or down out of it.
        let best = null
        for (const row of rows) {
            const first = row.areas[0], last = row.areas[row.areas.length - 1]
            if (y >= first.y + heightOf(row) || y + h <= first.y || row === leftRow && Math.abs(y - first.y) > near)
                continue
            for (const [index, distance] of [[0, Math.abs(x + w + g + workspace.fanRoom(row.frames[0]) - first.x)],
                                             [row.areas.length, Math.abs(x - g - workspace.fanRoom(dragGroup[0]) - last.x - last.width)]]) {
                const held = spot !== null && spot.kind === "edge" && spot.row === row && spot.index === index
                if (distance <= (held ? release : near) && (best === null || distance < best.distance))
                    best = { kind: "edge", row: row, index: index, target: null, distance: distance }
            }
        }
        if (best !== null || dragGroup.length > 1)
            return best

        // The pointer is on none (it can hold the tab above it), but it covers at least half of one, or is that much on it
        for (const row of rows)
            for (const [i, a] of row.areas.entries()) {
                const across = -workspace.gapX(Qt.rect(x, y, w, h), a), down = -workspace.gapY(Qt.rect(x, y, w, h), a)
                if (across > 0 && down > 0 && across * down >= Math.min(w * h, a.width * a.height) / 2 && workspace.canFan(dragGroup[0], row.frames[i]))
                    return { kind: "fan", row: row, index: i, target: row.frames[i] }
            }
        return null
    }

    // Let go: into its place in a group, or fanned behind the one it's dropped on. Dropped over others, it goes back to where
    // it was picked up: into its fan again, if it was pulled out of one.
    function dropped(frame) {
        if (movingFrame !== frame)
            return
        const group = dragGroup, target = mergeTarget
        // Where it's drawn from its place, to glide in from there
        let from = Qt.point(frame.dragShift.x, frame.dragShift.y)
        if (spot === null) {
            const g = workspace.components.componentGap
            const inWay = group.some(m => rows.some(row => row.areas.some((a, i) => workspace.gapX(m.area, a) < g && workspace.gapY(m.area, a) < g
                                                    || workspace.grouping && !workspace.manualGrouping && workspace.touching(m, row.frames[i]))))
            if (inWay && pulledFrom === null) {
                from = Qt.point(moved.x, moved.y)
                workspace.putRows(startRows)
            } else if (inWay) {
                workspace.fan(frame, pulledFrom)
            }
        }
        for (const f of group) {
            f.dragShift = Qt.point(0, 0)
            f.glideBy(from.x, from.y)
        }
        mergeTarget = null
        spot = null
        if (target !== null) {
            workspace.fan(frame, target)
            workspace.forgetColumn(frame)
        }
        dragGroup = []
        pulledFrom = null
        home = null
        leftRow = null
        movingFrame = null
        // The groups may have changed: their names follow them
        Qt.callLater(workspace.syncGroupNames)
    }
}
