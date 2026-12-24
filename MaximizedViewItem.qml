pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Dialogs
import QtQuick.Shapes
import QtQuick.Effects

// Shows components big and usable, in front of the workspace and OverlayView.
// show() moves a component's frame itself in here, out of the workspace, and grows it from where it was.
// The workspace behind flies in with the first one, as if the camera went to it (like the prototype): its place on the
// workspace grows and slides exactly as it does here, so the two stay together and the others move out of the way.
// The other components are reached through the lens (LensItem.qml), which can show one here too. They're laid out in rows of two, the last one in the middle when there's an odd number,
// placed like on the workspace: higher ones in higher rows, left ones on the left,
// as big as fits in nearly the whole window (MaximizedSize.qml area()), each keeping its shape (two side by side: halves).
// Their corners resize them, like on the workspace. Above each, at the right, a glass button
// puts that one back (minimize()), and a glass X button deletes it.
// Clicking outside them shrinks them all back to their places and hands them back to the workspace, while the
// workspace flies back out to where it was. Being the
// same frames, they keep everything done to them, like a note's edits or the page a web view is on.
// One resized here takes its new shape in its place on the workspace, keeping about the same size.
Item {
    id: view

    // The workspace the components come from and go back to
    required property Workspace workspace
    // The components shown here, in the order they were shown
    property list<ComponentFrame> frames
    // The ones that were resized here
    property list<ComponentFrame> resizedFrames
    // True while they shrink back
    property bool shrinking: false
    // The workspace's view before the first one was shown here: its zoom, and how far it was scrolled.
    // It flies back there when they shrink back.
    property real viewZoom: 1
    property point viewScroll
    // True from when the first one has finished growing until they start shrinking back. Showing more of them
    // meanwhile doesn't change it. The lens (LensItem.qml) is there while it's true.
    property bool arrived: false
    // Where the placeholder for one carried out of the lens is drawn, in front of the veil over everything else (Main.qml).
    // It fills the window like this does, so a place here is the same place there.
    required property Item clearLayer

    // The shape (width divided by height) of each shown component, in the same order as frames
    property list<real> aspects

    // True to maximize the ones fanned behind a component with it. False: just it.
    readonly property bool maximizeFan: true
    // True while they're shown in columns, side by side, scrolled sideways: more than two of them. (Two are halves, as
    // always, which is the same two columns.) The first has a column of its own, the others share theirs two by two, one
    // above the other.
    readonly property bool strip: maximizeFan && frames.length > 2
    readonly property int stripColumns: 1 + Math.ceil((frames.length - 1) / 2)
    readonly property real stripGap: 24
    // The space kept on each side, for the next and previous columns to peek in, when there are more than two
    readonly property real stripInset: stripColumns > 2 ? 80 : MaximizedSize.sideMargin
    // Two columns fill the window, less that
    readonly property real columnWidth: Math.max(1, Math.round((width - 2 * stripInset - stripGap) / 2))
    readonly property real stripWidth: 2 * MaximizedSize.sideMargin + stripColumns * (columnWidth + stripGap) - stripGap
    // Where the one at this place in frames goes in the columns, its tab included, before scrolling
    function stripCard(i) {
        const place = MaximizedSize.area(width, height)
        const column = Math.ceil(i / 2), half = Math.round((place.height - stripGap) / 2)
        return Qt.rect(place.x + column * (columnWidth + stripGap), i > 0 && i % 2 === 0 ? place.y + half + stripGap : place.y,
                       columnWidth, i === 0 ? place.height : half)
    }
    // True for the columns to scroll page by page: they only come to rest with whole columns showing, the next and previous
    // ones peeking in. Each scroll goes one column on, so one that was only peeking in is all there. A longer drag goes on
    // as many as it went past. False: they rest wherever they're let go.
    readonly property bool paged: true
    // The places they rest at: the first two columns at the left edge, the last two at the right one, two others in the middle
    readonly property list<real> stops: {
        const all = [0], last = Math.max(0, stripWidth - width)
        for (let i = 1; i < stripColumns - 2; i++)
            all.push(i * (columnWidth + stripGap) + MaximizedSize.sideMargin - stripInset)
        return last > 0 ? all.concat([last]) : all
    }
    function nearestStop(x) {
        return stops.reduce((best, stop) => Math.abs(stop - x) < Math.abs(best - x) ? stop : best, 0)
    }
    // The next one from there, to the right (1) or left (-1); at the end, the last one that way
    function nextStop(x, direction) {
        return direction > 0 ? stops.find(stop => stop > x + 1) ?? stops[stops.length - 1]
                             : Array.from(stops).reverse().find(stop => stop < x - 1) ?? 0
    }
    function scrollToStop(x) {
        pager.stop()
        if (Math.abs(x - scroller.contentX) < 1)
            return
        pager.to = x
        pager.start()
    }
    NumberAnimation {
        id: pager
        target: scroller
        property: "contentX"
        duration: 420
        easing.type: Easing.OutCubic
    }
    // How much of its column is scrolled past the left of the window (below 0) or the right (above 0), -1..1
    function stripOut(i) {
        const x = stripCard(i).x - scroller.contentX
        return Math.max(-1, Math.min(0, x / columnWidth)) + Math.min(1, Math.max(0, (x + columnWidth - width) / columnWidth))
    }
    // The size of the component itself there, at full size
    function stripSize(i) {
        const card = stripCard(i)
        return Qt.size(card.width, Math.max(1, card.height - (i < frames.length && twoTabRows(frames[i], card.width) ? 2 : 1) * closeSpace))
    }
    // ... and where it's drawn, scrolled: smaller the more of it is out of the window, staying level, and next to the
    // column beside it
    function stripSlot(i) {
        const card = stripCard(i), size = stripSize(i), out = stripOut(i)
        const scale = 1 - 0.18 * Math.abs(out)
        const x = card.x - scroller.contentX + (out < 0 ? card.width * (1 - scale) : 0)
        const y = card.y + card.height * (1 - scale) / 2 + (card.height - size.height) * scale
        return Qt.rect(Math.round(x), Math.round(y), Math.round(size.width * scale), Math.round(size.height * scale))
    }
    // ... and how much it's seen: fainter the more of it is out
    function fadeOf(i) {
        return strip ? 1 - 0.4 * Math.abs(stripOut(i)) : 1
    }
    // How much smaller than full size it's drawn there, for its tab and buttons to be too. In columns, it's laid out at
    // its full size there (heldLayout), so what's in it is shrunk as one.
    function scaleOf(frame) {
        return strip && frame.layoutHeld ? frame.width / frame.heldLayout.width : 1
    }
    // Lays each out for its column
    function holdStripLayout() {
        frames.forEach((frame, i) => frame.heldLayout = Qt.binding(() => view.strip ? view.stripSize(i) : Qt.size(0, 0)))
    }

    // Real apps' windows (AppSnapshotItem) can't move along smoothly, so they're hidden while the columns are scrolled, or
    // the shown ones slide to other places, and come back once that stops. Only those of columns that are all on screen:
    // one that's just peeking in shows its picture.
    readonly property bool moving: scroller.moving || outside.swiping || pager.running || sliding && glide.running
    onMovingChanged: hideWindows()
    function hideWindows() {
        frames.forEach((frame, i) => frame.windowHidden = moving || strip && Math.abs(stripOut(i)) > 0.001)
    }

    // The space left above each one for its tab, with its X button (MaximizedSize.qml)
    readonly property real closeSpace: MaximizedSize.closeSpace

    // Where each shown component sits once grown, in the same order as frames: in rows of two, the last one
    // in the middle when there's an odd number, in the middle of where maximized components go (MaximizedSize.qml
    // area()). All rows are as tall as each other, as tall as fits there, with 20 pixels between them, counting the
    // space for the X button above each one (closeSpace). Each keeps its shape: everything in a component is shrunk as
    // one (ComponentFrame), so it only grows, nothing in it is laid out again.
    // Two, side by side, are the exception, like the prototype's (split.js halves()): they share that space in two
    // halves, 12 pixels apart (MaximizedSize.qml splitGap), edge to edge, each as tall as there is room for. Each takes its half's shape (what's in it is laid
    // out again for it), except a picture, which keeps its shape: as big as fits in its half, in its middle.
    // While room is made for one more (roomSide), its empty slot is in it too, on that side (slotAspects, slotKeeps);
    // each shown one's slot is then slotOf() its place in frames.
    readonly property list<rect> layout: layoutOf(slotAspects, slotKeeps)
    // The same, for components of these shapes; `keeps` says, for each, whether it keeps its shape side by side (a
    // picture)
    function layoutOf(aspects, keeps) {
        const gap = 20
        const place = MaximizedSize.area(width, height)
        if (aspects.length === 2) {
            const split = MaximizedSize.splitGap
            // The left one takes leftShare of the width (splitShare), the right one the rest
            const leftWidth = (place.width - split) * leftShare, halfHeight = place.height - closeSpace
            const top = place.y + closeSpace
            return aspects.map((aspect, i) => {
                const x = i === 0 ? place.x : place.x + leftWidth + split
                const halfWidth = i === 0 ? leftWidth : place.width - split - leftWidth
                if (!(keeps?.[i] ?? false))
                    return Qt.rect(Math.round(x), Math.round(top), Math.round(halfWidth), Math.round(halfHeight))
                // A picture: as big as fits, keeping its shape, in the middle of its half
                const w = Math.min(halfWidth, halfHeight * aspect), h = w / aspect
                return Qt.rect(Math.round(x + (halfWidth - w) / 2), Math.round(top + (halfHeight - h) / 2), Math.round(w), Math.round(h))
            })
        }
        const rows = []
        for (let i = 0; i < aspects.length; i += 2)
            rows.push(aspects.slice(i, i + 2))
        const sum = (row) => row.reduce((a, b) => a + b, 0)
        let rowHeight = (place.height - gap * (rows.length - 1)) / rows.length - closeSpace
        for (const row of rows)
            rowHeight = Math.min(rowHeight, (place.width - gap * (row.length - 1)) / sum(row))
        const top = place.y + (place.height - (closeSpace + rowHeight) * rows.length - gap * (rows.length - 1)) / 2
        const rects = []
        rows.forEach((row, r) => {
            const rowWidth = rowHeight * sum(row) + gap * (row.length - 1)
            let x = place.x + (place.width - rowWidth) / 2
            for (const aspect of row) {
                // On whole pixels, so what's inside isn't drawn between them and blurred
                rects.push(Qt.rect(Math.round(x), Math.round(top + r * (closeSpace + rowHeight + gap) + closeSpace),
                                   Math.round(rowHeight * aspect), Math.round(rowHeight)))
                x += rowHeight * aspect + gap
            }
        })
        return rects
    }

    // Two side by side: how much of the width the first in frames takes, 0..1. The handle between them changes it
    // (splitHandle). Each new pair starts at halves (show()).
    property real splitShare: 0.5
    // ... and how much the one on the left takes: the first's, or while they've traded halves, the other's, each still at
    // least 220 pixels wide if the window gets narrower. With one shown and room made beside it, halves.
    readonly property real leftShare: frames.length !== 2 ? 0.5 : allowedShare(flipped ? 1 - splitShare : splitShare)
    // The share that leaves each at least 220 pixels wide (the prototype's), closest to `share`
    function allowedShare(share) {
        const all = MaximizedSize.area(width, height).width - MaximizedSize.splitGap
        const least = Math.min(0.5, 220 / Math.max(1, all))
        return Math.min(1 - least, Math.max(least, share))
    }

    // Room for one more beside the one shown, while one is carried out of the lens over this view, like the prototype's
    // (renderer.js sideAt(), setPreview()): over the left half of where maximized components go (MaximizedSize.qml:
    // nearly the whole window, area()), room on the left; over the right half, on the right; elsewhere (the margins round
    // them, or the lens itself), none. The one shown glides over to make it, and back when there's none.
    // Only with one shown, while it's not growing, shrinking or switching.
    // Which side the room is on: 0 left, 1 right, -1 none
    property int roomSide: -1
    // The shape (width divided by height) of the one it's for
    property real roomAspect: 1
    // ... and whether it keeps its shape side by side (a picture: ComponentFrame isPicture)
    property bool roomKeeps: false
    // The shapes of the slots: the shown ones', with the room's on its side; and whether each keeps its shape
    readonly property list<real> slotAspects: {
        const all = Array.from(aspects)
        if (roomSide >= 0)
            all.splice(roomSide, 0, roomAspect)
        return flipped ? all.reverse() : all
    }
    readonly property var slotKeeps: {
        const all = frames.map(f => f.isPicture)
        if (roomSide >= 0)
            all.splice(roomSide, 0, roomKeeps)
        return flipped ? all.reverse() : all
    }
    // The slot of the shown one at this place in frames: after the room, one further along; flipped, the other one's
    function slotOf(i) {
        if (flipped)
            return 1 - i
        return roomSide >= 0 && i >= roomSide ? i + 1 : i
    }
    // True when a component this wide is too narrow for its tab's items on one row: the ones that can go on a second
    // row go under the tab (ExpandedNavigationContainerItem wrapped), its X button staying beside the tab
    function twoTabRows(frame, width) {
        return frame.oneRowTabWidth > 0 && width < frame.oneRowTabWidth + MaximizedSize.buttonsSpace
    }
    // The space above this one for its tab, with the second row when it has one
    function tabSpace(frame) {
        return twoTabRows(frame, frame.width / scaleOf(frame)) ? 2 * closeSpace : closeSpace
    }
    // Where the shown one at this place in frames goes: its slot, less room at the top for a second row on its tab
    function frameSlot(i) {
        if (strip)
            return i < frames.length ? stripSlot(i) : Qt.rect(0, 0, 0, 0)
        const slot = layout[slotOf(i)], frame = frames[i]
        if (!frame || !twoTabRows(frame, slot.width))
            return slot
        return Qt.rect(slot.x, slot.y + closeSpace, slot.width, slot.height - closeSpace)
    }
    // Where each shown one goes, in the same order as frames
    function frameSlots() {
        return frames.map((frame, i) => frameSlot(i))
    }
    // Each shown one follows its slot from now on, so they follow the window's size
    function followLayout() {
        frames.forEach((frame, i) => {
            frame.x = Qt.binding(() => view.frameSlot(i).x)
            frame.y = Qt.binding(() => view.frameSlot(i).y)
            frame.width = Qt.binding(() => view.frameSlot(i).width)
            frame.height = Qt.binding(() => view.frameSlot(i).height)
            frame.opacity = Qt.binding(() => view.fadeOf(i))
        })
        if (strip)
            holdStripLayout()
        hideWindows()
    }
    // The lens (LensItem.qml) says one is carried (`frame`), the pointer at `point` in this view; or that none is, or
    // it's over the lens (null): room is made, moved over or taken away to match
    function previewDrop(frame, point) {
        let side = -1
        if (frame !== null && frames.length === 1 && arrived && !shrinking && !switching) {
            const place = MaximizedSize.area(width, height)
            if (point.x >= place.x && point.x <= place.x + place.width && point.y >= place.y && point.y <= place.y + place.height)
                side = point.x < place.x + place.width / 2 ? 0 : 1
        }
        if (side === roomSide)
            return
        slideAfter(() => {
            if (side >= 0) {
                roomAspect = frame.aspect
                roomKeeps = frame.isPicture
                roomFrame = frame
            }
            roomSide = side
        })
    }
    // Changes the slots, by calling `change`, and slides each shown one from where it is to its new one
    function slideAfter(change) {
        // Where each shown one is now, before the slots change. (Setting each to where it already is doesn't stop it
        // following its slot: it would jump to its new one as soon as they change.)
        const shown = Array.from(frames), starts = shown.map(f => Qt.rect(f.x, f.y, f.width, f.height))
        change()
        // Each put back where it was (no longer following its slot), to glide from there to its new one
        shown.forEach((frame, i) => {
            frame.x = starts[i].x
            frame.y = starts[i].y
            frame.width = starts[i].width
            frame.height = starts[i].height
        })
        // A slide: each laid out once, for the slot it's going to, and only stretched on the way (ComponentFrame
        // heldLayout)
        const slots = frameSlots()
        glideTo(slots, true)
        if (!strip)
            frames.forEach((frame, i) => frame.heldLayout = frame.layoutFor(slots[i].width, slots[i].height))
    }

    // Swapping two side by side, like the prototype's (renderer.js dragSides()): one is carried by the row above it (its
    // tab, or the empty part), in front of the other. Each time the pointer crosses the middle, the other slides to the
    // half left free. Let go, the one carried slides into its half.
    // The one carried (or carried last), true while it's in the hand, and where it was picked up
    property ComponentFrame carriedFrame: null
    property bool carrying: false
    property point carriedFrom
    // True while the two have traded halves but it's still in the hand. Their order in frames only changes once it's let
    // go (letGo()): that makes their tabs anew, which would end the drag.
    property bool flipped: false
    // The one in front of the other: the one carried, until it has slid into its half
    readonly property ComponentFrame frontFrame: carrying || glide.running ? carriedFrame : null
    Binding {
        target: view.frontFrame
        property: "z"
        value: 3
        when: view.frontFrame !== null
    }
    function pickUp(frame) {
        carriedFrame = frame
        carriedFrom = Qt.point(frame.x, frame.y)
        carrying = true
    }
    // Moved this far from where it was picked up, the pointer now at `pointerX`. Up and down, it only follows a quarter
    // of the way, so it stays about level.
    function carry(dx, dy, pointerX) {
        carriedFrame.x = carriedFrom.x + dx
        carriedFrame.y = carriedFrom.y + dy / 4
        if ((pointerX < width / 2 ? 0 : 1) !== slotOf(frames.indexOf(carriedFrame)))
            slideAfter(() => flipped = !flipped)
    }
    function letGo() {
        slideAfter(() => {
            carrying = false
            if (flipped) {
                frames = Array.from(frames).reverse()
                aspects = Array.from(aspects).reverse()
                // Each keeps its width
                splitShare = 1 - splitShare
                flipped = false
            }
        })
        keepSideBySide()
    }

    // The one room is made for (its name and colour, on its placeholder)
    property ComponentFrame roomFrame: null
    // The lens says the one it carried was let go, its picture at `from` in this view: with room made for it, it's
    // shown there, beside the one shown, growing from its picture into the room (show()), and this says so (true);
    // with none, nothing happens (false)
    function dropInRoom(frame, from) {
        if (roomSide < 0 || frame !== roomFrame)
            return false
        show(frame, from, roomSide)
        return true
    }

    // Where room is made, a placeholder for the one it's for, like the prototype's (style.css .split-ph,
    // renderer.js phFrame()): a see-through panel, a soft white wash with round corners, a faint shadow under it and a
    // faint glow round it in that one's group colour, its name in the middle. One for each side: it fades in on its
    // side as room is made there (about a quarter of a second, the prototype's 260 ms), and out where it was as the
    // room goes. It fills its slot, but never reaches past the one shown, which is gliding aside (or back): so it grows
    // in from the edge as that one makes room, and narrows as it takes the room back, like the prototype's.
    // It's drawn in front of the veil (clearLayer), so it's clear while everything round it is blurred.
    Repeater {
        parent: view.clearLayer
        model: 2
        Item {
            id: placeholder
            required property int index
            // Its slot: while room is made on its side, where it is (it follows the window's size); after, where it was
            readonly property bool here: view.roomSide === index
            readonly property rect target: here && index < view.layout.length ? view.layout[index] : Qt.rect(0, 0, 0, 0)
            property rect slot
            onTargetChanged: if (here) slot = target
            // Left or right of it, the one shown, 12 pixels apart (MaximizedSize.qml splitGap)
            readonly property Item shown: view.frames.length > 0 ? view.frames[0] : null
            readonly property real fromX: index === 1 && shown !== null
                ? Math.max(slot.x, shown.x + shown.width + MaximizedSize.splitGap) : slot.x
            readonly property real toX: index === 0 && shown !== null
                ? Math.min(slot.x + slot.width, shown.x - MaximizedSize.splitGap) : slot.x + slot.width
            x: fromX
            y: slot.y
            width: Math.max(0, toX - fromX)
            height: slot.height
            opacity: here ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }
            visible: opacity > 0.001 && width >= 1 && view.roomFrame !== null
            // Its colour: the group's glow, or for a group with no colour, a soft grey-blue (the prototype's)
            readonly property color tint: {
                const c = view.roomFrame !== null ? view.roomFrame.glowColor : "white"
                return Math.max(c.r, c.g, c.b) - Math.min(c.r, c.g, c.b) < 30 / 255 ? Qt.rgba(120 / 255, 130 / 255, 150 / 255, 1) : c
            }

            // The faint shadow under it, and the faint glow round it
            RectangularShadow {
                anchors.fill: parent
                offset.y: 12
                blur: 36
                radius: 24
                color: Qt.rgba(10 / 255, 20 / 255, 40 / 255, 0.08)
            }
            RectangularShadow {
                anchors.fill: parent
                blur: 30
                radius: 24
                color: Qt.alpha(placeholder.tint, 0.18)
            }
            // The see-through panel: a soft white wash, stronger at the top and bottom
            Rectangle {
                anchors.fill: parent
                radius: 24
                gradient: Gradient {
                    GradientStop { position: 0; color: Qt.rgba(1, 1, 1, 0.34) }
                    GradientStop { position: 0.55; color: Qt.rgba(1, 1, 1, 0.16) }
                    GradientStop { position: 1; color: Qt.rgba(1, 1, 1, 0.24) }
                }
            }
            // Its name, in the workspace's title colour, once it's wide enough for it (from 90 pixels, all of it at 230)
            Text {
                anchors.centerIn: parent
                width: Math.min(parent.width * 0.8, implicitWidth)
                text: view.roomFrame !== null ? view.workspace.componentTitle(view.roomFrame) : ""
                elide: Text.ElideRight
                color: "#5b5bd6"
                font.pixelSize: 19
                font.bold: true
                opacity: Math.min(1, Math.max(0, (placeholder.width - 90) / 140))
            }
        }
    }

    // What's shown for these: for a copy (CopyItem), the one it's a copy of, from the copy's place and back to it
    // (ComponentFrame openedFrom). Each only once: one that's among these itself is shown from its own place.
    function toShow(components) {
        const all = []
        for (const component of components) {
            const real = component.original ?? component
            if (all.includes(real) || real === goingBack || real !== component && components.includes(real))
                continue
            if (real !== component && !frames.includes(real))
                real.openedFrom = component
            all.push(real)
        }
        return all
    }

    // Shows this component here too, growing from `from` in this item's coordinates:
    // its thumbnail, or where it's drawn on the workspace when not given
    // Put beside one shown, `side` says where: 0 on its left, 1 on its right; not given, by their places on the workspace.
    function show(wanted, from, side) {
        if (shrinking || switching || carrying)
            return
        // The ones fanned behind it come with it, each from where it's drawn in the fan
        if (maximizeFan && frames.length === 0) {
            const fan = workspace.fannedBehind(wanted)
            if (fan.length > 0) {
                showFan(wanted, fan)
                return
            }
        }
        const component = toShow([wanted])[0]
        if (!component || frames.includes(component))
            return
        // Beside others in columns: last, the others sliding over to make room, scrolled to it
        if (maximizeFan && frames.length > 1) {
            const at = from ?? workspace.areaIn(workspace.homeOf(component), view)
            slideAfter(() => {
                lift(component, at)
                aspects = Array.from(aspects).concat([component.aspect])
                frames = Array.from(frames).concat([component])
                scroller.contentX = Math.max(0, stripWidth - width)
            })
            keepSideBySide()
            return
        }
        roomSide = -1
        splitShare = 0.5
        lift(component, from ?? workspace.areaIn(workspace.homeOf(component), view))
        // Placed on the side given; or like on the workspace: the higher ones in the higher rows, and in each row, left
        // to right
        let ordered = []
        if (side === 0 || side === 1) {
            ordered = side === 0 ? [component].concat(Array.from(frames)) : Array.from(frames).concat([component])
        } else {
            const middle = (f) => Qt.point(f.place.area.x + f.place.area.width / 2, f.place.area.y + f.place.area.height / 2)
            const byHeight = frames.concat([component]).sort((a, b) => middle(a).y - middle(b).y)
            for (let i = 0; i < byHeight.length; i += 2)
                ordered.push(...byHeight.slice(i, i + 2).sort((a, b) => middle(a).x - middle(b).x))
        }
        // Each keeps the shape it has: the ones already shown the one they were given (even if resized here, and not
        // the shape of a half they may be in now), the new one its shape on the workspace
        const known = new Map(Array.from(frames).map((f, i) => [f, aspects[i]]))
        aspects = ordered.map(f => known.get(f) ?? f.aspect)
        frames = ordered
        // The first one: the workspace flies in with it, its place there ending up exactly where it's shown here
        if (frames.length === 1)
            flyIn(component, layout[0])
        glideTo(frameSlots())
        if (frames.length > 1)
            keepSideBySide()
    }
    // Takes a component off the workspace into this view, at this place here
    function lift(component, at) {
        component.maximized = true
        component.parent = view
        component.x = at.x
        component.y = at.y
        component.width = at.width
        component.height = at.height
        // One from a fan straightens on the way
        component.rotation = 0
    }
    // The workspace flies in with the first one, its place there ending up at `to` here
    function flyIn(component, to) {
        viewZoom = workspace.zoom
        viewScroll = Qt.point(workspace.contentX, workspace.contentY)
        const area = component.place.area
        workspace.fitRect(area, to.width / area.width,
                          Qt.point(to.x + to.width / 2, to.y + to.height / 2))
    }
    // Shows this component and the ones fanned behind it, in the order they're in the fan
    function showFan(front, behind) {
        const all = toShow([front].concat(behind)), host = all[0], fan = all.slice(1)
        roomSide = -1
        splitShare = 0.5
        scroller.contentX = 0
        // Where each is drawn now: all of them before any is moved, as the fanned ones move with the one in front
        const places = fan.map(f => {
            const from = f.place, middle = from.mapToItem(view, from.width / 2, from.height / 2)
            const w = from.width * workspace.zoom, h = from.height * workspace.zoom
            return Qt.rect(middle.x - w / 2, middle.y - h / 2, w, h)
        })
        lift(host, workspace.areaIn(host.place, view))
        fan.forEach((f, i) => {
            f.betweenFan = true
            lift(f, places[i])
        })
        aspects = all.map(f => f.area.width / Math.max(1, f.area.height))
        frames = all
        flyIn(host, frameSlot(0))
        glideTo(frameSlots())
    }

    // Shows a component clicked on the workspace, and the ones it was last side by side with (WorkspaceModel.h
    // sideBySide), as they were. Going back out keeps them together; one put back or deleted isn't any more.
    function open(component) {
        show(component)
        showPartners()
    }
    // Shows the ones the first one shown was side by side with too, in the order they were in, each with the ones fanned
    // behind it
    function showPartners() {
        const shown = Array.from(frames)
        const set = workspace.components.sideBySide.find(s => shown.some(f => !f.place.fanned && s.ids.includes(f.place.componentId)))
        if (!set)
            return
        // Those that are still there, and not in a fan
        const partners = set.ids.map(id => workspace.allFrames().find(f => f.componentId === id && !f.fanned)).filter(f => f)
        const all = toShow([].concat(...partners.map(f => [f].concat(workspace.fannedBehind(f)))))
        const added = all.filter(f => !shown.includes(f))
        if (added.length === 0)
            return
        const share = set.share, known = new Map(shown.map((f, i) => [f, aspects[i]]))
        // Where each is drawn now: all of them before any is moved, as the fanned ones move with the one in front
        const places = added.map(f => workspace.areaIn(workspace.homeOf(f), view))
        added.forEach((f, i) => {
            f.betweenFan = f.place.fanned
            lift(f, places[i])
        })
        aspects = all.map(f => known.get(f) ?? f.area.width / Math.max(1, f.area.height))
        frames = all
        splitShare = share
        // In columns, scrolled to the one that was clicked
        scroller.contentX = strip ? nearestStop(stripCard(all.indexOf(shown[0])).x - MaximizedSize.sideMargin) : 0
        glideTo(frameSlots())
        keepSideBySide()
    }
    // Remembers the ones shown now as side by side, instead of what each was with before. With one shown, only forgets
    // that. Fanned ones aren't in it: they come with the one they're fanned behind.
    function keepSideBySide() {
        const shown = frames.map(f => f.place.componentId)
        const ids = Array.from(frames).filter(f => !f.place.fanned).map(f => f.place.componentId)
        const sets = workspace.components.sideBySide.filter(set => !set.ids.some(id => shown.includes(id)))
        if (ids.length > 1)
            sets.push({ ids: ids, share: splitShare })
        workspace.components.sideBySide = sets
    }

    // The workspace flies to the first one shown, its place there ending up exactly where it's shown here on its own.
    // `duration` and `curve`: Workspace.qml fitRect()
    function flyToFirst(duration, curve) {
        const area = frames[0].place.area, to = layoutOf([aspects[0]])[0]
        workspace.fitRect(area, to.width / area.width, Qt.point(to.x + to.width / 2, to.y + to.height / 2), duration, curve)
    }

    // Gives a shown component this shape (width divided by height), here and back on the workspace. An item asks for the
    // shape of what's inside it (AppSnapshotItem, its picture's); its margins are shrunk with it, so that's
    // close enough to the whole component's.
    function reshape(frame, aspect) {
        // In columns, the column gives it its shape: only its place on the workspace takes it
        if (strip) {
            if (!frame.place.fanned)
                workspace.reshape(frame.place, aspect)
            return
        }
        const changed = Array.from(aspects)
        changed[frames.indexOf(frame)] = aspect
        aspects = changed
        if (!resizedFrames.includes(frame))
            resizedFrames.push(frame)
        glideTo(frameSlots())
    }

    // Stops showing one of several shown, which then goes back to the workspace (minimize()) or is deleted (Main.qml); the
    // others slide to fill its place
    function drop(frame) {
        const i = frames.indexOf(frame)
        if (i < 0 || frames.length < 2 || shrinking || switching)
            return false
        frame.leaving = true
        slideAfter(() => {
            const wasStrip = strip
            frames = Array.from(frames).filter(f => f !== frame)
            const left = Array.from(aspects)
            left.splice(i, 1)
            aspects = left
            resizedFrames = Array.from(resizedFrames).filter(f => f !== frame)
            // In columns: not scrolled past the end of those left
            if (wasStrip)
                scroller.contentX = !strip ? 0 : paged ? nearestStop(scroller.contentX) : Math.max(0, Math.min(scroller.contentX, stripWidth - width))
        })
        keepSideBySide()
        return true
    }

    // Puts one back on the workspace. The others stay and slide to fill its place, and along with that, the workspace flies
    // to them and this one shrinks to its place on it (onGlidedChanged), behind them. The only one shown: it shrinks back.
    // The one shrinking to its place, until it's there, and where it was
    property ComponentFrame goingBack: null
    property rect goingBackFrom
    Binding {
        target: view.goingBack
        property: "z"
        value: -1
        when: view.goingBack !== null
    }
    // Its corners ease to the ones it has on the workspace, as they're drawn there now
    Binding {
        target: view.goingBack
        property: "radius"
        value: view.goingBack === null ? 0 : view.goingBack.maximizedRadius
               + (view.goingBack.workspaceRadius * workspace.zoom - view.goingBack.maximizedRadius) * view.glided
        when: view.goingBack !== null
    }
    function minimize(frame) {
        if (frames.length === 1) {
            hide()
            return
        }
        const resized = resizedFrames.includes(frame), from = Qt.rect(frame.x, frame.y, frame.width, frame.height)
        if (!drop(frame))
            return
        frame.heldLayout = Qt.size(0, 0)
        if (resized && !frame.place.fanned)
            workspace.reshape(frame.place, frame.aspect)
        // Into its fan, if it's in one
        frame.rotation = workspace.homeOf(frame).angle
        goingBackFrom = from
        goingBack = frame
        flyToFirst(slideDuration, slideCurve)
    }
    // It's there, or something else starts moving: the workspace has it again
    function endGoingBack() {
        const frame = goingBack
        goingBack = null
        if (frame !== null)
            workspace.takeBack(frame)
    }

    function hide() {
        if (frames.length === 0 || shrinking || switching)
            return
        roomSide = -1
        shrinking = true
        arrived = false
        scroller.cancelFlick()
        pager.stop()
        for (const frame of frames) {
            frame.leaving = true
            frame.betweenFan = frame.place.fanned
        }
        // (A fanned one's shape isn't changed: it'd push the others on the workspace out of its way)
        for (const frame of resizedFrames)
            if (!frame.place.fanned)
                workspace.reshape(frame.place, frame.aspect)
        // The workspace flies back out to its view from before, and each one shrinks to where it's drawn there
        const zoom = viewZoom, scroll = viewScroll
        const drawn = (r) => Qt.rect(r.x * zoom - scroll.x, r.y * zoom - scroll.y, r.width * zoom, r.height * zoom)
        const front = (Array.from(frames).find(f => !f.place.fanned) ?? frames[0]).place
        const first = drawn(front.area)
        workspace.fitRect(front.area, zoom, Qt.point(first.x + first.width / 2, first.y + first.height / 2))
        // Each to where it's drawn there: a fanned one, into its fan again
        const homes = frames.map(f => workspace.homeOf(f))
        glideTo(homes.map(home => drawn(home.area)))
        frames.forEach((frame, i) => {
            frame.rotation = homes[i].angle
            // Laid out once, for there, and only stretched on the way
            if (strip)
                frame.heldLayout = frame.layoutFor(homes[i].area.width, homes[i].area.height)
        })
    }

    // Goes over to this component (from the lens, LensItem.qml), instead of the ones shown, like the prototype's
    // (renderer.js switchTo(), goTile()): as if the camera flew across the workspace to it. The workspace flies so its
    // place there ends up where it's shown maximized (on its own), and every shown component, it included, stays on
    // its place on the workspace all the way (switchPlace()): everything moves as one picture. The one you were on
    // slides away with its place; this one, lifted onto this view where it's drawn now (at the zoom the one you were
    // on is shown at), slides in with its place and grows or shrinks with the zoom to its maximized size. The
    // prototype's flight: 1.05 seconds, starting slowly, speeding up, settling (config.js CAMERA).
    // At the end, the ones you were on are back on the workspace, and it's the one shown. Going back out (hide())
    // still goes back to where the workspace was before the first one was shown.
    signal switched()
    property bool switching: false
    // The ones going back to the workspace at the end of it
    property list<ComponentFrame> leaving
    // How far each shown one is from its place on the workspace at the start (x, y, width, height), in the same order
    // as frames. None for this one, nor for one shown on its own that wasn't resized; for the others (resized, or
    // side by side), it's taken up gradually as it flies, so nothing jumps.
    property var switchOffsets: []
    property real switchProgress: 0
    readonly property list<real> flightCurve: [0.55, 0, 0.3, 1]
    readonly property int flightDuration: 1050
    function switchTo(component) {
        if (shrinking || switching || frames.length === 0 || frames.includes(component) || component === goingBack)
            return
        glide.stop()
        roomSide = -1
        switching = true
        // Resized ones take their new shape on the workspace first, as when going back out
        for (const frame of resizedFrames)
            workspace.reshape(frame, frame.aspect)
        resizedFrames = []
        leaving = Array.from(frames)
        for (const frame of leaving)
            frame.leaving = true
        // Where it'll be shown, on its own, and how big each of its workspace pixels will be there (its corners)
        const to = layoutOf([component.aspect])[0]
        component.grownScale = Math.sqrt(to.width * to.height / Math.max(1, component.area.width * component.area.height))
        // Lifted onto this view, where it's drawn now
        const from = workspace.areaIn(component, view)
        component.maximized = true
        component.parent = view
        component.x = from.x
        component.y = from.y
        component.width = from.width
        component.height = from.height
        frames = leaving.concat([component])
        switchOffsets = frames.map(frame => {
            const place = workspace.areaIn(frame, view)
            return [frame.x - place.x, frame.y - place.y, frame.width - place.width, frame.height - place.height]
        })
        switchProgress = 0
        workspace.fitRect(component.area, to.width / component.area.width, Qt.point(to.x + to.width / 2, to.y + to.height / 2),
                          flightDuration, flightCurve)
        flight.restart()
    }
    // Puts each shown one on its place on the workspace as it's drawn now, less what's left of how far it was from it
    function switchPlace() {
        if (!switching)
            return
        const left = 1 - switchProgress
        frames.forEach((frame, i) => {
            const place = workspace.areaIn(frame, view), off = switchOffsets[i]
            frame.x = place.x + off[0] * left
            frame.y = place.y + off[1] * left
            frame.width = place.width + off[2] * left
            frame.height = place.height + off[3] * left
        })
    }
    onSwitchProgressChanged: switchPlace()
    // Each time the workspace moves under them in the flight
    Connections {
        target: view.workspace
        enabled: view.switching
        function onContentXChanged() { view.switchPlace() }
        function onContentYChanged() { view.switchPlace() }
        function onZoomChanged() { view.switchPlace() }
    }
    NumberAnimation {
        id: flight
        target: view
        property: "switchProgress"
        from: 0
        to: 1
        duration: view.flightDuration
        easing.type: Easing.BezierSpline
        easing.bezierCurve: view.flightCurve.concat([1, 1])
        onFinished: {
            view.switchPlace()
            // The ones you were on: back on the workspace
            for (const frame of view.leaving)
                view.workspace.takeBack(frame)
            const shown = view.frames.filter(f => !view.leaving.includes(f))
            view.leaving = []
            view.frames = shown
            view.aspects = shown.map(f => f.aspect)
            view.switching = false
            // Follow the window's size from now on, as when grown
            view.followLayout()
            view.switched()
            view.showPartners()
        }
    }

    // Moves and sizes each shown component to the rectangle at the same place in `rects`,
    // animated, from wherever it is now. Growing or shrinking back: in 0.3 seconds, as long as the workspace's flight with
    // them. A slide (`slide`: from one place among them to another, as when room is made beside one): like the
    // prototype's (config.js STAGE MOVE, EASE), 0.42 seconds, quick then a long soft landing; their tabs stay on them.
    property list<rect> glideStarts
    property list<rect> glideEnds
    // How much each is seen at the start
    property list<real> glideFades
    property real glided: 0
    property bool sliding: false
    readonly property int slideDuration: 420
    readonly property list<real> slideCurve: [0.22, 0.8, 0.24, 1]
    function glideTo(rects, slide) {
        glide.stop()
        // Any layout held for a slide before is let go (a slide holds them again, right after this)
        for (const frame of frames)
            frame.heldLayout = Qt.size(0, 0)
        sliding = slide === true
        glide.duration = sliding ? slideDuration : 300
        if (sliding) {
            glide.easing.type = Easing.BezierSpline
            glide.easing.bezierCurve = slideCurve.concat([1, 1])
        } else {
            glide.easing.type = Easing.OutCubic
        }
        glideStarts = frames.map(f => Qt.rect(f.x, f.y, f.width, f.height))
        glideEnds = rects
        glideFades = frames.map(f => f.opacity)
        if (strip && !shrinking)
            holdStripLayout()
        // Growing (not shrinking back): how many screen pixels each workspace pixel of each one will take once it's
        // there, for a picture's corners to ease over to the maximized ones as it nears that size (ComponentFrame radius)
        if (!shrinking)
            frames.forEach((frame, i) => frame.grownScale = Math.sqrt(rects[i].width * rects[i].height
                / Math.max(1, frame.area.width * frame.area.height)))
        glide.start()
    }
    onGlidedChanged: {
        const move = (frame, from, to) => {
            frame.x = from.x + (to.x - from.x) * glided
            frame.y = from.y + (to.y - from.y) * glided
            frame.width = from.width + (to.width - from.width) * glided
            frame.height = from.height + (to.height - from.height) * glided
        }
        frames.forEach((frame, i) => {
            // In the hand, it follows the pointer instead (carry())
            if (carrying && frame === carriedFrame)
                return
            move(frame, glideStarts[i], glideEnds[i])
            frame.opacity = glideFades[i] + ((shrinking ? 1 : fadeOf(i)) - glideFades[i]) * glided
        })
        // To its place on the workspace, wherever that's drawn now, as the workspace is flying
        if (goingBack !== null)
            move(goingBack, goingBackFrom, workspace.areaIn(workspace.homeOf(goingBack), view))
    }

    NumberAnimation {
        id: glide
        target: view
        property: "glided"
        from: 0
        to: 1
        // How long, and how it eases: set by glideTo() each time (growing or shrinking back: as long as the workspace's
        // flight, Workspace.qml fitGlide, eased the same way, so they move as one; a slide: the prototype's)
        duration: 300
        easing.type: Easing.OutCubic

        // Finished, or stopped on the way
        onStopped: view.endGoingBack()
        onFinished: {
            // Only the other one has slid to its half: the one in the hand does once it's let go
            if (view.carrying)
                return
            // Laid out for where they are now, as always
            for (const frame of view.frames) {
                // (In columns, it stays held)
                if (!view.strip || view.shrinking)
                    frame.heldLayout = Qt.size(0, 0)
                frame.betweenFan = false
            }
            view.sliding = false
            if (view.shrinking) {
                // Back in their places: the workspace has them again
                for (const frame of view.frames)
                    view.workspace.takeBack(frame)
                view.frames = []
                view.resizedFrames = []
                view.shrinking = false
            } else {
                view.arrived = true
                // Grown: follow the window's size from now on
                view.followLayout()
            }
        }
    }

    // A button on the tab: just its icon, no box around it, drawn as lines in a 16-pixel square in its middle so the
    // icons all line up and look alike. `kind` is "back", "forward" or "reload". Greyed out when it can't be used,
    // dimmed while pressed. A TapHandler rather than a Button, which would take the hovering from the glass under it.
    component NavigationIcon: Item {
        id: icon
        property string kind
        signal clicked()
        width: 28
        opacity: iconTap.pressed ? 0.5 : 1

        Shape {
            anchors.centerIn: parent
            width: 16
            height: 16
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                strokeColor: icon.enabled ? "#1d1d1f" : "#b0b0b5"
                strokeWidth: 2
                fillColor: "transparent"
                capStyle: ShapePath.RoundCap
                joinStyle: ShapePath.RoundJoin
                // Back and forward: a chevron. Reload: most of a circle, going round clockwise to an arrowhead at the top.
                PathSvg {
                    path: icon.kind === "back" ? "M 11 2 L 5 8 L 11 14"
                        : icon.kind === "forward" ? "M 5 2 L 11 8 L 5 14"
                        : "M 13.2 6 A 6 6 0 1 1 8 3 M 5.5 0.5 L 8 3 L 5.5 5.5"
                }
            }
        }

        TapHandler {
            id: iconTap
            onTapped: icon.clicked()
        }
    }

    // A text formatting button on the tab, like NavigationIcon but a letter or symbol: "B", "I", "•" and so on,
    // or lines drawn in a 16-pixel square like NavigationIcon's when it has a `path` (an SVG path) instead.
    // A faint square behind it while `checked`, for formatting the selected text already has, or the kind of list
    // its line is in.
    component FormatIcon: Item {
        id: format
        property alias text: label.text
        property string path
        property bool bold: false
        property bool italic: false
        property bool underline: false
        property bool checked: false
        signal clicked()
        // Narrower than NavigationIcon, so they sit close together
        width: 20
        opacity: formatTap.pressed ? 0.5 : 1

        Rectangle {
            anchors.centerIn: parent
            width: 24
            height: 24
            radius: 6
            color: "#1d1d1f"
            opacity: format.checked ? 0.12 : 0
        }
        Text {
            id: label
            anchors.centerIn: parent
            font.pixelSize: 17
            font.bold: format.bold
            font.italic: format.italic
            font.underline: format.underline
            color: "#1d1d1f"
        }
        Shape {
            visible: format.path !== ""
            anchors.centerIn: parent
            width: 16
            height: 16
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                strokeColor: "#1d1d1f"
                strokeWidth: 1.5
                fillColor: "transparent"
                capStyle: ShapePath.RoundCap
                joinStyle: ShapePath.RoundJoin
                PathSvg { path: format.path }
            }
        }

        TapHandler {
            id: formatTap
            onTapped: format.clicked()
        }
    }

    // A colour button on the tab: a tool drawn like FormatIcon's paths (`path`), with a dot of the colour it gives
    // (`swatch`) beside it. A transparent swatch means none: an empty ring with a red line through it.
    component ColorIcon: Item {
        id: colorIcon
        property string path
        property color swatch
        signal clicked()
        width: 34
        opacity: colorTap.pressed ? 0.5 : 1

        Shape {
            x: 1
            anchors.verticalCenter: parent.verticalCenter
            width: 16
            height: 16
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                strokeColor: "#1d1d1f"
                strokeWidth: 1.5
                fillColor: "transparent"
                capStyle: ShapePath.RoundCap
                joinStyle: ShapePath.RoundJoin
                PathSvg { path: colorIcon.path }
            }
        }
        Rectangle {
            x: 20
            anchors.verticalCenter: parent.verticalCenter
            width: 13
            height: 13
            radius: width / 2
            color: colorIcon.swatch
            // So white and pale colours still show; the ring for none
            border.width: colorIcon.swatch.a === 0 ? 1.5 : 1
            border.color: colorIcon.swatch.a === 0 ? "#86868b" : Qt.rgba(0, 0, 0, 0.15)
            Shape {
                visible: colorIcon.swatch.a === 0
                anchors.fill: parent
                preferredRendererType: Shape.CurveRenderer
                ShapePath {
                    strokeColor: "#e0483e"
                    strokeWidth: 1.5
                    capStyle: ShapePath.RoundCap
                    PathSvg { path: "M 3 10 L 10 3" }
                }
            }
        }

        TapHandler {
            id: colorTap
            onTapped: colorIcon.clicked()
        }
    }

    // The colours each colour button offers in colorPopup: for the text black, grey and bright ones; for the highlight
    // pale ones. And the last one picked with each, shown too (before the wheel) when it isn't one of these.
    readonly property list<color> textColors: ["#1d1d1f", "#6e6e73", "#4b4fd8", "#3d7fd9", "#3f9a64", "#e2a63a", "#d96a3a", "#cc3f4e"]
    readonly property list<color> highlightColors: ["#fdf0b0", "#f8d6b4", "#f6c9d0", "#e4d6f8", "#d3e1fb", "#d1eedf", "#e9eaee", "#2e2f33"]
    property color lastTextColor: "transparent"
    property color lastHighlightColor: "transparent"

    // Gives the selected text in this editor a colour, or a highlight in it; a transparent one is none: the editor's
    // own colour, or no highlight. Applies to the editor's selection, which it keeps while the picker has focus
    // (TextFieldItem's persistentSelection).
    function applyColor(editor, highlight, color) {
        if (highlight)
            TextFormatter.setHighlight(editor.textDocument, editor.selectionStart, editor.selectionEnd, color)
        else
            editor.cursorSelection.color = color.a === 0 ? editor.color : color
        if (color.a !== 0 && highlight)
            lastHighlightColor = color
        else if (color.a !== 0)
            lastTextColor = color
        editor.revision++
        editor.forceActiveFocus()
    }

    // What a colour button opens, under it (open() it with `parent` set to the button): its colours (after none,
    // for the highlight), the last one picked if it isn't one of them, and a colour wheel that opens the system's colour picker. The one the text has now is ringed.
    Popup {
        id: colorPopup
        property TextArea editor
        property bool highlight
        property color current
        x: (parent.width - width) / 2
        y: parent.height + 6
        padding: 14
        background: Rectangle {
            color: "#f5f6f8"
            radius: 22
            border.color: Qt.rgba(0, 0, 0, 0.06)
            layer.enabled: true
            layer.effect: MultiEffect {
                shadowEnabled: true
                shadowColor: Qt.rgba(0, 0, 0, 0.18)
                shadowBlur: 0.6
                shadowVerticalOffset: 3
            }
        }

        contentItem: Grid {
            columns: 5
            spacing: 14
            Repeater {
                // Transparent for none (only the highlight's), its colours, the last one picked, then the wheel
                model: {
                    const colors = colorPopup.highlight ? [Qt.color("transparent"), ...view.highlightColors] : [...view.textColors]
                    const last = colorPopup.highlight ? view.lastHighlightColor : view.lastTextColor
                    if (last.a !== 0 && !colors.some(c => Qt.colorEqual(c, last)))
                        colors.push(last)
                    return [...colors, "wheel"]
                }
                Item {
                    id: cell
                    required property var modelData
                    required property int index
                    readonly property bool wheel: modelData === "wheel"
                    readonly property bool none: colorPopup.highlight && index === 0
                    readonly property bool chosen: !wheel && (none ? colorPopup.current.a === 0
                                                                   : Qt.colorEqual(modelData, colorPopup.current))
                    width: 40
                    height: 40
                    opacity: cellTap.pressed ? 0.6 : 1

                    // The ring round the chosen one
                    Rectangle {
                        anchors.fill: parent
                        radius: width / 2
                        color: "transparent"
                        border.width: 3.5
                        border.color: "#4f52d9"
                        visible: cell.chosen
                    }
                    Rectangle {
                        anchors.centerIn: parent
                        width: cell.chosen ? 30 : 36
                        height: width
                        radius: width / 2
                        color: cell.none ? "white" : cell.wheel ? "transparent" : cell.modelData
                        border.width: cell.wheel ? 0 : 1
                        border.color: Qt.rgba(0, 0, 0, 0.1)
                        // None: a red line across
                        Rectangle {
                            visible: cell.none
                            anchors.centerIn: parent
                            width: 2.5
                            height: parent.width * 0.78
                            radius: width / 2
                            rotation: 45
                            color: "#e0483e"
                        }
                        // The wheel: the colours going round
                        Shape {
                            visible: cell.wheel
                            anchors.fill: parent
                            preferredRendererType: Shape.CurveRenderer
                            ShapePath {
                                strokeColor: "transparent"
                                fillGradient: ConicalGradient {
                                    centerX: 18; centerY: 18
                                    GradientStop { position: 0.0; color: "#e74c3c" }
                                    GradientStop { position: 0.17; color: "#f1c40f" }
                                    GradientStop { position: 0.33; color: "#2ecc71" }
                                    GradientStop { position: 0.5; color: "#1abc9c" }
                                    GradientStop { position: 0.67; color: "#3498db" }
                                    GradientStop { position: 0.83; color: "#9b59b6" }
                                    GradientStop { position: 1.0; color: "#e74c3c" }
                                }
                                PathAngleArc { centerX: 18; centerY: 18; radiusX: 18; radiusY: 18; sweepAngle: 360 }
                            }
                        }
                    }

                    TapHandler {
                        id: cellTap
                        onTapped: {
                            colorPopup.close()
                            if (cell.wheel) {
                                colorDialog.editor = colorPopup.editor
                                colorDialog.highlight = colorPopup.highlight
                                colorDialog.selectedColor = colorPopup.current.a === 0 ? "yellow" : colorPopup.current
                                colorDialog.open()
                            } else {
                                view.applyColor(colorPopup.editor, colorPopup.highlight, cell.modelData)
                            }
                        }
                    }
                }
            }
        }
    }

    // The system's colour picker, from colorPopup's wheel. The highlight one shows opacity too: picking a fully
    // see-through colour takes the highlight off.
    ColorDialog {
        id: colorDialog
        property TextArea editor
        property bool highlight
        options: highlight ? ColorDialog.ShowAlphaChannel : 0
        onAccepted: view.applyColor(editor, highlight, selectedColor)
    }

    // The font and size lists on the tab: no box, no hovering of their own (it'd take it from the glass under them),
    // never taking focus so the text keeps its selection. As tall as the other buttons, so the colour that goes
    // to the hovered one is the same height on each.
    component FormatList: ComboBox {
        flat: true
        hoverEnabled: false
        focusPolicy: Qt.NoFocus
        background: null
        // No padding above and below, so letters like g and y aren't cut off at the bottom: without its background
        // the style pads 5 pixels each side, leaving less than the text's height (its text is clipped to its box)
        topPadding: 0
        bottomPadding: 0
        // Room on the right for the chevron
        rightPadding: indicator.width + 8
        font.pixelSize: 15
        // A downward chevron at the right, drawn like the web buttons' icons, saying it opens a list
        indicator: Shape {
            x: parent.width - width - 4
            anchors.verticalCenter: parent.verticalCenter
            width: 10
            height: 6
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                strokeColor: "#1d1d1f"
                strokeWidth: 1.5
                fillColor: "transparent"
                capStyle: ShapePath.RoundCap
                joinStyle: ShapePath.RoundJoin
                PathSvg { path: "M 1 1 L 5 5 L 9 1" }
            }
        }
        // As wide as what it shows, plus the chevron. Not its implicitWidth, which the macOS style keeps at 90 or more.
        width: implicitContentWidth + leftPadding + rightPadding
        // Its list as wide as its longest choice, with its padding and each choice's (10 each side, in the macOS
        // style's Popup and MenuItem), and never narrower than it
        FontMetrics {
            id: listMetrics
            font: parent.font
        }
        popup.width: Math.max(width, Math.max(0, ...model.map(choice => listMetrics.advanceWidth(String(choice))))
                                     + popup.leftPadding + popup.rightPadding + 20)
        // Its list opens just below it rather than over it, so a long one like the fonts doesn't go off the top of
        // the window. At most 300 pixels tall, scrolling past that, and kept 8 pixels inside the window.
        popup.y: height
        popup.height: Math.min(popup.implicitContentHeight + popup.topPadding + popup.bottomPadding, 300)
        popup.margins: 8
    }

    // Two side by side: the gap between them, and a little of each one's inner edge, is a handle, like the prototype's
    // (split-size.js, style.css .split-bar). Dragged left or right, the edge they share moves: one grows as the other
    // shrinks. Over it, a small grey bar shows in the middle of the gap.
    Item {
        id: splitHandle
        z: 2
        visible: view.frames.length === 2 && !view.strip && view.arrived && !view.carrying && !view.switching && !view.shrinking
        // The gap, and 8 pixels into each side
        readonly property rect place: MaximizedSize.area(view.width, view.height)
        width: MaximizedSize.splitGap + 2 * 8
        height: place.height - view.closeSpace
        x: place.x + (place.width - MaximizedSize.splitGap) * view.leftShare + MaximizedSize.splitGap / 2 - width / 2
        y: place.y + view.closeSpace

        HoverHandler {
            id: splitHover
            cursorShape: Qt.SplitHCursor
        }
        DragHandler {
            id: splitDrag
            target: null
            cursorShape: Qt.SplitHCursor
            // The share when the drag started; then it's that, moved by as far as the pointer has gone
            property real startShare
            onActiveChanged: {
                if (active)
                    startShare = view.splitShare
                else
                    view.keepSideBySide()
            }
            onActiveTranslationChanged: if (active) {
                const all = splitHandle.place.width - MaximizedSize.splitGap
                view.splitShare = view.allowedShare(startShare + activeTranslation.x / Math.max(1, all))
            }
        }
        Rectangle {
            anchors.centerIn: parent
            width: 4
            height: 44
            radius: 2
            color: "#1d1d1f"
            opacity: splitHover.hovered || splitDrag.active ? 0.25 : 0
            Behavior on opacity { NumberAnimation { duration: 150 } }
        }
    }

    // Two side by side: the whole row above each is what it's carried by, to swap them (pickUp()). Behind its tab, so clicks
    // on the buttons there, and selecting in a field, work as usual.
    Repeater {
        model: view.frames
        Item {
            id: row
            required property ComponentFrame modelData
            z: modelData === view.frontFrame ? 2 : -1
            x: modelData.x
            y: modelData.y - view.closeSpace
            width: modelData.width
            height: view.closeSpace
            DragHandler {
                target: null
                enabled: view.frames.length === 2 && view.arrived && !view.switching
                // Let go a moment later, once this is done: it can make this row anew
                onActiveChanged: active ? view.pickUp(row.modelData) : Qt.callLater(view.letGo)
                onCentroidChanged: if (active) view.carry(centroid.scenePosition.x - centroid.scenePressPosition.x,
                                                          centroid.scenePosition.y - centroid.scenePressPosition.y,
                                                          centroid.scenePosition.x)
            }
        }
    }

    // For each shown component: the glass tab behind it, over it and the space above it, its tab at the top
    // left, its top level with the X button's. Behind the components, in front of the click catcher below.
    // Shown once they've grown.
    Repeater {
        model: view.frames
        ExpandedNavigationContainerItem {
            id: navigation
            required property ComponentFrame modelData
            z: modelData === view.frontFrame ? 2 : -1
            x: modelData.x
            y: modelData.y - view.tabSpace(modelData) * shrunk
            // Shrunk with it in the columns (scaleOf())
            readonly property real shrunk: view.scaleOf(modelData)
            scale: shrunk
            transformOrigin: Item.TopLeft
            width: modelData.width / shrunk
            height: modelData.height / shrunk + view.tabSpace(modelData)
            topSpace: view.closeSpace
            wrapped: view.twoTabRows(modelData, width)
            barColor: modelData.tabColor
            // How wide it needs to be for one row, so its slot leaves room for a second one when it's narrower
            Binding {
                target: navigation.modelData
                property: "oneRowTabWidth"
                value: navigation.oneRowWidth
                // The tabs are made anew when which are shown changes: an old one going mustn't undo what the new one set
                restoreMode: Binding.RestoreNone
            }
            // Hidden while they grow or shrink back; it stays on it while it slides (view.sliding). Only by opacity, never
            // `visible`: hidden, its items would all count as hidden, and it'd lose how wide one row needs to be
            // (oneRowWidth). Turned off meanwhile, so it takes no hovering or clicks.
            opacity: (!glide.running || view.sliding) && !view.shrinking ? modelData.opacity : 0
            Behavior on opacity { NumberAnimation { duration: 150 } }
            enabled: opacity > 0

            // Its web page, when it's a web view: then its back, forward and reload buttons and its address field are
            // on the tab, each on its own so the tab's colour can go to each. They don't react to hovering themselves:
            // they'd take it from the glass under them.
            readonly property Item web: modelData.item === "WebViewItem" ? modelData.loadedItem : null

            // Its text editor, when it's a note: then its formatting buttons are on the tab the same way (it has no
            // bar of its own)
            readonly property Item note: modelData.item === "TextFieldItem" ? modelData.loadedItem : null
            readonly property TextArea editor: note?.editor ?? null
            // What kind of list the line the selection starts on is in ("bullets", "numbers", "checkboxes" or ""), so
            // its button is lit up. Again whenever the text changes (the editor's revision) or the cursor moves.
            readonly property string listKind: {
                if (!editor)
                    return ""
                editor.revision
                editor.cursorPosition
                return TextFormatter.listKind(editor.textDocument, editor.selectionStart)
            }

            // Its name, the way the workspace calls it. Cut short with "…" rather than reaching the buttons
            // (or the web buttons and address field, for a web page, or the formatting buttons, for a note).
            Text {
                id: name
                width: Math.min(implicitWidth, navigation.web || navigation.note ? 240 : navigation.width - view.closeSpace - MaximizedSize.buttonsSpace)
                text: view.workspace.componentTitle(navigation.modelData)
                elide: Text.ElideRight
                font.pixelSize: 18
                font.bold: true
                color: "#1d1d1f"
            }
            NavigationIcon {
                id: back
                visible: navigation.web !== null
                height: name.height
                kind: "back"
                enabled: navigation.web?.page.canGoBack ?? false
                onClicked: navigation.web.page.goBack()
            }
            NavigationIcon {
                id: forward
                visible: navigation.web !== null
                height: name.height
                kind: "forward"
                enabled: navigation.web?.page.canGoForward ?? false
                onClicked: navigation.web.page.goForward()
            }
            NavigationIcon {
                id: reload
                visible: navigation.web !== null
                height: name.height
                kind: "reload"
                onClicked: navigation.web.page.reload()
            }
            // Just the address, no box around it. As wide as is left before the buttons, up to 360 pixels, never under 100.
            // Unless it's being typed in, it shows the start of the address, ending in "…" when it doesn't fit: its own
            // text is hidden then, and a Text that cuts it short is shown instead.
            TextField {
                id: address
                visible: navigation.web !== null
                // Its own height, so its text isn't cut off, centred on the name's line
                anchors.verticalCenter: name.verticalCenter
                width: Math.max(100, Math.min(360, navigation.width - MaximizedSize.buttonsSpace - 2 * navigation.glass.tabPadding
                                              - name.width - back.width - forward.width - reload.width - 4 * 8))
                background: null
                // Each side too: the macOS style sets them itself, which would win over `padding`
                padding: 0
                leftPadding: 0
                rightPadding: 0
                topPadding: 0
                bottomPadding: 0
                verticalAlignment: TextInput.AlignVCenter
                font.pixelSize: 17
                color: activeFocus ? "#6e6e73" : "transparent"
                clip: true
                text: navigation.web?.page.url ?? ""
                selectByMouse: true
                hoverEnabled: false
                // Typing breaks its link to the page's address: when typing stops, it follows the page again.
                // While it's not being typed in, its cursor stays at the start, so it's scrolled to the start like the
                // Text shown over it, and a click puts the cursor on the character that was clicked.
                onActiveFocusChanged: if (!activeFocus) {
                    text = Qt.binding(() => navigation.web?.page.url ?? "")
                    cursorPosition = 0
                }
                onTextChanged: if (!activeFocus) cursorPosition = 0
                // Opens it, and stops typing, so it shows the start again
                onAccepted: {
                    navigation.web.go(text)
                    focus = false
                }

                // On the line the field draws its text on (its cursor's), so the two line up exactly
                Text {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    y: address.cursorRectangle.y
                    visible: !address.activeFocus
                    text: address.text
                    elide: Text.ElideRight
                    font: address.font
                    color: "#6e6e73"
                }
            }

            // The note's formatting buttons, the only ones it has. When the note is too narrow for them beside its name,
            // they go on a second row under it (secondRow); take that line out of one to keep it on the tab.
            FormatList {
                property bool secondRow: true
                visible: navigation.note !== null
                height: name.height
                model: Qt.fontFamilies()
                displayText: navigation.editor?.cursorSelection.font.family ?? ""
                onActivated: (index) => {
                    navigation.editor.cursorSelection.font.family = model[index]
                    TextFormatter.matchMarkers(navigation.editor.textDocument, navigation.editor.selectionStart, navigation.editor.selectionEnd)
                    navigation.editor.forceActiveFocus()
                }
            }
            FormatList {
                property bool secondRow: true
                visible: navigation.note !== null
                height: name.height
                model: [8, 9, 10, 11, 12, 13, 14, 16, 18, 20, 24, 28, 36, 48, 72]
                displayText: Math.round(navigation.editor?.cursorSelection.font.pointSize ?? 0)
                onActivated: (index) => {
                    navigation.editor.cursorSelection.font.pointSize = model[index]
                    TextFormatter.matchMarkers(navigation.editor.textDocument, navigation.editor.selectionStart, navigation.editor.selectionEnd)
                    navigation.editor.forceActiveFocus()
                }
            }
            // Between groups of buttons: the font lists, bold to underline, and the ones for whole lines
            ExpandedNavigationContainerItem.Gap { visible: navigation.note !== null; property bool secondRow: true }
            FormatIcon {
                property bool secondRow: true
                visible: navigation.note !== null
                height: name.height
                text: "B"
                bold: true
                checked: navigation.editor?.cursorSelection.font.bold ?? false
                onClicked: navigation.editor.cursorSelection.font.bold = !checked
            }
            FormatIcon {
                property bool secondRow: true
                visible: navigation.note !== null
                height: name.height
                text: "I"
                italic: true
                checked: navigation.editor?.cursorSelection.font.italic ?? false
                onClicked: navigation.editor.cursorSelection.font.italic = !checked
            }
            FormatIcon {
                property bool secondRow: true
                visible: navigation.note !== null
                height: name.height
                text: "U"
                underline: true
                checked: navigation.editor?.cursorSelection.font.underline ?? false
                onClicked: navigation.editor.cursorSelection.font.underline = !checked
            }
            ExpandedNavigationContainerItem.Gap { visible: navigation.note !== null; property bool secondRow: true }
            // Lining up the selected lines on the left, in the middle or on the right: lit up for the way they already are
            FormatIcon {
                property bool secondRow: true
                visible: navigation.note !== null
                height: name.height
                path: "M 2 3 L 14 3 M 2 6.3 L 10 6.3 M 2 9.7 L 14 9.7 M 2 13 L 10 13"
                checked: !((navigation.editor?.cursorSelection.alignment ?? 0) & (Qt.AlignHCenter | Qt.AlignRight))
                onClicked: navigation.editor.cursorSelection.alignment = Qt.AlignLeft
            }
            FormatIcon {
                property bool secondRow: true
                visible: navigation.note !== null
                height: name.height
                path: "M 2 3 L 14 3 M 4 6.3 L 12 6.3 M 2 9.7 L 14 9.7 M 4 13 L 12 13"
                checked: ((navigation.editor?.cursorSelection.alignment ?? 0) & Qt.AlignHCenter) !== 0
                onClicked: navigation.editor.cursorSelection.alignment = Qt.AlignHCenter
            }
            FormatIcon {
                property bool secondRow: true
                visible: navigation.note !== null
                height: name.height
                path: "M 2 3 L 14 3 M 6 6.3 L 14 6.3 M 2 9.7 L 14 9.7 M 6 13 L 14 13"
                checked: ((navigation.editor?.cursorSelection.alignment ?? 0) & Qt.AlignRight) !== 0
                onClicked: navigation.editor.cursorSelection.alignment = Qt.AlignRight
            }
            ExpandedNavigationContainerItem.Gap { visible: navigation.note !== null; property bool secondRow: true }
            FormatIcon {
                property bool secondRow: true
                visible: navigation.note !== null
                height: name.height
                text: "•"
                checked: navigation.listKind === "bullets"
                onClicked: TextFormatter.toggleBullets(navigation.editor.textDocument, navigation.editor.selectionStart, navigation.editor.selectionEnd)
            }
            FormatIcon {
                property bool secondRow: true
                visible: navigation.note !== null
                height: name.height
                text: "1."
                checked: navigation.listKind === "numbers"
                onClicked: TextFormatter.toggleNumbers(navigation.editor.textDocument, navigation.editor.selectionStart, navigation.editor.selectionEnd)
            }
            FormatIcon {
                property bool secondRow: true
                visible: navigation.note !== null
                height: name.height
                // A rounded box with a tick in it
                checked: navigation.listKind === "checkboxes"
                path: "M 4 2 L 12 2 A 2 2 0 0 1 14 4 L 14 12 A 2 2 0 0 1 12 14 L 4 14 A 2 2 0 0 1 2 12 L 2 4 A 2 2 0 0 1 4 2 Z M 5 8.2 L 7.2 10.5 L 11 5.8"
                onClicked: TextFormatter.toggleCheckboxes(navigation.editor.textDocument, navigation.editor.selectionStart, navigation.editor.selectionEnd)
            }
            ExpandedNavigationContainerItem.Gap { visible: navigation.note !== null; property bool secondRow: true }
            // The text's colour: a pen
            ColorIcon {
                id: textColorButton
                property bool secondRow: true
                visible: navigation.note !== null
                height: name.height
                path: "M 2.5 13.5 L 3.2 10.6 L 10.8 3 A 1.6 1.6 0 0 1 13 5.2 L 5.4 12.8 Z M 9.4 4.4 L 11.6 6.6"
                swatch: navigation.editor?.cursorSelection.color ?? "#1d1d1f"
                onClicked: {
                    colorPopup.parent = textColorButton
                    colorPopup.editor = navigation.editor
                    colorPopup.highlight = false
                    // The editor's own colour counts as the black
                    colorPopup.current = Qt.colorEqual(swatch, navigation.editor.color) ? "#1d1d1f" : swatch
                    colorPopup.open()
                }
            }
            // Its highlight: a paintbrush. Again whenever the text changes or the cursor moves, like listKind.
            ColorIcon {
                id: highlightButton
                property bool secondRow: true
                visible: navigation.note !== null
                height: name.height
                path: "M 14 2 L 8.8 7.2 M 7 6.2 L 9.8 9 M 7 6.2 C 4.6 6.6 4.6 9 4.2 10.4 C 3.9 11.8 3.2 12.8 2 13.8 C 5.6 14.2 9.2 13 9.8 9"
                swatch: {
                    const editor = navigation.editor
                    if (!editor)
                        return "transparent"
                    editor.revision
                    editor.cursorPosition
                    return TextFormatter.highlight(editor.textDocument, editor.selectionStart, editor.selectionEnd)
                }
                onClicked: {
                    colorPopup.parent = highlightButton
                    colorPopup.editor = navigation.editor
                    colorPopup.highlight = true
                    colorPopup.current = swatch
                    colorPopup.open()
                }
            }
        }
    }

    // For each shown component: resizing it by a corner.
    // A resized one's corner follows the pointer and the opposite one stays put, never smaller than on the
    // workspace's minimum, nor past the window's edges.
    // From then on it keeps where it was put, and no longer follows the window's size.
    Repeater {
        model: view.frames
        Item {
            id: watcher
            // In front of the click catcher below, so its buttons can be clicked
            z: modelData === view.frontFrame ? 4 : 1
            required property ComponentFrame modelData
            // Where it was when the current resize started
            property rect resizeStart

            // The button that puts it back on the workspace, and the X button, which deletes it: above its top right corner, 10 pixels clear
            // of it. Shown once they've grown, and on it while it slides.
            Row {
                scale: view.scaleOf(watcher.modelData)
                transformOrigin: Item.TopRight
                x: watcher.modelData.x + watcher.modelData.width - width
                y: watcher.modelData.y - view.tabSpace(watcher.modelData) * scale
                spacing: MaximizedSize.buttonGap
                opacity: (!glide.running || view.sliding) && !view.shrinking ? watcher.modelData.opacity : 0
                Behavior on opacity { NumberAnimation { duration: 150 } }
                visible: opacity > 0

                GlassButton {
                    onClicked: view.minimize(watcher.modelData)

                    MaximizeIcon { maximized: true }
                }
                GlassButton {
                    // Not while going over to another one: hide() does nothing then, and it'd be deleted at the next one
                    onClicked: if (!view.switching) view.workspace.closeWanted(watcher.modelData)

                    CloseIcon {}
                }
            }

            Connections {
                target: watcher.modelData
                function onReshapeWanted(aspect) {
                    if (!view.shrinking)
                        view.reshape(watcher.modelData, aspect)
                }
                // Put exactly there, like after a resize by its corner
                function onAreaWanted(area) {
                    if (view.shrinking || view.strip)
                        return
                    glide.stop()
                    const frame = watcher.modelData
                    if (!view.resizedFrames.includes(frame))
                        view.resizedFrames.push(frame)
                    frame.x = area.x
                    frame.y = area.y
                    frame.width = area.width
                    frame.height = area.height
                }
                function onResizeStarted() {
                    glide.stop()
                    const frame = watcher.modelData
                    if (!view.resizedFrames.includes(frame))
                        view.resizedFrames.push(frame)
                    watcher.resizeStart = Qt.rect(frame.x, frame.y, frame.width, frame.height)
                }
                function onResizeMoved(atLeft, atTop, moved) {
                    const start = watcher.resizeStart
                    let left = start.x, top = start.y, right = start.x + start.width, bottom = start.y + start.height
                    if (atLeft)
                        left = Math.max(0, Math.min(left + moved.x, right - 114))
                    else
                        right = Math.min(view.width, Math.max(right + moved.x, left + 114))
                    // Not so high that its X button goes off the top
                    if (atTop)
                        top = Math.max(view.tabSpace(watcher.modelData), Math.min(top + moved.y, bottom - 72))
                    else
                        bottom = Math.min(view.height, Math.max(bottom + moved.y, top + 72))
                    const frame = watcher.modelData
                    frame.x = left
                    frame.y = top
                    frame.width = right - left
                    frame.height = bottom - top
                }
            }
        }
    }

    // The one the bar at the bottom asks the AI about (Main.qml): the one last clicked, its tab included, or else the first.
    // Null when none is shown.
    readonly property ComponentFrame askedFrame: frames.includes(lastClicked) ? lastClicked : frames[0] ?? null
    property ComponentFrame lastClicked: null
    // In front of everything else here, to notice each press before what's pressed takes it. It only notices.
    Item {
        z: 10
        anchors.fill: parent
        PointHandler {
            onActiveChanged: {
                if (!active)
                    return
                const p = point.pressPosition
                view.lastClicked = view.frames.find(f => p.x >= f.x && p.x <= f.x + f.width
                                                    && p.y >= f.y - view.tabSpace(f) && p.y <= f.y + f.height) ?? view.lastClicked
            }
        }
    }

    // Clicks anywhere outside them shrink them back, and nothing behind gets clicks or wheel turns meanwhile. While the bar
    // at the bottom is being typed in, a click only leaves that, like on the workspace.
    // Behind everything else here.
    // In columns, it's also what scrolls them: dragged, or with two fingers on the trackpad. They aren't in it, they
    // follow its contentX (stripSlot()).
    Flickable {
        id: scroller
        z: -2
        anchors.fill: parent
        visible: view.frames.length > 0
        contentWidth: view.strip ? view.stripWidth : width
        contentHeight: height
        flickableDirection: Flickable.HorizontalFlick
        boundsBehavior: Flickable.StopAtBounds
        // Whether they can be scrolled now. Page by page, `outside` does it.
        readonly property bool ready: view.strip && view.arrived && !view.shrinking && !glide.running
        interactive: ready && !view.paged

        MouseArea {
            id: outside
            width: scroller.contentWidth
            height: scroller.height
            // Where it was pressed, in the window
            property point pressedAt
            // Page by page: how far they were scrolled when it was pressed, and true once it's being dragged
            property real scrollStart
            property bool swiping: false
            onPressed: (mouse) => {
                pressedAt = mapToItem(null, mouse.x, mouse.y)
                pager.stop()
                scrollStart = scroller.contentX
            }
            onPositionChanged: (mouse) => {
                if (!view.paged || !scroller.ready)
                    return
                const moved = mapToItem(null, mouse.x, mouse.y).x - pressedAt.x
                if (Math.abs(moved) > 10)
                    swiping = true
                if (swiping)
                    scroller.contentX = Math.max(0, Math.min(scrollStart - moved, view.stripWidth - view.width))
            }
            onReleased: letGo()
            onCanceled: letGo()
            // At least one column on, the way it was dragged; or as many as it went past
            function letGo() {
                if (view.paged && scroller.ready) {
                    const x = scroller.contentX, near = view.nearestStop(x)
                    const next = x === scrollStart ? near : view.nextStop(scrollStart, x - scrollStart)
                    view.scrollToStop(x > scrollStart ? Math.max(near, next) : Math.min(near, next))
                }
                swiping = false
            }
            onClicked: (mouse) => {
                // A drag that had nowhere to scroll isn't a click
                const at = mapToItem(null, mouse.x, mouse.y)
                if (Math.hypot(at.x - pressedAt.x, at.y - pressedAt.y) > 10)
                    return
                if (view.workspace.barTyping) {
                    outside.forceActiveFocus()
                    return
                }
                // Clicks on them that they don't use themselves land here too, and so do clicks on their X buttons
                const onFrame = view.frames.some(f => {
                    const p = f.mapFromItem(outside, mouse.x, mouse.y)
                    return p.x >= 0 && p.x <= f.width && p.y >= -view.tabSpace(f) * view.scaleOf(f) && p.y <= f.height
                })
                if (!onFrame)
                    view.hide()
            }
            // In columns, two fingers sideways on the trackpad scroll them. Page by page: one column each time the fingers
            // move, however far, and nothing for the momentum after. A mouse's sideways wheel: one for each turn.
            property real wheeled: 0
            property bool wheelUsed: false
            onWheel: (wheel) => {
                wheel.accepted = view.paged || !view.strip
                if (!view.paged || !scroller.ready || pressed)
                    return
                if (wheel.phase === Qt.NoScrollPhase ? !pager.running : wheel.phase === Qt.ScrollBegin || wheel.phase === Qt.ScrollEnd) {
                    wheeled = 0
                    wheelUsed = false
                }
                if (wheelUsed || wheel.phase === Qt.ScrollMomentum || Math.abs(wheel.angleDelta.x) <= Math.abs(wheel.angleDelta.y))
                    return
                wheeled += wheel.angleDelta.x
                if (Math.abs(wheeled) < 20)
                    return
                wheelUsed = true
                view.scrollToStop(view.nextStop(pager.running ? pager.to : scroller.contentX, -wheeled))
            }
        }
    }

    // Behind the columns, plain, in the workspace's colour, so what's on it doesn't show between them
    Rectangle {
        z: -3
        anchors.fill: parent
        color: "#ebeef0"
        opacity: view.strip && !view.shrinking ? 1 : 0
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: 300; easing.type: Easing.OutCubic } }
    }
}
