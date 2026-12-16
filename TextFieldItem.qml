import QtQuick
import QtQuick.Controls

// A text field to type in. Works inside a component or anywhere else. Its formatting buttons are on a maximized
// component's tab (MaximizedViewItem), which formats the text through `editor`.
Item {
    id: textField

    // Where the text is typed, for buttons kept outside it
    readonly property TextArea editor: area

    // What's typed in it, as rich text with its formatting
    property alias text: area.text
    // How far it's scrolled
    readonly property point scroll: Qt.point(scroller.contentX, scroller.contentY)
    // Scrolls to this point once the text has been laid out
    function scrollTo(point) {
        Qt.callLater(() => {
            scroller.contentX = point.x
            scroller.contentY = point.y
        })
    }

    // What to ask the AI about when it's right-clicked (ComponentFrame): the selected text, if any,
    // and all the text that can be seen around it
    function askContext(point, done) {
        done({ selected: area.selectedText, around: area.getText(area.positionAt(0, 0), area.positionAt(area.width, area.height)) })
    }

    // Where the text goes. It scrolls when there's more than fits.
    Flickable {
        id: scroller
        anchors.fill: parent
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: ScrollBar {}

        TextArea.flickable: TextArea {
            id: area
            textFormat: TextEdit.RichText
            // Keep the selection while a font list is open, so the choice applies to it
            persistentSelection: true
            wrapMode: TextEdit.Wrap
            placeholderText: "Type here…"

            // A click to the left of a line, where its checkbox is, ticks or unticks it
            onReleased: (event) => {
                const position = positionAt(event.x, event.y)
                if (event.x < positionToRectangle(position).x - 4)
                    TextFormatter.flipCheckbox(textDocument, position)
            }
        }
    }
}