pragma ComponentBehavior: Bound

import QtQuick

// First, a grid of the windows open on this Mac to choose from, each with its app's icon. Once one is
// chosen, a live picture of it fills the whole item instead (LiveWindow.mm).
// While maximized, the app's real window is put right behind it, the same size, once the component stops moving or
// changing size, and the mouse goes through to it (WindowBehind.mm), so the app can be used as if it were the component.
// Shrunk back, the window takes the size this item is laid out at.
// The chosen window is saved (see text). When Tangens starts again, it shows that same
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
    // True until the first picture of a window it was showing before Tangens started again
    property bool restoring: false
    // True while the component is maximized. ComponentFrame fills it in.
    property bool maximized: false
    // True once it starts going back to the workspace. ComponentFrame fills it in.
    property bool leaving: false
    // True while the app is open: maximized, until it starts going back
    readonly property bool open: maximized && !leaving && pid !== 0
    // True while the app can't be used, as while the maximized view is scrolled. Once false again, its window is put
    // behind the item, wherever that is by then. ComponentFrame fills it in.
    property bool windowHidden: false
    // Shrunk back: the window takes the size this item is laid out at, and then the component takes the window's shape,
    // as the app can end up another size. The size is read a moment later, once the component is laid out for where it
    // is now.
    onMaximizedChanged: {
        if (maximized || pid === 0)
            return
        Qt.callLater(() => {
            const ours = snapshot.Window.window
            apps.fitWindow(pid, windowId, Qt.rect(ours.x, ours.y, Math.round(width), Math.round(height)))
            shapeLater.restart()
        })
    }
    // Once the app has drawn itself at that size
    Timer {
        id: shapeLater
        interval: 500
        onTriggered: snapshot.takeShape()
    }
    // The component takes the window's shape. Not for a difference too small to see, like from rounding.
    function takeShape() {
        const aspect = live.windowSize.width / live.windowSize.height
        if (Math.abs(aspect * height / width - 1) > 0.01)
            shaped(aspect)
    }

    // The chosen window, saved with the workspace, like {"pid":812,"id":4521,"app":"Safari"}. "" before
    // one is chosen. ComponentFrame fills it in with the saved one when it's loaded.
    property string text
    onTextChanged: {
        if (chosen || text === "")
            return
        // Loaded: show the saved window
        const saved = JSON.parse(text)
        restoring = true
        chosen = true
        pid = saved.pid
        windowId = saved.id
        appName = saved.app ?? ""
        live.show(pid, windowId)
    }

    // Sent with the window's shape (width divided by height), for the component to take
    signal shaped(real aspect)
    // Sent while maximized when the app's window is another size than this item, with where this item should be then, in
    // screen points, for the component to put it exactly there
    signal screenAreaWanted(rect area)

    AppWindows {
        id: apps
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
                    live.show(snapshot.pid, snapshot.windowId)
                }
            }
        }
    }

    // The chosen window
    LiveWindow {
        id: live
        visible: snapshot.chosen
        anchors.fill: parent
        full: snapshot.maximized
        part: follow.placed ? Qt.size(follow.last.width, follow.last.height) : Qt.size(0, 0)
        onStarted: {
            snapshot.restoring = false
            snapshot.text = JSON.stringify({ pid: snapshot.pid, id: snapshot.windowId, app: snapshot.appName })
            snapshot.takeShape()
        }
        onFailed: (error) => {
            if (!snapshot.restoring) {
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

    // Where this item is on screen, in screen points, as shown: it may be shrunk (ComponentFrame), so by its corners, not
    // its size
    function screenRect() {
        const topLeft = mapToGlobal(0, 0)
        const bottomRight = mapToGlobal(width, height)
        return Qt.rect(Math.round(topLeft.x), Math.round(topLeft.y),
                       Math.round(bottomRight.x - topLeft.x), Math.round(bottomRight.y - topLeft.y))
    }
    // While maximized: once this item has held still for a moment, the app's window is put right behind it, the same size,
    // and again each time it's moved or resized after that
    Timer {
        id: follow
        interval: 100
        repeat: true
        running: snapshot.open && !snapshot.windowHidden
        // Where the item was at the last check, in screen points
        property rect last
        // True once the window is behind it there, and where the window ended up
        property bool placed: false
        property rect ended

        onRunningChanged: placed = false
        onTriggered: {
            const now = snapshot.screenRect()
            if (now.x !== last.x || now.y !== last.y || now.width !== last.width || now.height !== last.height) {
                last = now
                placed = false
            } else if (!placed) {
                // Only tried once per spot: without the permission, macOS would keep asking
                placed = true
                apps.placeWindow(snapshot.pid, snapshot.windowId, now)
                ended = apps.windowRect(snapshot.pid, snapshot.windowId)
                takeSize()
            } else if (!behind.pressed()) {
                const window = apps.windowRect(snapshot.pid, snapshot.windowId)
                if (window.width <= 0)
                    return
                const moved = window.x !== ended.x || window.y !== ended.y
                const resized = window.width !== ended.width || window.height !== ended.height
                ended = window
                if (resized)
                    takeSize()
                // Dragged away by its title bar: put back
                else if (moved)
                    placed = false
            }
        }
        // The window is another size than this item, like when the app doesn't get that small: the component takes its size,
        // where it can
        function takeSize() {
            if (ended.width > 0 && (Math.abs(ended.width - last.width) > 1 || Math.abs(ended.height - last.height) > 1))
                snapshot.screenAreaWanted(Qt.rect(last.x, last.y, ended.width, ended.height))
        }
    }

    // Lets the app be used through its picture (WindowBehind.mm)
    WindowBehind {
        id: behind
        window: snapshot.Window.window
        pid: snapshot.pid
        windowId: snapshot.windowId
        open: snapshot.open
        area: follow.placed ? follow.last : Qt.rect(0, 0, 0, 0)
        onCovered: follow.placed = false
    }

    // Why there's no picture, if there's none
    Text {
        id: message
        visible: snapshot.chosen && text !== "" && live.windowSize.width <= 0
        anchors.centerIn: parent
        width: parent.width - 32
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.Wrap
        color: "#888"
        font.pixelSize: 12
    }
}
