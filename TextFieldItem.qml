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

    // Once it has its saved text (ComponentFrame), images in it that are still only on the web are kept too
    Component.onCompleted: Qt.callLater(() => NoteImages.keepCopies(area.textDocument))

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
    // The keys for undo or redo were pressed: they work on the whole app's steps, not just this text (UndoHistory.h)
    signal undoWanted(bool redo)
    // Puts back the text it had, by an undo or a redo, with the text cursor where it changed
    function putBack(text) {
        const was = area.getText(0, area.length), cursor = area.cursorPosition, scrolled = scroller.contentY
        area.text = text
        const now = area.getText(0, area.length), shortest = Math.min(was.length, now.length)
        let same = 0
        while (same < shortest && was[was.length - 1 - same] === now[now.length - 1 - same])
            ++same
        area.cursorPosition = was === now ? cursor : now.length - same
        // As it was scrolled, or only as far from there as it takes to see the cursor
        const line = area.cursorRectangle
        scroller.contentY = Math.max(line.y + line.height + endPadding - scroller.height, Math.min(scrolled, line.y - endPadding))
    }

    // An image is dragged over it, at this point: the text cursor shows where it would go. dragLeft() when it's gone.
    function dragOver(point) {
        const spot = area.mapFromItem(textField, point)
        area.cursorPosition = area.positionAt(spot.x, spot.y)
        area.cursorVisible = true
    }
    function dragLeft() {
        area.cursorVisible = area.activeFocus
    }
    // They're dropped there (ComponentFrame)
    function dropImages(addresses) {
        for (const address of addresses)
            NoteImages.add(area.textDocument, area.cursorPosition, address)
        dragLeft()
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
            Keys.onPressed: (event) => {
                event.accepted = event.matches(StandardKey.Undo) || event.matches(StandardKey.Redo)
                if (event.accepted)
                    textField.undoWanted(event.matches(StandardKey.Redo))
            }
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

            // The images in the text (NoteImages.h). Clicked, one is selected, so it can also be deleted, copied or cut.
            readonly property var images: { area.revision; return NoteImages.images(area.textDocument) }
            // The one that's selected, on its own
            readonly property var picked: area.selectionEnd !== area.selectionStart + 1 ? undefined
                                          : images.find(image => image.position === area.selectionStart)

            function moveImage(position, to) {
                const now = NoteImages.move(area.textDocument, position, to)
                area.select(now, now + 1)
            }

            // Over each image: pressing it selects it, and dragging it moves it to where the text cursor shows, in a table
            // cell too. A faint copy goes with the pointer.
            Repeater {
                model: area.images
                MouseArea {
                    id: imageArea
                    required property var modelData
                    property point pressedAt
                    property bool moving: false
                    x: area.leftPadding + modelData.rect.x
                    y: area.topPadding + modelData.rect.y
                    width: modelData.rect.width
                    height: modelData.rect.height
                    preventStealing: true
                    cursorShape: moving ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                    onPressed: (mouse) => {
                        pressedAt = Qt.point(mouse.x, mouse.y)
                        area.forceActiveFocus()
                        area.select(modelData.position, modelData.position + 1)
                    }
                    onPositionChanged: (mouse) => {
                        if (!moving && Math.hypot(mouse.x - pressedAt.x, mouse.y - pressedAt.y) < 6)
                            return
                        moving = true
                        ghost.x = mouse.x - pressedAt.x
                        ghost.y = mouse.y - pressedAt.y
                        textField.dragOver(mapToItem(textField, mouse.x, mouse.y))
                    }
                    onReleased: {
                        if (!moving)
                            return
                        moving = false
                        // Later, as this is made again once the text changes
                        Qt.callLater(area.moveImage, modelData.position, area.cursorPosition)
                    }
                    onCanceled: moving = false

                    Image {
                        id: ghost
                        visible: imageArea.moving
                        source: visible ? imageArea.modelData.source : ""
                        width: parent.width
                        height: parent.height
                        opacity: 0.5
                    }
                }
            }

            // Around the selected image: a border, and a dot on its corner that resizes it. Not one for each image, as those
            // are made again each time the text changes, which resizing does.
            Rectangle {
                visible: area.picked !== undefined
                x: area.leftPadding + (area.picked?.rect.x ?? 0)
                y: area.topPadding + (area.picked?.rect.y ?? 0)
                width: area.picked?.rect.width ?? 0
                height: area.picked?.rect.height ?? 0
                color: "transparent"
                border.color: area.palette.highlight
                border.width: 2

                Rectangle {
                    // Kept in view when the image goes past the edge
                    x: Math.min(parent.width, area.width - parent.x - 8) - width / 2
                    y: parent.height - height / 2
                    width: 14
                    height: 14
                    radius: 7
                    color: area.palette.highlight
                    border.color: "white"
                    border.width: 2

                    MouseArea {
                        property real startX
                        property real startWidth
                        property bool resized
                        anchors.fill: parent
                        anchors.margins: -5
                        preventStealing: true
                        cursorShape: Qt.SizeFDiagCursor
                        onPressed: (mouse) => {
                            startX = mapToItem(area, mouse.x, 0).x
                            startWidth = area.picked.rect.width
                            resized = false
                        }
                        onPositionChanged: (mouse) => {
                            if (area.picked === undefined)
                                return
                            NoteImages.resize(area.textDocument, area.picked.position,
                                              startWidth + mapToItem(area, mouse.x, 0).x - startX, resized)
                            resized = true
                        }
                    }
                }
            }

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