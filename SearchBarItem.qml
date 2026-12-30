pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Effects

// The bar at the bottom of the window, like the prototype's (ai-bar.js): a rounded field to type in, with a send button, and
// at its right a plus button and an apps button. While it's being typed in, it grows into a panel round all of them, with a
// row of things to do above the field. Enter, or the send button, asks the AI. Esc leaves it, keeping what was typed.
// It only says what was picked: Main.qml has the workspace do it.
Item {
    id: bar

    // What's behind the bar, for the glass of its two buttons to bend (GlassButton)
    property Item backdrop: null
    // The things to do (Workspace.qml addActions)
    required property var actions
    // Gives the same for each window open on this Mac now, then each other app (Workspace.qml appAction())
    required property var appActions
    // Gives the same for each component that matches what's typed (Workspace.qml findComponents())
    required property var findComponents
    // Shown while it's empty
    property string hint
    // True while it's being typed in
    readonly property bool typing: field.activeFocus
    onTypingChanged: if (!typing) way = ""
    // What the row above the field has: the components found, then what can be made from what's typed (""); everything that
    // can be made ("make", the plus button); or the open windows and the other apps ("apps", the apps button), of those only the
    // ones that match what's typed
    property string way: ""
    readonly property var found: way === "" ? findComponents(field.text) : []
    readonly property var apps: way === "apps" ? appActions() : []
    readonly property var row: way === "apps" ? apps.filter(action => (action.title + " " + action.app).toLowerCase().includes(field.text.trim().toLowerCase()))
                                              : found.concat(actions.filter(action => action.item !== "AppSnapshotItem" && (way === "make" || "start" in action)))
    // One of the two buttons clicked: shows its row, or closes if it's shown already
    function toggle(which) {
        if (way === which) {
            field.focus = false
            return
        }
        way = which
        field.forceActiveFocus()
    }
    // Sent when something is picked, with its action and what's been typed so far
    signal picked(var action, string text)

    // Empties it and leaves it, once what was picked is done
    function finish() {
        field.text = ""
        field.focus = false
    }
    // Enter, or the send button: asks the AI, or while choosing an app, picks the first one. With nothing typed, it's only
    // typed in.
    function send() {
        if (field.text.trim() === "")
            field.forceActiveFocus()
        else if (way === "apps" && row.length > 0)
            picked(row[0], field.text)
        else if (way !== "apps")
            picked(actions.find(action => action.asks), field.text)
    }

    // How far it has grown into the panel, 0 to 1
    property real grown: typing ? 1 : 0
    Behavior on grown { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }

    // The field and the two buttons. The panel reaches past them.
    width: fieldBox.width + 20 + buttons.width
    height: 40

    // The panel. It takes the clicks and wheel turns on it, so they don't reach what's behind.
    Rectangle {
        id: panel
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.margins: -10
        height: parent.height + 20 + 100 * bar.grown
        radius: 28
        color: "white"
        opacity: bar.grown
        visible: bar.grown > 0

        RectangularShadow {
            anchors.fill: parent
            z: -1
            radius: parent.radius
            offset.y: 6
            blur: 30
            color: "#30000000"
        }
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.AllButtons
            onWheel: {}
        }

        // The things to do: each a round icon with its name under it. The one Enter does is highlighted. An open window has
        // its app's icon instead. It scrolls sideways when there's more than fits.
        ListView {
            id: list
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.margins: 10
            y: 14
            height: 84
            orientation: ListView.Horizontal
            boundsBehavior: Flickable.StopAtBounds
            clip: true
            model: bar.row

            delegate: AbstractButton {
                id: button
                required property var modelData
                required property int index
                readonly property bool chosen: (bar.way === "apps" ? index === 0 : modelData.asks ?? false) && field.text.trim() !== ""

                width: 94
                height: list.height
                // Clicking it leaves the focus in the field
                focusPolicy: Qt.NoFocus
                onClicked: bar.picked(modelData, field.text)

                // Between the components found and what can be made
                Rectangle {
                    visible: button.index > 0 && button.index === bar.found.length
                    width: 1
                    height: 64
                    color: "#dddfe3"
                }
                Rectangle {
                    id: circle
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: 48
                    height: 48
                    radius: button.modelData.picture ? 14 : 24
                    color: button.down ? "#4c52d7" : button.hovered ? "#c1c5fd" : button.chosen ? "#d8dbfd" : "white"

                    ComponentIcon {
                        anchors.centerIn: parent
                        width: 21
                        height: 21
                        visible: !button.modelData.picture
                        item: button.modelData.asks ? "ask" : button.modelData.item
                        color: button.down ? "white" : button.hovered || button.chosen ? "#4c52d7" : "#1d1d1f"
                    }
                    // No bigger than it is: a site's can be small
                    Image {
                        anchors.centerIn: parent
                        width: Math.min(44, implicitWidth)
                        height: width
                        source: button.modelData.picture ?? ""
                        mipmap: true
                    }
                }
                Text {
                    anchors.top: circle.bottom
                    anchors.topMargin: 6
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: 86
                    horizontalAlignment: Text.AlignHCenter
                    text: button.modelData.title
                    textFormat: Text.PlainText
                    wrapMode: Text.Wrap
                    maximumLineCount: 2
                    elide: Text.ElideRight
                    color: "#1d1d1f"
                    font.pixelSize: 12
                }
            }

            Text {
                anchors.centerIn: parent
                visible: list.count === 0
                text: "No apps found"
                color: "#6e6e73"
                font.pixelSize: 12
            }
        }
    }

    // The field, wider while it's typed in, as far as the window has room beside undo and redo
    Rectangle {
        id: fieldBox
        width: Math.min(376 + 224 * bar.grown, bar.parent.width - 2 * 134 - 20 - buttons.width)
        height: parent.height
        radius: height / 2
        color: bar.typing ? "#f2f2f4" : "white"
        border.color: bar.typing ? "#f2f2f4" : "#dddfe3"

        TextField {
            id: field
            anchors.left: parent.left
            anchors.right: sendButton.left
            anchors.leftMargin: 12
            anchors.verticalCenter: parent.verticalCenter
            // The box is the background
            background: null
            color: "#1d1d1f"
            placeholderText: bar.hint
            placeholderTextColor: "#6e6e73"
            font.pixelSize: 14
            // Typed in, the row is again what can be made from that, or the apps that match
            onTextEdited: if (bar.way !== "apps") bar.way = ""
            onAccepted: bar.send()
            Keys.onEscapePressed: focus = false
        }
        AbstractButton {
            id: sendButton
            anchors.right: parent.right
            anchors.rightMargin: 5
            anchors.verticalCenter: parent.verticalCenter
            width: 30
            height: 30
            focusPolicy: Qt.NoFocus
            onClicked: bar.send()

            Rectangle {
                anchors.fill: parent
                radius: width / 2
                color: sendButton.down || sendButton.hovered ? "#3b41c6" : "#4c52d7"
            }
            ComponentIcon {
                anchors.centerIn: parent
                width: 16
                height: 16
                item: "send"
                color: "white"
            }
        }
    }

    // What's in the two glass buttons: an indigo icon on a pale lavender circle, like undo's (UndoIcon)
    component ButtonIcon: GlassContent {
        id: icon
        property alias item: drawing.item
        property bool hovered: false
        function orbHovered(hovered: bool) { icon.hovered = hovered }
        property bool pressed: false
        function orbPressed(pressed: bool) { icon.pressed = pressed }

        Rectangle {
            anchors.fill: parent
            radius: width / 2
            color: icon.pressed ? "#5056d8" : icon.hovered ? "#d0d3fa" : "#e4e6ff"
        }
        ComponentIcon {
            id: drawing
            anchors.centerIn: parent
            width: 22
            height: 22
            color: icon.pressed ? "white" : "#5056d8"
        }
    }

    Row {
        id: buttons
        // What's behind them: the window, and the panel while it's there
        readonly property var behind: [bar.backdrop, panel.visible ? panel : null].filter(item => item !== null)
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        spacing: 12

        GlassButton {
            id: plusButton
            backdrop: buttons.behind
            onClicked: bar.toggle("make")
            ButtonIcon { item: "plus" }
        }
        GlassButton {
            backdrop: buttons.behind.length > 0 ? [...buttons.behind, plusButton] : []
            onClicked: bar.toggle("apps")
            ButtonIcon { item: "apps" }
        }
    }
}
