import QtQuick
import QtQuick.Controls
import "LiftKeyframes.js" as LiftKeyframes

// The app's only window. It always fills the screen between the menu bar and the Dock, but without macOS's own full screen: that has
// a desktop of its own, where other apps' windows can't come, so using one (AppSnapshotItem.qml) would switch to another desktop.
ApplicationWindow {
    id: window
    x: freeArea.x
    y: freeArea.y
    width: freeArea.width
    height: freeArea.height
    // Asked again whenever the space on the screen changes, like when the Dock is resized or hidden
    readonly property rect freeArea: {
        Screen.desktopAvailableWidth
        Screen.desktopAvailableHeight
        return appWindows.freeArea()
    }
    visible: true
    flags: Qt.Window | Qt.FramelessWindowHint
    title: "Tangens"

    AppWindows {
        id: appWindows
    }

    // The components on the workspace and where they sit on it (WorkspaceModel.cpp)
    WorkspaceModel {
        id: componentList
        // The gap the snapping tool keeps between components (LiftKeyframes.js)
        componentGap: LiftKeyframes.snapGap
    }

    // What was done to them, to undo and redo it (UndoHistory.h)
    UndoHistory {
        id: history
        model: componentList
        shown: maximizedView.frames.map(f => f.place.componentId)
        // Not while two are changing places in a fan, or the maximized ones are on their way in or out
        readonly property bool ready: workspace.swappedBack === null && (maximizedView.frames.length === 0 || maximizedView.settled)
        onRestored: (gone) => {
            workspace.swapRestored()
            if (maximizedView.frames.length > 0)
                maximizedView.showRestored(gone)
        }
        onTextRestored: (id, text) => workspace.allFrames().find(f => f.componentId === id).loadedItem.putBack(text)
        function go(redo) {
            if (!ready)
                return
            if (redo)
                history.redo()
            else
                history.undo()
        }
    }
    Shortcut {
        sequences: [StandardKey.Undo]
        onActivated: history.go(false)
    }
    Shortcut {
        sequences: [StandardKey.Redo]
        onActivated: history.go(true)
    }

    // Everything behind the lens. While the lens is large, it's all drawn as one picture, blurred a little and made paler
    // (shaders/veil.frag), more and more as the lens grows, so it steps back. The rest of the time it's drawn as usual.
    Item {
        id: behindLens
        anchors.fill: parent
        enabled: !pip.pressed
        // Not yet while the lens only swells under the pointer: there's none to see then
        layer.enabled: lens.sphere.veil > 0.001
        layer.effect: ShaderEffect {
            // Each property here reaches the shader as the value with the same name; the picture is given as `source`
            property var source
            property size itemSize: Qt.size(width, height)
            property real amount: lens.sphere.veil
            fragmentShader: "qrc:/shaders/veil.frag.qsb"
        }

        Workspace {
            id: workspace
            anchors.fill: parent
            components: componentList
            // The maximized ones, shown in their places meanwhile (and so in the lens's picture of it)
            maximizedFrames: maximizedView.frames
            lensScale: lens.camScale
            // Gets no clicks, drags, pinches or wheel turns while a component is maximized
            enabled: maximizedView.frames.length === 0
            barTyping: searchBar.typing
            onComponentClicked: (frame) => maximizedView.show(frame)
            onFannedClicked: (frame) => maximizedView.swapIn(frame)
            onFannedDragged: (frame) => maximizedView.pullOut(frame)
            fansHeld: maximizedView.carrying || maximizedView.handling || maximizedView.shrinking || maximizedView.switching
            onUndoWanted: (redo) => history.go(redo)
            onAskAbout: (context, scenePosition) => askPopup.ask(context, scenePosition)
            // A web page that closed itself, like a sign-in page once it's done: its component is deleted. If it's the only
            // one maximized, they shrink back first, and it's deleted once it's back on the workspace. With others fanned
            // behind it, the first of them takes its place.
            onCloseWanted: (frame) => {
                const place = frame.place, next = frame.maximized ? workspace.fannedBehind(place)[0] : undefined
                if (next !== undefined && maximizedView.swapIn(next))
                    workspace.remove(place)
                else if (!frame.maximized || maximizedView.drop(frame))
                    workspace.remove(frame)
                else {
                    closeAfterHide.frame = frame.place
                    maximizedView.hide()
                }
            }
            // A link Cmd+clicked on a web page, or a pop-up it opens: a new web page next to that one, showing Chromium's
            // new window, maximized too if that one is (or picture in picture), like Cmd+T. It has to be opened in it right away (WebViewItem).
            onOpenBeside: (frame, request) => {
                const added = workspace.addBeside(frame, { item: "WebViewItem" })
                request.openIn(added.loadedItem.page)
                if (frame.usable)
                    maximizedView.show(added, undefined, 1, frame)
            }
        }

        // The UI on top of the workspace, which doesn't scroll or zoom with it (OverlayView.qml)
        OverlayView {
            anchors.fill: parent
            workspace: workspace
            enabled: maximizedView.frames.length === 0
        }

        // A clicked component, shown big and usable, in front of the workspace and OverlayView (MaximizedViewItem.qml)
        MaximizedViewItem {
            id: maximizedView
            anchors.fill: parent
            workspace: workspace
            clearLayer: clearLayer
            pip: pip
            // Gets no clicks, drags, pinches or wheel turns while the pointer is on the lens, or holds it: those are the lens's
            enabled: !lens.pointed && !lens.held
        }
    }

    // What the glass buttons in front of all that bend. Nothing while it's veiled: they'd show it without its veil.
    readonly property Item glassBackdrop: behindLens.layer.enabled ? null : behindLens

    // In front of that, clear: the placeholder for a component carried out of the lens (MaximizedViewItem.qml puts it here)
    Item {
        id: clearLayer
        anchors.fill: parent
    }

    // The bar at the bottom to ask the AI or add something, behind the lens so the large one covers it (SearchBarItem.qml).
    // What's added goes in the middle of the workspace's view. With a component maximized, it's shown maximized too, in
    // the middle of the ones in view, or right of the one the AI is asked about. The AI is then asked about the one last clicked (askedFrame).
    SearchBarItem {
        id: searchBar
        // Out of the way of a component filling the window
        visible: maximizedView.filledFrame === null
        backdrop: window.glassBackdrop
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        // Level with undo and redo (TopMostViewItem.qml)
        anchors.bottomMargin: 19
        actions: workspace.addActions
        appActions: () => appWindows.openWindows().concat(appWindows.otherApps()).map(workspace.appAction)
        findComponents: (typed) => workspace.findComponents(typed)
        // Says what the AI is asked about, when it's something it can be given
        hint: ["WebViewItem", "TextFieldItem", "ImageItem"].includes(maximizedView.askedFrame?.item)
              ? "Ask about " + (workspace.componentTitle(maximizedView.askedFrame) || "this") + "…" : "Type to create…"
        onPicked: (action, text) => {
            // Nothing can be shown beside them while they're shrinking back or changing
            if (maximizedView.shrinking || maximizedView.switching)
                return
            if (action.frame) {
                openFound(action.frame)
                return
            }
            // What's in it is read before the answer's note opens beside it, as that changes what can be seen of it.
            // Not at any spot in it, unlike a right click, so no image on a web page or in a grid.
            const about = maximizedView.askedFrame?.loadedItem ?? null
            if (action.asks && about !== null && "askContext" in about)
                about.askContext(Qt.point(-1, -1), (found) => add(action, text, found))
            else
                add(action, text)
        }
        // One that's on the workspace already: opened like when it's clicked there, or the one it's fanned behind; or
        // beside the ones shown, from a copy of it that joins their group
        function openFound(frame) {
            if (maximizedView.frames.length > 0)
                maximizedView.show(workspace.copyInto(frame, maximizedView.askedFrame), undefined, 1)
            else
                maximizedView.show(frame.fanned ? workspace.allFrames().find(f => f.componentId === frame.stackedOn) : frame)
            finish()
        }
        function add(action, text, context) {
            const beside = maximizedView.askedFrame
            // Kept with the ones shown, so it opens with them next time
            const added = beside !== null ? workspace.addBeside(beside, action, text, context) : workspace.addInView(action, text)
            if (added === null)
                return
            if (beside !== null)
                maximizedView.show(added, undefined, 1, context !== undefined ? beside : null)
            finish()
        }
    }

    // Where the bar is over a real app, the mouse is the bar's (WindowBehind.mm)
    WindowBehind {
        inFront: searchBar
    }

    // The lens at the bottom left while components are maximized: clicked, back out to the workspace (LensItem.qml)
    LensItem {
        id: lens
        anchors.fill: parent
        enabled: !pip.pressed
        maximizedView: maximizedView
        workspace: workspace
    }
    WindowBehind {
        inFront: lens
    }

    // Undo and redo, in front of everything, even the maximized components (TopMostViewItem.qml)
    TopMostViewItem {
        anchors.fill: parent
        visible: maximizedView.filledFrame === null
        backdrop: window.glassBackdrop
        canUndo: history.ready && history.canUndo
        canRedo: history.ready && history.canRedo
        onUndoClicked: history.undo()
        onRedoClicked: history.redo()
    }

    // One component kept small in a corner, in front of all that (PictureInPictureItem.qml). It stays there whatever is
    // maximized, or when nothing is.
    PictureInPictureItem {
        id: pip
        anchors.fill: parent
        backdrop: window.glassBackdrop
        title: frame !== null ? workspace.componentTitle(frame) : ""
        onBackClicked: maximizedView.fromPip()
    }
    WindowBehind {
        inFront: pip.overApps
    }

    // Cmd+T while a web page is maximized, like a new tab: a new web page next to it on the workspace, shown maximized too.
    // Right of the one last clicked, or else of the first.
    Shortcut {
        sequence: StandardKey.AddTab
        enabled: maximizedView.frames.some(f => f.item === "WebViewItem")
        onActivated: {
            const asked = maximizedView.askedFrame
            const page = asked.item === "WebViewItem" ? asked : maximizedView.frames.find(f => f.item === "WebViewItem")
            maximizedView.show(workspace.addBeside(page, { item: "WebViewItem" }), undefined, 1, page)
        }
    }

    // TEMPORARY, until there's a real way to delete components: Delete, or Cmd+Backspace on keyboards without it, deletes
    // the maximized component, once it's back on the workspace. With several maximized, the focused one, or else the first.
    // Not while typing: the keys are the text's then. Only text items have readOnly.
    Shortcut {
        sequences: ["Delete", "Ctrl+Backspace"] // Ctrl is Cmd on a Mac
        autoRepeat: false
        enabled: maximizedView.frames.length > 0 && !maximizedView.switching && activeFocusItem?.readOnly !== false
                 && !pip.holds(activeFocusItem)
        onActivated: {
            let item = activeFocusItem
            while (item && !maximizedView.frames.includes(item))
                item = item.parent
            workspace.closeWanted(item ?? maximizedView.frames[0])
        }
    }

    // The component to delete once the maximized ones are back on the workspace (Workspace's onCloseWanted)
    Connections {
        id: closeAfterHide
        property ComponentFrame frame: null
        target: maximizedView
        enabled: frame !== null
        function onFramesChanged() {
            if (maximizedView.frames.length > 0)
                return
            workspace.remove(closeAfterHide.frame)
            closeAfterHide.frame = null
        }
    }

    // A card to ask the AI about something right-clicked, in front of everything (AskPopupItem.qml)
    AskPopupItem {
        id: askPopup
    }
}
