import QtQuick
import QtQuick.Shapes

// A dark red X on a red circle: the content of the X buttons (a GlassButton) that delete components.
// While the mouse is over it, the colours swap: a white X on a red circle.
GlassContent {
    id: icon

    property bool hovered: false
    function orbHovered(hovered: bool) { icon.hovered = hovered }

    readonly property color red: "#fe382a"

    Rectangle {
        anchors.fill: parent
        radius: Math.min(width, height) / 2
        color: icon.hovered ? icon.red : "#f92419"
        Behavior on color { ColorAnimation { duration: 150 } }
    }

    Shape {
        anchors.centerIn: parent
        width: 24
        height: 24
        scale: Math.min(parent.width, parent.height) * 0.72 / 24
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            strokeColor: icon.hovered ? "white" : "#730905"
            Behavior on strokeColor { ColorAnimation { duration: 150 } }
            strokeWidth: 3.5
            fillColor: "transparent"
            capStyle: ShapePath.RoundCap
            PathSvg { path: "M6 6L18 18 M18 6L6 18" }
        }
    }
}
