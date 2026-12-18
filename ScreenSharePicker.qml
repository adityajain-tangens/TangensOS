import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtWebEngine

// Picks the screen or window a page gets to share, like in a video call, from a list across the top of the page
// (WebViewItem). It's asked each time, and nothing is remembered: what to share changes from one call to the next.
// Needs the Screen Recording permission, like AppWindows.
Pane {
    id: picker

    // The address of the page that's asking
    property string site
    // The page's request (a webEngineDesktopMediaRequest), or null. Its lists follow windows opening and closing.
    property var request: null
    // True from when something is picked until Qt asks to confirm it, see confirm()
    property bool picked: false

    function ask(newRequest) {
        cancel()
        request = newRequest
    }

    // Shares nothing: the page is told it was refused
    function cancel() {
        const cancelled = request
        request = null
        picked = false
        cancelled?.cancel()
    }

    // Once something is picked, Qt asks again, as a permission, whether the page can capture the screen. Returns
    // whether this is that permission, and answers it: yes only right after a pick, since pages can also ask for it
    // without the picker. It's reset so the next time is asked too.
    function confirm(permission) {
        const types = WebEnginePermission.PermissionType
        if (permission.permissionType !== types.DesktopVideoCapture && permission.permissionType !== types.DesktopAudioVideoCapture)
            return false
        if (picked)
            permission.grant()
        else
            permission.deny()
        picked = false
        permission.reset()
        return true
    }

    function shareScreen(row) {
        const answered = request
        picked = true
        answered.selectScreen(answered.screensModel.index(row, 0))
        request = null
    }

    function shareWindow(row) {
        const answered = request
        picked = true
        answered.selectWindow(answered.windowsModel.index(row, 0))
        request = null
    }

    visible: request !== null
    padding: 8
    leftPadding: 12

    background: Rectangle {
        color: "white"
        border.color: "#dddad3"
    }

    component Title: Text {
        topPadding: 6
        color: "#777"
    }

    contentItem: ColumnLayout {
        spacing: 8

        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            Text {
                Layout.fillWidth: true
                text: "Choose what to share with " + picker.site.replace(/^\w+:\/\//, "").replace(/\/.*$/, "")
                textFormat: Text.PlainText
                font.bold: true
                elide: Text.ElideRight
            }
            Button {
                text: "Cancel"
                focusPolicy: Qt.NoFocus
                onClicked: picker.cancel()
            }
        }

        ScrollView {
            id: scroll
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.preferredHeight: Math.min(list.implicitHeight, 280)
            contentWidth: availableWidth

            Column {
                id: list
                width: scroll.availableWidth

                Title { text: "Screens" }
                Repeater {
                    model: picker.request?.screensModel ?? null
                    ItemDelegate {
                        required property int index
                        required property var model
                        width: list.width
                        text: model.display
                        onClicked: picker.shareScreen(index)
                    }
                }
                Title { text: "Windows" }
                Repeater {
                    model: picker.request?.windowsModel ?? null
                    ItemDelegate {
                        required property int index
                        required property var model
                        width: list.width
                        text: model.display
                        onClicked: picker.shareWindow(index)
                    }
                }
            }
        }
    }
}
