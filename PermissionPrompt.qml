import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtWebEngine

// Asks whether a site can use the camera, microphone or location, or send notifications, in a bar across the top
// of its page (WebViewItem). Allow is remembered for that site, so it isn't asked again: by WebProfile for the camera
// and microphone, by Qt for the others. Block only counts this once.
// This is apart from macOS's own prompts, which ask only once, for all of Tangens.
Pane {
    id: prompt

    // The requests waiting for an answer, like { permission, site, wants, devices }. The first one is shown.
    property var requests: []
    readonly property var current: requests[0] ?? null

    // Answers a page's request if the site was allowed before, and shows the prompt if not.
    // Requests for anything not in kindOf(), like reading the clipboard, are left unanswered.
    function ask(permission) {
        const kind = kindOf(permission.permissionType)
        if (!kind)
            return
        requests = [...requests, { permission: permission, site: permission.origin.toString(), wants: kind.wants, devices: kind.devices }]
        grant(isAllowed)
    }

    // Forgets the requests, once the page that made them is gone
    function clear() {
        requests = []
    }

    // What the site wants, as the prompt says it, and the devices WebProfile has to remember, if any
    function kindOf(type) {
        const types = WebEnginePermission.PermissionType
        if (type === types.MediaAudioVideoCapture)
            return { wants: "use your camera and microphone", devices: ["camera", "microphone"] }
        if (type === types.MediaVideoCapture)
            return { wants: "use your camera", devices: ["camera"] }
        if (type === types.MediaAudioCapture)
            return { wants: "use your microphone", devices: ["microphone"] }
        if (type === types.Geolocation)
            return { wants: "know your location", devices: [] }
        if (type === types.Notifications)
            return { wants: "send you notifications", devices: [] }
        return null
    }

    function isAllowed(request) {
        return request.devices.length > 0 && WebProfile.isAllowed(request.site, request.devices)
    }

    // Grants the waiting requests that match, and keeps the others waiting
    function grant(matches) {
        const granted = requests.filter(matches)
        requests = requests.filter(r => !matches(r))
        granted.forEach(r => r.permission.grant())
    }

    function allow() {
        const allowed = current
        if (allowed.devices.length > 0)
            WebProfile.allow(allowed.site, allowed.devices)
        grant(r => isAllowed(r) || r.site === allowed.site && r.wants === allowed.wants)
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
            text: prompt.current ? "wants to " + prompt.current.wants : ""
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
