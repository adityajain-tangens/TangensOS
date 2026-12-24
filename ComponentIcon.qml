import QtQuick
import QtQuick.Shapes

// The icon of a kind of component: a globe for a web page, a sticky note for a note, and so on; or of a button of the bar at
// the bottom (SearchBarItem). It's drawn as lines, with
// round ends, in a square of 20 by 20, and scaled as one to the icon's size. The drawings are the prototype's
// (renderer.js ICON), each a line of text: where the pen goes (SVG path data). To change an icon, or add one, change its
// line here.
Item {
    id: icon

    // The kind of component: the name of its QML file, like "WebViewItem" (ComponentFrame item). Or a button: "ask",
    // "plus", "apps" or "send".
    required property string item
    property color color: "#1d1d1f"

    readonly property string globe: `M 3 10 a 7 7 0 1 0 14 0 a 7 7 0 1 0 -14 0 M 3 10 h 14
        M 10 3 c -2.4 2.2 -2.4 11.8 0 14 M 10 3 c 2.4 2.2 2.4 11.8 0 14`
    readonly property string stickyNote: `M 4 4.5 a 0.5 0.5 0 0 1 0.5 -0.5 h 11 a 0.5 0.5 0 0 1 0.5 0.5 V 12 l -4 4 H 4.5
        a 0.5 0.5 0 0 1 -0.5 -0.5 z M 16 12 h -3.5 a 0.5 0.5 0 0 0 -0.5 0.5 V 16`
    readonly property string picture: `M 5.5 4.5 h 9 a 2 2 0 0 1 2 2 v 7 a 2 2 0 0 1 -2 2 h -9 a 2 2 0 0 1 -2 -2 v -7
        a 2 2 0 0 1 2 -2 z M 4 13 l 3.5 -3.5 l 3 3 l 2 -2 l 3.5 3.5 M 11.8 8 a 1 1 0 1 0 2 0 a 1 1 0 1 0 -2 0`
    readonly property string page: "M 5.5 3.5 h 6 l 3 3 v 10 h -9 z M 11.5 3.5 v 3 h 3"
    readonly property string camera: `M 4.5 5.5 h 7 a 2 2 0 0 1 2 2 v 5 a 2 2 0 0 1 -2 2 h -7 a 2 2 0 0 1 -2 -2 v -5
        a 2 2 0 0 1 2 -2 z M 13.5 9 l 4 -2.5 v 7 l -4 -2.5`
    // A window, its three dots, and a pointer
    readonly property string appWindow: `M 17 9 V 5 a 1.5 1.5 0 0 0 -1.5 -1.5 h -12 A 1.5 1.5 0 0 0 2 5 v 8
        a 1.5 1.5 0 0 0 1.5 1.5 H 9 M 4.2 6.6 a 0.4 0.4 0 1 0 0.8 0 a 0.4 0.4 0 1 0 -0.8 0
        M 6.4 6.6 a 0.4 0.4 0 1 0 0.8 0 a 0.4 0.4 0 1 0 -0.8 0 M 8.6 6.6 a 0.4 0.4 0 1 0 0.8 0 a 0.4 0.4 0 1 0 -0.8 0
        M 11 10.5 l 6.5 2.4 l -2.8 1.1 l -1.1 2.8 z`
    readonly property string star: "M 10 2.5 v 15 M 2.5 10 h 15 M 4.7 4.7 l 10.6 10.6 M 15.3 4.7 L 4.7 15.3"
    readonly property string cross: "M 10 4.2 v 11.6 M 4.2 10 h 11.6"
    readonly property string paperPlane: "M 17 3 L 8.6 11.4 M 17 3 l -5.3 14 l -3.1 -5.6 L 3 8.3 z"
    // Six small rounded squares, in two rows
    readonly property string squares: [[2.2, 4.6], [8, 4.6], [13.8, 4.6], [2.2, 11.4], [8, 11.4], [13.8, 11.4]].map(([x, y]) =>
        `M ${x + 1.1} ${y} h 1.8 a 1.1 1.1 0 0 1 1.1 1.1 v 1.8 a 1.1 1.1 0 0 1 -1.1 1.1 h -1.8 a 1.1 1.1 0 0 1 -1.1 -1.1
         v -1.8 a 1.1 1.1 0 0 1 1.1 -1.1 z`).join(" ")
    // Which one each kind has; any other kind, the page
    readonly property var drawings: ({
        WebViewItem: globe,
        TextFieldItem: stickyNote,
        ImageItem: picture,
        GridItem: picture,
        DropZoneItem: picture,
        VideoItem: camera,
        AppSnapshotItem: appWindow,
        ask: star,
        plus: cross,
        apps: squares,
        send: paperPlane
    })

    Shape {
        anchors.centerIn: parent
        width: 20
        height: 20
        scale: icon.width / 20
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            strokeColor: icon.color
            strokeWidth: 1.4
            fillColor: "transparent"
            capStyle: ShapePath.RoundCap
            joinStyle: ShapePath.RoundJoin
            PathSvg { path: icon.drawings[icon.item] ?? icon.page }
        }
    }
}
