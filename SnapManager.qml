import QtQuick
import "LiftKeyframes.js" as LiftKeyframes

// Moves the components on the workspace as they're dragged, snaps them to the others, and says when each lifts and
// lies down again (ComponentFrame.qml plays how, LiftKeyframes.js). Workspace.qml has one, and passes on what the
// components send it: pressed, dragged, let go.
//
// Pressed, a component lifts, and so does the rest of its group (the components joined to it), one after another:
// each starts as the side of the one before it that faces it starts lifting, lifting from that side. As their
// edges grow out, they move apart to keep the same gap between them (ComponentFrame liftShift).
// Dragged, it moves with the pointer, its group with it (just it once held still, solo). Nothing is pushed out of its
// way. When an edge of what's dragged comes within snapDistance of another component, side by side with it, it snaps
// there, one gap away, gliding into place, and plays Snap; corners line up too when they're close. It lets go of the
// snap again once dragged snapRelease away. Let go over other components, it goes back to where it was picked up.
QtObject {
    id: manager

    // The workspace it moves the components on (Workspace.qml)
    required property Item workspace
    // On screen, in px: how near an edge has to come to snap, and how far it's dragged away to let go of it again
    // (LiftKeyframes.js, from the snapping tool)
    property real snapDistance: LiftKeyframes.snapDistance
    property real snapRelease: LiftKeyframes.snapRelease

    // The component being dragged, or null when nothing is
    property ComponentFrame movingFrame: null
    // The components moving with it: its whole group, or just it when it was held still first (solo)
    property var dragGroup: []
    // Where each of them was when the drag started
    property var dragStarts: []
    // Where in the dragged one the pointer picked it up, at full size
    property point grabOffset
    // How far they've been moved from where they started
    property point moved
    // The component the dragged one will be fanned behind if let go now, or null (Workspace.qml mergeTargetFor())
    property ComponentFrame mergeTarget: null
    // The one the dragged one was fanned behind before this drag pulled it out, or null. Let go over others, it goes
    // back into that one's fan.
    property ComponentFrame pulledFrom: null
    // The snap now: { member: which of dragGroup is snapped, edge: its side that is ("left", "right", "top",
    // "bottom"), target: the component it's snapped to, x, y: where member goes (null for a way that's free) }, or null
    property var snap: null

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

    // Pressed at this point in it: it lifts from there, and the rest of its group after it, each from the side
    // facing the one it's joined to that lifted first
    function pressed(frame, position) {
        ++round
        snap = null
        const group = workspace.groupOf(frame)
        const angle = Math.hypot(frame.width / 2 - position.x, frame.height / 2 - position.y) < 1 ? 0
            : Math.atan2(frame.height / 2 - position.y, frame.width / 2 - position.x)
        frame.liftRound = round
        frame.liftParent = null
        frame.press(angle, 0)
        // When each starts, and the way it lifts: the next is always the one that can start soonest
        const starts = new Map([[frame, { t: 0, angle: angle }]])
        for (;;) {
            let next = null
            for (const [a, from] of starts)
                for (const b of group) {
                    if (starts.has(b) || !workspace.touching(a.area, b.area))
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
        lifted = Array.from(starts.keys())

        // The title: joined to the top side of the topmost one, so it starts when that side does
        const base = group.reduce((a, b) => b.area.y < a.area.y || b.area.y === a.area.y && b.area.x < a.area.x ? b : a)
        const from = starts.get(base)
        const side = -Math.sin(from.angle) >= 0 ? "far" : "near"
        titleLift = { base: base, delay: from.t + LiftKeyframes.pressSideStart(side), members: group }
    }

    // Let go: everything the press lifted lies down again; the snapped one, from its snapped edge
    function released() {
        for (const f of lifted)
            f.letGo(snap !== null && snap.member === f)
        lifted = []
        titleLift = null
    }

    // Held still, so the drag moves just it: the rest of its group is quickly back flat in its own place (settle()),
    // and moves no more with it. It keeps the gaps from no one now, gliding back from where it was moved to for them.
    function soloed(frame) {
        // All of them from where they're drawn now, before any stops keeping its gaps
        const was = frame.liftShift
        const others = lifted.filter(f => f !== frame)
        for (const f of others)
            f.settle()
        for (const f of others)
            f.liftRound = -1
        lifted = lifted.filter(f => f === frame)
        // Its group's title lies down with the rest of the group, and its own title, once it's away from them, is
        // lifted with it. One on its own keeps its title lifted as it was.
        if (others.length > 0)
            titleLift = { base: frame, delay: 0, members: [frame] }
        frame.liftParent = null
        frame.glideBy(was.x, was.y)
    }

    // Keeps the gaps from `root` out: the others in the drag move away from it as they lift (liftShift), each from
    // the one it's joined to on the way to root. Where each is drawn stays where it was, gliding over to its new place.
    function relink(root) {
        const was = dragGroup.map(f => f.liftShift)
        const done = [root]
        root.liftParent = null
        for (let i = 0; i < done.length; ++i)
            for (const b of dragGroup)
                if (!done.includes(b) && workspace.touching(done[i].area, b.area)) {
                    b.liftParent = done[i]
                    b.liftAxis = axisBetween(done[i], b)
                    done.push(b)
                }
        dragGroup.forEach((f, i) => f.glideBy(was[i].x - f.liftShift.x, was[i].y - f.liftShift.y))
    }

    function dragStarted(frame) {
        const components = workspace.components
        // A fanned one is pulled out of its fan, and dragged on its own
        pulledFrom = frame.fanned ? workspace.pullOut(frame) : null
        components.startChange()
        workspace.boundsAtDragStart = components.bounds
        dragGroup = frame.solo || pulledFrom !== null ? [frame] : workspace.groupOf(frame)
        dragStarts = dragGroup.map(f => Qt.rect(f.area.x, f.area.y, f.area.width, f.area.height))
        const p = frame.parent.mapFromItem(null, frame.dragPressPoint.x, frame.dragPressPoint.y)
        grabOffset = Qt.point(p.x - frame.area.x, p.y - frame.area.y)
        moved = Qt.point(0, 0)
        snap = null
        movingFrame = frame
    }

    // The pointer moved: everything dragged goes where it puts it, or snapped next to another component
    function dragMoved(frame) {
        if (movingFrame !== frame)
            return
        mergeTarget = workspace.mergeTargetFor(frame)
        const i = dragGroup.indexOf(frame)
        const p = frame.parent.mapFromItem(null, frame.dragPoint.x, frame.dragPoint.y)
        let to = Qt.point(Math.round(p.x - grabOffset.x - dragStarts[i].x), Math.round(p.y - grabOffset.y - dragStarts[i].y))

        const was = snap
        snap = mergeTarget !== null ? null : findSnap(to)
        if (snap !== null) {
            const start = dragStarts[dragGroup.indexOf(snap.member)]
            to = Qt.point(snap.x !== null ? snap.x - start.x : to.x, snap.y !== null ? snap.y - start.y : to.y)
        }
        const same = (a, b) => a === null ? b === null
            : b !== null && a.member === b.member && a.edge === b.edge && a.target === b.target && a.x === b.x && a.y === b.y
        if (!same(was, snap)) {
            // Snapped, let go of the snap, or snapped elsewhere: glide there from where it's drawn now
            for (const f of dragGroup)
                f.glideBy(moved.x - to.x, moved.y - to.y)
            if (was !== null && (snap === null || snap.member !== was.member))
                was.member.unsnap()
            if (snap !== null && (was === null || was.edge !== snap.edge || was.member !== snap.member)) {
                const e = snap.edge
                snap.member.snapTo(Math.atan2(e === "top" ? 1 : e === "bottom" ? -1 : 0, e === "left" ? 1 : e === "right" ? -1 : 0))
            }
            // The snapped one keeps its place; the others keep their gaps from it
            if (snap !== null && (was === null || snap.member !== was.member))
                relink(snap.member)
            else if (snap === null && was !== null)
                relink(frame)
        }
        if (to.x !== moved.x || to.y !== moved.y) {
            moved = to
            workspace.components.moveComponents(dragGroup.map(f => f.index), to.x, to.y)
        }
    }

    // Where what's dragged snaps to, moved this far from where it started: next to the nearest edge of another
    // component within snapDistance and side by side with it, plus its corners lined up with that one's when they're
    // close. Once snapped, it holds on until dragged snapRelease away. Null: nowhere.
    function findSnap(to) {
        const g = workspace.components.componentGap
        const near = snapDistance / workspace.zoom, release = snapRelease / workspace.zoom
        const others = workspace.frames().filter(f => !dragGroup.includes(f))
        let best = null
        dragGroup.forEach((m, i) => {
            const w = dragStarts[i].width, h = dragStarts[i].height
            const fx = dragStarts[i].x + to.x, fy = dragStarts[i].y + to.y
            for (const o of others) {
                const b = o.area
                const options = []
                if (fy < b.y + b.height && fy + h > b.y) {
                    options.push({ edge: "left", x: b.x + b.width + g, distance: Math.abs(fx - (b.x + b.width + g)) })
                    options.push({ edge: "right", x: b.x - g - w, distance: Math.abs(fx + w - (b.x - g)) })
                }
                if (fx < b.x + b.width && fx + w > b.x) {
                    options.push({ edge: "top", y: b.y + b.height + g, distance: Math.abs(fy - (b.y + b.height + g)) })
                    options.push({ edge: "bottom", y: b.y - g - h, distance: Math.abs(fy + h - (b.y - g)) })
                }
                for (const option of options) {
                    const held = snap !== null && snap.member === m && snap.edge === option.edge && snap.target === o
                    if (option.distance <= (held ? release : near) && (best === null || option.distance < best.distance))
                        best = Object.assign(option, { member: m, target: o, free: option.x !== undefined ? fy : fx, w: w, h: h })
                }
            }
        })
        if (best === null)
            return null
        // The corners: the two ends of the snapped edge lined up with the other component's
        const b = best.target.area
        const across = best.x !== undefined
        const ends = across ? [b.y, b.y + b.height - best.h] : [b.x, b.x + b.width - best.w]
        const held = snap !== null && snap.member === best.member && snap.target === best.target && (across ? snap.y : snap.x) !== null
        let corner = null
        for (const end of ends)
            if (Math.abs(best.free - end) <= (held ? release : near) && (corner === null || Math.abs(best.free - end) < Math.abs(best.free - corner)))
                corner = end
        return { member: best.member, edge: best.edge, target: best.target,
                 x: across ? best.x : corner, y: across ? corner : best.y }
    }

    // Let go: dropped on another component, it's fanned behind that one. Dropped over others, it goes back to where it
    // was picked up: into its fan again, if it was pulled out of one.
    function dropped(frame) {
        if (movingFrame !== frame)
            return
        const group = dragGroup
        if (mergeTarget !== null) {
            const target = mergeTarget
            mergeTarget = null
            snap = null
            workspace.fan(frame, target)
        } else {
            const g = workspace.components.componentGap
            const others = workspace.frames().filter(f => !group.includes(f))
            const overlaps = group.some(m => others.some(o => workspace.gapX(m.area, o.area) < g && workspace.gapY(m.area, o.area) < g))
            if (overlaps) {
                if (snap !== null)
                    snap.member.unsnap()
                snap = null
                if (pulledFrom !== null) {
                    workspace.fan(frame, pulledFrom)
                } else {
                    for (const f of group)
                        f.glideBy(moved.x, moved.y)
                    workspace.components.moveComponents(group.map(f => f.index), 0, 0)
                }
            }
        }
        dragGroup = []
        pulledFrom = null
        movingFrame = null
        // The groups may have changed: their names follow them
        Qt.callLater(workspace.syncGroupNames)
    }
}
