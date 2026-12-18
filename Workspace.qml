pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls

// The area that holds the components. They can go anywhere on it: it has no end in any direction,
// and is dragged to scroll in every direction. There's always some empty space around the
// components on every side. Its layout doesn't depend on the window's size.
// Pinching the trackpad or turning the mouse wheel zooms one step in or out around the pointer (see stepZoom()):
// from the whole space, to everything, down through the groups nearest the pointer, to one component of a group.
// One step in past that shows it maximized.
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
    // The components moving with it: its whole group (groupOf()), or just it when it was held still first (solo)
    readonly property var dragGroup: snapper.dragGroup
    // The component the dragged one will be fanned behind if let go now, or null
    readonly property ComponentFrame mergeTarget: snapper.mergeTarget

    // The most components that can be fanned behind one
    readonly property int maxFanned: 10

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
        if (dragGroup.length !== 1)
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

    // A fanned component clicked: it comes to the front, in the place of the one it was behind, which joins the fan
    function bringToFront(frame) {
        components.bringToFront(frame.index)
        arrangeFans()
    }

    // The side of this one its fan peeks out of: the top, unless another component is snapped there; then the left,
    // the right or the bottom, the first that's free. The top when none is.
    function fanSideOf(host) {
        const taken = []
        for (const group of groups)
            for (const other of group) {
                if (other === host || !touching(host.area, other.area))
                    continue
                const a = host.area, b = other.area
                taken.push(gapX(a, b) >= gapY(a, b) ? (b.x < a.x ? "left" : "right") : (b.y < a.y ? "top" : "bottom"))
            }
        return ["top", "left", "right", "bottom"].find(side => !taken.includes(side)) ?? "top"
    }

    // Where a fanned component goes, in the one it's behind: smaller than it, keeping its own shape, spread along the
    // side it peeks out of so the fan reaches across 3/4 of that side, each turned a little more than the one before,
    // like cards fanned out in a hand
    function fanPlace(frame) {
        const host = frame.parent as ComponentFrame
        if (host === null)
            return { x: 0, y: 0, width: 1, height: 1, angle: 0, z: -1 }
        const all = fannedBehind(host)
        const i = Math.max(0, all.indexOf(frame))
        const t = all.length > 1 ? i / (all.length - 1) : 0.5
        const w = host.width, h = host.height
        const side = fanSideOf(host)
        const across = side === "top" || side === "bottom"
        // The side's length, and how much of it the fan reaches across
        const length = across ? w : h, span = length * 0.75
        // Each card's size: its own shape, fitted in half the side's length along it and 60% of the component the
        // other way. Smaller the more there are, so each one still shows at least a third of itself past the one
        // after it: n cards are 1 + (n - 1) / 3 cards long across the fan.
        const most = Math.min(length * 0.5, span / (1 + (all.length - 1) / 3))
        const sizeOf = (f) => {
            const aspect = f.area.width / Math.max(1, f.area.height)
            const boxW = across ? most : w * 0.6
            const boxH = across ? h * 0.6 : most
            const width = Math.min(boxW, boxH * aspect)
            return { width: width, height: width / aspect }
        }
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

    // Puts each fanned component inside the one it's behind, drawn behind it (fanPlace()), and each one that's no longer
    // fanned back on the workspace. Called whenever which are fanned changes.
    function arrangeFans() {
        const all = allFrames()
        for (const frame of all) {
            if (frame.maximized)
                continue
            const host = frame.fanned ? all.find(f => f.componentId === frame.stackedOn) ?? null : null
            const to = host ?? componentLayer
            if (frame.parent === to)
                continue
            frame.jumping = true
            frame.parent = to
            if (host !== null) {
                frame.x = Qt.binding(() => workspace.fanPlace(frame).x)
                frame.y = Qt.binding(() => workspace.fanPlace(frame).y)
                frame.width = Qt.binding(() => workspace.fanPlace(frame).width)
                frame.height = Qt.binding(() => workspace.fanPlace(frame).height)
                frame.rotation = Qt.binding(() => workspace.fanPlace(frame).angle)
                frame.fanZ = Qt.binding(() => workspace.fanPlace(frame).z)
                frame.visible = Qt.binding(() => !host.maximized)
            } else {
                followArea(frame)
                frame.rotation = 0
                frame.visible = true
            }
            frame.jumping = false
        }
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
        components.resizeComponent(frame.index, atLeft, atTop, Math.round(moved.x / zoom), Math.round(moved.y / zoom))
    }

    // How far apart two rectangles are: the larger of the space between them across and up and down,
    // or 0 when they touch or overlap
    function gap(a, b) {
        return Math.max(0, gapX(a, b), gapY(a, b))
    }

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
    // A fanned one is in no group: it's on its own.
    function groupOf(frame, all = frames()) {
        const group = [frame]
        if (frame.fanned)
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

    // Every group, a component on its own included. Updates by itself whenever a component is added, removed,
    // moved or resized, as it reads them all.
    readonly property var groups: allGroups()
    // True while hovering a component doesn't wake its glow: while something is dragged, or the workspace is zooming
    // (ComponentFrame.qml hoverAllowed), like the prototype's
    readonly property bool hoverQuiet: movingFrame !== null || fitGlide.running

    // The same, the maximized ones counted in their places, for the groups' glow colours: a group keeps its colour
    // while one of it is maximized
    readonly property var glowGroups: allGroups(frames().concat(Array.from(maximizedFrames)))

    // What a component is called: the name typed for it, else what its item calls itself (a web page's title, an AI chat's first question, an
    // app's name), else its file's name (the first, for a grid), else a web page's site until its title has loaded,
    // else the first line of its text (a note). Empty when it has none yet, like an empty drop zone.
    function componentTitle(frame) {
        if (frame.customName !== "")
            return frame.customName
        if (frame.title !== "")
            return frame.title
        if (frame.file !== "")
            return decodeURIComponent(frame.file.split("\n")[0].split("/").pop()).replace(/\.[^.]+$/, "")
        if (frame.item === "WebViewItem") {
            const site = frame.text.match(/^\w+:\/\/([^\/?#]+)/)
            return site ? site[1].replace(/^www\./, "") : frame.text
        }
        // Rich text: its head and styles left out, then the tags, then the first line that has something
        const plain = frame.text.replace(/<head>[\s\S]*?<\/head>/i, "").replace(/<br\s*\/?>|<\/p>/gi, "\n")
                                .replace(/<[^>]*>/g, "").replace(/&nbsp;/g, " ").replace(/&lt;/g, "<")
                                .replace(/&gt;/g, ">").replace(/&quot;/g, "\"").replace(/&#39;/g, "'").replace(/&amp;/g, "&")
        return plain.split("\n").map(line => line.trim()).find(line => line !== "") ?? ""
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

    // Zooming goes from one stop to the next, like the prototype's frames.js. The stops are worked out from the groups
    // (allGroups()) and the spot under the fingers each time: the whole space, everything, then down a tree of the groups
    // toward the fingers, then the one component of the group nearest them. One step in past that shows it maximized.

    // The groups nested by distance: the two closest become one, again and again. When two clusters are about as far
    // apart as the ones inside them, they become one level side by side instead of one inside the other (three groups in
    // a triangle are one level of three). Each node: { r: the rectangle holding it, kids: what's inside, members: a group's }
    function zoomTree() {
        let list = allGroups().map(g => ({ r: g.map(f => f.area).reduce(unite), members: g, gap: 0 }))
        while (list.length > 1) {
            let best = null
            for (let i = 0; i < list.length; ++i)
                for (let j = i + 1; j < list.length; ++j) {
                    const d = gap(list[i].r, list[j].r)
                    if (best === null || d < best.d)
                        best = { d: d, i: i, j: j }
                }
            const a = list[best.i], b = list[best.j]
            const kids = []
            for (const n of [a, b]) {
                if (n.kids && n.gap * 1.7 + 60 >= best.d)
                    kids.push(...n.kids)
                else
                    kids.push(n)
            }
            list = list.filter((_, k) => k !== best.i && k !== best.j)
            list.push({ r: unite(a.r, b.r), kids: kids, gap: best.d })
        }
        return list.length > 0 ? list[0] : null
    }

    // The nodes from the top of the tree down toward the spot p (at full size). At each level, when p is between some of
    // what's inside (about as near as the nearest one, but not all of them), those together come first. Then the nearest
    // one, and so on down to a group, then its component nearest p.
    function zoomPath(top, p) {
        const spot = Qt.rect(p.x, p.y, 0, 0)
        const out = []
        let n = top
        while (n) {
            out.push(n)
            if (!n.kids)
                break
            const near = n.kids.map(q => ({ q: q, d: gap(q.r, spot) })).sort((x, y) => x.d - y.d)
            const close = near.filter(e => e.d <= near[0].d * 1.6 + Math.max(n.r.width, n.r.height) * 0.02)
            if (near[0].d > 0 && close.length > 1 && close.length < near.length)
                out.push({ r: close.map(e => e.q.r).reduce(unite) })
            n = near[0].q
        }
        const group = out[out.length - 1].members
        if (group && group.length > 1)
            out.push({ r: group.reduce((x, y) => gap(y.area, spot) < gap(x.area, spot) ? y : x).area })
        return out
    }

    // The stops around the spot p, farthest first: the whole space, then each node of zoomPath() fitted to the window.
    // A node that isn't at least 18% closer than the stop before is left out, except the last one, which takes that
    // stop's place, so zooming always ends at the closest one.
    function zoomStops(p) {
        const whole = Qt.rect(-spaceLeft, -spaceTop, spaceLeft + spaceRight, spaceTop + spaceBottom)
        const stops = [{ r: whole, level: fitZoom(whole, 0) }]
        const top = zoomTree()
        if (top === null)
            return stops
        const nodes = zoomPath(top, p)
        nodes.forEach((n, i) => {
            const stop = { r: n.r, level: fitZoom(n.r, 60) }
            if (stop.level >= stops[stops.length - 1].level * 1.18)
                stops.push(stop)
            else if (i === nodes.length - 1 && stops.length > 1)
                stops[stops.length - 1] = stop
        })
        return stops
    }

    // One step in or out around the spot under the fingers (in window coordinates): to the next stop (zoomStops()).
    // The view is at a stop when it's about as close and shows about the same place. When it's between stops, zooming in
    // goes to the first one clearly closer (or about as close but elsewhere), zooming out to the nearest one clearly farther.
    // Zooming in past the last stop shows the component nearest the fingers maximized, like clicking it.
    // mayMaximize: false for the further steps of a pinch, so they stop at the last stop instead.
    // jump: how many stops to go on at once (Infinity: as far as there are), for a fast pinch.
    function stepZoom(inward, inWindow, mayMaximize = true, jump = 1) {
        if (frames().length === 0)
            return
        // Where the view is, or is gliding to
        const level = fitGlide.running ? zoomGlide.to : zoom
        const middle = fitGlide.running ? zoomSpot : Qt.point((contentX + width / 2) / zoom, (contentY + height / 2) / zoom)
        const stops = zoomStops(Qt.point((contentX + inWindow.x) / zoom, (contentY + inWindow.y) / zoom))
        // How far a stop's middle is from the view's, as a share of the window
        const off = (s) => Math.hypot((s.r.x + s.r.width / 2 - middle.x) / width, (s.r.y + s.r.height / 2 - middle.y) / height)
                           * Math.max(s.level, level)
        const here = stops.findIndex(s => Math.abs(Math.log(s.level / level)) < 0.1 && off(s) < 0.12)
        // The stops it could go to, nearest first
        let ahead
        if (inward)
            ahead = here >= 0 ? stops.slice(here + 1) : stops.filter(s => s.level > level * 1.1 || (s.level > level * 0.86 && off(s) > 0.12))
        else
            ahead = (here >= 0 ? stops.slice(0, here) : stops.filter(s => s.level < level / 1.1)).reverse()
        const next = ahead[Math.min(ahead.length, jump) - 1]
        if (next !== undefined)
            fitRect(next.r, next.level)
        else if (inward && mayMaximize)
            componentClicked(frameNear(inWindow))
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

    // Pinching the trackpad: apart steps in, together steps out, around the fingers. The farther a pinch goes, the
    // more steps: the first after a small pinch (10%), each further one in the same direction after a lot more (about
    // 70% more than at the step before, like the prototype). Turning back steps the other way after a small pinch again.
    // Only a pinch's first step can show a component maximized, so a long pinch stops at the closest stop instead.
    // How fast it goes says how far each step goes, like the prototype: the fastest it has been so far in this
    // direction, above 3.4 two stops at once, above 6.5 as far as there are (zoom per second, as a logarithm).
    PinchHandler {
        target: null
        // How far the pinch was at its last step (1 before any), how many steps it has made, and which way the last went
        property real stepScale: 1
        property int steps: 0
        property bool lastInward: true
        // How fast it's going now (smoothed) and the fastest so far, and when and how far it was at the last change
        property real speed: 0
        property real fastest: 0
        property real lastTime: 0
        property real lastScale: 1
        onActiveChanged: {
            stepScale = 1
            steps = 0
            speed = 0
            fastest = 0
            lastTime = Date.now()
            lastScale = 1
        }
        onActiveScaleChanged: {
            const now = Date.now()
            const current = Math.abs(Math.log(activeScale / lastScale)) / Math.max(8, Math.min(now - lastTime, 60)) * 1000
            speed += (current - speed) * 0.35
            fastest = Math.max(fastest, speed)
            lastTime = now
            lastScale = activeScale

            const moved = Math.log(activeScale / stepScale)
            const inward = moved > 0
            const need = steps > 0 && inward === lastInward ? 0.55 : 0.1
            if (Math.abs(moved) < need)
                return
            // Turned back: how fast it went the other way doesn't count
            if (steps > 0 && inward !== lastInward)
                fastest = speed
            const jump = fastest > 6.5 ? Infinity : fastest > 3.4 ? 2 : 1
            const inWindow = workspace.mapFromItem(null, centroid.scenePosition.x, centroid.scenePosition.y)
            workspace.stepZoom(inward, inWindow, steps === 0, jump)
            stepScale = activeScale
            lastInward = inward
            ++steps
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

    // Gives a component this shape (width divided by height), keeping about the same size: the same area, and the
    // same top-left corner. Components in the way are pushed aside. (Its margins and top bar are shrunk with what's
    // inside it, ComponentFrame, so the shape of what's inside, like an app's picture, is close enough to its own.)
    function reshape(frame, aspect) {
        const size = frame.area.width * frame.area.height
        const width = Math.round(Math.sqrt(size * aspect))
        const height = Math.round(Math.sqrt(size / aspect))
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
        frame.x = Qt.binding(() => frame.area.x + frame.glideX)
        frame.y = Qt.binding(() => frame.area.y + frame.glideY)
        frame.width = Qt.binding(() => frame.area.width)
        frame.height = Qt.binding(() => frame.area.height)
    }

    // The components on the workspace. A maximized one isn't: it's in MaximizedViewItem.
    function frames() {
        return componentLayer.children.filter(child => (child as ComponentFrame) !== null)
    }

    // Adds a component holding this item next to `frame`, on its right, and returns the new one's frame.
    // If another component is already right there, it goes past the right edge of all of them instead.
    // It's the newest, so its frame is the last one. Its item is already loaded (ComponentFrame loadedItem).
    function addBeside(frame, item) {
        if (!components.addComponent(item, "", frame.area.x + frame.area.width + 12, frame.area.y))
            components.addComponent(item, "", components.bounds.x + components.bounds.width + 12, frame.area.y)
        return frameRepeater.itemAt(frameRepeater.count - 1) as ComponentFrame
    }

    // Deletes a component
    function remove(frame) {
        for (let i = 0; i < frameRepeater.count; i++) {
            if (frameRepeater.itemAt(i) !== frame)
                continue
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

        // Each group's title above it. No box around a group: like the prototype, its members' glows will show they
        // belong together. Clicking a title edits it (in front of clickArea, so it doesn't add a prompt).
        Repeater {
            model: workspace.groups
            Item {
                id: groupView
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
                    workspaceZoom: workspace.zoom
                    hoverAllowed: !workspace.hoverQuiet

                    // Part of what's being dragged: follows the pointer exactly, without gliding
                    held: workspace.dragGroup.includes(frame)
                    // Pressed, dragged and let go: SnapManager lifts it, moves it and snaps it
                    onPointerPressed: (position) => snapper.pressed(frame, position)
                    onPointerReleased: snapper.released()
                    onSoloChanged: if (solo) snapper.soloed(frame)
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
                            solo = false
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
                    // A fanned one comes to the front instead
                    onClicked: frame.fanned ? workspace.bringToFront(frame) : workspace.componentClicked(frame)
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
                    onResizeStarted: if (!maximized) workspace.components.startChange()
                    onResizeMoved: (atLeft, atTop, moved) => { if (!maximized) workspace.followResize(frame, atLeft, atTop, moved) }
                }
            }
        }

        // The prompts typed onto empty spots, in front of the components
        Item {
            id: promptLayer
        }
    }
}
