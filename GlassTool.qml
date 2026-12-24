pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Dialogs
import QtQuick.Shapes

// A tool for tuning the look of GlassButton.qml and of the glass tab of ExpandedNavigationContainerItem.qml,
// one on each tab. Opens instead of Tangens when the app is started with --glass-tool. It starts from the
// settings saved in the file, shows them live, and can copy the settings as QML or write them back into the file.
ApplicationWindow {
    id: tool
    width: 1280
    height: 820
    visible: true
    title: "Glass tool"

    // The tab that's showing: 0 for the glass button, 1 for the navigation container
    readonly property int page: tabs.currentIndex
    // Undo and redo are for one tab at a time
    onPageChanged: {
        undoStack = []
        redoStack = []
    }
    // What the settings are read from and changed on
    readonly property GlassButton target: page === 0 ? glass : navigation.glass
    // The file they're saved to
    readonly property string fileName: page === 0 ? "GlassButton.qml" : "ExpandedNavigationContainerItem.qml"
    // The settings of this tab
    readonly property var settings: page === 0 ? buttonSettings : barSettings

    // Every setting of the glass button, in the order they're written to GlassButton.qml
    readonly property var buttonSettings: [
        { group: "Size", name: "orbSize", type: "real", from: 20, to: 400, step: 1 },
        { group: "Size", name: "contentPaddingX", pair: "contentPaddingY", type: "real", from: 0, to: 0.45, step: 0.005 },
        { group: "Size", name: "contentPaddingY", pair: "contentPaddingX", type: "real", from: 0, to: 0.45, step: 0.005 },
        { group: "Size", name: "contentPaddingHoverX", pair: "contentPaddingHoverY", type: "real", from: 0, to: 0.45, step: 0.005 },
        { group: "Size", name: "contentPaddingHoverY", pair: "contentPaddingHoverX", type: "real", from: 0, to: 0.45, step: 0.005 },
        { group: "Orb glass", name: "magnificationX", pair: "magnificationY", type: "real", from: 0.5, to: 3, step: 0.01 },
        { group: "Orb glass", name: "magnificationY", pair: "magnificationX", type: "real", from: 0.5, to: 3, step: 0.01 },
        { group: "Orb glass", name: "magnificationHoverX", pair: "magnificationHoverY", type: "real", from: 0.5, to: 3, step: 0.01 },
        { group: "Orb glass", name: "magnificationHoverY", pair: "magnificationHoverX", type: "real", from: 0.5, to: 3, step: 0.01 },
        { group: "Orb glass", name: "edgeDistortionX", pair: "edgeDistortionY", type: "real", from: -3, to: 1, step: 0.01 },
        { group: "Orb glass", name: "edgeDistortionY", pair: "edgeDistortionX", type: "real", from: -3, to: 1, step: 0.01 },
        { group: "Orb glass", name: "edgeDistortionHoverX", pair: "edgeDistortionHoverY", type: "real", from: -3, to: 1, step: 0.01 },
        { group: "Orb glass", name: "edgeDistortionHoverY", pair: "edgeDistortionHoverX", type: "real", from: -3, to: 1, step: 0.01 },
        { group: "Orb glass", name: "distortionWidthX", pair: "distortionWidthY", type: "real", from: 0.05, to: 1, step: 0.01 },
        { group: "Orb glass", name: "distortionWidthY", pair: "distortionWidthX", type: "real", from: 0.05, to: 1, step: 0.01 },
        { group: "Orb glass", name: "distortionWidthHoverX", pair: "distortionWidthHoverY", type: "real", from: 0.05, to: 1, step: 0.01 },
        { group: "Orb glass", name: "distortionWidthHoverY", pair: "distortionWidthHoverX", type: "real", from: 0.05, to: 1, step: 0.01 },
        { group: "Orb glass", name: "centerBulge", type: "real", from: 0, to: 0.9, step: 0.01 },
        { group: "Orb glass", name: "centerBulgeHover", type: "real", from: 0, to: 0.9, step: 0.01 },
        { group: "Orb glass", name: "edgeMirror", type: "real", from: 0, to: 1, step: 0.01 },
        { group: "Orb glass", name: "mirrorWidth", type: "real", from: 0, to: 40, step: 0.5 },
        { group: "Orb glass", name: "edgeClear", type: "real", from: 0, to: 1, step: 0.01 },
        { group: "Orb glass", name: "colorFringeX", pair: "colorFringeY", type: "real", from: 0, to: 0.15, step: 0.001 },
        { group: "Orb glass", name: "colorFringeY", pair: "colorFringeX", type: "real", from: 0, to: 0.15, step: 0.001 },
        { group: "Orb glass", name: "blurAmount", type: "real", from: 0, to: 6, step: 0.1 },
        { group: "Orb glass", name: "tint", type: "color" },
        { group: "Orb glass", name: "tintOpacity", type: "real", from: 0, to: 1, step: 0.01 },
        { group: "Orb glass", name: "highlightStrength", type: "real", from: 0, to: 1, step: 0.01 },
        { group: "Orb glass", name: "highlightSizeX", pair: "highlightSizeY", type: "real", from: 0.02, to: 1, step: 0.01 },
        { group: "Orb glass", name: "highlightSizeY", pair: "highlightSizeX", type: "real", from: 0.02, to: 1, step: 0.01 },
        { group: "Orb glass", name: "highlightX", type: "real", from: -1, to: 1, step: 0.01 },
        { group: "Orb glass", name: "highlightY", type: "real", from: -1, to: 1, step: 0.01 },
        { group: "Orb glass", name: "innerGlow", type: "real", from: 0, to: 1, step: 0.01 },
        { group: "Orb glass", name: "rimSheen", type: "real", from: 0, to: 1, step: 0.01 },
        { group: "Border", name: "borderWidth", type: "real", from: 0, to: 20, step: 0.5 },
        { group: "Border", name: "borderColor", type: "color" },
        { group: "Border", name: "borderOpacity", type: "real", from: 0, to: 1, step: 0.01 },
        { group: "Border", name: "borderSoftness", type: "real", from: 0, to: 10, step: 0.1 },
        { group: "Inner shadow", name: "shadowColor", type: "color" },
        { group: "Inner shadow", name: "shadowOpacity", type: "real", from: 0, to: 1, step: 0.01 },
        { group: "Inner shadow", name: "shadowSize", type: "real", from: 0, to: 60, step: 0.5 },
        { group: "Inner shadow", name: "shadowOffsetX", type: "real", from: -30, to: 30, step: 0.5 },
        { group: "Inner shadow", name: "shadowOffsetY", type: "real", from: -30, to: 30, step: 0.5 },
        { group: "Left glint (top left)", name: "leftGlintStrength", type: "real", from: 0, to: 1, step: 0.01 },
        { group: "Left glint (top left)", name: "leftGlintLength", type: "real", from: 1, to: 80, step: 0.5 },
        { group: "Left glint (top left)", name: "leftGlintWidth", type: "real", from: 0.5, to: 10, step: 0.1 },
        { group: "Left glint (top left)", name: "leftGlintInset", type: "real", from: 0, to: 20, step: 0.5 },
        { group: "Left glint (top left)", name: "leftGlintX", type: "real", from: -60, to: 200, step: 0.5 },
        { group: "Left glint (top left)", name: "leftGlintY", type: "real", from: 0, to: 200, step: 0.5 },
        { group: "Right glint (right side; X from that side)", name: "rightGlintStrength", type: "real", from: 0, to: 1, step: 0.01 },
        { group: "Right glint (right side; X from that side)", name: "rightGlintLength", type: "real", from: 1, to: 80, step: 0.5 },
        { group: "Right glint (right side; X from that side)", name: "rightGlintWidth", type: "real", from: 0.5, to: 10, step: 0.1 },
        { group: "Right glint (right side; X from that side)", name: "rightGlintInset", type: "real", from: 0, to: 20, step: 0.5 },
        { group: "Right glint (right side; X from that side)", name: "rightGlintX", type: "real", from: -60, to: 200, step: 0.5 },
        { group: "Right glint (right side; X from that side)", name: "rightGlintY", type: "real", from: 0, to: 200, step: 0.5 },
        { group: "Mouse", name: "mouseFollowX", pair: "mouseFollowY", type: "real", from: 0, to: 1, step: 0.01 },
        { group: "Mouse", name: "mouseFollowY", pair: "mouseFollowX", type: "real", from: 0, to: 1, step: 0.01 },
        { group: "Mouse", name: "maxMove", type: "real", from: 0, to: 100, step: 1 },
        { group: "Mouse", name: "followSpeed", type: "real", from: 0, to: 40, step: 0.5 },
        { group: "Mouse", name: "outsideReach", type: "real", from: 0, to: 300, step: 1 },
        { group: "Mouse", name: "outsideFollowSpeed", type: "real", from: 0, to: 40, step: 0.5 },
        { group: "Mouse", name: "returnOnLeave", type: "bool" },
        { group: "Mouse", name: "orbPressedScale", type: "real", from: 0.8, to: 1, step: 0.01 },
        { group: "Mouse", name: "hoverScale", type: "real", from: 1, to: 1.6, step: 0.01 }
    ]

    // Every setting of the navigation container's glass, in the order they're written to
    // ExpandedNavigationContainerItem.qml. Its size comes from the container, so it has no orbSize. The ones
    // marked `declare` are its own, written there as new properties; the rest are GlassButton's, written as plain assignments.
    readonly property var barSettings: [
        { group: "Tab", name: "tabPadding", declare: true, type: "real", from: 0, to: 60, step: 1 },
        { group: "Tab", name: "hoverPadding", declare: true, type: "real", from: 0, to: 30, step: 0.5 },
        { group: "Tab", name: "hoverRadius", declare: true, type: "real", from: 0, to: 30, step: 0.5 },
        { group: "Tab", name: "hoverSpring", declare: true, type: "real", from: 0.5, to: 20, step: 0.1 },
        { group: "Tab", name: "hoverDamping", declare: true, type: "real", from: 0.05, to: 1, step: 0.01 },
        { group: "Tab", name: "cornerRadius", type: "real", from: 0, to: 40, step: 0.5 }
    ].concat(buttonSettings.filter(setting => setting.name !== "orbSize"))

    function valueText(setting) {
        const value = target[setting.name]
        // For a moment while switching tabs, the settings can be the other tab's
        if (value === undefined)
            return ""
        if (setting.type === "color")
            return '"' + value.toString() + '"'
        if (setting.type === "bool")
            return value ? "true" : "false"
        return String(Number(value.toFixed(3)))
    }

    // The lines that go between the glass-tool markers in the file: in GlassButton.qml they declare the
    // properties, and in ExpandedNavigationContainerItem.qml they're set on the bar's GlassButton
    function code() {
        let text = ""
        for (const setting of settings) {
            if (page === 0)
                text += "    property " + setting.type + " " + setting.name + ": "
            else if (setting.declare)
                text += "        property " + setting.type + " " + setting.name + ": "
            else
                text += "        " + setting.name + ": "
            text += valueText(setting) + "\n"
        }
        return text
    }

    // Undo and redo: each change saves all the settings as they were just before it
    property var undoStack: []
    property var redoStack: []

    function snapshot() {
        let values = {}
        for (const setting of settings) {
            const value = target[setting.name]
            values[setting.name] = setting.type === "color" ? value.toString() : value
        }
        return values
    }
    function restore(values) {
        for (const name in values)
            target[name] = values[name]
    }
    // Call just before changing a setting
    function remember() {
        undoStack = undoStack.concat([snapshot()])
        redoStack = []
    }
    function undo() {
        if (undoStack.length === 0)
            return
        redoStack = redoStack.concat([snapshot()])
        restore(undoStack[undoStack.length - 1])
        undoStack = undoStack.slice(0, -1)
    }
    function redo() {
        if (redoStack.length === 0)
            return
        undoStack = undoStack.concat([snapshot()])
        restore(redoStack[redoStack.length - 1])
        redoStack = redoStack.slice(0, -1)
    }

    Shortcut {
        sequences: [StandardKey.Undo]
        onActivated: tool.undo()
    }
    Shortcut {
        sequences: [StandardKey.Redo]
        onActivated: tool.redo()
    }

    header: TabBar {
        id: tabs
        TabButton { text: "Glass button" }
        TabButton { text: "Navigation bar" }
    }

    RowLayout {
        anchors.fill: parent
        spacing: 0

        // The live button, over a background that can be changed
        Rectangle {
            id: preview
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            color: ["#101418", "white", "white", "white"][backgroundChoice.currentIndex]

            // The background, as one for the glass to bend
            Rectangle {
                id: background
                anchors.fill: parent
                color: preview.color

                // Colourful
                Rectangle {
                    anchors.fill: parent
                    visible: backgroundChoice.currentIndex === 2
                    gradient: Gradient {
                        orientation: Gradient.Horizontal
                        GradientStop { position: 0; color: "#ff5f6d" }
                        GradientStop { position: 0.5; color: "#7b5cff" }
                        GradientStop { position: 1; color: "#00c2a8" }
                    }
                }
                // Checkerboard, to see where the orb is see-through
                Grid {
                    anchors.fill: parent
                    visible: backgroundChoice.currentIndex === 3
                    columns: Math.ceil(width / 20)
                    Repeater {
                        model: Math.ceil(preview.width / 20) * Math.ceil(preview.height / 20)
                        Rectangle {
                            required property int index
                            readonly property int columns: Math.ceil(preview.width / 20)
                            width: 20
                            height: 20
                            color: (index % columns + Math.floor(index / columns)) % 2 ? "#d0d0d0" : "white"
                        }
                    }
                }
            }

            GlassButton {
                id: glass
                backdrop: [background]
                visible: tool.page === 0
                anchors.centerIn: parent
                // The preview-only size, when it's on; never saved to GlassButton.qml
                width: customSize.checked ? previewWidth.value : orbSize
                height: customSize.checked ? previewHeight.value : orbSize
                onClicked: clickCount.count++

                // The test content picked above. Hovering and pressing are passed on to it, for the ones that change then.
                GlassContent {
                    function orbHovered(hovered: bool) {
                        if (testContent.item && "orbHovered" in testContent.item)
                            testContent.item.orbHovered(hovered)
                    }
                    function orbPressed(pressed: bool) {
                        if (testContent.item && "orbPressed" in testContent.item)
                            testContent.item.orbPressed(pressed)
                    }
                    Loader {
                        id: testContent
                        anchors.fill: parent
                        sourceComponent: [closeContent, labelContent, stripesContent][contentChoice.currentIndex]
                        // A newly picked one starts out hovered if the button is
                        onLoaded: if ("orbHovered" in item) item.orbHovered(glass.isHovered)
                    }
                }
            }

            // The navigation container: a stand-in for a maximized component, with the glass tab behind it and
            // the X button above it, placed as MaximizedViewItem places them
            Item {
                id: stand
                visible: tool.page === 1
                anchors.centerIn: parent
                anchors.verticalCenterOffset: closeSpace / 2
                // The preview-only size, when it's on
                width: customSize.checked ? previewWidth.value : 640
                height: customSize.checked ? previewHeight.value : 400
                readonly property real closeSpace: close.width + 10

                ExpandedNavigationContainerItem {
                    id: navigation
                    backdrop: [background]
                    y: -stand.closeSpace
                    width: stand.width
                    height: stand.height + stand.closeSpace
                    topSpace: stand.closeSpace

                    // Stand-ins for the items that will go on the tab
                    Rectangle {
                        width: 22
                        height: 22
                        radius: 5
                        color: "#40000000"
                    }
                    Label {
                        text: "Sample component"
                        font.pixelSize: 18
                        font.bold: true
                        color: "#202020"
                    }
                }

                // The component, in front of the glass
                Rectangle {
                    id: standIn
                    anchors.fill: parent
                    radius: 12
                    color: "#2a62d6"
                }

                GlassButton {
                    id: close
                    backdrop: [background, navigation, standIn]
                    x: stand.width - width
                    y: -stand.closeSpace
                    CloseIcon {}
                }
            }

            Binding {
                target: tool.target
                property: "previewHovered"
                value: showHovered.checked
            }

            Label {
                id: clickCount
                visible: tool.page === 0
                property int count: 0
                anchors.bottom: parent.bottom
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottomMargin: 16
                text: "Clicked " + count + " times"
                color: backgroundChoice.currentIndex === 0 ? "white" : "black"
                opacity: 0.6
            }

            RowLayout {
                anchors.top: parent.top
                anchors.left: parent.left
                anchors.margins: 12
                ComboBox {
                    id: backgroundChoice
                    model: ["Dark background", "White background", "Colourful background", "Checkerboard"]
                    currentIndex: 1
                    implicitContentWidthPolicy: ComboBox.WidestText
                }
                ComboBox {
                    id: contentChoice
                    visible: tool.page === 0
                    model: ["X icon", "Text label", "Stripes"]
                    implicitContentWidthPolicy: ComboBox.WidestText
                }
            }
        }

        // The settings, and the code they make
        Rectangle {
            Layout.preferredWidth: 420
            Layout.fillHeight: true
            color: palette.window

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 12
                spacing: 8

                ScrollView {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    contentWidth: availableWidth

                    Column {
                        width: parent.width
                        spacing: 2

                        // Only for trying the button at other shapes: not part of the code or the saved file
                        Label {
                            text: "Preview only (not saved)"
                            font.bold: true
                            font.pixelSize: 15
                            bottomPadding: 4
                        }
                        CheckBox {
                            id: linkXY
                            text: "Link X and Y (moving one moves both)"
                            checked: true
                        }
                        CheckBox {
                            id: showHovered
                            text: "Show as hovered (to tune the Hover values)"
                        }
                        CheckBox {
                            id: customSize
                            text: tool.page === 0 ? "Custom width and height" : "Custom component width and height"
                        }
                        RowLayout {
                            width: parent.width
                            enabled: customSize.checked
                            Label { text: "width"; Layout.preferredWidth: 130 }
                            Slider { id: previewWidth; Layout.fillWidth: true; from: 40; to: 700; stepSize: 1; value: 320 }
                            Label { text: previewWidth.value; Layout.preferredWidth: 44; horizontalAlignment: Text.AlignRight; font.family: "Menlo" }
                        }
                        RowLayout {
                            width: parent.width
                            enabled: customSize.checked
                            Label { text: "height"; Layout.preferredWidth: 130 }
                            Slider { id: previewHeight; Layout.fillWidth: true; from: 40; to: 700; stepSize: 1; value: 120 }
                            Label { text: previewHeight.value; Layout.preferredWidth: 44; horizontalAlignment: Text.AlignRight; font.family: "Menlo" }
                        }
                        Item { width: 1; height: 10 }

                        Repeater {
                            model: tool.settings

                            Column {
                                id: row
                                required property var modelData
                                required property int index
                                width: parent.width

                                Label {
                                    visible: row.index === 0 || tool.settings[row.index - 1].group !== row.modelData.group
                                    text: row.modelData.group
                                    font.bold: true
                                    font.pixelSize: 15
                                    topPadding: row.index === 0 ? 0 : 14
                                    bottomPadding: 4
                                }

                                RowLayout {
                                    width: parent.width
                                    Label {
                                        text: row.modelData.name
                                        Layout.preferredWidth: 130
                                    }
                                    Slider {
                                        visible: row.modelData.type === "real"
                                        Layout.fillWidth: true
                                        from: row.modelData.from ?? 0
                                        to: row.modelData.to ?? 1
                                        stepSize: row.modelData.step ?? 0
                                        value: row.modelData.type === "real" ? tool.target[row.modelData.name] ?? 0 : 0
                                        onPressedChanged: if (pressed) tool.remember()
                                        onMoved: {
                                            tool.target[row.modelData.name] = value
                                            // Linked: the X and Y of a pair move together
                                            if (linkXY.checked && row.modelData.pair)
                                                tool.target[row.modelData.pair] = value
                                        }
                                    }
                                    Label {
                                        visible: row.modelData.type === "real"
                                        text: row.modelData.type === "real" ? tool.valueText(row.modelData) : ""
                                        Layout.preferredWidth: 44
                                        horizontalAlignment: Text.AlignRight
                                        font.family: "Menlo"
                                    }
                                    CheckBox {
                                        visible: row.modelData.type === "bool"
                                        checked: row.modelData.type === "bool" && tool.target[row.modelData.name]
                                        onToggled: {
                                            tool.remember()
                                            tool.target[row.modelData.name] = checked
                                        }
                                    }
                                    Rectangle {
                                        visible: row.modelData.type === "color"
                                        width: 60
                                        height: 22
                                        radius: 4
                                        border.color: "#888"
                                        color: row.modelData.type === "color" ? tool.target[row.modelData.name] : "transparent"
                                        TapHandler {
                                            onTapped: {
                                                colorDialog.settingName = row.modelData.name
                                                colorDialog.selectedColor = tool.target[row.modelData.name]
                                                colorDialog.open()
                                            }
                                        }
                                    }
                                    Item { Layout.fillWidth: row.modelData.type !== "real" }
                                }
                            }
                        }
                    }
                }

                Label {
                    text: "Code for " + tool.fileName
                    font.bold: true
                }
                ScrollView {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 160
                    TextArea {
                        text: tool.code()
                        readOnly: true
                        selectByMouse: true
                        font.family: "Menlo"
                        font.pixelSize: 11
                    }
                }

                RowLayout {
                    Button {
                        text: "Undo"
                        enabled: tool.undoStack.length > 0
                        onClicked: tool.undo()
                    }
                    Button {
                        text: "Redo"
                        enabled: tool.redoStack.length > 0
                        onClicked: tool.redo()
                    }
                    Button {
                        text: "Copy"
                        onClicked: {
                            GlassToolFile.copy(tool.code())
                            status.text = "Copied"
                        }
                    }
                    Button {
                        text: "Save to file"
                        onClicked: {
                            const error = GlassToolFile.save(tool.fileName, tool.code())
                            status.text = error || "Saved. Rebuild to see it in Tangens."
                        }
                    }
                }
                Label {
                    id: status
                    Layout.fillWidth: true
                    wrapMode: Text.Wrap
                    opacity: 0.7
                }
            }
        }
    }

    ColorDialog {
        id: colorDialog
        property string settingName
        options: ColorDialog.ShowAlphaChannel
        onAccepted: {
            tool.remember()
            tool.target[settingName] = selectedColor
        }
    }

    // Content to try the orb on
    Component {
        id: closeContent
        CloseIcon {}
    }
    Component {
        id: labelContent
        Rectangle {
            radius: 16
            color: "#1d4fd8"
            Label {
                anchors.centerIn: parent
                text: "Search"
                color: "white"
                font.pixelSize: Math.min(parent.width, parent.height) * 0.3
                font.bold: true
            }
        }
    }
    Component {
        id: stripesContent
        Rectangle {
            clip: true
            color: "white"
            Column {
                Repeater {
                    model: 30
                    Rectangle {
                        required property int index
                        width: 400
                        height: 6
                        color: index % 2 ? "#222" : "white"
                    }
                }
            }
        }
    }
}
