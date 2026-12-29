import QtQuick
import QtQuick.Controls
import QtQuick.Shapes

// A text field to type in. Works inside a component or anywhere else. Its formatting buttons are on a maximized
// component's tab (MaximizedViewItem), which formats the text through `editor`.
Item {
    id: textField

    // Where the text is typed, for buttons kept outside it
    readonly property TextArea editor: area
    // True while it's maximized (ComponentFrame): its text then has less space around it
    property bool maximized: false
    // The space between the text and its edges: left and right, top and bottom
    readonly property real sidePadding: maximized ? 16 : 50
    readonly property real endPadding: maximized ? 14 : 50

    // The colour behind the text. Our checkboxes cover Qt's own with it.
    property color backgroundColor: "white"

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

    // A link was clicked: its page opens next to this (Main.qml), which hands over the web view to open it in
    signal openBeside(var request)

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
            onLinkActivated: (link) => textField.openBeside({ openIn: (page) => page.url = link })
            // Space between the text and the component's edges, less when maximized. Inside the scrolling, so the text
            // scrolls through it.
            // Each side: the macOS style sets them itself, which would win over `padding`.
            leftPadding: textField.sidePadding
            rightPadding: textField.sidePadding
            topPadding: textField.endPadding
            bottomPadding: textField.endPadding

            // Counts up whenever the text or its layout changes, so the checkboxes below move with it
            property int revision: 0
            onTextChanged: revision++
            onWidthChanged: revision++
            onContentHeightChanged: revision++

            // Our own checkboxes, over Qt's, which is a box with a cross in it when ticked and can't be changed: a
            // rounded box with a tick in it when ticked, drawn like the tab's icons and as big as the line's text.
            // Each first covers Qt's with the colour behind the text. Tapping one ticks or unticks it.
            Repeater {
                model: { area.revision; return TextFormatter.checkboxes(area.textDocument) }
                // Over Qt's box, a pixel past it each side so none of it shows. The document is drawn inside the padding.
                Item {
                    id: checkbox
                    required property var modelData
                    x: area.leftPadding + modelData.cover.x - 1
                    y: area.topPadding + modelData.cover.y - 1
                    width: modelData.cover.width + 2
                    height: modelData.cover.height + 2

                    Rectangle {
                        anchors.fill: parent
                        color: textField.backgroundColor
                    }
                    // Drawn in a 16-pixel square, scaled to the text's size, its lines too
                    Shape {
                        x: area.leftPadding + checkbox.modelData.center.x - checkbox.x - width / 2
                        y: area.topPadding + checkbox.modelData.center.y - checkbox.y - height / 2
                        width: 16
                        height: 16
                        // A ticked one a little smaller, around the same middle
                        scale: checkbox.modelData.size * (checkbox.modelData.checked ? 0.52 : 0.6) / 16
                        preferredRendererType: Shape.CurveRenderer
                        ShapePath {
                            strokeColor: area.color
                            strokeWidth: 1.5
                            fillColor: "transparent"
                            capStyle: ShapePath.RoundCap
                            joinStyle: ShapePath.RoundJoin
                            PathSvg {
                                path: "M 4 1.5 L 12 1.5 A 2.5 2.5 0 0 1 14.5 4 L 14.5 12 A 2.5 2.5 0 0 1 12 14.5 L 4 14.5"
                                    + " A 2.5 2.5 0 0 1 1.5 12 L 1.5 4 A 2.5 2.5 0 0 1 4 1.5 Z"
                                    + (checkbox.modelData.checked ? " M 4.8 8.2 L 7.1 10.6 L 11.2 5.6" : "")
                            }
                        }
                    }

                    TapHandler {
                        onTapped: TextFormatter.flipCheckbox(area.textDocument, checkbox.modelData.start)
                    }
                }
            }
        }
    }
}