import QtQuick
import QtQuick.Shapes

// A red X on a pale red circle: the content of the X buttons (a GlassButton) that delete components.
// While the mouse is over it, both get a little deeper. While it's pressed, it's a white X on a red circle.
GlassContent {
    id: icon

    property bool hovered: false
    function orbHovered(hovered: bool) { icon.hovered = hovered }
    property bool pressed: false
    function orbPressed(pressed: bool) { icon.pressed = pressed }

    Rectangle {
        anchors.fill: parent
        radius: Math.min(width, height) / 2
        color: icon.pressed ? Qt.rgba(0.828, 0.294, 0.235, 1)
             : icon.hovered ? Qt.rgba(0.949, 0.722, 0.686, 1) : Qt.rgba(0.949, 0.828, 0.812, 1)
        Behavior on color { ColorAnimation { duration: 150 } }
    }

    Shape {
        anchors.centerIn: parent
        width: 24
        height: 24
        scale: Math.min(parent.width, parent.height) * 0.72 / 24
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            strokeColor: icon.pressed ? Qt.rgba(0.996, 1.0, 1.0, 1)
                       : icon.hovered ? Qt.rgba(0.765, 0.224, 0.169, 1) : Qt.rgba(0.828, 0.294, 0.235, 1)
            Behavior on strokeColor { ColorAnimation { duration: 150 } }
            strokeWidth: 3.5
            fillColor: "transparent"
            capStyle: ShapePath.RoundCap
            PathSvg { path: "M6 6L18 18 M18 6L6 18" }
        }
    }
}
