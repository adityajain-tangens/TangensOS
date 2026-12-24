import QtQuick
import QtQuick.Shapes

// Two green arrows on a light green circle: the content of the buttons (a GlassButton) that make maximized components
// fill the window, next to the X buttons (CloseIcon). They point outwards, or inwards when it's `maximized`, to put it back.
// While the mouse is over it, both get a little deeper. While it's pressed, they're white on a green circle.
GlassContent {
    id: icon

    property bool maximized: false

    property bool hovered: false
    function orbHovered(hovered: bool) { icon.hovered = hovered }
    property bool pressed: false
    function orbPressed(pressed: bool) { icon.pressed = pressed }

    Rectangle {
        anchors.fill: parent
        radius: Math.min(width, height) / 2
        color: icon.pressed ? Qt.rgba(0.16, 0.5, 0.15, 1)
             : icon.hovered ? Qt.rgba(0.5, 0.79, 0.4, 1) : Qt.rgba(0.6, 0.86, 0.5, 1)
        Behavior on color { ColorAnimation { duration: 150 } }
    }

    Shape {
        anchors.centerIn: parent
        width: 24
        height: 24
        scale: Math.min(parent.width, parent.height) * 0.72 / 24
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            strokeWidth: 1
            strokeColor: fillColor
            joinStyle: ShapePath.RoundJoin
            fillColor: icon.pressed ? "white" : icon.hovered ? Qt.rgba(0.07, 0.32, 0.08, 1) : Qt.rgba(0.11, 0.4, 0.11, 1)
            Behavior on fillColor { ColorAnimation { duration: 150 } }
            PathSvg {
                path: icon.maximized ? "M11 11L11 3L3 11Z M13 13L13 21L21 13Z" : "M5 5L16 5L5 16Z M19 19L8 19L19 8Z"
            }
        }
    }
}
