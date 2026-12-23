pragma ComponentBehavior: Bound

import QtQuick

// First, a grid of the windows open on this Mac to choose from, each with its app's icon. Once one is
// chosen, a picture of it fills the whole item instead (AppWindows.mm takes it).
// While maximized, the app's real window is put right over it, the same size, so the app can be used
// as if it were the component. It's put there once the component stops moving or changing size.
// After that, moving or resizing the app's window moves or resizes the component to match.
// The pictures are taken with the window at the size this item is laid out at.
// The chosen window is saved (see text). When Tangens starts again, it takes a new picture of that same
// window, or goes back to choosing an app if the window has been closed since.
Item {
    id: snapshot

    // True once a window has been chosen
    property bool chosen: false
    // The app it belongs to
    property int pid: 0
    // Its id
    property int windowId: 0
    // The app's name, to make the saved window easy to tell apart
    property string appName
    // Its title on the workspace (Workspace.qml componentTitle()): the app's name, as soon as one is chosen
    readonly property string title: appName
    // The app's icon, for the component's label (ComponentFrame). Empty until one is chosen.
    readonly property url ownIcon: pid === 0 ? "" : apps.appIcon(pid)
    // True while it's taking a picture of a window it was showing before Tangens started again
    property bool restoring: false
    // True while the component is maximized. ComponentFrame fills it in.
    property bool maximized: false
    // True once it starts going back to the workspace: Tangens comes back in front of the app's window.
    // ComponentFrame fills it in.
    property bool leaving: false
    onLeavingChanged: if (leaving) snapshot.Window.window.raise()
    // True to keep the app's window behind Tangens, its picture showing instead, as while the maximized view is scrolled.
    // Once false again, the window is put back over the item, wherever it is by then. ComponentFrame fills it in.
    property bool windowHidden: false
    onWindowHiddenChanged: {
        if (!windowHidden || !maximized || leaving || pid === 0)
            return
        apps.cover(snapshot.Window.window)
        // Its picture as it is now. Behind Tangens, it can still be taken.
        keepShape = true
        apps.capture(pid, windowId)
    }
    // True while the picture is one taken as the window was hidden: the component doesn't take its shape
    property bool keepShape: false
    // Shrunk back: a new picture, showing the app as it was left, and the component takes its shape
    onMaximizedChanged: if (!maximized) takePicture()

    // Takes a new picture, with the window at the size this item is laid out at. The component then
    // takes its shape. The size is read a moment later, once the component is laid out for where it is now.
    function takePicture() {
        if (pid === 0)
            return
        Qt.callLater(() => {
            const ours = snapshot.Window.window
            apps.fitWindow(pid, windowId, Qt.rect(ours.x, ours.y, Math.round(width), Math.round(height)))
            pictureLater.restart()
        })
    }
    // Once the app has drawn itself at that size
    Timer {
        id: pictureLater
        interval: 500
        onTriggered: {
            snapshot.keepShape = false
            apps.capture(snapshot.pid, snapshot.windowId)
        }
    }

    // The chosen window, saved with the workspace, like {"pid":812,"id":4521,"app":"Safari"}. "" before
    // one is chosen. ComponentFrame fills it in with the saved one when it's loaded.
    property string text
    onTextChanged: {
        if (chosen || text === "")
            return
        // Loaded: take a new picture of the saved window
        const saved = JSON.parse(text)
        restoring = true
        chosen = true
        pid = saved.pid
        windowId = saved.id
        appName = saved.app ?? ""
        apps.capture(pid, windowId)
    }

    // Sent when the picture arrives, with its shape (width divided by height), for the component to take
    signal shaped(real aspect)
    // Sent while maximized when the app's window is moved or resized, with where it is now in screen
    // points, for the component to put this item exactly there
    signal screenAreaWanted(rect area)

    AppWindows {
        id: apps
        shownWindow: follow.placed ? snapshot.windowId : 0
        onCaptured: (image, windowId) => {
            picture.source = image
            snapshot.restoring = false
            snapshot.windowId = windowId
            snapshot.text = JSON.stringify({ pid: snapshot.pid, id: windowId, app: snapshot.appName })
        }
        onFailed: (error) => {
            if (!snapshot.restoring) {
                // One taken as the window was hidden: the picture there stays
                if (!snapshot.keepShape)
                    message.text = error
                return
            }
            // The saved window is gone: choose an app again
            snapshot.restoring = false
            snapshot.chosen = false
            snapshot.pid = 0
            snapshot.windowId = 0
            snapshot.text = ""
        }
    }

    // Choosing a window
    Column {
        id: titles
        visible: !snapshot.chosen
        x: 16
        y: 16
        spacing: 2

        Text {
            text: "Choose a window"
            color: "#333"
            font.pixelSize: 18
            font.bold: true
        }
        Text {
            text: "Windows currently open"
            color: "#888"
            font.pixelSize: 12
        }
    }

    GridView {
        visible: !snapshot.chosen
        anchors.fill: parent
        anchors.margins: 16
        anchors.topMargin: titles.y + titles.height + 12
        clip: true
        cellWidth: 88
        cellHeight: 88
        model: apps.openWindows()

        delegate: Item {
            id: app
            required property var modelData
            width: 88
            height: 88

            Column {
                anchors.horizontalCenter: parent.horizontalCenter
                y: 2
                spacing: 4

                Image {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: 48
                    height: 48
                    source: app.modelData.icon
                }
                Text {
                    width: 80
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.Wrap
                    maximumLineCount: 2
                    elide: Text.ElideRight
                    text: app.modelData.title
                    color: "#333"
                    font.pixelSize: 12
                }
            }

            TapHandler {
                onTapped: {
                    snapshot.chosen = true
                    snapshot.pid = app.modelData.pid
                    snapshot.windowId = app.modelData.windowId
                    snapshot.appName = app.modelData.app
                    apps.capture(snapshot.pid, snapshot.windowId)
                }
            }
        }
    }

    // The chosen window
    Image {
        id: picture
        visible: snapshot.chosen
        anchors.fill: parent
        fillMode: Image.PreserveAspectCrop
        clip: true
        // Not for a difference too small to see, like from rounding
        onStatusChanged: {
            const aspect = implicitWidth / implicitHeight
            if (status === Image.Ready && !snapshot.keepShape && Math.abs(aspect * snapshot.height / snapshot.width - 1) > 0.01)
                snapshot.shaped(aspect)
        }
    }

    // Where this item is on screen, in screen points, as shown: it may be shrunk (ComponentFrame), so by its corners, not
    // its size
    function screenRect() {
        const topLeft = mapToGlobal(0, 0)
        const bottomRight = mapToGlobal(width, height)
        return Qt.rect(Math.round(topLeft.x), Math.round(topLeft.y),
                       Math.round(bottomRight.x - topLeft.x), Math.round(bottomRight.y - topLeft.y))
    }
    // While maximized, checks where this item and the app's window are on screen. Once the item has
    // held still for a moment, the window is put over it, and again each time the item is moved or
    // resized after that. Once it's there, a window moved or resized by hand takes the item with it.
    Timer {
        id: follow
        interval: 100
        repeat: true
        running: snapshot.maximized && !snapshot.leaving && !snapshot.windowHidden && snapshot.pid !== 0
        // Where it was at the last check, in screen points
        property rect last
        // True once the window is over it there
        property bool placed: false

        onRunningChanged: placed = false
        onTriggered: {
            const now = snapshot.screenRect()
            const same = (a, b) => a.x === b.x && a.y === b.y && a.width === b.width && a.height === b.height
            if (placed) {
                // Clicking Tangens brings it to the front: the app's window stays over it
                apps.keepBehind(snapshot.Window.window, snapshot.pid, snapshot.windowId, true)
                const window = apps.windowRect(snapshot.pid, snapshot.windowId)
                if (window.width > 0 && !same(window, now)) {
                    // The window was moved or resized: the item follows, and the window stays put
                    last = window
                    snapshot.screenAreaWanted(window)
                    return
                }
            }
            if (!same(now, last)) {
                last = now
                placed = false
            } else if (!placed) {
                // Only tried once per spot: without the permission, macOS would keep asking
                placed = true
                apps.placeWindow(snapshot.pid, snapshot.windowId, now)
            }
        }
    }

    // Why there's no picture, if it couldn't be taken
    Text {
        id: message
        visible: snapshot.chosen && text !== ""
        anchors.centerIn: parent
        width: parent.width - 32
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.Wrap
        color: "#888"
        font.pixelSize: 12
    }
}
