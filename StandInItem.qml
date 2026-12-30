import QtQuick
import QtQuick.Window

// A marked picture of a component, standing in for it where it isn't, like the prototype's: what's in it blurred and greyed,
// its icon and name over it (shaders/mark.frag). For the maximized ones in the lens (Workspace.qml standIns), and in the frame
// of the one that's picture in picture (ComponentFrame), which says so under its name.
// It's only a picture: it takes no clicks.
Item {
    id: standIn

    // The component it stands in for
    required property ComponentFrame component
    // What it's a picture of: the whole component, or what's in it
    property Item picture: component
    // How many of its pixels one pixel of its icon, name, blur and glow takes: how big they are
    required property real windowPixel
    // How round its corners are, and whether its group's colour glows round it. In a frame, both are the frame's.
    property real corner: 0
    property bool glowing: false
    // True for the one that's picture in picture
    property bool pip: false

    ShaderEffectSource {
        id: live
        anchors.fill: parent
        sourceItem: standIn.picture
        // Smooth when drawn much smaller
        mipmap: true
        visible: false
    }
    // Each property here reaches the shader as the value with the same name
    ShaderEffect {
        anchors.fill: parent
        // Room for the glow: it's gone about 45 window pixels out
        anchors.margins: standIn.glowing ? -45 * standIn.windowPixel : 0
        fragmentShader: "qrc:/shaders/mark.frag.qsb"
        property var source: live
        property size itemSize: Qt.size(width, height)
        property size boxSize: Qt.size(standIn.width, standIn.height)
        property real corner: standIn.corner
        property real windowPixel: standIn.windowPixel
        property real pictureScale: (standIn.picture?.width ?? 1) * Screen.devicePixelRatio / Math.max(1, standIn.width)
        property color card: standIn.component.color
        property color glowColor: standIn.component.glowColor
        property var label: label
        property size labelSize: Qt.size(label.width, label.height)
        property real labelShown: label.shown ? 1 : 0
    }

    // Its icon, and its name under it: laid out in window pixels. Only a picture of their shape, for the shader, which puts it
    // in the middle and picks its colour. Seen too small, the name is left out, then the icon.
    Item {
        id: label
        // The component's size, in window pixels
        readonly property real seenWidth: standIn.width / standIn.windowPixel
        readonly property real seenHeight: standIn.height / standIn.windowPixel
        readonly property bool shown: seenWidth >= 34 && seenHeight >= 30
        readonly property bool named: seenWidth >= 60 && seenHeight >= 66 && name.text !== ""
        // Room round them for the soft edge the shader puts round their shape
        readonly property real margin: 5
        // Room under them for the sign that it's picture in picture
        readonly property real signSpace: sign.visible ? 10 + sign.height : 0
        width: (named ? Math.max(icon.width, name.width) : icon.width) + 2 * margin
        height: icon.height + (named ? 8 + name.height : 0) + signSpace + 2 * margin
        visible: false
        layer.enabled: true

        ComponentIcon {
            id: icon
            item: standIn.component.item
            width: 30
            height: 30
            anchors.horizontalCenter: parent.horizontalCenter
            y: label.margin
        }
        Text {
            id: name
            visible: label.named
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: icon.bottom
            anchors.topMargin: 8
            // Cut short when there's no room
            width: Math.min(implicitWidth, 0.86 * label.seenWidth)
            text: standIn.component.shownTitle
            elide: Text.ElideRight
            font.pixelSize: 16
            font.bold: true
        }
    }

    // The sign that it's picture in picture, in the space the label leaves for it: in the colours of the button that put it there
    Rectangle {
        id: sign
        visible: standIn.pip && label.named
        width: signText.width + 20
        height: signText.height + 8
        radius: height / 2
        color: Qt.rgba(1, 0.8, 0.54, 1)
        transformOrigin: Item.Center
        scale: standIn.windowPixel
        x: (standIn.width - width) / 2
        y: standIn.height / 2 + (label.height / 2 - label.margin - height / 2) * standIn.windowPixel - height / 2

        Text {
            id: signText
            anchors.centerIn: parent
            text: "Picture in picture"
            font.pixelSize: 12
            font.bold: true
            color: Qt.rgba(0.6, 0.28, 0.03, 1)
        }
    }
}
