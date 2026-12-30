import QtQuick
import QtQuick.Shapes

// An orange picture-in-picture sign on a light orange circle: the content of the buttons (a GlassButton) that put a
// maximized component in the corner of the window, and back (PictureInPictureItem.qml).
// While the mouse is over it, both get a little deeper. While it's pressed, it's white on an orange circle.
GlassContent {
    id: icon

    property bool hovered: false
    function orbHovered(hovered: bool) { icon.hovered = hovered }
    property bool pressed: false
    function orbPressed(pressed: bool) { icon.pressed = pressed }

    Rectangle {
        anchors.fill: parent
        radius: Math.min(width, height) / 2
        color: icon.pressed ? Qt.rgba(0.85, 0.45, 0.08, 1)
             : icon.hovered ? Qt.rgba(0.98, 0.7, 0.38, 1) : Qt.rgba(1, 0.8, 0.54, 1)
        Behavior on color { ColorAnimation { duration: 150 } }
    }

    Shape {
        id: sign
        anchors.centerIn: parent
        width: 24
        height: 24
        scale: Math.min(parent.width, parent.height) * 0.72 / 24
        preferredRendererType: Shape.CurveRenderer
        property color color: icon.pressed ? "white" : icon.hovered ? Qt.rgba(0.55, 0.25, 0.02, 1) : Qt.rgba(0.68, 0.33, 0.04, 1)
        Behavior on color { ColorAnimation { duration: 150 } }
        // The big screen, open where the small one is
        ShapePath {
            strokeWidth: 2
            strokeColor: sign.color
            fillColor: "transparent"
            capStyle: ShapePath.RoundCap
            joinStyle: ShapePath.RoundJoin
            PathSvg { path: "M9.5 17.5L7 17.5A2 2 0 0 1 5 15.5L5 8.5A2 2 0 0 1 7 6.5L17 6.5A2 2 0 0 1 19 8.5L19 10" }
        }
        ShapePath {
            strokeWidth: 1.5
            strokeColor: sign.color
            fillColor: sign.color
            joinStyle: ShapePath.RoundJoin
            PathSvg { path: "M13 13.5L19 13.5L19 17.5L13 17.5Z" }
        }
    }
}
