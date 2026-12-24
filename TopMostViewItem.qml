import QtQuick

// The UI in front of everything, even MaximizedViewItem: it fills the window and is always usable.
// Where it has nothing, clicks go through to what's underneath.
Item {
    id: topMost

    // Whether there's anything to undo and to redo: the button is disabled when there isn't. The app keeps no undo
    // history yet, so they stay false; whatever keeps it sets them (Main.qml).
    property bool canUndo: false
    property bool canRedo: false
    // What's behind the buttons, for their glass to bend (GlassButton)
    property Item backdrop: null
    signal undoClicked()
    signal redoClicked()

    // Undo and redo, at the bottom right of the window (the bottom left is the lens's, LensItem.qml)
    Row {
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.margins: 20
        spacing: 10

        GlassButton {
            id: undo
            backdrop: [topMost.backdrop]
            disabled: !topMost.canUndo
            onClicked: topMost.undoClicked()

            UndoIcon {}
        }
        GlassButton {
            backdrop: topMost.backdrop ? [topMost.backdrop, undo] : []
            disabled: !topMost.canRedo
            onClicked: topMost.redoClicked()

            UndoIcon { redo: true }
        }
    }
}
