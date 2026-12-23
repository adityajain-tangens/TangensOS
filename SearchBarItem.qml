import QtQuick
import QtQuick.Controls

// The bar at the bottom of the window: a text field to type in, with a menu of things to do right above it while it's being
// typed in. Enter asks the AI. Esc leaves it, keeping what was typed.
// It only says what was picked: Main.qml has the workspace do it.
Column {
    id: bar

    // The things to do, one for each button (Workspace.qml addActions)
    required property var actions
    // Shown while it's empty
    property string hint
    // True while it's being typed in
    readonly property bool typing: field.activeFocus
    // Sent when a button is clicked or Enter is pressed, with its action and what's been typed so far
    signal picked(var action, string text)

    // Empties it and leaves it, once what was picked is done
    function finish() {
        field.text = ""
        field.focus = false
    }

    spacing: 8

    ButtonsMenuItem {
        visible: bar.typing
        anchors.horizontalCenter: parent.horizontalCenter
        buttons: bar.actions
        onClicked: (index) => bar.picked(bar.actions[index], field.text)
    }

    TextField {
        id: field
        anchors.horizontalCenter: parent.horizontalCenter
        width: 480
        placeholderText: bar.hint
        onAccepted: bar.picked(bar.actions.find(action => action.asks), text)
        Keys.onEscapePressed: focus = false
    }
}
