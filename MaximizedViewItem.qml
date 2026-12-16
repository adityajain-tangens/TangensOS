pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Shapes

// Shows components big and usable, in front of the workspace and OverlayView.
// show() moves a component's frame itself in here, out of the workspace, and grows it from where it was.
// The workspace behind flies in with the first one, as if the camera went to it (like the prototype): its place on the
// workspace grows and slides exactly as it does here, so the two stay together and the others move out of the way.
// The other components are shown small around them (MaximizedComponentsViewItem). Tapping one of those shows
// it here too. They're laid out in rows of two, the last one in the middle when there's an odd number,
// placed like on the workspace: higher ones in higher rows, left ones on the left,
// as big as fits in 80% of the window's width and 90% of its height, each keeping its shape.
// Their corners resize them, like on the workspace. Above each, at the right, a glass X button
// shrinks them back, like clicking outside them (it doesn't delete anything).
// Clicking outside them shrinks them all back to their places and hands them back to the workspace, while the
// workspace flies back out to where it was. Being the
// same frames, they keep everything done to them, like a note's edits or the page a web view is on.
// One resized here takes its new shape in its place on the workspace, keeping about the same size.
Item {
    id: view

    // The workspace the components come from and go back to
    required property Workspace workspace
    // The components shown here, in the order they were shown
    property list<ComponentFrame> frames
    // The ones that were resized here
    property list<ComponentFrame> resizedFrames
    // True while they shrink back
    property bool shrinking: false
    // The workspace's view before the first one was shown here: its zoom, and how far it was scrolled.
    // It flies back there when they shrink back.
    property real viewZoom: 1
    property point viewScroll
    // True from when the first one has finished growing until they start shrinking back. Showing more of them
    // meanwhile doesn't change it. The lens (LensItem.qml) is there while it's true.
    property bool arrived: false
    // A place near the window's edges where the pointer doesn't bring the edge thumbnails out: the lens
    property rect quietArea

    // The shape (width divided by height) of each shown component, in the same order as frames
    property list<real> aspects

    // The space left above each one for its tab, with its X button (MaximizedSize.qml)
    readonly property real closeSpace: MaximizedSize.closeSpace

    // Where each shown component sits once grown, in the same order as frames: in rows of two, the last one
    // in the middle when there's an odd number. All rows are as tall as each other, as tall as fits the share of
    // the window's width and height set in MaximizedSize.qml, with 20 pixels between them, counting the space for the
    // X button above each one (closeSpace). Each keeps its shape: everything in a component is shrunk as one
    // (ComponentFrame), so it only grows, nothing in it is laid out again.
    readonly property list<rect> layout: {
        const gap = 20
        const rows = []
        for (let i = 0; i < aspects.length; i += 2)
            rows.push(aspects.slice(i, i + 2))
        const sum = (row) => row.reduce((a, b) => a + b, 0)
        let rowHeight = (height * MaximizedSize.heightShare - gap * (rows.length - 1)) / rows.length - closeSpace
        for (const row of rows)
            rowHeight = Math.min(rowHeight, (width * MaximizedSize.widthShare - gap * (row.length - 1)) / sum(row))
        const top = (height - (closeSpace + rowHeight) * rows.length - gap * (rows.length - 1)) / 2
        const rects = []
        rows.forEach((row, r) => {
            const rowWidth = rowHeight * sum(row) + gap * (row.length - 1)
            let x = (width - rowWidth) / 2
            for (const aspect of row) {
                // On whole pixels, so what's inside isn't drawn between them and blurred
                rects.push(Qt.rect(Math.round(x), Math.round(top + r * (closeSpace + rowHeight + gap) + closeSpace),
                                   Math.round(rowHeight * aspect), Math.round(rowHeight)))
                x += rowHeight * aspect + gap
            }
        })
        return rects
    }

    // Shows this component here too, growing from `from` in this item's coordinates:
    // its thumbnail, or where it's drawn on the workspace when not given
    function show(component, from) {
        if (shrinking)
            return
        from = from ?? workspace.areaIn(component, view)
        component.maximized = true
        component.parent = view
        component.x = from.x
        component.y = from.y
        component.width = from.width
        component.height = from.height
        // Placed like on the workspace: the higher ones in the higher rows, and in each row, left to right
        const middle = (f) => Qt.point(f.area.x + f.area.width / 2, f.area.y + f.area.height / 2)
        const byHeight = frames.concat([component]).sort((a, b) => middle(a).y - middle(b).y)
        const ordered = []
        for (let i = 0; i < byHeight.length; i += 2)
            ordered.push(...byHeight.slice(i, i + 2).sort((a, b) => middle(a).x - middle(b).x))
        // Each keeps the shape it has now: the ones already shown even if resized, the new one its shape on the workspace
        aspects = ordered.map(f => f.aspect)
        frames = ordered
        // The first one: the workspace flies in with it, its place there ending up exactly where it's shown here
        if (frames.length === 1) {
            viewZoom = workspace.zoom
            viewScroll = Qt.point(workspace.contentX, workspace.contentY)
            const to = layout[0]
            workspace.fitRect(component.area, to.width / component.area.width,
                              Qt.point(to.x + to.width / 2, to.y + to.height / 2))
        }
        glideTo(layout)
    }

    // Gives a shown component this shape (width divided by height), here and back on the workspace. An item asks for the
    // shape of what's inside it (AppSnapshotItem, its picture's); its margins are shrunk with it, so that's
    // close enough to the whole component's.
    function reshape(frame, aspect) {
        const changed = Array.from(aspects)
        changed[frames.indexOf(frame)] = aspect
        aspects = changed
        if (!resizedFrames.includes(frame))
            resizedFrames.push(frame)
        glideTo(layout)
    }

    function hide() {
        if (frames.length === 0 || shrinking)
            return
        shrinking = true
        arrived = false
        for (const frame of resizedFrames)
            workspace.reshape(frame, frame.aspect)
        // The workspace flies back out to its view from before, and each one shrinks to where it's drawn there
        const zoom = viewZoom, scroll = viewScroll
        const drawn = (r) => Qt.rect(r.x * zoom - scroll.x, r.y * zoom - scroll.y, r.width * zoom, r.height * zoom)
        const first = drawn(frames[0].area)
        workspace.fitRect(frames[0].area, zoom, Qt.point(first.x + first.width / 2, first.y + first.height / 2))
        glideTo(frames.map(f => drawn(f.area)))
    }

    // Moves and sizes each shown component to the rectangle at the same place in `rects`,
    // animated, from wherever it is now
    property list<rect> glideStarts
    property list<rect> glideEnds
    property real glided: 0
    function glideTo(rects) {
        glide.stop()
        glideStarts = frames.map(f => Qt.rect(f.x, f.y, f.width, f.height))
        glideEnds = rects
        // Growing (not shrinking back): how many screen pixels each workspace pixel of each one will take once it's
        // there, for a picture's corners to ease over to the maximized ones as it nears that size (ComponentFrame radius)
        if (!shrinking)
            frames.forEach((frame, i) => frame.grownScale = Math.sqrt(rects[i].width * rects[i].height
                / Math.max(1, frame.area.width * frame.area.height)))
        glide.start()
    }
    onGlidedChanged: {
        frames.forEach((frame, i) => {
            const from = glideStarts[i], to = glideEnds[i]
            frame.x = from.x + (to.x - from.x) * glided
            frame.y = from.y + (to.y - from.y) * glided
            frame.width = from.width + (to.width - from.width) * glided
            frame.height = from.height + (to.height - from.height) * glided
        })
    }

    NumberAnimation {
        id: glide
        target: view
        property: "glided"
        from: 0
        to: 1
        // As long as the workspace's glide (Workspace.qml fitGlide), and eased the same way, so they move as one
        duration: 300
        easing.type: Easing.OutCubic

        onFinished: {
            if (view.shrinking) {
                // Back in their places: the workspace has them again
                for (const frame of view.frames)
                    view.workspace.takeBack(frame)
                view.frames = []
                view.resizedFrames = []
                view.shrinking = false
            } else {
                view.arrived = true
                // Grown: follow the window's size from now on
                view.frames.forEach((frame, i) => {
                    frame.x = Qt.binding(() => view.layout[i].x)
                    frame.y = Qt.binding(() => view.layout[i].y)
                    frame.width = Qt.binding(() => view.layout[i].width)
                    frame.height = Qt.binding(() => view.layout[i].height)
                })
            }
        }
    }

    // A button on the tab: just its icon, no box around it, drawn as lines in a 16-pixel square in its middle so the
    // icons all line up and look alike. `kind` is "back", "forward" or "reload". Greyed out when it can't be used,
    // dimmed while pressed. A TapHandler rather than a Button, which would take the hovering from the glass under it.
    component NavigationIcon: Item {
        id: icon
        property string kind
        signal clicked()
        width: 28
        opacity: iconTap.pressed ? 0.5 : 1

        Shape {
            anchors.centerIn: parent
            width: 16
            height: 16
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                strokeColor: icon.enabled ? "#1d1d1f" : "#b0b0b5"
                strokeWidth: 2
                fillColor: "transparent"
                capStyle: ShapePath.RoundCap
                joinStyle: ShapePath.RoundJoin
                // Back and forward: a chevron. Reload: most of a circle, going round clockwise to an arrowhead at the top.
                PathSvg {
                    path: icon.kind === "back" ? "M 11 2 L 5 8 L 11 14"
                        : icon.kind === "forward" ? "M 5 2 L 11 8 L 5 14"
                        : "M 13.2 6 A 6 6 0 1 1 8 3 M 5.5 0.5 L 8 3 L 5.5 5.5"
                }
            }
        }

        TapHandler {
            id: iconTap
            onTapped: icon.clicked()
        }
    }

    // A text formatting button on the tab, like NavigationIcon but a letter or symbol: "B", "I", "•" and so on,
    // or lines drawn in a 16-pixel square like NavigationIcon's when it has a `path` (an SVG path) instead.
    // A faint square behind it while `checked`, for formatting the selected text already has, or the kind of list
    // its line is in.
    component FormatIcon: Item {
        id: format
        property alias text: label.text
        property string path
        property bool bold: false
        property bool italic: false
        property bool underline: false
        property bool checked: false
        signal clicked()
        // Narrower than NavigationIcon, so they sit close together
        width: 20
        opacity: formatTap.pressed ? 0.5 : 1

        Rectangle {
            anchors.centerIn: parent
            width: 24
            height: 24
            radius: 6
            color: "#1d1d1f"
            opacity: format.checked ? 0.12 : 0
        }
        Text {
            id: label
            anchors.centerIn: parent
            font.pixelSize: 17
            font.bold: format.bold
            font.italic: format.italic
            font.underline: format.underline
            color: "#1d1d1f"
        }
        Shape {
            visible: format.path !== ""
            anchors.centerIn: parent
            width: 16
            height: 16
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                strokeColor: "#1d1d1f"
                strokeWidth: 1.5
                fillColor: "transparent"
                capStyle: ShapePath.RoundCap
                joinStyle: ShapePath.RoundJoin
                PathSvg { path: format.path }
            }
        }

        TapHandler {
            id: formatTap
            onTapped: format.clicked()
        }
    }

    // The font and size lists on the tab: no box, no hovering of their own (it'd take it from the glass under them),
    // never taking focus so the text keeps its selection. As tall as the other buttons, so the colour that goes
    // to the hovered one is the same height on each.
    component FormatList: ComboBox {
        flat: true
        hoverEnabled: false
        focusPolicy: Qt.NoFocus
        background: null
        // No padding above and below, so letters like g and y aren't cut off at the bottom: without its background
        // the style pads 5 pixels each side, leaving less than the text's height (its text is clipped to its box)
        topPadding: 0
        bottomPadding: 0
        // Room on the right for the chevron
        rightPadding: indicator.width + 8
        font.pixelSize: 15
        // A downward chevron at the right, drawn like the web buttons' icons, saying it opens a list
        indicator: Shape {
            x: parent.width - width - 4
            anchors.verticalCenter: parent.verticalCenter
            width: 10
            height: 6
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                strokeColor: "#1d1d1f"
                strokeWidth: 1.5
                fillColor: "transparent"
                capStyle: ShapePath.RoundCap
                joinStyle: ShapePath.RoundJoin
                PathSvg { path: "M 1 1 L 5 5 L 9 1" }
            }
        }
        // As wide as what it shows, plus the chevron. Not its implicitWidth, which the macOS style keeps at 90 or more.
        width: implicitContentWidth + leftPadding + rightPadding
        // Its list as wide as its longest choice, with its padding and each choice's (10 each side, in the macOS
        // style's Popup and MenuItem), and never narrower than it
        FontMetrics {
            id: listMetrics
            font: parent.font
        }
        popup.width: Math.max(width, Math.max(0, ...model.map(choice => listMetrics.advanceWidth(String(choice))))
                                     + popup.leftPadding + popup.rightPadding + 20)
        // Its list opens just below it rather than over it, so a long one like the fonts doesn't go off the top of
        // the window. At most 300 pixels tall, scrolling past that, and kept 8 pixels inside the window.
        popup.y: height
        popup.height: Math.min(popup.implicitContentHeight + popup.topPadding + popup.bottomPadding, 300)
        popup.margins: 8
    }

    // For each shown component: the glass tab behind it, over it and the space above it, its tab at the top
    // left, its top level with the X button's. Behind the components, in front of the click catcher below.
    // Shown once they've grown.
    Repeater {
        model: view.frames
        ExpandedNavigationContainerItem {
            id: navigation
            required property ComponentFrame modelData
            z: -1
            x: modelData.x
            y: modelData.y - view.closeSpace
            width: modelData.width
            height: modelData.height + view.closeSpace
            topSpace: view.closeSpace
            barColor: modelData.tabColor
            opacity: !glide.running && !view.shrinking ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: 150 } }
            visible: opacity > 0

            // Its web page, when it's a web view: then its back, forward and reload buttons and its address field are
            // on the tab, each on its own so the tab's colour can go to each, and its own bar is hidden until it
            // starts shrinking back. They don't react to hovering themselves: they'd take it from the glass under them.
            readonly property Item web: modelData.item === "WebViewItem" ? modelData.loadedItem : null
            Binding {
                target: navigation.web
                property: "showBar"
                value: false
                when: navigation.web !== null && !view.shrinking
            }

            // Its text editor, when it's a note: then its formatting buttons are on the tab the same way (it has no
            // bar of its own)
            readonly property Item note: modelData.item === "TextFieldItem" ? modelData.loadedItem : null
            readonly property TextArea editor: note?.editor ?? null
            // What kind of list the line the selection starts on is in ("bullets", "numbers", "checkboxes" or ""), so
            // its button is lit up. Again whenever the text changes (the editor's revision) or the cursor moves.
            readonly property string listKind: {
                if (!editor)
                    return ""
                editor.revision
                editor.cursorPosition
                return TextFormatter.listKind(editor.textDocument, editor.selectionStart)
            }

            // Its name, the way the workspace calls it. Cut short with "…" rather than reaching the X button
            // (or the web buttons and address field, for a web page, or the formatting buttons, for a note).
            Text {
                id: name
                width: Math.min(implicitWidth, navigation.web || navigation.note ? 240 : navigation.width - 2 * view.closeSpace)
                text: view.workspace.componentTitle(navigation.modelData)
                elide: Text.ElideRight
                font.pixelSize: 18
                font.bold: true
                color: "#1d1d1f"
            }
            NavigationIcon {
                id: back
                visible: navigation.web !== null
                height: name.height
                kind: "back"
                enabled: navigation.web?.page.canGoBack ?? false
                onClicked: navigation.web.page.goBack()
            }
            NavigationIcon {
                id: forward
                visible: navigation.web !== null
                height: name.height
                kind: "forward"
                enabled: navigation.web?.page.canGoForward ?? false
                onClicked: navigation.web.page.goForward()
            }
            NavigationIcon {
                id: reload
                visible: navigation.web !== null
                height: name.height
                kind: "reload"
                onClicked: navigation.web.page.reload()
            }
            // Just the address, no box around it. As wide as is left before the X button, up to 360 pixels, never under 100.
            // Unless it's being typed in, it shows the start of the address, ending in "…" when it doesn't fit: its own
            // text is hidden then, and a Text that cuts it short is shown instead.
            TextField {
                id: address
                visible: navigation.web !== null
                // Its own height, so its text isn't cut off, centred on the name's line
                anchors.verticalCenter: name.verticalCenter
                width: Math.max(100, Math.min(360, navigation.width - view.closeSpace - 2 * navigation.glass.tabPadding
                                              - name.width - back.width - forward.width - reload.width - 4 * 8))
                background: null
                // Each side too: the macOS style sets them itself, which would win over `padding`
                padding: 0
                leftPadding: 0
                rightPadding: 0
                topPadding: 0
                bottomPadding: 0
                verticalAlignment: TextInput.AlignVCenter
                font.pixelSize: 17
                color: activeFocus ? "#6e6e73" : "transparent"
                clip: true
                text: navigation.web?.page.url ?? ""
                selectByMouse: true
                hoverEnabled: false
                // Typing breaks its link to the page's address: when typing stops, it follows the page again.
                // While it's not being typed in, its cursor stays at the start, so it's scrolled to the start like the
                // Text shown over it, and a click puts the cursor on the character that was clicked.
                onActiveFocusChanged: if (!activeFocus) {
                    text = Qt.binding(() => navigation.web?.page.url ?? "")
                    cursorPosition = 0
                }
                onTextChanged: if (!activeFocus) cursorPosition = 0
                // Opens it, and stops typing, so it shows the start again
                onAccepted: {
                    navigation.web.go(text)
                    focus = false
                }

                // On the line the field draws its text on (its cursor's), so the two line up exactly
                Text {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    y: address.cursorRectangle.y
                    visible: !address.activeFocus
                    text: address.text
                    elide: Text.ElideRight
                    font: address.font
                    color: "#6e6e73"
                }
            }

            // The note's formatting buttons, the only ones it has
            FormatList {
                visible: navigation.note !== null
                height: name.height
                model: Qt.fontFamilies()
                displayText: navigation.editor?.cursorSelection.font.family ?? ""
                onActivated: (index) => {
                    navigation.editor.cursorSelection.font.family = model[index]
                    TextFormatter.matchMarkers(navigation.editor.textDocument, navigation.editor.selectionStart, navigation.editor.selectionEnd)
                    navigation.editor.forceActiveFocus()
                }
            }
            FormatList {
                visible: navigation.note !== null
                height: name.height
                model: [8, 9, 10, 11, 12, 13, 14, 16, 18, 20, 24, 28, 36, 48, 72]
                displayText: Math.round(navigation.editor?.cursorSelection.font.pointSize ?? 0)
                onActivated: (index) => {
                    navigation.editor.cursorSelection.font.pointSize = model[index]
                    TextFormatter.matchMarkers(navigation.editor.textDocument, navigation.editor.selectionStart, navigation.editor.selectionEnd)
                    navigation.editor.forceActiveFocus()
                }
            }
            // Between groups of buttons: the font lists, bold to underline, and the ones for whole lines
            ExpandedNavigationContainerItem.Gap { visible: navigation.note !== null }
            FormatIcon {
                visible: navigation.note !== null
                height: name.height
                text: "B"
                bold: true
                checked: navigation.editor?.cursorSelection.font.bold ?? false
                onClicked: navigation.editor.cursorSelection.font.bold = !checked
            }
            FormatIcon {
                visible: navigation.note !== null
                height: name.height
                text: "I"
                italic: true
                checked: navigation.editor?.cursorSelection.font.italic ?? false
                onClicked: navigation.editor.cursorSelection.font.italic = !checked
            }
            FormatIcon {
                visible: navigation.note !== null
                height: name.height
                text: "U"
                underline: true
                checked: navigation.editor?.cursorSelection.font.underline ?? false
                onClicked: navigation.editor.cursorSelection.font.underline = !checked
            }
            ExpandedNavigationContainerItem.Gap { visible: navigation.note !== null }
            // Lining up the selected lines on the left, in the middle or on the right: lit up for the way they already are
            FormatIcon {
                visible: navigation.note !== null
                height: name.height
                path: "M 2 3 L 14 3 M 2 6.3 L 10 6.3 M 2 9.7 L 14 9.7 M 2 13 L 10 13"
                checked: !((navigation.editor?.cursorSelection.alignment ?? 0) & (Qt.AlignHCenter | Qt.AlignRight))
                onClicked: navigation.editor.cursorSelection.alignment = Qt.AlignLeft
            }
            FormatIcon {
                visible: navigation.note !== null
                height: name.height
                path: "M 2 3 L 14 3 M 4 6.3 L 12 6.3 M 2 9.7 L 14 9.7 M 4 13 L 12 13"
                checked: ((navigation.editor?.cursorSelection.alignment ?? 0) & Qt.AlignHCenter) !== 0
                onClicked: navigation.editor.cursorSelection.alignment = Qt.AlignHCenter
            }
            FormatIcon {
                visible: navigation.note !== null
                height: name.height
                path: "M 2 3 L 14 3 M 6 6.3 L 14 6.3 M 2 9.7 L 14 9.7 M 6 13 L 14 13"
                checked: ((navigation.editor?.cursorSelection.alignment ?? 0) & Qt.AlignRight) !== 0
                onClicked: navigation.editor.cursorSelection.alignment = Qt.AlignRight
            }
            ExpandedNavigationContainerItem.Gap { visible: navigation.note !== null }
            FormatIcon {
                visible: navigation.note !== null
                height: name.height
                text: "•"
                checked: navigation.listKind === "bullets"
                onClicked: TextFormatter.toggleBullets(navigation.editor.textDocument, navigation.editor.selectionStart, navigation.editor.selectionEnd)
            }
            FormatIcon {
                visible: navigation.note !== null
                height: name.height
                text: "1."
                checked: navigation.listKind === "numbers"
                onClicked: TextFormatter.toggleNumbers(navigation.editor.textDocument, navigation.editor.selectionStart, navigation.editor.selectionEnd)
            }
            FormatIcon {
                visible: navigation.note !== null
                height: name.height
                // A rounded box with a tick in it
                checked: navigation.listKind === "checkboxes"
                path: "M 4 2 L 12 2 A 2 2 0 0 1 14 4 L 14 12 A 2 2 0 0 1 12 14 L 4 14 A 2 2 0 0 1 2 12 L 2 4 A 2 2 0 0 1 4 2 Z M 5 8.2 L 7.2 10.5 L 11 5.8"
                onClicked: TextFormatter.toggleCheckboxes(navigation.editor.textDocument, navigation.editor.selectionStart, navigation.editor.selectionEnd)
            }
        }
    }

    // For each shown component: resizing it by a corner.
    // A resized one's corner follows the pointer and the opposite one stays put, never smaller than on the
    // workspace's minimum, nor past the window's edges.
    // From then on it keeps where it was put, and no longer follows the window's size.
    Repeater {
        model: view.frames
        Item {
            id: watcher
            // In front of the click catcher below, so its X button can be clicked
            z: 1
            required property ComponentFrame modelData
            // Where it was when the current resize started
            property rect resizeStart

            // The X button: above its top right corner, 10 pixels clear of it. Shown once they've grown.
            GlassButton {
                x: watcher.modelData.x + watcher.modelData.width - width
                y: watcher.modelData.y - view.closeSpace
                opacity: !glide.running && !view.shrinking ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: 150 } }
                visible: opacity > 0
                onClicked: view.hide()

                CloseIcon {}
            }

            Connections {
                target: watcher.modelData
                function onReshapeWanted(aspect) {
                    if (!view.shrinking)
                        view.reshape(watcher.modelData, aspect)
                }
                // Put exactly there, like after a resize by its corner
                function onAreaWanted(area) {
                    if (view.shrinking)
                        return
                    glide.stop()
                    const frame = watcher.modelData
                    if (!view.resizedFrames.includes(frame))
                        view.resizedFrames.push(frame)
                    frame.x = area.x
                    frame.y = area.y
                    frame.width = area.width
                    frame.height = area.height
                }
                function onResizeStarted() {
                    glide.stop()
                    const frame = watcher.modelData
                    if (!view.resizedFrames.includes(frame))
                        view.resizedFrames.push(frame)
                    watcher.resizeStart = Qt.rect(frame.x, frame.y, frame.width, frame.height)
                }
                function onResizeMoved(atLeft, atTop, moved) {
                    const start = watcher.resizeStart
                    let left = start.x, top = start.y, right = start.x + start.width, bottom = start.y + start.height
                    if (atLeft)
                        left = Math.max(0, Math.min(left + moved.x, right - 114))
                    else
                        right = Math.min(view.width, Math.max(right + moved.x, left + 114))
                    // Not so high that its X button goes off the top
                    if (atTop)
                        top = Math.max(view.closeSpace, Math.min(top + moved.y, bottom - 72))
                    else
                        bottom = Math.min(view.height, Math.max(bottom + moved.y, top + 72))
                    const frame = watcher.modelData
                    frame.x = left
                    frame.y = top
                    frame.width = right - left
                    frame.height = bottom - top
                }
            }
        }
    }

    // The other components, small, around them. In front of them, as they can slide over their edges.
    // Turned off for now: while it's on, the X buttons' orbs don't follow the mouse. Set `on` to true to bring it back.
    MaximizedComponentsViewItem {
        readonly property bool on: false
        visible: on
        enabled: on
        anchors.fill: parent
        z: 1
        workspace: view.workspace
        frames: view.frames
        quietArea: view.quietArea
        // Only once they're done growing, and gone as soon as they start shrinking back. Hidden by opacity,
        // not visible, so it keeps following the pointer to tell when it's near the window's edges.
        opacity: !glide.running && !view.shrinking ? 1 : 0
        onTapped: (component, from) => view.show(component, from)
    }

    // Clicks anywhere outside them shrink them back, and nothing behind gets clicks or wheel turns meanwhile.
    // Behind everything else here.
    Item {
        z: -2
        anchors.fill: parent
        visible: view.frames.length > 0

        MouseArea {
            id: outside
            anchors.fill: parent
            onClicked: (mouse) => {
                // Clicks on them that they don't use themselves land here too, and so do clicks on their X buttons
                const onFrame = view.frames.some(f => {
                    const p = f.mapFromItem(outside, mouse.x, mouse.y)
                    return p.x >= 0 && p.x <= f.width && p.y >= -view.closeSpace && p.y <= f.height
                })
                if (!onFrame)
                    view.hide()
            }
            onWheel: (wheel) => {}
        }
    }
}
