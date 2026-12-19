import QtQuick
import QtQuick.Shapes

// An indigo arrow turning back on a pale lavender circle: the content of the undo button (a GlassButton), or, when it's
// `redo`, of the redo button, with the arrow the other way round (TopMostViewItem).
// While the mouse is over it, both get a little deeper. While it's pressed, it's a white arrow on an indigo circle.
// While the button is disabled, it's a gray arrow on a pale gray circle.
GlassContent {
    id: icon

    property bool redo: false

    property bool hovered: false
    function orbHovered(hovered: bool) { icon.hovered = hovered }
    property bool pressed: false
    function orbPressed(pressed: bool) { icon.pressed = pressed }

    Rectangle {
        anchors.fill: parent
        radius: Math.min(width, height) / 2
        color: icon.disabled ? "#eaeef0" : icon.pressed ? "#5056d8" : icon.hovered ? "#d0d3fa" : "#e4e6ff"
        Behavior on color { ColorAnimation { duration: 150 } }
    }

    Shape {
        anchors.centerIn: parent
        width: 24
        height: 24
        scale: Math.min(parent.width, parent.height) * 0.52 / 24
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            strokeColor: icon.disabled ? "#aab3ba" : icon.pressed ? "white" : icon.hovered ? "#3d42bd" : "#5056d8"
            Behavior on strokeColor { ColorAnimation { duration: 150 } }
            strokeWidth: 2.8
            fillColor: "transparent"
            capStyle: ShapePath.RoundCap
            joinStyle: ShapePath.RoundJoin
            PathSvg {
                path: icon.redo ? "M15 14L20 9L15 4 M20 9H9.5A5.5 5.5 0 0 0 9.5 20H13"
                                : "M9 14L4 9L9 4 M4 9H14.5A5.5 5.5 0 0 1 14.5 20H11"
            }
        }
    }
}
