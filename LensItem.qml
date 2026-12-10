import QtQuick

// The lens: a small glass ball at the bottom left of the window, like the prototype's (its lens/ folder).
// It's there while components are maximized (MaximizedViewItem), once the first one has finished growing, and gone
// as soon as they start shrinking back. Clicking it goes back out to the workspace, like clicking outside them.
// It's drawn by its own shader (shaders/lens.frag): a test card (testCard) seen as through a lit crystal ball.
// Later the whole workspace takes the test card's place, and the ball grows into a large sphere when the pointer
// rests on it.
// It fills the window, like TopMostViewItem. Where it has nothing, clicks go through to what's underneath.
Item {
    id: lens

    // The maximized components it goes back out from
    required property MaximizedViewItem maximizedView

    // The glass ball's size and place, like the prototype's (config.js GLASS): 82 pixels across,
    // 24 pixels in from the left, its middle 48 pixels above the bottom
    readonly property real radius: 41
    readonly property point center: Qt.point(24 + radius, height - 48)
    // Room kept around it on every side for the shadow the glass will cast
    readonly property real shadowRoom: 44
    // Where the ball is in the window. The edge thumbnails (MaximizedComponentsViewItem) stay hidden while the
    // pointer is on it.
    readonly property rect area: Qt.rect(center.x - radius, center.y - radius, radius * 2, radius * 2)

    // True while it's shown: once the first one has grown, and while there's still one maximized (deleting the last
    // one with its X button leaves none)
    readonly property bool shown: maximizedView.arrived && maximizedView.frames.length > 0

    // The ball, with its shadow room around it. Only the ball itself takes the pointer (containmentMask).
    Item {
        id: orb
        width: (lens.radius + lens.shadowRoom) * 2
        height: width
        x: lens.center.x - width / 2
        y: lens.center.y - height / 2
        // Gone at once when it's no longer shown; fades in when it is
        visible: lens.shown
        opacity: lens.shown ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }

        // Only the round ball counts as being on it, not the corners of its square, nor the shadow room
        containmentMask: QtObject {
            function contains(point: point): bool {
                return Math.hypot(point.x - orb.width / 2, point.y - orb.height / 2) < lens.radius
            }
        }

        // The glass, drawn pixel by pixel by shaders/lens.frag, over the whole item: the ball, and the room around it
        // for its shadow. Each property here reaches the shader as the value with the same name.
        ShaderEffect {
            anchors.fill: parent
            fragmentShader: "qrc:/shaders/lens.frag.qsb"
            // The ball's radius, in pixels
            property real radius: lens.radius
            // The item's size, in pixels
            property size itemSize: Qt.size(width, height)
            // What's seen through it: the test card, as a picture
            property var map: cardPicture
            // How much of the picture the ball's radius would cover with no bending, from its middle, as a share of its
            // size: its middle 80%. The bend enlarges the middle of that and gathers the rest of the card, and a little
            // background past it, toward the rim (about twice as far out there). Later: the part of the workspace you'd
            // go back out to.
            property real reach: 0.4
            // The workspace's background (Workspace.qml), seen past the picture's edges
            property color ground: "#ebeef0"
            // 1 while the pointer is on it, below 0 while it's pressed. For now always 0: not on it.
            property real hover: 0
            // How lit it is: its shadow, rim, glint and the light it gathers. All of it; later it fades in as it arrives.
            property real lit: 1
        }

        HoverHandler {
            cursorShape: Qt.PointingHandCursor
        }

        // Takes the press, so the click doesn't also land behind it on the maximized view's outside area
        TapHandler {
            gesturePolicy: TapHandler.ReleaseWithinBounds
            onTapped: lens.maximizedView.hide()
        }
    }

    // For now, what's seen in the glass: a test card that shows how the glass bends and blurs what's in it. A fine
    // grid, a few cards with titles like a small workspace, and a different mark in each corner, so it's easy to tell
    // it isn't flipped or cut off. Never shown in the window itself: it's only there to be taken a picture of
    // (cardPicture). Later, the workspace drawn small takes its place.
    Rectangle {
        id: testCard
        width: 1024
        height: 1024
        // The workspace's background (Workspace.qml)
        color: "#ebeef0"

        // The grid: a line every 64 pixels each way
        Repeater {
            model: 15
            Rectangle {
                required property int index
                x: (index + 1) * 64 - 1
                width: 2
                height: testCard.height
                color: "#c3cad1"
            }
        }
        Repeater {
            model: 15
            Rectangle {
                required property int index
                y: (index + 1) * 64 - 1
                width: testCard.width
                height: 2
                color: "#c3cad1"
            }
        }

        // Cards like components, each with a coloured top bar and a title
        Repeater {
            model: [
                { x: 200, y: 180, w: 260, h: 200, color: "#5b5bd6", title: "Notes" },
                { x: 520, y: 150, w: 300, h: 240, color: "#e5484d", title: "Maps" },
                { x: 160, y: 440, w: 220, h: 300, color: "#30a46c", title: "Photos" },
                { x: 430, y: 450, w: 400, h: 160, color: "#f76b15", title: "Research" },
                { x: 430, y: 660, w: 180, h: 180, color: "#0090ff", title: "PDF" },
                { x: 650, y: 660, w: 200, h: 200, color: "#8e4ec6", title: "Claude" }
            ]
            Rectangle {
                id: card
                required property var modelData
                x: modelData.x
                y: modelData.y
                width: modelData.w
                height: modelData.h
                radius: 18
                // The prototype's card colour, like ComponentFrame
                color: "#f5f7f9"
                border.color: "#d5dbe1"
                border.width: 2

                Rectangle {
                    width: parent.width
                    height: 44
                    radius: 18
                    color: card.modelData.color
                    // Square bottom corners, under the rounded top ones
                    Rectangle {
                        y: parent.height - 18
                        width: parent.width
                        height: 18
                        color: card.modelData.color
                    }
                }
                Text {
                    x: 16
                    y: 6
                    text: card.modelData.title
                    color: "white"
                    font.pixelSize: 26
                    font.weight: Font.DemiBold
                }
            }
        }

        // A different mark in each corner: top left, top right, bottom left, bottom right
        Repeater {
            model: [
                { x: 24, y: 24, color: "#e5484d", label: "TL" },
                { x: 1024 - 24 - 110, y: 24, color: "#30a46c", label: "TR" },
                { x: 24, y: 1024 - 24 - 110, color: "#0090ff", label: "BL" },
                { x: 1024 - 24 - 110, y: 1024 - 24 - 110, color: "#f76b15", label: "BR" }
            ]
            Rectangle {
                id: mark
                required property var modelData
                x: modelData.x
                y: modelData.y
                width: 110
                height: 110
                radius: 55
                color: modelData.color
                Text {
                    anchors.centerIn: parent
                    text: mark.modelData.label
                    color: "white"
                    font.pixelSize: 40
                    font.weight: Font.Bold
                }
            }
        }
    }

    // A picture of the test card, for the glass to show. Taken once: the card never changes. Hides the card itself,
    // so it's never drawn in the window. Smaller copies of it are kept too (mipmap), so it stays smooth and doesn't
    // shimmer when it's squeezed into the small ball.
    ShaderEffectSource {
        id: cardPicture
        sourceItem: testCard
        hideSource: true
        live: false
        mipmap: true
        visible: false
        Component.onCompleted: scheduleUpdate()
    }
}
