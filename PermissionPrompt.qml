import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtWebEngine

// Asks whether a site can use the camera or microphone, in a bar across the top of its page (WebViewItem).
// Allow is remembered for that site (WebProfile), so it isn't asked again. Block only counts this once.
// This is apart from macOS's own prompt, which asks only once, for all of Tangens.
Pane {
    id: prompt

    // The requests waiting for an answer, like { permission, site, devices }. The first one is shown.
    property var requests: []
    readonly property var current: requests[0] ?? null

    // Answers a page's request if the site was allowed before, and shows the prompt if not.
    // Requests for anything but the camera and microphone, like notifications, are left unanswered.
    function ask(permission) {
        const devices = devicesFor(permission.permissionType)
        if (devices.length === 0)
            return
        requests = [...requests, { permission: permission, site: permission.origin.toString(), devices: devices }]
        grantAllowed()
    }

    // Forgets the requests, once the page that made them is gone
    function clear() {
        requests = []
    }

    function devicesFor(type) {
        if (type === WebEnginePermission.PermissionType.MediaAudioVideoCapture)
            return ["camera", "microphone"]
        if (type === WebEnginePermission.PermissionType.MediaVideoCapture)
            return ["camera"]
        if (type === WebEnginePermission.PermissionType.MediaAudioCapture)
            return ["microphone"]
        return []
    }

    // Grants the waiting requests that are allowed, and keeps the others waiting
    function grantAllowed() {
        const isAllowed = r => WebProfile.isAllowed(r.site, r.devices)
        const allowed = requests.filter(isAllowed)
        requests = requests.filter(r => !isAllowed(r))
        allowed.forEach(r => r.permission.grant())
    }

    function allow() {
        WebProfile.allow(current.site, current.devices)
        grantAllowed()
    }

    function block() {
        const blocked = current
        requests = requests.slice(1)
        blocked.permission.deny()
        // Otherwise Qt keeps refusing this site without asking, even after a reload
        blocked.permission.reset()
    }

    visible: current !== null
    padding: 8
    leftPadding: 12

    background: Rectangle {
        color: "white"
        border.color: "#dddad3"
    }

    contentItem: RowLayout {
        spacing: 8

        // A long address loses its start, not its end, which says whose site it really is
        Text {
            Layout.fillWidth: true
            text: prompt.current ? prompt.current.site.replace(/^https:\/\//, "").replace(/\/$/, "") : ""
            textFormat: Text.PlainText
            font.bold: true
            elide: Text.ElideLeft
            Layout.maximumWidth: Math.ceil(implicitWidth)
        }
        Text {
            Layout.fillWidth: true
            text: prompt.current ? "wants to use your " + prompt.current.devices.join(" and ") : ""
            wrapMode: Text.Wrap
        }
        Button {
            text: "Block"
            focusPolicy: Qt.NoFocus
            onClicked: prompt.block()
        }
        Button {
            text: "Allow"
            focusPolicy: Qt.NoFocus
            onClicked: prompt.allow()
        }
    }
}
