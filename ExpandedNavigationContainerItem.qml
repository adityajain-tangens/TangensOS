import QtQuick

// The glass behind a maximized component: as big as the component plus the space above it (topSpace), shaped
// like a tab: the component's rectangle, with a tab on top at the left that curves into it. It's one orb of glass,
// like GlassButton, over a rectangle that gives it its colour. The component covers most of it, so mostly
// the tab shows. The mouse over the tab makes the whole glass lean toward it a little, showing its edges
// around the component.
// The items put inside this one are lined up left to right on the tab, on top of the glass, and move with it.
// The tab reaches tabPadding past the right edge of the last of them, the same as the gap before the first.
//
// The look is set by the lines between the "glass-tool" markers. Tune them with the glass tool
// (start the app with --glass-tool, "Navigation bar" tab), whose Save button rewrites those lines.
Item {
    id: container

    // The space above the component: the tab's height
    property real topSpace: 48
    // The items lined up on the tab
    default property alias navigationItems: items.data
    // The glass, for the glass tool
    property alias glass: glass

    GlassButton {
        id: glass
        width: container.width
        height: container.height
        // The Row is as wide as from its left to the right edge of its last item. Never narrower than its two round
        // corners, which is only when there's nothing on it.
        tabWidth: Math.max(2 * cornerRadius, tabPadding + items.width + tabPadding)
        tabHeight: container.topSpace
        // The mouse is watched over the tab only
        pointerArea: tab
        // The colour reaches as far past the edges as the glass can lean, so its edges never show empty space
        contentOverflow: maxMove

        // glass-tool: begin
        property real tabPadding: 14
        property color barColor: "#e5ecbc"
        cornerRadius: 20
        contentPaddingX: 0
        contentPaddingY: 0
        contentPaddingHoverX: 0
        contentPaddingHoverY: 0
        magnificationX: 1
        magnificationY: 1
        magnificationHoverX: 1
        magnificationHoverY: 1
        edgeDistortionX: 0
        edgeDistortionY: 0
        edgeDistortionHoverX: 0
        edgeDistortionHoverY: 0
        distortionWidthX: 0.58
        distortionWidthY: 0.58
        distortionWidthHoverX: 0.58
        distortionWidthHoverY: 0.58
        colorFringeX: 0
        colorFringeY: 0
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
        borderOpacity: 0.23
        borderSoftness: 1.5
        shadowColor: "#000000"
        shadowOpacity: 0.08
        shadowSize: 38.5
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
        returnOnLeave: true
        pressedScale: 1
        hoverScale: 1
        // glass-tool: end

        // The colour, seen through the glass
        GlassContent {
            Rectangle {
                anchors.fill: parent
                color: glass.barColor
            }
        }
    }

    // Where the tab is, for the mouse
    Item {
        id: tab
        width: glass.tabWidth
        height: glass.tabHeight
    }

    // The items, on top of the glass so they stay sharp, moving with it as it leans
    Row {
        id: items
        x: glass.tabPadding + glass.moveX
        y: (glass.tabHeight - height) / 2 + glass.moveY
        spacing: 8
    }
}
