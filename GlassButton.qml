import QtQuick

// A button that looks like a ball of glass sitting on its content. Put a GlassContent inside it as the
// content; it's drawn a little smaller than the orb, and the orb magnifies and bends it (GlassOrb.frag).
// The content's orbHovered() is called when the mouse comes over the button and leaves it, and its orbPressed()
// when the button is pressed and let go.
// Where the orb looks past the content, it bends what's behind the button too (backdrop), or is see-through without one.
// The orb leans toward the mouse.
//
// The look is set by the properties between the "glass-tool" lines. For the ones with an X and a Y,
// see paddingPixels and the lines after it for how they're combined.
// Tune them with the glass tool (start the app with --glass-tool), whose Save button rewrites those lines.
Item {
    id: button

    // The bottom layer: the GlassContent put inside the button, like CloseIcon. It's made to fill the
    // space inside the padding, so it needs no size of its own.
    default property GlassContent content
    onContentChanged: if (content) {
        content.parent = contentHolder
        content.anchors.fill = contentHolder
    }
    signal clicked()

    // What's behind the button, for the glass to bend: every item that may be there, the ones in front last, wherever they
    // are. Never one the button is in, or one that has this button among its own. Empty: the glass is see-through instead.
    property list<Item> backdrop
    readonly property var behindItems: Array.from(backdrop).filter(item => item !== null)
    // True while what's behind may be seen through the glass: hovered, leaning, or just after, or always round a
    // clear edge (edgeClear). Otherwise the content covers it all, so no pictures of it are taken, which would draw those
    // items once more each frame.
    readonly property bool seesThrough: behindItems.length > 0 && visible && (edgeClear > 0 || uncovered || settling.running)
    readonly property bool uncovered: hoverAmount > 0 || mouseNear || Math.abs(moveX) > 0.05 || Math.abs(moveY) > 0.05
    onUncoveredChanged: if (!uncovered) settling.restart()
    Timer {
        id: settling
        interval: 1000
    }

    // True to turn it off: it doesn't click, hover or lean toward the mouse, and the content is told (GlassContent's
    // `disabled`), which picks its own grays. Use this, not `enabled`: with that false, clicks would go through to
    // what's under the button.
    property bool disabled: false
    // Back to the middle, even if the mouse is still over it
    onDisabledChanged: if (disabled) {
        targetX = 0
        targetY = 0
    }
    Binding {
        target: button.content
        property: "disabled"
        value: button.disabled
    }

    // glass-tool: begin
    property real orbSize: 38
    property real contentPaddingX: 0
    property real contentPaddingY: 0
    property real contentPaddingHoverX: 0
    property real contentPaddingHoverY: 0
    property real magnificationX: 1
    property real magnificationY: 1
    property real magnificationHoverX: 0.75
    property real magnificationHoverY: 0.75
    property real edgeDistortionX: 0.3
    property real edgeDistortionY: 0.3
    property real edgeDistortionHoverX: 0.5
    property real edgeDistortionHoverY: 0.5
    property real distortionWidthX: 0.58
    property real distortionWidthY: 0.58
    property real distortionWidthHoverX: 0.4
    property real distortionWidthHoverY: 0.4
    property real centerBulge: 0
    property real centerBulgeHover: 0.3
    property real edgeMirror: 0
    property real mirrorWidth: 10
    property real edgeClear: 0
    property real colorFringeX: 0.03
    property real colorFringeY: 0.03
    property real blurAmount: 0
    property color tint: "#ffffff"
    property real tintOpacity: 0
    property real highlightStrength: 0
    property real highlightSizeX: 1
    property real highlightSizeY: 1
    property real highlightX: -0.4
    property real highlightY: -0.45
    property real innerGlow: 0
    property real rimSheen: 1
    property real borderWidth: 0.5
    property color borderColor: "#000000"
    property real borderOpacity: 0.15
    property real borderSoftness: 1.5
    property color shadowColor: "#000000"
    property real shadowOpacity: 0
    property real shadowSize: 8
    property real shadowOffsetX: 0
    property real shadowOffsetY: 2
    property real leftGlintStrength: 0
    property real leftGlintLength: 18
    property real leftGlintWidth: 2
    property real leftGlintInset: 2.5
    property real leftGlintX: 6
    property real leftGlintY: 6
    property real rightGlintStrength: 0
    property real rightGlintLength: 14
    property real rightGlintWidth: 2
    property real rightGlintInset: 2.5
    property real rightGlintX: 0
    property real rightGlintY: 24
    property real mouseFollowX: 0.6
    property real mouseFollowY: 0.6
    property real maxMove: 72
    property real followSpeed: 14
    property real outsideReach: 29
    property real outsideFollowSpeed: 5
    property bool returnOnLeave: true
    property real orbPressedScale: 0.96
    property real hoverScale: 1.1
    // glass-tool: end

    // For a tab shape instead of a round one: a rectangle with a tab on top at the left this size, and its corners
    // this round (ExpandedNavigationContainerItem). 0 wide for the round one.
    property real tabWidth: 0
    property real tabHeight: 0
    property real cornerRadius: 0
    // Where the mouse is watched, for hovering, leaning and clicking, in the button's coordinates: all of it, or a part
    // of it, like the tab. The orb leans toward the mouse from this area's middle.
    property rect pointerRect: Qt.rect(0, 0, width, height)
    // True while the mouse is over pointerRect, and where it is in the window then. For things built on the button
    // that follow the mouse too (ExpandedNavigationContainerItem), so they don't need a HoverHandler of their own:
    // one over this one's area would take the hovering from it.
    readonly property bool pointerHovered: hover.hovered
    readonly property point pointerScenePosition: hover.point.scenePosition
    // How far the content reaches past the button's edges, in pixels, on every side. The orb's shape cuts it off,
    // so this much of it is only seen as the orb leans, instead of empty space. 0 keeps it inside the padding.
    property real contentOverflow: 0

    // Square by default; give it a different width and height for a pill-shaped orb
    implicitWidth: orbSize
    implicitHeight: orbSize

    // The orb also leans toward the mouse while it's outside pointerRect but no more than outsideReach pixels from
    // its edge, gliding there at outsideFollowSpeed (slower than followSpeed). The pull grows as the mouse comes
    // closer: barely any at outsideReach, up to the same lean as inside at the button's edge (outsideAmount).
    // It only moves while the mouse does: when the mouse stops, the orb stops where it is.
    // An outsideReach of 0 turns this off.
    // True while the mouse is there. Looked up a few times a second (MousePosition), as a HoverHandler that
    // reached that far would take the hovering from the ones under it.
    property bool mouseNear: false
    // Where the mouse was last frame while outside, to tell whether it's moving
    property point lastOutsideMouse
    Timer {
        interval: 50
        repeat: true
        running: button.visible && !button.disabled && button.outsideReach > 0
        onTriggered: button.mouseNear = !hover.hovered && button.outsideAmount(button.mouseInZone()) > 0
        onRunningChanged: if (!running) button.mouseNear = false
    }
    // For a point outside pointerZone (in its coordinates): 1 at its edge, down to 0 at outsideReach from it and past
    function outsideAmount(p) {
        const dx = Math.max(-p.x, 0, p.x - pointerZone.width)
        const dy = Math.max(-p.y, 0, p.y - pointerZone.height)
        return Math.max(0, 1 - Math.hypot(dx, dy) / button.outsideReach)
    }
    // Where the mouse is, in pointerZone's coordinates, from anywhere on the screen
    function mouseInZone() {
        const p = MousePosition.position()
        return pointerZone.mapFromGlobal(p.x, p.y)
    }

    // How far the orb has moved toward the mouse, in pixels, and where it's heading
    property real moveX: 0
    property real moveY: 0
    property real targetX: 0
    property real targetY: 0

    // What the X/Y pairs come to. Lengths are worked out in pixels for each direction, and the smaller
    // is used all round, so a wide button keeps an even gap and an even rim at any size. Strengths use
    // the smaller of X and Y, so the effect is the same in every direction.
    // The ones with a Hover version move from the normal value to it as the mouse comes over (hoverAmount).
    function hovered(normal, hover) { return normal + (hover - normal) * hoverAmount }
    readonly property real paddingPixels: Math.min(hovered(contentPaddingX, contentPaddingHoverX) * width,
                                                   hovered(contentPaddingY, contentPaddingHoverY) * height)
    readonly property real distortionWidthPixels: Math.min(hovered(distortionWidthX, distortionWidthHoverX) * width / 2,
                                                           hovered(distortionWidthY, distortionWidthHoverY) * height / 2)
    readonly property real highlightSizePixels: Math.min(highlightSizeX * width / 2, highlightSizeY * height / 2)
    readonly property real magnification: Math.max(0.05, Math.min(hovered(magnificationX, magnificationHoverX),
                                                                  hovered(magnificationY, magnificationHoverY)))
    readonly property real edgeDistortion: Math.min(hovered(edgeDistortionX, edgeDistortionHoverX),
                                                    hovered(edgeDistortionY, edgeDistortionHoverY))
    readonly property real colorFringe: Math.min(colorFringeX, colorFringeY)
    readonly property real centerBulgeAmount: hovered(centerBulge, centerBulgeHover)
    readonly property real mouseFollow: Math.min(mouseFollowX, mouseFollowY)

    // True to show it as hovered without the mouse over it, like the glass tool does to tune the Hover values
    property bool previewHovered: false
    // True while the mouse is over it, or previewHovered
    readonly property bool isHovered: !disabled && (hover.hovered || previewHovered)
    onIsHoveredChanged: if (content) content.orbHovered(isHovered)
    // True while it's pressed. The content is told (orbPressed()), and the orb, not the content, shrinks by orbPressedScale.
    readonly property bool isPressed: !disabled && tap.pressed
    onIsPressedChanged: if (content) content.orbPressed(isPressed)
    property real pressAmount: isPressed ? 1 : 0
    Behavior on pressAmount { NumberAnimation { duration: 120; easing.type: Easing.OutQuad } }

    // 0 to 1 as the mouse comes over it, for the hover growth and the Hover values
    property real hoverAmount: isHovered ? 1 : 0
    Behavior on hoverAmount { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

    // Each frame, read where the pointer is and glide the orb toward it (also while mouseNear). Reading it every frame,
    // rather than waiting for hover events, keeps it moving smoothly; the pointer comes from the
    // TapHandler while pressed, since the HoverHandler stops getting moves then.
    FrameAnimation {
        running: !button.disabled && (hover.hovered || tap.pressed || button.mouseNear) || Math.abs(button.moveX - button.targetX) > 0.05
                 || Math.abs(button.moveY - button.targetY) > 0.05
        onTriggered: {
            const inside = !button.disabled && (hover.hovered || tap.pressed)
            if (inside || button.mouseNear) {
                const area = pointerZone
                const position = inside ? area.mapFromItem(null, tap.pressed ? tap.point.scenePosition : hover.point.scenePosition)
                                        : button.mouseInZone()
                let dx = (position.x - area.width / 2) * button.mouseFollow
                let dy = (position.y - area.height / 2) * button.mouseFollow
                const length = Math.hypot(dx, dy)
                if (length > button.maxMove) {
                    dx *= button.maxMove / length
                    dy *= button.maxMove / length
                }
                // Outside, the same lean, less the farther the mouse is (outsideAmount)
                if (!inside) {
                    const amount = button.outsideAmount(position)
                    dx *= amount
                    dy *= amount
                }
                button.targetX = dx
                button.targetY = dy
            } else if (button.returnOnLeave) {
                button.targetX = 0
                button.targetY = 0
            }
            // Outside, the orb stops when the mouse does
            if (!inside && button.mouseNear) {
                const mouse = button.mouseInZone()
                const still = mouse.x === button.lastOutsideMouse.x && mouse.y === button.lastOutsideMouse.y
                button.lastOutsideMouse = mouse
                if (still)
                    return
            }
            // The same glide at any frame rate; a speed of 0 means it jumps straight there
            const speed = !inside && button.mouseNear ? button.outsideFollowSpeed : button.followSpeed
            const step = speed <= 0 ? 1 : 1 - Math.exp(-frameTime * speed)
            button.moveX += (button.targetX - button.moveX) * step
            button.moveY += (button.targetY - button.moveY) * step
        }
    }

    // The area the mouse is watched over (pointerRect)
    Item {
        id: pointerZone
        x: button.pointerRect.x
        y: button.pointerRect.y
        width: button.pointerRect.width
        height: button.pointerRect.height

        HoverHandler {
            id: hover
        }
        TapHandler {
            id: tap
            // Stays pressed while the mouse is dragged around inside, and clicks when let go there. Dragged out, it's
            // no longer pressed, and letting go does nothing.
            gesturePolicy: TapHandler.WithinBounds
            // However long it's held, letting go still clicks
            longPressThreshold: 3600
            onTapped: if (!button.disabled) button.clicked()
        }
    }

    Item {
        id: contentHolder
        x: (button.width - width) / 2
        y: (button.height - height) / 2
        // The same gap on every side (paddingPixels), or reaching past the edges (contentOverflow)
        width: Math.max(1, button.width - 2 * (button.paddingPixels - button.contentOverflow))
        height: Math.max(1, button.height - 2 * (button.paddingPixels - button.contentOverflow))
    }

    ShaderEffectSource {
        id: contentTexture
        sourceItem: contentHolder
        hideSource: true
        // Sharp enough to stay crisp when magnified
        textureSize: Qt.size(Math.ceil(contentHolder.width * Math.max(1, button.magnification) * Screen.devicePixelRatio),
                             Math.ceil(contentHolder.height * Math.max(1, button.magnification) * Screen.devicePixelRatio))
        visible: false
    }

    // What's behind the orb, and a little round it, as the bending can look past the orb's edge: a picture of that part of
    // each item in the backdrop, one over the other. Only the glass shows it.
    Item {
        id: behindOrb
        readonly property real margin: Math.min(button.width, button.height) / 4
        x: orb.x - margin
        y: orb.y - margin
        width: orb.width + 2 * margin
        height: orb.height + 2 * margin
        scale: orb.scale
        visible: button.seesThrough

        Repeater {
            model: button.seesThrough ? button.behindItems : []
            ShaderEffectSource {
                id: picture
                required property Item modelData
                anchors.fill: parent
                sourceItem: modelData
                textureSize: Qt.size(Math.ceil(behindOrb.width * Screen.devicePixelRatio), Math.ceil(behindOrb.height * Screen.devicePixelRatio))
                function follow() {
                    sourceRect = modelData.mapFromItem(behindOrb, 0, 0, behindOrb.width, behindOrb.height)
                }
                Component.onCompleted: follow()
                // Before each frame is drawn, as either may have moved, by themselves or with what they're in
                Connections {
                    target: button.Window.window
                    function onAfterAnimating() { picture.follow() }
                }
            }
        }
    }
    ShaderEffectSource {
        id: backdropTexture
        sourceItem: button.seesThrough ? behindOrb : null
        hideSource: true
        visible: false
    }

    ShaderEffect {
        id: orb
        x: (button.width - width) / 2 + button.moveX
        y: (button.height - height) / 2 + button.moveY
        // Round when the button is square; a pill shape when it's wider or taller
        width: button.width
        height: button.height
        // Grows by hoverScale while the mouse is over it, and shrinks by orbPressedScale while pressed. The content
        // keeps its size (magnification below).
        scale: (1 + (button.hoverScale - 1) * button.hoverAmount) * (1 + (button.orbPressedScale - 1) * button.pressAmount)
        fragmentShader: "qrc:/GlassOrb.frag.qsb"

        property variant source: contentTexture
        property variant behind: backdropTexture
        property real backdropOn: button.seesThrough ? 1 : 0
        property real backdropMargin: behindOrb.margin
        property size orbSize: Qt.size(width, height)
        property point contentOrigin: Qt.point(contentHolder.x - x, contentHolder.y - y)
        property size contentSize: Qt.size(contentHolder.width, contentHolder.height)
        // Growing the orb would grow the content inside it just as much; this takes that back out, so the
        // content's size is set by magnification alone
        property real magnification: button.magnification / scale
        property real edgeDistortion: button.edgeDistortion
        property real centerBulge: button.centerBulgeAmount
        property real edgeMirror: button.edgeMirror
        property real mirrorWidth: button.mirrorWidth
        property real edgeClear: button.edgeClear
        property real distortionWidth: button.distortionWidthPixels
        property real colorFringe: button.colorFringe
        property real blurAmount: button.blurAmount
        property color tint: button.tint
        property real tintOpacity: button.tintOpacity
        property real highlightStrength: button.highlightStrength
        property real highlightSize: button.highlightSizePixels
        property point highlightPosition: Qt.point(button.highlightX, button.highlightY)
        property real borderWidth: button.borderWidth
        property color borderColor: button.borderColor
        property real borderOpacity: button.borderOpacity
        property real borderSoftness: button.borderSoftness
        property color shadowColor: button.shadowColor
        property real shadowOpacity: button.shadowOpacity
        property real shadowSize: button.shadowSize
        property point shadowOffset: Qt.point(button.shadowOffsetX, button.shadowOffsetY)
        property real leftGlintStrength: button.leftGlintStrength
        property real leftGlintLength: button.leftGlintLength
        property real leftGlintWidth: button.leftGlintWidth
        property real leftGlintInset: button.leftGlintInset
        property point leftGlintPosition: Qt.point(button.leftGlintX, button.leftGlintY)
        property real rightGlintStrength: button.rightGlintStrength
        property real rightGlintLength: button.rightGlintLength
        property real rightGlintWidth: button.rightGlintWidth
        property real rightGlintInset: button.rightGlintInset
        property point rightGlintPosition: Qt.point(button.rightGlintX, button.rightGlintY)
        property real innerGlow: button.innerGlow
        property real rimSheen: button.rimSheen
        property size tabSize: Qt.size(button.tabWidth, button.tabHeight)
        property real cornerRadius: button.cornerRadius
    }
}
