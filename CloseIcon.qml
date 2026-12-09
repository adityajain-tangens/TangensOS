import QtQuick
import QtQuick.Shapes

// A red X on a white circle: the content of the X buttons (a GlassButton) that delete components
Rectangle {
    radius: Math.min(width, height) / 2
    color: "white"

    Shape {
        anchors.centerIn: parent
        width: 24
        height: 24
        scale: Math.min(parent.width, parent.height) * 0.6 / 24
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            strokeColor: "#fe382a"
            strokeWidth: 3.5
            fillColor: "transparent"
            capStyle: ShapePath.RoundCap
            PathSvg { path: "M6 6L18 18 M18 6L6 18" }
        }
    }
}
