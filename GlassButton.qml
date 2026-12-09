import QtQuick

// A button that looks like a ball of glass sitting on its content. Put any item inside it as the
// content; it's drawn a little smaller than the orb, and the orb magnifies and bends it (GlassOrb.frag).
// Where the orb looks past the content, it's see-through. The orb leans toward the mouse.
//
// The look is set by the properties between the "glass-tool" lines. Those ending in X act across the
// orb and those ending in Y up and down, so a wide button can be tuned differently in each direction.
// Tune them with the glass tool (start the app with --glass-tool), whose Save button rewrites those lines.
Item {
    id: button

    // The bottom layer: whatever is put inside the button. Make it fill its parent.
    default property alias content: contentHolder.data
    signal clicked()

    // glass-tool: begin
    property real orbSize: 160
    property real contentPaddingX: 0.2
    property real contentPaddingY: 0.2
    property real magnificationX: 1.25
    property real magnificationY: 1.25
    property real edgeDistortionX: 0.22
    property real edgeDistortionY: 0.22
    property real distortionWidthX: 0.33
    property real distortionWidthY: 0.33
    property real colorFringeX: 0.013
    property real colorFringeY: 0.013
    property real blurAmount: 0
    property color tint: "#ffffff"
    property real tintOpacity: 0
    property real highlightStrength: 0.35
    property real highlightSizeX: 1
    property real highlightSizeY: 1
    property real highlightX: -0.4
    property real highlightY: -0.45
    property real innerGlow: 0.25
    property real borderWidth: 3
    property color borderColor: "#000000"
    property real borderOpacity: 0.85
    property real borderSoftness: 1.5
    property real mouseFollowX: 0.25
    property real mouseFollowY: 0.25
    property real maxMove: 20
    property real followSpeed: 14
    property bool returnOnLeave: true
    property real pressedScale: 0.96
    // glass-tool: end

    // Square by default; give it a different width and height for a pill-shaped orb
    implicitWidth: orbSize
    implicitHeight: orbSize
    scale: tap.pressed ? pressedScale : 1
    Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutQuad } }

    // How far the orb has moved toward the mouse, in pixels, and where it's heading
    property real moveX: 0
    property real moveY: 0
    property real targetX: 0
    property real targetY: 0

    // Each frame, read where the pointer is and glide the orb toward it. Reading it every frame,
    // rather than waiting for hover events, keeps it moving smoothly; the pointer comes from the
    // TapHandler while pressed, since the HoverHandler stops getting moves then.
    FrameAnimation {
        running: hover.hovered || tap.pressed || Math.abs(button.moveX - button.targetX) > 0.05
                 || Math.abs(button.moveY - button.targetY) > 0.05
        onTriggered: {
            if (hover.hovered || tap.pressed) {
                const position = tap.pressed ? tap.point.position : hover.point.position
                let dx = (position.x - button.width / 2) * button.mouseFollowX
                let dy = (position.y - button.height / 2) * button.mouseFollowY
                const length = Math.hypot(dx, dy)
                if (length > button.maxMove) {
                    dx *= button.maxMove / length
                    dy *= button.maxMove / length
                }
                button.targetX = dx
                button.targetY = dy
            } else if (button.returnOnLeave) {
                button.targetX = 0
                button.targetY = 0
            }
            // The same glide at any frame rate; followSpeed 0 means it jumps straight there
            const step = button.followSpeed <= 0 ? 1 : 1 - Math.exp(-frameTime * button.followSpeed)
            button.moveX += (button.targetX - button.moveX) * step
            button.moveY += (button.targetY - button.moveY) * step
        }
    }

    HoverHandler {
        id: hover
    }
    TapHandler {
        id: tap
        onTapped: button.clicked()
    }

    Item {
        id: contentHolder
        x: (button.width - width) / 2
        y: (button.height - height) / 2
        // The padding is a share of the orb's width (X) or height (Y) on each side, so 0.2 leaves 60% for the content
        width: Math.max(1, button.width * (1 - 2 * button.contentPaddingX))
        height: Math.max(1, button.height * (1 - 2 * button.contentPaddingY))
    }

    ShaderEffectSource {
        id: contentTexture
        sourceItem: contentHolder
        hideSource: true
        // Sharp enough to stay crisp when magnified
        textureSize: Qt.size(Math.ceil(contentHolder.width * Math.max(1, button.magnificationX) * Screen.devicePixelRatio),
                             Math.ceil(contentHolder.height * Math.max(1, button.magnificationY) * Screen.devicePixelRatio))
        visible: false
    }

    ShaderEffect {
        id: orb
        x: (button.width - width) / 2 + button.moveX
        y: (button.height - height) / 2 + button.moveY
        // Round when the button is square; a pill shape when it's wider or taller
        width: button.width
        height: button.height
        fragmentShader: "qrc:/GlassOrb.frag.qsb"

        property variant source: contentTexture
        property size orbSize: Qt.size(width, height)
        property point contentOrigin: Qt.point(contentHolder.x - x, contentHolder.y - y)
        property size contentSize: Qt.size(contentHolder.width, contentHolder.height)
        // The settings with an X and a Y go to the shader as pairs
        property point magnification: Qt.point(Math.max(0.05, button.magnificationX), Math.max(0.05, button.magnificationY))
        property point edgeDistortion: Qt.point(button.edgeDistortionX, button.edgeDistortionY)
        property point distortionWidth: Qt.point(button.distortionWidthX, button.distortionWidthY)
        property point colorFringe: Qt.point(button.colorFringeX, button.colorFringeY)
        property real blurAmount: button.blurAmount
        property color tint: button.tint
        property real tintOpacity: button.tintOpacity
        property real highlightStrength: button.highlightStrength
        property point highlightSize: Qt.point(button.highlightSizeX, button.highlightSizeY)
        property point highlightPosition: Qt.point(button.highlightX, button.highlightY)
        property real borderWidth: button.borderWidth
        property color borderColor: button.borderColor
        property real borderOpacity: button.borderOpacity
        property real borderSoftness: button.borderSoftness
        property real innerGlow: button.innerGlow
    }
}
