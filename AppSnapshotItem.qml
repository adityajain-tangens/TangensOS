pragma ComponentBehavior: Bound

import QtQuick

// First, a grid of the windows open on this Mac to choose from, each with its app's icon. Once one is
// chosen, a picture of it fills the whole item instead (AppWindows.mm takes it).
// While maximized, the app's real window is put right over it, the same size, so the app can be used
// as if it were the component. It's put there once the component stops moving or changing size.
// After that, moving or resizing the app's window moves or resizes the component to match.
// On the workspace at full size it's put there too, if the app agrees to be exactly that size. If it doesn't, the picture
// stays, and so it does while things move. The pictures are taken with the window at the size this item is laid out at.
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
    // Shrunk back: a new picture, showing the app as it was left, and the component takes its shape
    onMaximizedChanged: if (!maximized) takePicture(true)

    // True while the component can be used on the workspace, at full size, and while something is moving there, or in
    // front of it, that the app's window would be in the way of. ComponentFrame fills them in.
    property bool usable: false
    property bool away: false
    // Zoomed out, or another one maximized: a new picture, if the app was used since the last one
    onUsableChanged: if (!usable && !maximized && used) takePicture(false)
    property bool used: false
    // True while the app's window is over it on the workspace
    property bool windowShown: false
    // True when it's just a picture, with nothing in it to click
    readonly property bool previewOnly: chosen && !windowShown

    // Takes a new picture, with the window at the size this item is laid out at. `reshape`: whether the component then
    // takes its shape. The size is read a moment later, once the component is laid out for where it is now.
    property bool takingPicture: false
    property bool reshape: true
    function takePicture(reshape) {
        if (pid === 0)
            return
        takingPicture = true
        used = false
        snapshot.reshape = reshape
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
        onTriggered: apps.capture(snapshot.pid, snapshot.windowId)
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
        shownWindow: snapshot.windowShown || follow.placed ? snapshot.windowId : 0
        onCaptured: (image, windowId) => {
            picture.source = image
            snapshot.restoring = false
            snapshot.takingPicture = false
            snapshot.windowId = windowId
            snapshot.text = JSON.stringify({ pid: snapshot.pid, id: windowId, app: snapshot.appName })
        }
        onFailed: (error) => {
            snapshot.takingPicture = false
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
                    snapshot.takingPicture = true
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
            if (status === Image.Ready && snapshot.reshape && Math.abs(aspect * snapshot.height / snapshot.width - 1) > 0.01)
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
    // Within a pixel, as the corners are rounded
    function near(a, b) {
        return Math.abs(a.x - b.x) <= 1 && Math.abs(a.y - b.y) <= 1
            && Math.abs(a.width - b.width) <= 1 && Math.abs(a.height - b.height) <= 1
    }

    // On the workspace: once this item has held still for a moment, any of it in sight, the app's window is given its
    // place and size while still behind Tangens. Only if it takes them is it brought in front. It can reach past the
    // screen's sides and bottom, but macOS lets no window go above the top: there it's as tall as what's in sight.
    Timer {
        id: place
        interval: 100
        repeat: true
        running: snapshot.usable && !snapshot.away && !snapshot.maximized && !snapshot.takingPicture
                 && !snapshot.restoring && snapshot.pid !== 0 && snapshot.windowId !== 0
        // "wait" for it to hold still, "fit" the window, "shown", or "left" alone: moved away by hand, or closed
        property string step: "wait"
        property rect last
        // How many checks in a row the window hasn't been where it should
        property int misses: 0
        // The place the app wouldn't take: not tried again there. All of it in sight, it's the size it wouldn't take, so
        // it isn't tried anywhere until the component has another.
        property rect refused
        property bool refusedSize: false
        // How many checks until the app is asked again, when it didn't answer
        property int pause: 0
        // How many times it was brought forward and still isn't in front
        property int tries: 0

        // Tangens comes back in front, showing the picture
        function putAway() {
            if (snapshot.windowShown) {
                snapshot.windowShown = false
                snapshot.Window.window.raise()
            }
            step = "wait"
        }
        onRunningChanged: if (!running) { putAway(); last = Qt.rect(0, 0, 0, 0) }
        onTriggered: {
            const ours = snapshot.Window.window
            const whole = snapshot.screenRect()
            const cut = Math.max(0, ours.y - whole.y)
            const now = Qt.rect(whole.x, whole.y + cut, whole.width, whole.height - cut)
            if (!snapshot.near(now, last)) {
                last = now
                putAway()
                return
            }
            if (step === "wait") {
                const sameSize = now.width === refused.width && now.height === refused.height
                if (pause > 0) {
                    --pause
                    return
                }
                if (sameSize && (refusedSize || snapshot.near(now, refused)) || now.height <= 0 || now.y >= ours.y + ours.height
                    || now.x + now.width <= ours.x || now.x >= ours.x + ours.width)
                    return
                misses = 0
                tries = 0
                if (apps.fitWindow(snapshot.pid, snapshot.windowId, now))
                    step = "fit"
                else
                    pause = 20
                return
            }
            if (step === "left")
                return
            const fits = snapshot.near(apps.windowBounds(snapshot.windowId), now)
            if (fits)
                misses = 0
            else
                ++misses
            if (step === "fit" && fits) {
                step = "shown"
                snapshot.windowShown = true
                snapshot.used = true
                apps.raiseWindow(snapshot.pid, snapshot.windowId)
            } else if (step === "fit" && misses >= 10) {
                // It won't be that size, or there: the picture stays
                refused = now
                refusedSize = cut === 0 && now.x >= ours.x && now.x + now.width <= ours.x + ours.width
                              && now.y + now.height <= ours.y + ours.height
                step = "wait"
                if (refusedSize)
                    snapshot.takePicture(false)
            } else if (step === "shown" && misses >= 3) {
                step = "left"
                snapshot.windowShown = false
            } else if (step === "shown") {
                // Clicking Tangens brings it to the front: the app's window stays over it. With another window between
                // them, it has to be brought forward, a few times at most. One of its app's own that's still there
                // after that stays in front of it, like a dialog.
                if (apps.keepBehind(ours, snapshot.pid, snapshot.windowId, tries >= 3))
                    tries = 0
                else if (ours.active && tries < 20) {
                    ++tries
                    apps.bringForward(ours, snapshot.pid, snapshot.windowId)
                }
            }
        }
    }

    // While maximized, checks where this item and the app's window are on screen. Once the item has
    // held still for a moment, the window is put over it, and again each time the item is moved or
    // resized after that. Once it's there, a window moved or resized by hand takes the item with it.
    Timer {
        id: follow
        interval: 100
        repeat: true
        running: snapshot.maximized && !snapshot.leaving && snapshot.pid !== 0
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
