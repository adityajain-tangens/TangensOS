import QtQuick

// The glass tab above a maximized component, in the space above it (topSpace), at its left. It's one orb of glass,
// like GlassButton, over a rectangle that gives it its colour. It reaches a little down behind the component, so
// its bottom stays hidden as it leans. The mouse over the tab makes the glass lean toward it a little.
// This one is as big as the component plus topSpace; the glass covers only the tab.
// The items put inside this one are lined up left to right on the tab, on top of the glass, and move with it.
// The tab reaches tabPadding past the right edge of the last of them, the same as the gap before the first.
// While the mouse is over the tab, the colour shrinks to the item under it, or within hoverReach of it (hoverPadding around it, its corners
// hoverRadius round) and the rest of the glass is see-through; it grows back to fill everything when the mouse leaves.
// Items can say they go on a second row (a `property bool secondRow: true` of their own). While `wrapped`, they're
// lined up on a row under the tab, as tall as it, and the glass reaches across the whole width under the tab for it.
// The others stay on the tab. Whoever uses this one says when it's wrapped, by oneRowWidth.
//
// The look is set by the lines between the "glass-tool" markers. Tune them with the glass tool
// (start the app with --glass-tool, "Navigation bar" tab), whose Save button rewrites those lines.
Item {
    id: container

    // Extra space between groups of items on the tab, on top of the usual spacing either side of it. Put one between
    // the last item of a group and the first of the next. The colour never goes to it on hover (itemAt()).
    // It's 1 pixel tall: the Row leaves out items with no height.
    component Gap: Item {
        readonly property bool gap: true
        width: 8
        height: 1
    }

    // The space above the component: the tab's height
    property real topSpace: 48
    // True for two rows: the items marked secondRow go on a row under the tab
    property bool wrapped: false
    // The height of the tab, and of the row under it while wrapped
    readonly property real barsHeight: wrapped ? 2 * topSpace : topSpace
    // How wide the tab would be with every item on it (and the curve on its right where it meets the component); 0 when
    // none of them can go on a second row
    // It goes by whether each item is visible, so keep this one visible: hide it with opacity instead. Hidden, every
    // item in it counts as hidden, and this would drop to 0.
    readonly property real oneRowWidth: {
        let total = 0, count = 0, any = false
        for (const item of allItems) {
            if (!item.visible || item.width <= 0 || item.height <= 0)
                continue
            total += item.width
            count++
            any = any || item.secondRow === true
        }
        return any ? 2 * glass.tabPadding + total + Math.max(0, count - 1) * items.spacing + glass.cornerRadius : 0
    }
    // Every item, in the order they were put in, whichever row each is on now
    property list<Item> allItems
    // Puts each item on its row. Each one is taken off first, so each row gets them back in their order.
    function placeItems() {
        for (const item of allItems)
            item.parent = container
        for (const item of allItems)
            item.parent = wrapped && item.secondRow === true ? secondItems : items
    }
    Component.onCompleted: {
        allItems = Array.from(items.children)
        placeItems()
    }
    // Once whatever changed it has settled: moving items changes what oneRowWidth reads, which wrapped follows
    onWrappedChanged: Qt.callLater(placeItems)
    // The tab's colour: one of the set colours (ComponentColors.qml). The component's own (ComponentFrame's
    // tabColor) where it's used, in MaximizedViewItem.
    property color barColor: ComponentColors.green
    // The items lined up on the tab
    default property alias navigationItems: items.data
    // What's behind it, for the glass to bend where the colour isn't (GlassButton)
    property alias backdrop: glass.backdrop
    // The glass, for the glass tool
    property alias glass: glass
    // False to keep the colour filling the whole tab, instead of going to the item under the mouse
    property bool highlightHovered: true
    // The item on the tab under the mouse, or within hoverReach of it; null when it's further from every item. The glass
    // watches the mouse (a HoverHandler of this one's own over the tab would take the hovering from the glass's), over
    // the tab only (and the second row while wrapped), so nothing is picked off the glass.
    readonly property Item hoveredItem: highlightHovered && glass.pointerHovered
        ? itemAt(container.mapFromItem(null, glass.pointerScenePosition.x, glass.pointerScenePosition.y)) : null
    // How far past an item's edges the mouse still picks it. More than half the space between items, so moving along
    // them goes straight from one to the next, without the colour filling the tab again in between.
    readonly property real hoverReach: 30

    // The item this point is on, or the nearest within hoverReach of it (in this one's coordinates); null when there's none
    function itemAt(point) {
        let nearest = null
        let nearestDistance = hoverReach
        for (const item of allItems) {
            if (!item.visible || item.width <= 0 || item.height <= 0 || item.gap)
                continue
            let r = container.mapFromItem(item, 0, 0, item.width, item.height)
            // On the second row, only the part of it in sight; none of it, when it's scrolled out of sight
            if (item.parent === secondItems) {
                const left = Math.max(r.x, secondRow.x), right = Math.min(r.x + r.width, secondRow.x + secondRow.width)
                if (right <= left)
                    continue
                r = Qt.rect(left, r.y, right - left, r.height)
            }
            const dx = Math.max(r.x - point.x, 0, point.x - r.x - r.width)
            const dy = Math.max(r.y - point.y, 0, point.y - r.y - r.height)
            const distance = Math.hypot(dx, dy)
            if (distance <= nearestDistance) {
                nearest = item
                nearestDistance = distance
            }
        }
        return nearest
    }

    GlassButton {
        id: glass
        // Just the tab, reaching down behind the component (overhang) so its bottom never shows as it leans: far
        // enough that its round bottom corners stay hidden too, even past the component's own round top-left corner.
        // Wider than the tab by the curve on its right where it meets the component (cornerRadius), and by as far
        // as it can lean, so that curve isn't cut off.
        // While wrapped, it's as wide as the component, for the row under the tab.
        readonly property real overhang: Math.min(container.height - container.barsHeight, maxMove + 2 * cornerRadius)
        width: container.wrapped ? container.width : Math.min(container.width, tabWidth + cornerRadius + maxMove)
        height: container.barsHeight + overhang
        // The Row is as wide as from its left to the right edge of its last item. Never narrower than its two round
        // corners, which is only when there's nothing on it.
        tabWidth: Math.max(2 * cornerRadius, tabPadding + items.width + tabPadding)
        tabHeight: container.topSpace
        // The mouse is watched over the tab only, and the row under it while wrapped
        pointerRect: container.wrapped ? Qt.rect(0, 0, width, container.barsHeight) : Qt.rect(0, 0, tabWidth, tabHeight)
        // The colour reaches as far past the edges as the glass can lean, so its edges never show empty space
        contentOverflow: maxMove

        // glass-tool: begin
        property real tabPadding: 14
        property real hoverPadding: 6
        property real hoverRadius: 15
        property real hoverSpring: 11.5
        property real hoverDamping: 0.7
        cornerRadius: 20
        contentPaddingX: 0
        contentPaddingY: 0
        contentPaddingHoverX: 0
        contentPaddingHoverY: 0
        magnificationX: 1
        magnificationY: 1
        magnificationHoverX: 1
        magnificationHoverY: 1
        edgeDistortionX: 0.8
        edgeDistortionY: 0.8
        edgeDistortionHoverX: 0.8
        edgeDistortionHoverY: 0.8
        distortionWidthX: 0.58
        distortionWidthY: 0.58
        distortionWidthHoverX: 0.15
        distortionWidthHoverY: 0.15
        centerBulge: 0
        centerBulgeHover: 0
        edgeMirror: 0
        mirrorWidth: 5.5
        edgeClear: 0.06
        colorFringeX: 0.02
        colorFringeY: 0.02
        blurAmount: 0
        tint: "#ffffff"
        tintOpacity: 0
        highlightStrength: 0
        highlightSizeX: 1
        highlightSizeY: 1
        highlightX: -0.4
        highlightY: -0.45
        innerGlow: 0
        rimSheen: 0.35
        borderWidth: 0.5
        borderColor: "#000000"
        borderOpacity: 0.05
        borderSoftness: 1.5
        shadowColor: "#000000"
        shadowOpacity: 0.08
        shadowSize: 2.5
        shadowOffsetX: 0
        shadowOffsetY: 2
        leftGlintStrength: 1
        leftGlintLength: 22
        leftGlintWidth: 3.2
        leftGlintInset: 8.5
        leftGlintX: 6
        leftGlintY: 6
        rightGlintStrength: 1
        rightGlintLength: 19
        rightGlintWidth: 2.8
        rightGlintInset: 6
        rightGlintX: 0
        rightGlintY: 24
        mouseFollowX: 0.02
        mouseFollowY: 0.02
        maxMove: 6
        followSpeed: 14
        outsideReach: 0
        outsideFollowSpeed: 4
        returnOnLeave: true
        orbPressedScale: 1
        hoverScale: 1
        // glass-tool: end

        // The colour, seen through the glass
        GlassContent {
            id: colorLayer

            Rectangle {
                id: colorFill
                // Where it's heading: around the hovered item, else all of it. Worked out as if the glass weren't
                // leaning (the items lean with it, the colour doesn't), and the lean added back below.
                readonly property rect target: {
                    const item = container.hoveredItem
                    if (!item)
                        return Qt.rect(0, 0, colorLayer.width, colorLayer.height)
                    const pad = glass.hoverPadding
                    const r = colorLayer.mapFromItem(item, -pad, -pad, item.width + 2 * pad, item.height + 2 * pad)
                    return Qt.rect(r.x - glass.moveX, r.y - glass.moveY, r.width, r.height)
                }
                property real targetX: target.x
                property real targetY: target.y
                // Springy: it overshoots a little and settles. hoverSpring is how fast it pulls toward where it's
                // heading, hoverDamping how quickly the bounce dies down (lower bounces more).
                Behavior on targetX { SpringAnimation { spring: glass.hoverSpring; damping: glass.hoverDamping } }
                Behavior on targetY { SpringAnimation { spring: glass.hoverSpring; damping: glass.hoverDamping } }
                Behavior on width { SpringAnimation { spring: glass.hoverSpring; damping: glass.hoverDamping } }
                Behavior on height { SpringAnimation { spring: glass.hoverSpring; damping: glass.hoverDamping } }
                Behavior on radius { SpringAnimation { spring: glass.hoverSpring; damping: glass.hoverDamping } }

                // It leans with the glass, like the items. Filling everything, it reaches past the edges by as much
                // as the glass can lean (contentOverflow), so the edges stay covered.
                x: targetX + glass.moveX
                y: targetY + glass.moveY
                width: target.width
                height: target.height
                radius: container.hoveredItem ? glass.hoverRadius : 0
                color: container.barColor
            }
        }
    }

    // The items, on top of the glass so they stay sharp, moving with it as it leans
    Row {
        id: items
        x: glass.tabPadding + glass.moveX
        y: (glass.tabHeight - height) / 2 + glass.moveY
        spacing: 8
    }
    // The second row's items, under the tab, while wrapped. Scrolled sideways (dragged, or with a trackpad or the mouse
    // wheel) when they don't all fit in the component's width. It scrolls edge to edge, with the tab's padding before
    // the first item and after the last, so neither hugs the edge.
    Flickable {
        id: secondRow
        x: glass.moveX
        y: container.topSpace + (container.topSpace - height) / 2 + glass.moveY
        width: container.width
        height: secondItems.height
        contentWidth: glass.tabPadding + secondItems.width + glass.tabPadding
        contentHeight: height
        flickableDirection: Flickable.HorizontalFlick
        boundsBehavior: Flickable.StopAtBounds
        interactive: contentWidth > width
        clip: true

        Row {
            id: secondItems
            x: glass.tabPadding
            spacing: items.spacing
        }

        // An ordinary mouse wheel turns up and down: that scrolls it sideways too
        WheelHandler {
            enabled: secondRow.interactive
            orientation: Qt.Vertical
            target: null
            onWheel: (event) => {
                if (event.angleDelta.x !== 0)
                    return
                secondRow.contentX = Math.max(0, Math.min(secondRow.contentWidth - secondRow.width,
                                                          secondRow.contentX - event.angleDelta.y / 2))
            }
        }
    }
}
