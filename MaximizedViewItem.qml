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
// The other components are reached through the lens (LensItem.qml), which can show one here too. One on its own is as big
// as fits in nearly the whole window (MaximizedSize.qml area()), and its corners resize it, like on the workspace. Several
// are in columns, one or two in each (columns): bars between them resize them, and dragged by its tab, one goes to another
// column. How they're left is kept with the workspace. Those fanned behind them stay behind them, peeking out of their left
// side. A click on one swaps the two (swapIn()), and it can be dragged out, to a column of its own (pullOut()). Dropped on the
// middle of another, a component is fanned behind it (fanCarried()). Above each, at the right, a glass button makes that one fill the
// window, or puts it back among the others (toggleFilled()), one left of it puts it in a corner of the window (toPip()), and a
// glass X button deletes it.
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
    // True while they stay as they are, except for sliding to other places among them
    readonly property bool settled: arrived && !shrinking && !switching && !carrying && !handling && goingBack === null
    // Where the placeholder for one carried out of the lens is drawn, in front of the veil over everything else (Main.qml).
    // It fills the window like this does, so a place here is the same place there.
    required property Item clearLayer
    // Where the one that's picture in picture is (toPip())
    required property PictureInPictureItem pip

    // What's behind everything here, for the glass of the tabs and buttons to bend: the workspace, or in columns what covers it
    readonly property Item glassBackdrop: plain.opacity === 1 ? plain : workspace
    // What's behind this one's tab: that, and for the one in the hand, the others and their tabs too, which it's carried
    // over. The others don't have it in theirs, as each would be in the other's picture.
    function behindTab(frame) {
        const others = frame === frontFrame && frame !== filledFrame ? frames.filter(f => f !== frame) : []
        return [glassBackdrop, ...others.map(f => f.tabItem), ...others]
    }

    // The one filling the whole window, in front of the others, which are hidden meanwhile, as is everything at the bottom
    // of the window (Main.qml). Null when none does.
    property ComponentFrame filledFrame: null
    onFilledFrameChanged: {
        for (const frame of frames)
            frame.fanHidden = frame === filledFrame
    }
    // Makes this one fill the window, or puts it back in its place
    function toggleFilled(frame) {
        if (shrinking || switching || carrying || handling)
            return
        // One resized here keeps its shape from now on, not the window's
        if (resizedFrames.includes(frame) && filledFrame === null) {
            workspace.reshape(frame.place, frame.aspect)
            const changed = Array.from(aspects)
            changed[frames.indexOf(frame)] = frame.aspect
            resizedFrames = Array.from(resizedFrames).filter(f => f !== frame)
            slideAfter(() => { aspects = changed; filledFrame = frame })
        } else {
            slideAfter(() => filledFrame = filledFrame === frame ? null : frame)
        }
        // Stays in front while it slides back
        carriedFrame = frame
    }
    // Where it goes: all of the window but this much on every side, its tab at the top. A picture keeps its shape.
    readonly property real filledMargin: 12
    function filledSlot(i) {
        const w = width - 2 * filledMargin
        const top = filledMargin + (twoTabRows(frames[i], w) ? 2 : 1) * closeSpace
        const h = Math.max(1, height - top - filledMargin)
        if (!frames[i].isPicture)
            return Qt.rect(filledMargin, top, w, h)
        const pictureWidth = Math.min(w, h * aspects[i]), pictureHeight = pictureWidth / aspects[i]
        return Qt.rect(Math.round((width - pictureWidth) / 2), Math.round(top + (h - pictureHeight) / 2),
                       Math.round(pictureWidth), Math.round(pictureHeight))
    }

    // The shape (width divided by height) of each shown component, in the same order as frames
    property list<real> aspects

    // True to maximize a component's whole group with it. False: just it.
    readonly property bool maximizeFan: true
    // Several are shown in columns, side by side, scrolled sideways: one in each, or two, one above the other. Each is
    // { width: in columnWidths, frames: the one or two in it, from the top, heights: how much of the height each takes,
    // 0..1, widths: how wide each is, when not all as wide as the column }. They always fill its height. Resized by the bars
    // between them (handles), and moved by their tabs (pickUp()). Empty while only one is shown.
    property var columns: []
    readonly property bool strip: columns.length > 0 && frames.length > 1
    readonly property int stripColumns: columns.length
    readonly property real stripGap: 24
    // The space kept beside a column for the next or previous one to peek in
    readonly property real peekSpace: 80
    // Two columns this wide fill the window
    readonly property real columnWidth: Math.max(1, Math.round((width - 2 * MaximizedSize.sideMargin - stripGap) / 2))
    // How wide new ones are, in columnWidths, when there'll be this many: more than two, and there's room for the next and
    // previous ones to peek in
    function newWidth(count) { return count > 2 ? (width - 2 * peekSpace - stripGap) / 2 / columnWidth : 1 }
    readonly property real stripWidth: columns.reduce((sum, col, c) => sum + columnSpan(c), 0)
                                       + (stripColumns - 1) * stripGap + 2 * MaximizedSize.sideMargin
    // Narrower than the window, they're in the middle of it: this far in. It stays while a bar is dragged, or one
    // carried, so they don't move away under the pointer.
    property real stripShift: 0
    Binding {
        target: view
        property: "stripShift"
        value: Math.max(0, (view.width - view.stripWidth) / 2)
        when: !view.handling && !view.carrying
        restoreMode: Binding.RestoreNone
    }
    // The least a component can be made: a share of the height, its tab included, and in columnWidths
    readonly property real leastHeight: Math.min(0.4, 200 / stripHeight)
    readonly property real leastWidth: Math.min(0.9, 300 / columnWidth)
    // A real app's window has a smallest size of its own (AppSnapshotItem), which its component isn't made smaller than. In
    // pixels, without its tab; 0 for the others.
    function smallestOf(frame) { return frame?.loadedItem?.smallest ?? Qt.size(0, 0) }
    // The least share of the height this one can have in a column of two, leaving the other one some
    function leastHeightOf(frame) {
        return Math.max(leastHeight, Math.min((smallestOf(frame).height + closeSpace) / stripHeight, 1 - leastHeight))
    }
    // The nearest to this share that the first of these two can have, over or under the other
    function shareOf(share, frame, other) { return Math.max(leastHeightOf(frame), Math.min(share, 1 - leastHeightOf(other))) }
    // The least a column can be wide, in pixels: what the ones in it need, as far as the window has it
    function leastSpan(col) {
        return Math.min(width - 2 * MaximizedSize.sideMargin, Math.max(0, ...col.frames.map(f => smallestOf(f).width)))
    }
    // The space left and right of a column at its widest: more on a side with another column, so that one peeks in
    function spaceLeft(c) { return c > 0 ? peekSpace : MaximizedSize.sideMargin }
    function spaceRight(c) { return c + 1 < columns.length ? peekSpace : MaximizedSize.sideMargin }
    // The widest it can be, in pixels: the window, less those
    function widest(c) { return Math.max(1, width - spaceLeft(c) - spaceRight(c)) }
    // The height two in a column share
    readonly property real stripHeight: Math.max(1, MaximizedSize.area(width, height).height - stripGap)

    // A column's left side, before scrolling, and its width; in these columns, or the ones shown
    function columnX(c, cols = columns) {
        let x = MaximizedSize.sideMargin + stripShift
        for (let i = 0; i < c; i++)
            x += columnSpan(i, cols) + stripGap
        return x
    }
    function columnSpan(c, cols = columns) {
        return Math.max(leastSpan(cols[c]), Math.min(width - 2 * MaximizedSize.sideMargin, Math.round(cols[c].width * columnWidth)))
    }
    // Whether all of a column is in view now: in the window, less the space at its sides (or what one moved there too wide
    // for that leaves)
    function inView(c) {
        const x = columnX(c) - scroller.contentX, span = columnSpan(c), left = (width - span) / 2
        return x >= Math.min(spaceLeft(c), left) - 1 && x + span <= width - Math.min(spaceRight(c), left) + 1
    }
    // Where a new column goes: right after the one of the component it comes from (`origin`), if any, or of the one filling
    // the window. Or else between two of those at least half in view, the nearest to the middle; after it when there's one.
    function nextColumn(origin) {
        if (!strip)
            return 1
        const from = placeIn(columns, origin ?? filledFrame)
        if (from !== null)
            return from.c + 1
        const middle = (c) => columnX(c) + columnSpan(c) / 2 - scroller.contentX
        const seen = columns.map((col, c) => c).filter(c => middle(c) > 0 && middle(c) < width)
        const off = (c) => Math.abs(columnX(c) - stripGap / 2 - scroller.contentX - width / 2)
        return seen.length > 1 ? seen.slice(1).reduce((best, c) => off(c) < off(best) ? c : best) : (seen[0] ?? 0) + 1
    }
    // Which column of these a component is in (c), and its place there from the top (r); null when it's in none
    function placeIn(cols, frame) {
        const c = cols.findIndex(col => col.frames.includes(frame))
        return c < 0 ? null : { c: c, r: cols[c].frames.indexOf(frame) }
    }
    // Where the one at this place in frames goes in the columns, its tab included, before scrolling
    function stripCard(i) {
        const at = placeIn(columns, frames[i])
        if (at === null)
            return Qt.rect(0, 0, 1, 1)
        const place = MaximizedSize.area(width, height), col = columns[at.c]
        const height0 = col.heights[at.r] === 1 ? place.height : Math.round(col.heights[at.r] * stripHeight)
        const width0 = Math.min(columnSpan(at.c), Math.max(smallestOf(frames[i]).width,
                                                           Math.round((col.widths?.[at.r] ?? col.width) * columnWidth)))
        // Its fan is in its column too, on the left
        const room = fanSpace(frames[i], width0, height0)
        // At the bottom: the second one, or one being made smaller from its top
        return Qt.rect(columnX(at.c) + room, at.r === 1 || col.atBottom ? place.y + place.height - height0 : place.y, width0 - room, height0)
    }
    // The space one this big needs on its left for the ones fanned behind it: none without any, or while it fills the window
    function fanSpace(frame, width, height) {
        return frame.place.hasFan && frame !== filledFrame ? workspace.fanReach(width, height, true) : 0
    }
    // Where one shown on its own goes, with that space: this slot, made smaller when there's not enough beside it
    function besideFan(slot, frame) {
        const short = fanSpace(frame, slot.width, slot.height) - (slot.x - 12)
        if (!frame.place.hasFan || frame === filledFrame || short <= 0)
            return slot
        const w = slot.width - short, h = slot.height * w / slot.width
        return Qt.rect(Math.round(slot.x + short), Math.round(slot.y + (slot.height - h) / 2), Math.round(w), Math.round(h))
    }

    // The columns these are shown in, in the order they have on the workspace, which they're given in: two that were in one the last
    // time (WorkspaceModel maximizedColumns), and are still next to each other, share it again, the first of them at the top;
    // new ones share them two by two. The first time, the first has a column of its own. One opened from a copy is kept by
    // the copy's id, so it can have another place in each group it's in.
    function columnsFor(all) {
        const saved = savedColumns(id => all.some(f => f.place.componentId === id))
            .map(col => ({ width: col.width, frames: col.ids.map(id => all.find(f => f.place.componentId === id)),
                            heights: col.heights, widths: col.widths }))
        const cols = []
        for (let i = 0; i < all.length;) {
            const was = saved.find(col => col.frames.includes(all[i]))
            const both = i + 1 < all.length && was === saved.find(col => col.frames.includes(all[i + 1])) && (i > 0 || saved.length > 0)
            const frames = all.slice(i, i + (both ? 2 : 1))
            // Where each was in it
            const at = frames.map(f => was?.frames.indexOf(f) ?? 0)
            cols.push({ width: was?.width ?? 0, frames: frames, heights: both ? at.map(r => was?.heights[r] ?? 0.5) : [1],
                        widths: both && was?.widths.length === 2 ? at.map(r => was.widths[r]) : [] })
            if (!both && was?.widths.length === 2)
                cols[cols.length - 1].width = was.widths[at[0]]
            i += frames.length
        }
        for (const col of cols)
            col.width = col.width || newWidth(cols.length)
        return filled(cols)
    }
    // The saved columns, with only the components whose id passes `wanted`
    function savedColumns(wanted) {
        const out = []
        for (const col of workspace.components.maximizedColumns) {
            const ids = Array.from(col.ids), kept = ids.filter(wanted)
            if (kept.length > 0)
                out.push({ width: col.width, ids: kept, heights: kept.length < ids.length ? [1] : Array.from(col.heights),
                           widths: kept.length < ids.length ? [] : Array.from(col.widths ?? []) })
        }
        return out
    }
    function saveColumns() {
        // Everything else's stay, except those of deleted ones
        const shown = frames.map(f => f.place.componentId)
        const others = workspace.allFrames().map(f => f.componentId).filter(id => !shown.includes(id))
        workspace.components.maximizedColumns = savedColumns(id => others.includes(id)).concat(
            columns.map(col => ({ width: col.width, ids: col.frames.map(f => f.place.componentId), heights: col.heights,
                                  widths: col.widths ?? [] })))
        // Their groups on the workspace get the same order: each column's top one, then its bottom one
        workspace.orderRows(columns.reduce((all, col) => all.concat(col.frames), []).map(f => f.place))
    }

    // These columns after a change: none empty, and one on its own as wide as the window
    function settle(cols) {
        const out = cols.filter(col => col.frames.length > 0)
        if (out.length === 1)
            out[0].width = (width - 2 * MaximizedSize.sideMargin) / columnWidth
        return out
    }
    function copyOf(cols) {
        return cols.map(col => ({ width: col.width, frames: col.frames.slice(), heights: col.heights.slice(),
                                 widths: (col.widths ?? []).slice() }))
    }
    // These columns with no empty space in any: one on its own takes the whole height, and with two, the one that isn't
    // `keep` takes what the other leaves
    function filled(cols, keep) {
        for (const col of cols) {
            const r = Math.max(0, col.frames.indexOf(keep))
            const h = shareOf(col.heights[r], col.frames[r], col.frames[1 - r])
            col.heights = col.frames.length === 1 ? [1] : r === 0 ? [h, 1 - h] : [1 - h, h]
        }
        return cols
    }
    // Takes a component out of its column; the one left there fills it. (An empty column stays until settle().)
    function takeOut(cols, frame) {
        const at = placeIn(cols, frame), col = cols[at.c]
        col.frames.splice(at.r, 1)
        col.heights = col.frames.map(() => 1)
        col.widths = []
    }
    // Puts a component with no room in its column at the top of this one, the next. The second one there, if any, goes on
    // to the one after, and so on; past the last, in a new one.
    function pushInto(cols, c, frame, height) {
        if (c >= cols.length)
            cols.push({ width: newWidth(cols.length + 1), frames: [], heights: [] })
        const col = cols[c], second = col.frames[1], secondHeight = col.heights[1]
        const h = shareOf(height, frame, col.frames[0])
        col.heights = col.frames.length > 0 ? [h, 1 - h] : [1]
        col.frames = [frame].concat(col.frames.slice(0, 1))
        col.widths = []
        if (second !== undefined)
            pushInto(cols, c + 1, second, secondHeight)
    }

    // Which component is where in these, to compare
    function orderOf(cols) {
        return cols.map(col => col.frames.map(f => f.componentId).join()).join("|")
    }
    // Changes the columns: the components follow at once, or slide over when any goes to another place
    function setColumns(cols) {
        if (orderOf(cols) === orderOf(columns)) {
            columns = cols
            return
        }
        slideAfter(() => {
            columns = cols
            scroller.contentX = nearestStop(scroller.contentX)
        })
    }

    // The bars they're resized by: between each two columns ("width"), between the two in a column ("between"), and over and
    // under one on its own in its column ("top", "bottom"). Not made again while one is dragged, which would end the drag.
    property bool handling: false
    property var handles: []
    function updateHandles() {
        if (handling)
            return
        const out = []
        columns.forEach((col, c) => {
            if (c + 1 < columns.length)
                out.push({ kind: "width", c: c })
            for (const kind of col.frames.length === 2 ? ["between"] : ["top", "bottom"])
                out.push({ kind: kind, c: c })
        })
        handles = out
    }
    onColumnsChanged: updateHandles()
    // The middle of a bar, before scrolling
    function handlePoint(handle) {
        const c = handle.c, col = columns[c]
        if (col === undefined)
            return Qt.point(0, 0)
        const place = MaximizedSize.area(width, height)
        if (handle.kind === "width")
            return Qt.point(columnX(c) + columnSpan(c) + stripGap / 2, place.y + place.height / 2)
        return Qt.point(columnX(c) + columnSpan(c) / 2, handle.kind === "top" ? place.y - stripGap / 2
            : place.y + (col.heights[0] === 1 ? place.height : col.heights[0] * stripHeight) + stripGap / 2)
    }
    // The columns `start`, with this bar dragged this far. Sideways, one of the columns beside it grows as the other shrinks,
    // and once that's as narrow as it gets, pushes it along, until it's as wide as it can be (widest()). One that wasn't all
    // in view when the drag started (`moves`: { left, right }) keeps its width, and only moves.
    // Up or down, so do the two components; one made too small goes to the next column, and the other fills this one. One on
    // its own shrinks, and once there's room beside it, the nearest one from the next column comes in there (from the
    // previous one, over it), or from the other side when there's none.
    function resized(start, handle, dx, dy, moves) {
        const cols = copyOf(start), c = handle.c, col = cols[c]
        if (handle.kind === "width") {
            const next = cols[c + 1], was = col.width
            const least = (column) => Math.min(Math.max(leastWidth, leastSpan(column) / columnWidth), column.width)
            let by = dx / columnWidth
            if (!moves.left)
                by = Math.min(by, Math.max(0, widest(c) / columnWidth - was))
            if (!moves.right)
                by = Math.max(by, Math.min(0, next.width - widest(c + 1) / columnWidth))
            if (!moves.left)
                Object.assign(col, { width: Math.max(least(col), was + by), widths: [] })
            if (!moves.right)
                Object.assign(next, { width: Math.max(least(next), next.width - by), widths: [] })
            // How far they scroll with it, so the bar stays under the pointer
            col.scrolled = col.width - was - by
            return cols
        }
        if (handle.kind === "between") {
            const h = col.heights[0] + dy / stripHeight
            const out = dy < 0 && h < leastHeightOf(col.frames[0]) ? col.frames[0]
                      : dy > 0 && 1 - h < leastHeightOf(col.frames[1]) ? col.frames[1] : null
            if (out === null) {
                col.heights = [h, 1 - h]
            } else {
                takeOut(cols, out)
                pushInto(cols, c + 1, out, 0.5)
            }
            return settle(cols)
        }
        const under = handle.kind === "bottom", was = col.heights[0]
        const h = Math.max(leastHeightOf(col.frames[0]), Math.min(1, was + (under ? dy : -dy) / stripHeight))
        col.heights = [h]
        col.atBottom = !under && h < 1
        const next = cols[c + 1]?.frames[0], previous = cols[c - 1]?.frames.slice(-1)[0]
        const other = under ? next ?? previous : previous ?? next
        if (h < was && 1 - h >= leastHeightOf(other)) {
            takeOut(cols, other)
            col.frames = under ? [col.frames[0], other] : [other, col.frames[0]]
            col.heights = under ? [h, 1 - h] : [1 - h, h]
            col.atBottom = false
        }
        return settle(cols)
    }
    // The bar let go: one on its own that nothing came in beside fills its column again. Scrolled to where all of
    // `seen` is, when given.
    function endResize(seen) {
        const cols = copyOf(columns)
        for (const col of cols)
            if (col.frames.length === 1)
                col.heights = [1]
        slideAfter(() => {
            handling = false
            columns = cols
            scroller.contentX = seen ? stopFor(seen) : nearestStop(scroller.contentX)
        })
        saveColumns()
    }

    // True for the columns to scroll page by page: they only come to rest with whole columns showing, the next and previous
    // ones peeking in. Each scroll goes one column on, so one that was only peeking in is all there. A longer drag goes on
    // as many as it went past. False: they rest wherever they're let go.
    readonly property bool paged: true
    // The places they rest at: each column at the left, the previous one peeking in, as far as the last one at the right edge
    readonly property list<real> stops: {
        const all = [0], last = Math.max(0, stripWidth - width)
        for (let c = 1; c < columns.length; c++) {
            const x = columnX(c) - Math.min(peekSpace, (width - columnSpan(c)) / 2)
            if (x > 0 && x < last - 1)
                all.push(x)
        }
        return last > 0 ? all.concat([last]) : all
    }
    // The nearest one where all of this component is seen
    function stopFor(frame) {
        const c = placeIn(columns, frame).c, left = columnX(c), right = left + columnSpan(c)
        const near = (all) => all.reduce((best, stop) => Math.abs(stop - scroller.contentX) < Math.abs(best - scroller.contentX) ? stop : best)
        const seen = Array.from(stops).filter(stop => left >= stop && right <= stop + width)
        return seen.length > 0 ? near(seen) : nearestStop(left - peekSpace)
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
        onStopped: view.makeRoom()
    }
    // How much of its column is scrolled past the left of the window (below 0) or the right (above 0), -1..1
    function stripOut(i) {
        const card = stripCard(i), x = card.x - scroller.contentX
        return Math.max(-1, Math.min(0, x / card.width)) + Math.min(1, Math.max(0, (x + card.width - width) / card.width))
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
    // ... and how much it's seen: fainter the more of it is out, and not at all behind one filling the window
    function fadeOf(i) {
        if (filledFrame !== null)
            return frames[i] === filledFrame ? 1 : 0
        return strip ? 1 - 0.4 * Math.abs(stripOut(i)) : 1
    }
    // How much smaller than full size it's drawn there, for its tab and buttons to be too. In columns, it's laid out at
    // its full size there (heldLayout), so what's in it is shrunk as one.
    function scaleOf(frame) {
        return strip && frame.heldLayout.width > 0 && frame !== filledFrame ? Math.min(1, frame.width / frame.heldLayout.width) : 1
    }
    // Lays each out for its column, or for the whole window, except one in the hand, which stays as it is
    function holdStripLayout() {
        frames.forEach((frame, i) => {
            if (!carrying || frame !== carriedFrame)
                frame.heldLayout = Qt.binding(() => {
                    if (frame === view.filledFrame)
                        return Qt.size(view.filledSlot(i).width, view.filledSlot(i).height)
                    return view.strip ? view.stripSize(i) : Qt.size(0, 0)
                })
        })
    }

    // Real apps' windows (AppSnapshotItem) can't move along smoothly, so they're hidden while the columns are scrolled, or
    // the shown ones slide to other places, and come back once that stops. Only those of columns that are all on screen:
    // one that's just peeking in shows its picture.
    readonly property bool moving: scroller.moving || outside.swiping || strip && scrollBar.pressed || pager.running || sliding && glide.running || handling || carrying
    onMovingChanged: hideWindows()
    function hideWindows() {
        frames.forEach((frame, i) => frame.windowHidden = moving
            || (filledFrame !== null ? frame !== filledFrame : strip && Math.abs(stripOut(i)) > 0.001))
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
            const leftWidth = (place.width - split) / 2, halfHeight = place.height - closeSpace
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
        return all
    }
    readonly property var slotKeeps: {
        const all = frames.map(f => f.isPicture)
        if (roomSide >= 0)
            all.splice(roomSide, 0, roomKeeps)
        return all
    }
    // The slot of the shown one at this place in frames: after the room, one further along
    function slotOf(i) {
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
        if (filledFrame !== null && frames[i] === filledFrame)
            return filledSlot(i)
        if (strip)
            return i < frames.length ? stripSlot(i) : Qt.rect(0, 0, 0, 0)
        const frame = frames[i], slot = frame ? besideFan(layout[slotOf(i)], frame) : layout[slotOf(i)]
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
            // In the hand, it follows the pointer instead (carry())
            if (carrying && frame === carriedFrame)
                return
            frame.x = Qt.binding(() => view.frameSlot(i).x)
            frame.y = Qt.binding(() => view.frameSlot(i).y)
            frame.width = Qt.binding(() => view.frameSlot(i).width)
            frame.height = Qt.binding(() => view.frameSlot(i).height)
            frame.opacity = Qt.binding(() => view.fadeOf(i))
        })
        if (strip || filledFrame !== null)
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
        const fades = shown.map(f => f.opacity)
        change()
        // Each put back where it was (no longer following its slot), to glide from there to its new one
        shown.forEach((frame, i) => {
            if (carrying && frame === carriedFrame)
                return
            frame.x = starts[i].x
            frame.y = starts[i].y
            frame.width = starts[i].width
            frame.height = starts[i].height
            frame.opacity = fades[i]
        })
        // A slide: each laid out once, for the slot it's going to, and only stretched on the way (ComponentFrame
        // heldLayout)
        const slots = frameSlots()
        glideTo(slots, true)
        if (!strip)
            frames.forEach((frame, i) => frame.heldLayout = frame === filledFrame
                ? Qt.size(slots[i].width, slots[i].height) : frame.layoutFor(slots[i].width, slots[i].height))
    }

    // Moving one to another column, by its tab, or the empty part beside it: it follows the pointer, and the others make room
    // for it as it goes. Only their heights change, to fill
    // their columns (filled()), and go back as it moves on.
    // In the hand it shrinks to half its size, toward the pointer, and swings like one dragged on the workspace
    // (ComponentFrame.qml swing). Let go, it grows into its place.
    // The one carried (or carried last), true while it's in the hand, where it was picked up, how far
    // it was moved from there, and where the pointer is
    property ComponentFrame carriedFrame: null
    property bool carrying: false
    property point carriedFrom
    property point carriedBy
    property point carriedAt
    // How much of its size it has in the hand
    property real carriedScale: 1
    NumberAnimation {
        id: carriedShrink
        target: view
        property: "carriedScale"
        from: 1
        to: 0.5
        duration: 200
        easing.type: Easing.OutCubic
    }
    Binding {
        target: view.carriedFrame
        property: "carried"
        value: view.carrying
        when: view.carriedFrame !== null
    }
    // Turns what's drawn with a component, like its tab, along with it as it swings, round the same point
    component SwingWith: Rotation {
        required property ComponentFrame frame
        required property Item item
        origin.x: frame.x + frame.swingOrigin.x - item.x
        origin.y: frame.y + frame.swingOrigin.y - item.y
        angle: frame.swingShown
    }
    // The columns when it was picked up, and how much further than those the ones shown now are scrolled. Where it goes is
    // always worked out from where the others were then, so they don't get away from the pointer as they make room, and
    // they go back as it moves on.
    property var carriedStart: []
    property real carriedShift: 0
    // The shown one it'll be fanned behind if let go now, or null: the pointer is on the middle of it
    property ComponentFrame fanTarget: null
    onCarryingChanged: if (!carrying) fanTarget = null
    // Makes room where it's carried now: over a column, at the top or bottom of it, the one there shrinking to share it
    // (with two there, the one in its place goes on to a new column after it); near the column's sides, before or after it.
    // One as tall as the window never shares a column: it only goes before or after it, whichever half it's over.
    // Over the middle of another one, it's fanned behind it instead: they're all where they were then.
    function makeRoom() {
        if (!carrying || pager.running)
            return
        const start = carriedStart, from = placeIn(start, carriedFrame), alone = start[from.c].frames.length === 1
        const x = carriedAt.x + scroller.contentX - carriedShift
        let c = 0
        while (c + 1 < start.length && x >= columnX(c + 1, start) - stripGap / 2)
            c++
        const across = (x - columnX(c, start)) / columnSpan(c, start), full = start[from.c].heights[from.r] === 1
        const side = c === from.c ? 0 : full ? 0.5 : 0.15
        const place = MaximizedSize.area(width, height)
        // The one it's over, and how far down it
        const col = start[c], r = col.frames.length === 2 && carriedAt.y > place.y + col.heights[0] * stripHeight + stripGap / 2 ? 1 : 0
        const tall = col.heights[r] === 1 ? place.height : col.heights[r] * stripHeight
        const down = (carriedAt.y - (r === 1 ? place.y + place.height - tall : place.y)) / tall, edge = full ? 0 : 0.25
        fanTarget = col.frames[r] !== carriedFrame && across >= 0.25 && across <= 0.75 && down >= edge && down <= 1 - edge
            && workspace.canFan(carriedFrame.place, col.frames[r].place) ? col.frames[r] : null
        const to = across < side ? { c: c, fresh: true } : across >= 1 - side ? { c: c + 1, fresh: true }
                 : { c: c, r: carriedAt.y < place.y + place.height / 2 ? 0 : 1 }
        // Over or right beside the column it had to itself: back in it
        if (alone && (c === from.c || to.fresh && to.c === from.c + 1))
            Object.assign(to, { c: from.c, fresh: true })
        const cols = fanTarget !== null ? copyOf(start) : moved(start, carriedFrame, to)
        if (orderOf(cols) === orderOf(columns))
            return
        slideAfter(() => {
            const scrolled = scroller.contentX - carriedShift
            columns = cols
            // Its column comes where the one it's over was, under the pointer, or last, where they ended. (A full one's only
            // trades places: it's there.)
            const at = placeIn(columns, carriedFrame).c, end = columnX(start.length, start) - stripGap
            carriedShift = full || fanTarget !== null ? 0 : columnX(at) - Math.min(columnX(to.c, start), end - columnSpan(at))
            scroller.contentX = scrolled + carriedShift
        })
    }
    // These columns with a component moved there: { c, r }: in this column, at the top or bottom, instead of the one there,
    // which goes to a new one after it; { c, fresh: true }: in a new one before this one. All keep their widths.
    function moved(start, frame, to) {
        const cols = copyOf(start)
        // Takes the one at this place out of its column, giving a column with just that one
        const take = (c, r) => {
            const col = cols[c], one = { width: col.widths[r] ?? col.width, frames: [col.frames[r]], heights: [col.heights[r]], widths: [] }
            const left = 1 - r
            cols[c] = col.frames.length === 2
                ? { width: col.widths[left] ?? col.width, frames: [col.frames[left]], heights: [col.heights[left]], widths: [] }
                : { width: 0, frames: [], heights: [], widths: [] }
            return one
        }
        const from = placeIn(cols, frame), one = take(from.c, from.r)
        if (to.fresh) {
            cols.splice(to.c, 0, one)
        } else {
            const out = cols[to.c].frames.length === 2 ? [take(to.c, to.r)] : []
            const both = to.r === 0 ? [one, cols[to.c]] : [cols[to.c], one]
            cols.splice(to.c, 1, { width: Math.max(both[0].width, both[1].width), frames: both.map(col => col.frames[0]),
                                   heights: both.map(col => col.heights[0]), widths: both.map(col => col.width) }, ...out)
        }
        return filled(cols.filter(col => col.frames.length > 0), frame)
    }
    // The one in front of the others: the one carried, until it has slid into its place, or the one filling the window
    readonly property ComponentFrame frontFrame: filledFrame ?? (carrying || glide.running ? carriedFrame : null)
    Binding {
        target: view.frontFrame
        property: "z"
        value: 3
        when: view.frontFrame !== null
    }
    function pickUp(frame, at) {
        if (pulled === null && (glide.running || pager.running))
            return
        carriedFrame = frame
        carriedFrom = Qt.point(frame.x, frame.y)
        carriedBy = Qt.point(0, 0)
        carriedAt = at
        carriedStart = columns
        carriedShift = 0
        carriedShrink.stop()
        carriedScale = 1
        // It follows the pointer instead of its slot, shrinking toward it. (Set to where it already is, it'd go on following
        // its slot: slideAfter().)
        const size = Qt.size(frame.width, frame.height), grab = Qt.point(at.x - frame.x, at.y - frame.y)
        frame.x = Qt.binding(() => view.carriedFrom.x + view.carriedBy.x + grab.x * (1 - view.carriedScale))
        frame.y = Qt.binding(() => view.carriedFrom.y + view.carriedBy.y + grab.y * (1 - view.carriedScale))
        frame.width = Qt.binding(() => size.width * view.carriedScale)
        frame.height = Qt.binding(() => size.height * view.carriedScale)
        // It swings on its own, round where it's held, whatever was last dragged with it on the workspace
        for (const f of frames)
            f.swingLeader = null
        frame.swingGroup = []
        frame.swingPivot = Qt.binding(() => Qt.point(frame.width * grab.x / size.width, frame.height * grab.y / size.height))
        frame.startSwing()
        carrying = true
        // One from a fan is small already
        if (pulled === null)
            carriedShrink.start()
        frame.heldLayout = pulled === null ? Qt.size(frame.heldLayout.width, frame.heldLayout.height) : Qt.size(0, 0)
        frame.opacity = Qt.binding(() => 0.85)
    }
    // Moved this far from where it was picked up, the pointer now at `at`
    function carry(dx, dy, at) {
        if (!carrying)
            return
        carriedBy = Qt.point(dx, dy)
        carriedAt = at
        makeRoom()
    }
    function letGo() {
        if (!carrying) {
            endPull()
            return
        }
        // A moment later: it takes away the row this drag can be on
        if (fanTarget !== null) {
            Qt.callLater(fanCarried)
            return
        }
        carriedShrink.stop()
        endPull()
        workspace.arrangeFans()
        slideAfter(() => {
            carrying = false
            scroller.contentX = stopFor(carriedFrame)
        })
        saveColumns()
    }
    // Carried to the left or right of the window, the columns scroll on that way for as long as it's held there: with the
    // pointer near that side, or the component past it, wherever it's held by. Faster the further it is.
    FrameAnimation {
        // How fast: 0 not at all, 1 the fastest to the right, -1 to the left
        readonly property real push: {
            if (!view.carrying || view.carriedBy.x === 0)
                return 0
            const right = view.carriedBy.x > 0, frame = view.carriedFrame
            const pointer = right ? view.width - view.carriedAt.x : view.carriedAt.x
            const past = right ? frame.x + frame.width - view.width : -frame.x
            return (right ? 1 : -1) * Math.max(0, Math.min(1, Math.max((80 - pointer) / 60, (past - 40) / 300)))
        }
        running: push !== 0
        onTriggered: {
            // At most 1200 pixels a second, as far as the columns went when it was picked up
            const last = view.columnX(view.carriedStart.length, view.carriedStart) - view.stripGap + MaximizedSize.sideMargin - view.width
            const at = scroller.contentX - view.carriedShift
            scroller.contentX = view.carriedShift + Math.max(Math.min(0, at), Math.min(Math.max(last, at, 0), at + push * 1200 * Math.min(frameTime, 0.05)))
            view.makeRoom()
        }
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
    // `origin` is the shown one it comes from, if any, like a web page's link: it goes right of that one (nextColumn()).
    function show(wanted, from, side, origin) {
        if (shrinking || switching || carrying)
            return
        // The marked picture of the one that's picture in picture, in its column: it goes back there. (Clicked on the
        // workspace, that picture is shown here like any other, and the one in the corner stays. Not by a double click there.)
        if (wanted === pip.frame && frames.includes(wanted)) {
            if (arrived)
                fromPip()
            return
        }
        // In the fan of one shown: in front of it
        if (frames.includes(wanted.parent)) {
            swapIn(wanted)
            return
        }
        // Its group comes with it, each from where it's drawn
        if (maximizeFan && frames.length === 0) {
            const all = toShow(workspace.rowOf(wanted))
            if (all.length > 1) {
                showGroup(wanted.original ?? wanted, all, from)
                return
            }
        }
        const component = toShow([wanted])[0]
        if (!component || frames.includes(component))
            return
        // Beside others: in a column of its own (nextColumn(); or first, on the left of the one shown), the
        // others sliding over to make room, scrolled to it
        if (maximizeFan && frames.length > 0) {
            const at = from ?? workspace.areaIn(workspace.homeOf(component), view)
            const next = side === 0 ? 0 : nextColumn(origin)
            slideAfter(() => {
                roomSide = -1
                filledFrame = null
                lift(component, at)
                const added = { width: newWidth(columns.length + 1), frames: [component], heights: [1] }
                const cols = strip ? copyOf(columns) : [{ width: 1, frames: [frames[0]], heights: [1] }]
                aspects = Array.from(aspects).concat([component.aspect])
                frames = Array.from(frames).concat([component])
                cols.splice(next, 0, added)
                columns = settle(cols)
                scroller.contentX = stopFor(component)
            })
            // Its group on the workspace gets this order too, so it's the same the next time
            saveColumns()
            return
        }
        roomSide = -1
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
            flyIn(component, besideFan(layout[0], component))
        glideTo(frameSlots())
    }
    // Takes a component off the workspace into this view, at this place here
    function lift(component, at) {
        // Its fan comes along, gliding from how it's drawn (it can be open) to how it is here
        const scale = at.width / component.width
        const fan = workspace.fannedBehind(component.place).filter(f => f.parent === component)
        const starts = fan.map(f => Qt.rect(f.x * scale, f.y * scale, f.width * scale, f.height * scale))
        if (workspace.openFan === component)
            workspace.openFan = null
        component.maximized = true
        component.visible = true
        component.parent = view
        component.x = at.x
        component.y = at.y
        component.width = at.width
        component.height = at.height
        // One from a fan straightens on the way
        component.rotation = 0
        fan.forEach((f, i) => f.glideFan(starts[i]))
        // A copy's fan goes to the one shown for it
        Qt.callLater(workspace.arrangeFans)
    }
    // Where one in a fan is drawn here, straightened
    function drawnRect(card) {
        const middle = card.mapToItem(view, card.width / 2, card.height / 2)
        return Qt.rect(middle.x - card.width / 2, middle.y - card.height / 2, card.width, card.height)
    }
    // One resized here takes its shape on the workspace now, as when they shrink back
    function keepShape(frame) {
        if (!resizedFrames.includes(frame))
            return
        workspace.reshape(frame.place, frame.aspect)
        const changed = Array.from(aspects)
        changed[frames.indexOf(frame)] = frame.aspect
        aspects = changed
        resizedFrames = Array.from(resizedFrames).filter(f => f !== frame)
    }
    // One in the fan of a shown one is being dragged out: it gets a column of its own, right after that one's, and is carried
    // from there like any other (pickUp()), but at the size it has in the fan.
    // The one whose drag carries it: itself, or the copy it's shown for
    property ComponentFrame pulled: null
    function pullOut(card) {
        const host = card.parent as ComponentFrame, at = frames.indexOf(host), shown = card.original ?? card
        if (shrinking || switching || carrying || handling || filledFrame !== null || at < 0 || frames.includes(shown)
            || shown === goingBack || workspace.swappedBack !== null)
            return
        const from = drawnRect(card), press = view.mapFromItem(null, card.dragPressPoint)
        keepShape(host)
        pager.stop()
        pulled = card
        card.pulledOut = true
        workspace.takeFromFan(card, host, () => slideAfter(() => {
            if (shown !== card) {
                shown.openedFrom = card
                // It keeps the drag, unseen
                card.opacity = 0
            }
            lift(shown, from)
            const cols = strip ? copyOf(columns) : [{ width: newWidth(2), frames: [host], heights: [1], widths: [] }]
            cols.splice(placeIn(cols, host).c + 1, 0, { width: newWidth(cols.length + 1), frames: [shown], heights: [1], widths: [] })
            aspects = Array.from(aspects).concat([card.area.width / Math.max(1, card.area.height)])
            frames = Array.from(frames).concat([shown])
            columns = cols
        }))
        pickUp(shown, press)
    }
    Connections {
        target: view.pulled
        function onDragPointChanged() {
            const frame = view.pulled, at = frame.dragPoint, press = frame.dragPressPoint
            if (frame.dragging)
                view.carry(at.x - press.x, at.y - press.y, view.mapFromItem(null, at))
        }
        function onDraggingChanged() {
            if (!view.pulled.dragging)
                view.letGo()
        }
    }
    function endPull() {
        if (pulled === null)
            return
        pulled.pulledOut = false
        if (pulled !== carriedFrame)
            pulled.opacity = 1
        pulled = null
    }
    // The carried one let go on another (fanTarget): it goes in the fan behind that one, with its own fan
    function fanCarried() {
        const frame = carriedFrame, target = fanTarget
        if (!carrying || target === null)
            return
        const place = frame.place
        carriedShrink.stop()
        endPull()
        workspace.putInFan(place, target, workspace.drawnAt(frame), () => {
            slideAfter(() => {
                carrying = false
                carriedFrame = null
                const cols = copyOf(carriedStart), left = Array.from(aspects)
                takeOut(cols, frame)
                columns = frames.length > 2 ? settle(cols) : []
                left.splice(frames.indexOf(frame), 1)
                aspects = left
                frames = Array.from(frames).filter(f => f !== frame)
                scroller.contentX = strip ? stopFor(target) : 0
            })
            lastClicked = target
            frame.maximized = false
            frame.heldLayout = Qt.size(0, 0)
            frame.windowHidden = false
            frame.opacity = 1
        })
        // Shown for a copy, which is what went in the fan: back to its own place
        if (place !== frame)
            workspace.takeBack(frame)
        if (strip)
            saveColumns()
        else
            flyToFirst(slideDuration, slideCurve)
    }
    // Puts one fanned behind a shown one in that one's place here, growing from where it's drawn, and that one in the fan
    // with the others, like on the workspace (Workspace.qml bringToFront()). Returns whether it did.
    function swapIn(card) {
        const host = card.parent as ComponentFrame, at = frames.indexOf(host), shown = card.original ?? card
        if (shrinking || switching || carrying || handling || at < 0 || frames.includes(shown) || shown === goingBack
            || workspace.swappedBack !== null)
            return false
        const from = drawnRect(card)
        keepShape(host)
        const swapped = (f) => f === host ? shown : f
        workspace.bringToFront(card, () => {
            slideAfter(() => {
                if (shown !== card)
                    shown.openedFrom = card
                lift(shown, from)
                const shapes = Array.from(aspects)
                shapes[at] = card.area.width / Math.max(1, card.area.height)
                aspects = shapes
                columns = columns.map(col => Object.assign({}, col, { frames: col.frames.map(swapped) }))
                const wasFilled = filledFrame === host
                if (carriedFrame === host)
                    carriedFrame = null
                frames = Array.from(frames).map(swapped)
                if (wasFilled)
                    filledFrame = shown
            })
            lastClicked = shown
            host.maximized = false
            host.heldLayout = Qt.size(0, 0)
            host.windowHidden = false
            host.fanHidden = false
            host.opacity = 1
            if (host.place !== host)
                workspace.takeBack(host)
        })
        // On its own, the workspace behind goes along to its new shape there
        if (!strip)
            flyToFirst(slideDuration, slideCurve)
        return true
    }
    // The workspace flies in with the first one, its place there ending up at `to` here
    function flyIn(component, to) {
        viewZoom = workspace.zoom
        viewScroll = Qt.point(workspace.contentX, workspace.contentY)
        const area = component.place.area
        workspace.fitRect(area, to.width / area.width,
                          Qt.point(to.x + to.width / 2, to.y + to.height / 2))
    }
    // Shows all of these, in their columns, scrolled to where this one of them is seen. That one grows from `at`, if given.
    function showGroup(component, all, at) {
        roomSide = -1
        // Where each is drawn now
        const places = all.map(f => {
            if (f === component && at)
                return at
            const from = f.place, middle = from.mapToItem(view, from.width / 2, from.height / 2)
            const w = from.width * workspace.zoom, h = from.height * workspace.zoom
            return Qt.rect(middle.x - w / 2, middle.y - h / 2, w, h)
        })
        all.forEach((f, i) => lift(f, places[i]))
        aspects = all.map(f => f.area.width / Math.max(1, f.area.height))
        frames = all
        columns = columnsFor(all)
        scroller.contentX = 0
        scroller.contentX = stopFor(component)
        flyIn(component, frameSlot(all.indexOf(component)))
        glideTo(frameSlots())
    }

    // The workspace flies to the first one shown, its place there ending up exactly where it's shown here on its own.
    // `duration` and `curve`: Workspace.qml fitRect()
    function flyToFirst(duration, curve) {
        const area = frames[0].place.area, to = besideFan(layoutOf([aspects[0]])[0], frames[0])
        workspace.fitRect(area, to.width / area.width, Qt.point(to.x + to.width / 2, to.y + to.height / 2), duration, curve)
    }

    // Gives a shown component this shape (width divided by height), here and back on the workspace. An item asks for the
    // shape of what's inside it (AppSnapshotItem, its picture's); its margins are shrunk with it, so that's
    // close enough to the whole component's.
    function reshape(frame, aspect) {
        // In columns, the column gives it its shape: only its place on the workspace takes it
        if (strip) {
            workspace.reshape(frame.place, aspect)
            return
        }
        const changed = Array.from(aspects)
        changed[frames.indexOf(frame)] = aspect
        aspects = changed
        workspace.reshape(frame.place, aspect)
        glideTo(frameSlots())
    }

    // An undo or a redo has changed the workspace (UndoHistory restored()): shows the group of the ones shown as it is now, in
    // the columns it has now. The ones no longer in it go back to the workspace, and new ones come from where they're drawn.
    // There's always one that stays (UndoHistory canGo()).
    // `gone`: the ids of those about to be deleted.
    function showRestored(gone) {
        const stays = frames.find(f => !gone.includes(f.place.componentId))
        const all = toShow(workspace.membersWith(stays).filter(f => !gone.includes(f.componentId)))
        const leaving = frames.filter(f => !all.includes(f)), coming = all.filter(f => !frames.includes(f))
        const starts = coming.map(f => frames.includes(f.parent) ? drawnRect(f) : workspace.areaIn(workspace.homeOf(f), view))
        endPull()
        pager.stop()
        slideAfter(() => {
            roomSide = -1
            filledFrame = null
            carriedFrame = null
            coming.forEach((f, i) => lift(f, starts[i]))
            aspects = all.map(f => f.place.area.width / Math.max(1, f.place.area.height))
            frames = all
            columns = all.length > 1 ? columnsFor(all) : []
            scroller.contentX = !strip ? 0 : coming.length > 0 ? stopFor(coming[0]) : nearestStop(scroller.contentX)
        })
        for (const frame of leaving) {
            frame.leaving = true
            frame.heldLayout = Qt.size(0, 0)
            frame.windowHidden = false
            workspace.takeBack(frame)
        }
        if (!strip)
            flyToFirst(slideDuration, slideCurve)
    }

    // Stops showing one of several shown, which then goes back to the workspace (minimize()) or is deleted (Main.qml); the
    // others slide to fill its place
    function drop(frame) {
        const i = frames.indexOf(frame)
        if (i < 0 || frames.length < 2 || shrinking || switching)
            return false
        frame.leaving = true
        endPull()
        carrying = false
        slideAfter(() => {
            if (frame === filledFrame)
                filledFrame = null
            // Not in front any more (frontFrame) before it's deleted: its Binding would crash on a deleted one
            if (frame === carriedFrame)
                carriedFrame = null
            const wasStrip = strip
            if (strip) {
                const cols = copyOf(columns)
                takeOut(cols, frame)
                columns = frames.length > 2 ? settle(cols) : []
            }
            frames = Array.from(frames).filter(f => f !== frame)
            const left = Array.from(aspects)
            left.splice(i, 1)
            aspects = left
            resizedFrames = Array.from(resizedFrames).filter(f => f !== frame)
            // In columns: not scrolled past the end of those left
            if (wasStrip)
                scroller.contentX = !strip ? 0 : paged ? nearestStop(scroller.contentX) : Math.max(0, Math.min(scroller.contentX, stripWidth - width))
        })
        saveColumns()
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
    // (No button does this now. Kept for later.)
    function minimize(frame) {
        if (frames.length === 1) {
            hide()
            return
        }
        const resized = resizedFrames.includes(frame), from = Qt.rect(frame.x, frame.y, frame.width, frame.height)
        if (!drop(frame))
            return
        frame.heldLayout = Qt.size(0, 0)
        if (resized)
            workspace.reshape(frame.place, frame.aspect)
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

    // Puts what's inside a shown one picture in picture (PictureInPictureItem.qml), instead of what's there. Its frame stays in
    // its column, with a marked picture in it. The only one shown would leave nothing else to see: it goes back to its place on
    // the workspace, which flies back out. The one that's there already goes back in its frame.
    function toPip(frame) {
        if (shrinking || switching || carrying || handling || !arrived)
            return
        if (frame === pip.frame) {
            fromPip()
            return
        }
        const from = Qt.rect(frame.x, frame.y, frame.width, frame.height)
        if (pip.frame !== null)
            pip.release()
        if (frames.length > 1) {
            // Not over the others
            if (filledFrame === frame)
                toggleFilled(frame)
            pip.take(frame, from)
            return
        }
        keepShape(frame)
        if (workspace.openFan === frame)
            workspace.setOpenFan(null)
        glide.stop()
        // It no longer follows its slot, which goes. As bindings: a plain value doesn't always end the one it had.
        for (const side of ["x", "y", "width", "height"])
            frame[side] = Qt.binding(() => from[side])
        pip.take(frame, from)
        roomSide = -1
        arrived = false
        carriedFrame = null
        frames = []
        columns = []
        aspects = []
        filledFrame = null
        frame.heldLayout = Qt.size(0, 0)
        frame.windowHidden = false
        workspace.takeBack(frame)
        flyOut(pip.origin.area)
    }

    // Puts the one that's picture in picture back in its frame: in its column, scrolled to it, or on the workspace, wherever
    // it is by now, and nothing else moves. While others cover that, it only shrinks away.
    function fromPip() {
        if (pip.frame === null || shrinking || switching || carrying || handling)
            return
        const small = pip.frame
        if (frames.includes(small)) {
            // Not under the one that fills the window
            if (filledFrame !== null && filledFrame !== small)
                toggleFilled(filledFrame)
            if (strip)
                scrollToStop(stopFor(small))
            lastClicked = small
        }
        pip.leave(frames.length > 0 && !small.maximized ? null : () => {
            if (small.maximized)
                return Qt.rect(small.x, small.y, small.width, small.height)
            // Again as it's scrolled or zoomed
            workspace.contentX
            workspace.contentY
            workspace.zoom
            // (The copy it was opened from can be deleted by now)
            return workspace.areaIn(workspace.homeOf(pip.origin ?? small), view)
        })
    }
    Connections {
        target: view.pip
        function onGone() {
            // Deleted on its way
            if (view.pip.frame !== null)
                view.pip.release()
        }
    }

    // Where a place on the workspace is drawn in its view from before
    function drawnOut(r) {
        return Qt.rect(r.x * viewZoom - viewScroll.x, r.y * viewZoom - viewScroll.y, r.width * viewZoom, r.height * viewZoom)
    }
    // The workspace flies back out to that view, from this place on it
    function flyOut(area) {
        const to = drawnOut(area)
        workspace.fitRect(area, viewZoom, Qt.point(to.x + to.width / 2, to.y + to.height / 2))
    }

    function hide() {
        if (frames.length === 0 || shrinking || switching)
            return
        roomSide = -1
        carrying = false
        endPull()
        workspace.setOpenFan(null)
        shrinking = true
        arrived = false
        scroller.cancelFlick()
        pager.stop()
        for (const frame of frames)
            frame.leaving = true
        for (const frame of resizedFrames)
            workspace.reshape(frame.place, frame.aspect)
        // The workspace flies back out to its view from before, and each one shrinks to where it's drawn there
        flyOut(frames[0].place.area)
        glideTo(frames.map(f => drawnOut(f.place.area)))
        // Laid out once, for there, and only stretched on the way
        if (strip)
            for (const frame of frames)
                frame.heldLayout = frame.layoutFor(frame.place.area.width, frame.place.area.height)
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
            view.columns = []
            view.frames = shown
            view.aspects = shown.map(f => f.aspect)
            view.switching = false
            // Follow the window's size from now on, as when grown
            view.followLayout()
            view.switched()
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
            if (!carrying || frame !== carriedFrame)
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
            // In columns, to where it goes now: a bar can still be dragged as they slide
            move(frame, glideStarts[i], strip && sliding ? frameSlot(i) : glideEnds[i])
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
            // Laid out for where they are now, as always
            for (const frame of view.frames) {
                // (In columns, or filling the window, it stays held)
                if (!view.strip && frame !== view.filledFrame || view.shrinking)
                    frame.heldLayout = Qt.size(0, 0)
            }
            view.sliding = false
            if (view.shrinking) {
                view.filledFrame = null
                // Back in their places: the workspace has them again
                for (const frame of view.frames)
                    view.workspace.takeBack(frame)
                view.frames = []
                view.columns = []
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

    // In columns: the bars they're resized by (handles), see-through grey, shown while the pointer is on them. Each only goes
    // one way: sideways, or up and down.
    Repeater {
        model: view.handles
        Item {
            id: handle
            required property var modelData
            readonly property bool sideways: modelData.kind === "width"
            readonly property point at: view.handlePoint(modelData)
            // Up and down, it goes with the pointer, as what it's between can change as it's dragged
            property point pressedAt
            z: 2
            visible: view.strip && view.arrived && view.filledFrame === null && !view.carrying && !view.switching && !view.shrinking
            width: sideways ? view.stripGap : 140
            height: sideways ? 140 : view.stripGap
            x: (barDrag.active && !sideways ? pressedAt.x : at.x - scroller.contentX) - width / 2
            y: (barDrag.active && !sideways ? pressedAt.y + barDrag.activeTranslation.y : at.y) - height / 2

            HoverHandler {
                id: barHover
                cursorShape: handle.sideways ? Qt.SplitHCursor : Qt.SplitVCursor
            }
            DragHandler {
                id: barDrag
                target: null
                cursorShape: handle.sideways ? Qt.SplitHCursor : Qt.SplitVCursor
                // The columns as they were when the drag started: always worked out from them, so dragging back undoes it
                property var start
                // ... how far they were scrolled, and which of the two beside it only move (resized())
                property real startScroll
                property var moves
                // Sideways, one in the column it makes wider, to keep on screen after; null when none is
                property ComponentFrame seen: null
                onActiveChanged: {
                    if (active) {
                        handle.pressedAt = Qt.point(handle.at.x - scroller.contentX, handle.at.y)
                        // (As wide as they're shown: one can be set wider than fits where it is now)
                        start = view.columns.map((col, c) => Object.assign({}, col, { width: view.columnSpan(c) / view.columnWidth }))
                        startScroll = scroller.contentX
                        if (handle.sideways)
                            moves = { left: !view.inView(handle.modelData.c), right: !view.inView(handle.modelData.c + 1) }
                        view.handling = true
                    } else {
                        // Later, as it makes this bar anew
                        Qt.callLater(view.endResize, seen)
                    }
                }
                onActiveTranslationChanged: {
                    if (!active)
                        return
                    view.setColumns(view.resized(start, handle.modelData, activeTranslation.x, activeTranslation.y, moves))
                    if (!handle.sideways)
                        return
                    const c = handle.modelData.c
                    scroller.contentX = startScroll + view.columns[c].scrolled * view.columnWidth
                    seen = view.columns.find((col, i) => col.width > start[i].width)?.frames[0] ?? null
                }
            }
            Rectangle {
                anchors.centerIn: parent
                width: handle.sideways ? 10 : 114
                height: handle.sideways ? 114 : 10
                radius: 5
                color: "#808080"
                opacity: barHover.hovered || barDrag.active ? 0.5 : 0
                Behavior on opacity { NumberAnimation { duration: 150 } }
            }
        }
    }

    // The scrollbar, 24 pixels above the bar at the bottom (SearchBarItem.qml, 19 pixels from the window's bottom and 40
    // tall), and as far under the components (MaximizedSize.qml bottomMargin):
    // how much of the columns is in view, and where. Dragged, it scrolls them; a click beside the thumb scrolls there. Let
    // go, they come to rest at the nearest stop. With nothing to scroll, the thumb fills it.
    MouseArea {
        id: scrollBar
        // In front of the bars that resize them, which reach down to it
        z: 2
        anchors.horizontalCenter: parent.horizontalCenter
        width: Math.min(620, parent.width - 2 * MaximizedSize.sideMargin)
        // A little taller than it's drawn, to be easier to press
        y: parent.height - 96
        height: 18
        opacity: view.arrived && !view.shrinking && view.filledFrame === null ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 150 } }
        visible: opacity > 0

        // How far they scroll in all, and where on the thumb it was pressed
        readonly property real most: view.strip ? Math.max(0, view.stripWidth - view.width) : 0
        property real grabbedAt
        // How far they're scrolled with the pointer here
        function scrollFor(x) {
            return Math.max(0, Math.min(1, (x - grabbedAt) / Math.max(1, width - thumb.width))) * most
        }
        onPressed: (mouse) => {
            pager.stop()
            // Beside the thumb: its middle comes to the pointer
            grabbedAt = mouse.x >= thumb.x && mouse.x <= thumb.x + thumb.width ? mouse.x - thumb.x : thumb.width / 2
        }
        onPositionChanged: (mouse) => {
            if (scroller.ready)
                scroller.contentX = scrollFor(mouse.x)
        }
        onReleased: (mouse) => {
            if (scroller.ready)
                view.scrollToStop(view.paged ? view.nearestStop(scrollFor(mouse.x)) : scrollFor(mouse.x))
        }

        Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width
            height: 8
            radius: 4
            color: "#d5d8f3"
            Rectangle {
                id: thumb
                width: Math.max(40, parent.width * view.width / (view.width + scrollBar.most))
                height: parent.height
                radius: 4
                color: "#4c52d7"
                x: (parent.width - width) * Math.max(0, Math.min(1, scroller.contentX / Math.max(1, scrollBar.most)))
            }
        }
    }

    // In columns: the whole row above each is what it's carried by, to move it (pickUp()). Behind its tab, so clicks
    // on the buttons there, and selecting in a field, work as usual.
    Repeater {
        model: view.frames
        Item {
            id: row
            required property ComponentFrame modelData
            z: modelData === view.frontFrame ? 2 : -1
            x: modelData.x
            y: modelData.y - height
            width: modelData.width
            height: view.tabSpace(modelData) * view.scaleOf(modelData)
            transform: SwingWith { frame: row.modelData; item: row }
            // The soft shadow under it while it's in the hand, over the others
            RectangularShadow {
                y: row.height
                width: row.width
                height: row.modelData.height
                radius: row.modelData.radius
                offset.y: 8
                blur: 60
                color: Qt.rgba(0, 0, 0, 0.3)
                opacity: view.carrying && row.modelData === view.carriedFrame ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: 200 } }
                visible: opacity > 0
            }
            DragHandler {
                target: null
                enabled: view.strip && view.arrived && !view.switching && !view.shrinking && view.filledFrame === null
                onActiveChanged: active ? view.pickUp(row.modelData, view.mapFromItem(null, centroid.scenePosition)) : view.letGo()
                onCentroidChanged: if (active) view.carry(centroid.scenePosition.x - centroid.scenePressPosition.x,
                                                          centroid.scenePosition.y - centroid.scenePressPosition.y,
                                                          view.mapFromItem(null, centroid.scenePosition))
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
            transform: SwingWith { frame: navigation.modelData; item: navigation }
            width: modelData.width / shrunk
            height: modelData.height / shrunk + view.tabSpace(modelData)
            topSpace: view.closeSpace
            readonly property bool inHand: view.carrying && modelData === view.carriedFrame
            backdrop: view.behindTab(modelData)
            // In the hand, the colour stays behind every item on it, so they can be read over what it's carried over
            highlightHovered: !inHand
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
            Binding {
                target: navigation.modelData
                property: "tabItem"
                value: navigation
                restoreMode: Binding.RestoreNone
            }
            // Hidden while they grow or shrink back; it stays on it while it slides (view.sliding). Only by opacity, never
            // `visible`: hidden, its items would all count as hidden, and it'd lose how wide one row needs to be
            // (oneRowWidth). Turned off meanwhile, so it takes no hovering or clicks.
            // In the hand, it isn't faded like its component: its glass shows what's behind it already, bent, and that would
            // show through it again, not bent.
            opacity: (!glide.running || view.sliding) && !view.shrinking
                     ? inHand ? 1 : modelData.opacity : 0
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
    // A resized one's corner follows the pointer and its middle stays put, never smaller than on the
    // workspace's minimum, nor past where maximized components go (MaximizedSize.qml area()).
    // From then on it keeps where it was put, and no longer follows the window's size.
    Repeater {
        model: view.frames
        Item {
            id: watcher
            // In front of the click catcher below, so its buttons can be clicked
            z: modelData === view.frontFrame ? 4 : 1
            required property ComponentFrame modelData
            required property int index
            // Where it was when the current resize started
            property rect resizeStart

            // The button that puts it picture in picture, the one that makes it fill the window, or puts it back, and the X button,
            // which deletes it: above its top right corner, in the middle
            // of its tab's height. Shown once they've grown, and on it while it slides.
            Row {
                id: buttons
                scale: view.scaleOf(watcher.modelData)
                transformOrigin: Item.TopRight
                transform: SwingWith { frame: watcher.modelData; item: buttons }
                x: watcher.modelData.x + watcher.modelData.width - width
                y: watcher.modelData.y - (view.tabSpace(watcher.modelData) - (view.closeSpace - height) / 2) * scale
                spacing: MaximizedSize.buttonGap
                opacity: (!glide.running || view.sliding) && !view.shrinking ? watcher.modelData.opacity : 0
                Behavior on opacity { NumberAnimation { duration: 150 } }
                visible: opacity > 0

                GlassButton {
                    id: pipButton
                    orbSize: MaximizedSize.buttonSize
                    backdrop: [...view.behindTab(watcher.modelData), watcher.modelData.tabItem, watcher.modelData]
                    onClicked: view.toPip(watcher.modelData)

                    PipIcon {}
                }
                GlassButton {
                    id: fillButton
                    orbSize: MaximizedSize.buttonSize
                    backdrop: [...pipButton.backdrop, pipButton]
                    onClicked: view.toggleFilled(watcher.modelData)

                    MaximizeIcon { maximized: view.filledFrame === watcher.modelData }
                }
                GlassButton {
                    orbSize: MaximizedSize.buttonSize
                    backdrop: [...fillButton.backdrop, fillButton]
                    // Not while going over to another one: hide() does nothing then, and it'd be deleted at the next one
                    onClicked: if (!view.switching) view.workspace.closeWanted(watcher.modelData)

                    CloseIcon {}
                }
            }

            // In columns, one that isn't all on screen can't be used: over it, its tab and its buttons, this takes the
            // pointer from them, and a click scrolls to it
            MouseArea {
                x: watcher.modelData.x
                y: watcher.modelData.y - height + watcher.modelData.height
                width: watcher.modelData.width
                height: watcher.modelData.height + view.tabSpace(watcher.modelData) * view.scaleOf(watcher.modelData)
                visible: view.strip && view.arrived && !view.carrying && !view.switching && !view.shrinking
                         && view.filledFrame === null && Math.abs(view.stripOut(watcher.index)) > 0.001
                hoverEnabled: true
                onClicked: {
                    if (view.workspace.barTyping)
                        forceActiveFocus()
                    view.scrollToStop(view.stopFor(watcher.modelData))
                }
                // Scrolls the columns, like beside them
                onWheel: (wheel) => outside.wheel(wheel)
            }

            Connections {
                target: watcher.modelData
                function onReshapeWanted(aspect) {
                    if (!view.shrinking && view.filledFrame !== watcher.modelData && !watcher.modelData.pip)
                        view.reshape(watcher.modelData, aspect)
                }
                // Put exactly there, like after a resize by its corner
                function onAreaWanted(area) {
                    if (view.shrinking || view.strip || view.filledFrame === watcher.modelData || watcher.modelData.pip)
                        return
                    glide.stop()
                    const frame = watcher.modelData
                    if (!view.resizedFrames.includes(frame))
                        view.resizedFrames.push(frame)
                    frame.x = area.x
                    frame.y = area.y
                    frame.width = area.width
                    frame.height = area.height
                    view.keepShape(frame)
                }
                function onResizingChanged() {
                    if (!watcher.modelData.resizing)
                        view.keepShape(watcher.modelData)
                }
                function onResizeStarted() {
                    glide.stop()
                    const frame = watcher.modelData
                    if (!view.resizedFrames.includes(frame))
                        view.resizedFrames.push(frame)
                    watcher.resizeStart = Qt.rect(frame.x, frame.y, frame.width, frame.height)
                }
                function onResizeMoved(atLeft, atTop, moved) {
                    const start = watcher.resizeStart, smallest = view.smallestOf(watcher.modelData)
                    const least = Qt.size(Math.min(start.width, Math.max(114, smallest.width)),
                                          Math.min(start.height, Math.max(72, smallest.height)))
                    const frame = watcher.modelData
                    // As far as it can go: where maximized components go, or nearly the whole window while it fills that.
                    // Its fan and its tab stay in there too.
                    const margin = view.filledMargin
                    const place = view.filledFrame === frame
                        ? Qt.rect(margin, margin, view.width - 2 * margin, view.height - 2 * margin)
                        : MaximizedSize.area(view.width, view.height)
                    const right = place.x + place.width, bottom = place.y + place.height
                    const left = Math.max(place.x, 12 + view.fanSpace(frame, start.width, start.height))
                    // Both sides move, so it grows by twice what the pointer moved
                    const w = Math.max(least.width, Math.min(right - left, start.width + (atLeft ? -2 : 2) * moved.x))
                    const top = place.y + (view.twoTabRows(frame, w) ? 2 : 1) * view.closeSpace
                    const h = Math.max(least.height, Math.min(bottom - top, start.height + (atTop ? -2 : 2) * moved.y))
                    // Round the middle it had, unless that puts it past a limit
                    frame.x = Math.round(Math.max(left, Math.min(start.x + (start.width - w) / 2, right - w)))
                    frame.y = Math.round(Math.max(top, Math.min(start.y + (start.height - h) / 2, bottom - h)))
                    frame.width = w
                    frame.height = h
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

    // Round the one the carried one will be fanned behind
    Rectangle {
        z: 2
        visible: view.fanTarget !== null
        x: (view.fanTarget?.x ?? 0) - 4
        y: (view.fanTarget?.y ?? 0) - 4
        width: (view.fanTarget?.width ?? 0) + 8
        height: (view.fanTarget?.height ?? 0) + 8
        radius: (view.fanTarget?.radius ?? 0) + 4
        color: "transparent"
        border.color: "#5b5bd6"
        border.width: 3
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
        contentWidth: view.strip ? Math.max(width, view.stripWidth) : width
        contentHeight: height
        flickableDirection: Flickable.HorizontalFlick
        boundsBehavior: Flickable.StopAtBounds
        // Whether they can be scrolled now. Page by page, `outside` does it.
        readonly property bool ready: view.strip && view.arrived && !view.shrinking && !glide.running && view.filledFrame === null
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
                // ... and those on their fans, which swap one in
                const onFan = view.workspace.swappedBack !== null || view.workspace.allFrames().some(f => {
                    const p = f.mapFromItem(outside, mouse.x, mouse.y)
                    return f.inMaximized && f.visible && p.x >= 0 && p.x <= f.width && p.y >= 0 && p.y <= f.height
                })
                if (!onFrame && !onFan)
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
        id: plain
        z: -3
        anchors.fill: parent
        color: "#ebeef0"
        opacity: view.strip && !view.shrinking ? 1 : 0
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: 300; easing.type: Easing.OutCubic } }
    }
}
