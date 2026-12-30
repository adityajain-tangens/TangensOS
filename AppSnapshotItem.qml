pragma ComponentBehavior: Bound

import QtQuick

// First, the windows open on this Mac to choose from, and under them the other apps, each with its app's icon. Once a window
// is chosen, a live picture of it fills the whole item instead (LiveWindow.mm). An app is opened first, and its window is
// chosen once it shows up.
// While maximized, the app's real window is put right behind it, the same size, once the component stops moving or
// changing size, and the mouse goes through to it (WindowBehind.mm), so the app can be used as if it were the component.
// The window is always the size of this item (windowSize), so the app is laid out again as the component is resized.
// The chosen window is saved (see text). When Tangens starts again, it shows that same
// window, or goes back to choosing an app if the window has been closed since.
Item {
    id: snapshot

    // True once a window has been chosen
    property bool chosen: false
    // The app that's being opened, one of apps.otherApps(), or null
    property var opening: null
    // Why the last one didn't open
    property string problem
    // The windows and apps to choose from, while there's nothing chosen
    readonly property bool choosing: !chosen && opening === null
    property var windows: []
    property var otherApps: []
    onChoosingChanged: listApps()
    Component.onCompleted: Qt.callLater(listApps)
    function listApps() {
        if (!choosing)
            return
        windows = apps.openWindows()
        otherApps = apps.otherApps()
    }
    function choose(pid, windowId, name) {
        chosen = true
        snapshot.pid = pid
        snapshot.windowId = windowId
        appName = name
        live.show(pid, windowId)
    }
    function openApp(app) {
        problem = ""
        appName = app.app
        opening = app
        apps.openApp(app.path)
    }
    // The app it belongs to
    property int pid: 0
    // Its id
    property int windowId: 0
    // The app's name, to make the saved window easy to tell apart
    property string appName
    // Its title on the workspace (Workspace.qml componentTitle()): the app's name, as soon as one is chosen
    readonly property string title: appName
    // The app's icon, for the component's label (ComponentFrame). Empty until one is chosen.
    readonly property url ownIcon: pid !== 0 ? apps.appIcon(pid) : opening?.icon ?? ""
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
    // The smallest the app's window gets, in screen points: the component can't be resized smaller on the workspace
    // (Workspace.qml followResize()). 0 × 0 until it's known.
    property size smallest: Qt.size(0, 0)
    function findSmallest() {
        live.hold(500)
        smallest = apps.smallestSize(pid, windowId)
        fit()
    }

    // The window is always the size of this item, wherever the component is and whatever changes it. That's the size it's
    // laid out at; or, maximized on its own and given a size there (sizedThere), the size it has on screen, as it's laid out
    // larger and shrunk then. ComponentFrame fills in the first three.
    property real shrink: 1
    property bool resizing: false
    property bool layoutHeld: false
    property bool sizedThere: false
    readonly property size windowSize: {
        const scale = sizedThere && !layoutHeld ? shrink : 1
        return Qt.size(Math.round(width * scale), Math.round(height * scale))
    }
    onWindowSizeChanged: {
        Qt.callLater(fit)
        catchUp.restart()
    }
    // The app is a moment behind while that changes: until it's had time to catch up, all of its window is shown, stretched
    // to this item, rather than cut off or not reaching its edges
    Timer {
        id: catchUp
        interval: 300
    }
    onResizingChanged: if (resizing && maximized) sizedThere = true
    function fit() {
        if (pid === 0)
            return
        apps.keepSize(pid, windowId, windowSize)
        if (!maximized)
            shapeLater.restart()
    }
    // Going back, it takes the size it'll have there at once, not every size on the way
    onLeavingChanged: if (leaving) sizedThere = false
    // Shrunk back, the window goes to Tangens' top left corner, out of sight behind it
    onMaximizedChanged: {
        // Others may have been opened or closed since
        if (maximized)
            listApps()
        if (maximized || pid === 0)
            return
        Qt.callLater(() => {
            const ours = snapshot.Window.window
            apps.fitWindow(pid, windowId, Qt.rect(ours.x, ours.y, windowSize.width, windowSize.height))
            shapeLater.restart()
        })
    }
    // On the workspace, once the app has drawn itself at that size, the component takes the window's shape, as the app can
    // end up another size. Not while a corner is still held.
    Timer {
        id: shapeLater
        interval: 500
        onTriggered: {
            if (behind.pressed()) {
                restart()
                return
            }
            if (snapshot.maximized)
                return
            // It didn't get that small: its smallest size has changed, like when a sidebar was opened in it
            if (live.windowSize.width > Math.max(snapshot.width, snapshot.smallest.width) + 1
                || live.windowSize.height > Math.max(snapshot.height, snapshot.smallest.height) + 1)
                snapshot.findSmallest()
            snapshot.takeShape()
        }
    }
    // The component takes the window's shape. Not for a difference too small to see, like from rounding.
    function takeShape() {
        const aspect = live.windowSize.width / live.windowSize.height
        if (Math.abs(aspect * height / width - 1) > 0.01)
            shaped(aspect)
    }

    // The chosen window, saved with the workspace, like {"pid":812,"id":4521,"app":"Safari"}. "" before
    // one is chosen. ComponentFrame fills it in with the saved one when it's loaded; or, added from the bar at the bottom,
    // with an app to open, one of apps.otherApps() (Workspace.qml appAction()).
    property string text
    onTextChanged: {
        if (chosen || text === "")
            return
        const saved = JSON.parse(text)
        if (saved.path !== undefined) {
            // Not saved, so it isn't opened again the next time Tangens starts
            Qt.callLater(() => text = "")
            openApp(saved)
            return
        }
        // Loaded: show the saved window
        restoring = true
        choose(saved.pid, saved.id, saved.app ?? "")
    }

    // Sent with the window's shape (width divided by height), for the component to take
    signal shaped(real aspect)
    // Sent while maximized when the app's window is another size than this item, with where this item should be then, in
    // screen points, for the component to put it exactly there
    signal screenAreaWanted(rect area)

    AppWindows {
        id: apps
        onOpened: (pid, windowId) => {
            snapshot.choose(pid, windowId, snapshot.appName)
            snapshot.opening = null
        }
        onOpenFailed: (error) => {
            snapshot.problem = snapshot.appName + ": " + error
            snapshot.appName = ""
            snapshot.opening = null
        }
    }

    // Choosing one
    component Heading: Text {
        color: "#333"
        font.pixelSize: 18
        font.bold: true
        bottomPadding: 8
    }
    component Choice: Item {
        id: choice
        required property var modelData
        signal tapped()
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
                source: choice.modelData.icon
                mipmap: true
            }
            Text {
                width: 80
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
                maximumLineCount: 2
                elide: Text.ElideRight
                text: choice.modelData.title
                color: "#333"
                font.pixelSize: 12
            }
        }

        TapHandler {
            onTapped: choice.tapped()
        }
    }

    // The other apps, with the open windows above them, scrolling along
    GridView {
        id: grid
        visible: snapshot.choosing
        anchors.fill: parent
        anchors.margins: 16
        clip: true
        cellWidth: 88
        cellHeight: 88
        model: snapshot.otherApps
        delegate: Choice {
            onTapped: snapshot.openApp(modelData)
        }
        header: Column {
            width: grid.width

            Text {
                visible: text !== ""
                width: parent.width
                text: snapshot.problem
                wrapMode: Text.Wrap
                color: "#cc3f4e"
                font.pixelSize: 12
                bottomPadding: 12
            }
            Heading {
                visible: snapshot.windows.length > 0
                text: "Open now"
            }
            Flow {
                width: parent.width
                bottomPadding: 12

                Repeater {
                    model: snapshot.windows
                    Choice {
                        onTapped: snapshot.choose(modelData.pid, modelData.windowId, modelData.app)
                    }
                }
            }
            Heading { text: "All apps" }
        }
    }

    // The app being opened, until its window shows up
    Column {
        visible: snapshot.opening !== null
        anchors.centerIn: parent
        spacing: 8

        Image {
            anchors.horizontalCenter: parent.horizontalCenter
            width: 64
            height: 64
            source: snapshot.opening?.icon ?? ""
            mipmap: true
        }
        Text {
            text: "Opening " + snapshot.appName + "…"
            color: "#888"
            font.pixelSize: 13
        }
    }

    // The chosen window
    LiveWindow {
        id: live
        visible: snapshot.chosen
        anchors.fill: parent
        full: snapshot.maximized
        // Open, each thing in it is where it is in the window, for the mouse
        part: snapshot.open && !catchUp.running ? snapshot.windowSize : Qt.size(0, 0)
        onStarted: {
            snapshot.restoring = false
            snapshot.text = JSON.stringify({ pid: snapshot.pid, id: snapshot.windowId, app: snapshot.appName })
            snapshot.takeShape()
            snapshot.findSmallest()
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
            } else if (behind.pressed()) {
                // Held still in the middle of a drag: the app would become the active one, and that ends the drag
                return
            } else if (!placed) {
                // Only tried once per spot: without the permission, macOS would keep asking
                placed = true
                // Not known yet, like before the permission was given
                if (snapshot.smallest.width <= 0)
                    snapshot.findSmallest()
                apps.placeWindow(snapshot.pid, snapshot.windowId, now)
                ended = apps.windowRect(snapshot.pid, snapshot.windowId)
                takeSize()
            } else {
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
            if (ended.width > 0 && (Math.abs(ended.width - last.width) > 1 || Math.abs(ended.height - last.height) > 1)) {
                snapshot.sizedThere = true
                snapshot.screenAreaWanted(Qt.rect(last.x, last.y, ended.width, ended.height))
            }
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
