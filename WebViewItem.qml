import QtQuick
import QtWebEngine

// A web page, filling the whole item. Works inside a component or anywhere else. Its back, forward and reload buttons and
// its address field are on a maximized component's tab (MaximizedViewItem), which works the page through `page` and go().
Item {
    id: web

    // What to open first, opened like what's typed in the address field. ComponentFrame fills it in.
    // Afterwards it follows the page that's open, so it can be saved.
    property string text
    // The page's own title, for the component's title on the workspace (Workspace.qml componentTitle())
    readonly property string title: page.title
    // The site's icon, for the component's label (ComponentFrame). Empty when it has none, or until it's loaded.
    readonly property url ownIcon: page.icon
    // The page, for buttons kept outside it
    property alias page: page
    // How much it's shrunk where it's shown (ComponentFrame's shrink): 1 when shown at the size it's laid out at. Shown much
    // smaller, as on the workspace, the page is smoothed (layer below), so its small text doesn't break up.
    property real shrink: 1
    // Sent each time a page has loaded, so its component's tab takes the page's colour (ComponentFrame)
    signal contentShown()
    // Sent when a link or the page asks for a new tab or window, like Cmd+click, a link that opens in a new tab or a
    // sign-in pop-up, so a new web page can open next to this one (Main.qml). The request has to be opened in that
    // page (request.openIn()) before this returns, or Chromium drops the window it made for it. That window stays
    // linked to this page, so a sign-in pop-up can send its answer back to it and close itself.
    signal openBeside(var request)
    // Sent when the page closes itself (window.close()), like a sign-in page once it's done, so its component goes
    signal closeWanted()
    onTextChanged: if (text !== page.url.toString()) go(text)

    // The size the page is laid out at: this item's size, but only once that has stopped changing for a tenth of a second
    // (pageSizeLater). While this item is being resized (by a corner, the edge between two side by side, ...), it stays as
    // it was, so the page keeps playing as it is: given a new size at every step, it would be laid out again each time,
    // never catch up, and freeze until the resizing stopped. It's laid out once, when it does. The first size it's given
    // at once.
    property size pageSize: Qt.size(0, 0)
    onWidthChanged: sizeChanged()
    onHeightChanged: sizeChanged()
    function sizeChanged() {
        console.log("[resize-log]", Date.now() % 100000, "size", width.toFixed(1), height.toFixed(1), "cover", cover.visible, cover.opacity.toFixed(2))
        if (pageSize.width <= 0 || pageSize.height <= 0) {
            pageSize = Qt.size(width, height)
            return
        }
        // Resized again: the live page is shown again, zoomed to fit (the picture over it would no longer fit)
        uncover()
        pageSizeLater.restart()
    }
    // Stopped: a picture of the page just as it looks now covers it (cover), and once that's taken, the page is given its
    // new size under it (onFrameSwapped below)
    Timer {
        id: pageSizeLater
        interval: 100
        onTriggered: {
            console.log("[resize-log]", Date.now() % 100000, "still: taking picture")
            cover.width = page.width
            cover.height = page.height
            cover.scale = page.scale
            cover.scheduleUpdate()
            coverFade.stop()
            cover.opacity = 1
            cover.visible = true
            web.framesToCover = 2
        }
    }
    // How many more frames the window draws before the picture has been taken and shown: two, as the first may already
    // have been on its way when it was asked for, without it. 0: none being taken.
    property int framesToCover: 0
    Connections {
        target: web.Window.window
        enabled: web.framesToCover > 0
        function onFrameSwapped() {
            if (--web.framesToCover > 0)
                return
            console.log("[resize-log]", Date.now() % 100000, "picture shown, page given", web.width.toFixed(1), web.height.toFixed(1))
            web.pageSize = Qt.size(web.width, web.height)
            uncoverAtLatest.restart()
        }
    }

    // While the page is laid out again at its new size, the engine shows it out of place for a few frames, in the old size
    // or a mix of both. A still picture of how it looked just before covers it meanwhile, so the page changes only once,
    // from how it looked to its new layout. It's taken away when the page says it's laid out at the new size (its message
    // below, onJavaScriptConsoleMessage), a quarter of a second later: its new drawing reaches the screen well after it says
    // so, a tenth of a second or more on a heavy page like YouTube. Or after 0.7 seconds at the latest.
    // It fades out then, so the change from how it looked to its new layout is soft (fadeCover()).
    ShaderEffectSource {
        id: cover
        // Over the page
        z: 1
        sourceItem: page
        live: false
        visible: false
        transformOrigin: Item.TopLeft
    }
    // Takes the picture away at once
    function uncover() {
        if (cover.visible) console.log("[resize-log]", Date.now() % 100000, "picture removed at once")
        coverFade.stop()
        cover.visible = false
        framesToCover = 0
        uncoverSoon.stop()
        uncoverAtLatest.stop()
    }
    // ... or fading out, in a fifth of a second
    function fadeCover() {
        console.log("[resize-log]", Date.now() % 100000, "fade starts", uncoverAtLatest.running ? "(page said done)" : "(half-second limit)")
        uncoverSoon.stop()
        uncoverAtLatest.stop()
        if (cover.visible && !coverFade.running)
            coverFade.start()
    }
    NumberAnimation {
        id: coverFade
        target: cover
        property: "opacity"
        to: 0
        duration: 200
        easing.type: Easing.OutCubic
        onFinished: cover.visible = false
    }
    Timer {
        id: uncoverSoon
        interval: 250
        onTriggered: web.fadeCover()
    }
    Timer {
        id: uncoverAtLatest
        interval: 700
        onTriggered: web.fadeCover()
    }

    // How far the page is scrolled, in the page's own pixels. Until the page has been scrolled back to
    // where it was, that's where it was, so the saved spot isn't lost while the page loads.
    readonly property point scroll: pendingScroll !== null ? pendingScroll : page.scrollPosition
    // Where to scroll to once the page has loaded, or null
    property var pendingScroll: null
    function scrollTo(point) {
        pendingScroll = point
    }

    // Once the page has loaded, scrolls it to pendingScroll several times over a couple of seconds, then stops.
    // Once isn't enough: many pages keep growing after they load, or scroll themselves back to the top.
    Timer {
        id: rescroll
        property int left: 0
        interval: 200
        repeat: true
        onTriggered: {
            page.runJavaScript("window.scrollTo(" + web.pendingScroll.x + ", " + web.pendingScroll.y + ")")
            if (--left > 0)
                return
            stop()
            web.pendingScroll = null
        }
    }

    // What to ask the AI about when it's right-clicked (ComponentFrame): the text selected on the page, if any,
    // the page's title, address and all the text that can be seen on it, and the image at that point, if there is one.
    // Leaves out menus, footers and sidebars, where promotions and link lists usually are, and hidden text.
    function askContext(point, done) {
        // In the page's own pixels
        const at = page.mapFromItem(web, point)
        page.runJavaScript(`(() => {
            const walker = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT)
            const range = document.createRange()
            const seen = []
            for (let node; (node = walker.nextNode());) {
                if (node.textContent.trim() === "" || node.parentElement.closest("nav, footer, aside, script, style, noscript"))
                    continue
                range.selectNodeContents(node)
                const r = range.getBoundingClientRect()
                if (r.width > 0 && r.bottom > 0 && r.top < innerHeight && r.right > 0 && r.left < innerWidth)
                    seen.push(node.textContent.trim())
            }
            const image = document.elementFromPoint(${at.x}, ${at.y})?.closest("img")
            return {
                selected: getSelection().toString(),
                around: document.title + " (" + location.href + ")\\n\\n" + seen.join(" "),
                image: image ? image.currentSrc || image.src : ""
            }
        })()`, (found) => done(found ?? {}))
    }

    // Opens what was typed (in the address field on the tab): a web address (like apple.com or chrome://gpu), or a Google search for anything else
    function go(typed) {
        const text = typed.trim()
        if (text === "")
            return
        if (text.includes("://") || text.includes(".") && !text.includes(" "))
            page.url = text.includes("://") ? text : "https://" + text
        else
            page.url = "https://www.google.com/search?q=" + encodeURIComponent(text)
    }

    // The page itself, at the size it's laid out at (ComponentFrame), never zoomed: shown smaller or bigger, it's shrunk
    // or grown as a picture. So moving it, growing or shrinking it, or zooming the workspace never asks the page to draw
    // itself again: it would only catch up a moment later, and jump. Only a new size it's laid out at does (a new shape,
    // like dragging the edge between two side by side): then it reflows, like a browser window being resized.
    // While a page is full screen (like a YouTube video), it's moved into a window of its own, which macOS shows
    // full screen in a space of its own, as browsers do, and fills it.
    WebEngineView {
        id: page
        parent: isFullScreen ? fullScreenWindow.contentItem : web
        // At the size it's laid out at (pageSize), from the top left; full screen, its window's
        width: isFullScreen ? parent.width : web.pageSize.width
        height: isFullScreen ? parent.height : web.pageSize.height
        // While this item's size is new but it's still laid out at the old one, it's zoomed evenly, from the top left, just
        // enough to cover this item: nothing squashed and no gap, and what reaches past the right or bottom edge is cut off
        // (the component cuts it to its own shape) until it's laid out at the new size
        transformOrigin: Item.TopLeft
        scale: isFullScreen ? 1 : Math.max(web.width / Math.max(1, web.pageSize.width),
                                           web.height / Math.max(1, web.pageSize.height))
        // Shown at under three quarters of its size, it's drawn into a picture that keeps smaller and smaller copies of
        // itself (mipmaps), and shown from the one closest in size: smooth, rather than its text breaking up. Only then, as
        // it takes a little more work each time the page changes. Never while it's full screen.
        layer.enabled: !isFullScreen && web.shrink < 0.75
        layer.mipmap: true
        layer.smooth: true
        settings.fullScreenSupportEnabled: true
        onFullScreenRequested: (request) => {
            request.accept()
            if (request.toggleOn)
                fullScreenWindow.showFullScreen()
            else
                fullScreenWindow.close()
        }
        // Remembers cookies and logins between launches (WebProfile.qml)
        profile: WebProfile
        url: "https://www.google.com"
        onUrlChanged: web.text = url.toString()
        onNewWindowRequested: (request) => web.openBeside(request)
        onWindowCloseRequested: web.closeWanted()
        // Qt shows no prompt of its own: until this is answered, the page just waits
        onPermissionRequested: (permission) => {
            if (!screenSharePicker.confirm(permission))
                permissionPrompt.ask(permission)
        }
        // Only on for the moment after something is picked: while it's on, a page that names a screen itself gets to
        // capture it without anyone being asked
        settings.screenCaptureEnabled: screenSharePicker.picked
        onDesktopMediaRequested: (request) => screenSharePicker.ask(request)
        // The page says each time it's laid out at a new size, two frames after it was given it, so once it has drawn it:
        // "laid out" and its size (the script below). At the size it's been given, the picture over it can go soon after.
        onJavaScriptConsoleMessage: (level, message) => {
            const said = message.match(/^tangens-laid-out (\d+) (\d+)$/)
            if (said) console.log("[resize-log]", Date.now() % 100000, "page says laid out", said[1], said[2], "wanted", web.pageSize.width, web.pageSize.height)
            if (said && cover.visible && Math.abs(said[1] - web.pageSize.width) <= 1
                    && Math.abs(said[2] - web.pageSize.height) <= 1)
                uncoverSoon.restart()
        }
        onLoadingChanged: (loading) => {
            // The page that asked is gone
            if (loading.status === WebEngineView.LoadStartedStatus) {
                permissionPrompt.clear()
                screenSharePicker.cancel()
            }
            if (loading.status === WebEngineView.LoadSucceededStatus) {
                web.contentShown()
                runJavaScript(`addEventListener("resize", () => requestAnimationFrame(() => requestAnimationFrame(() =>
                    console.log("tangens-laid-out " + innerWidth + " " + innerHeight))))`)
            }
            if (loading.status !== WebEngineView.LoadSucceededStatus || web.pendingScroll === null)
                return
            rescroll.left = 10
            rescroll.start()
        }
    }

    // Asks whether the page can use things like the camera, across the top of the page, full screen or not
    PermissionPrompt {
        id: permissionPrompt
        parent: page.parent
        y: page.y
        width: parent.width
    }

    // Picks what to share when the page wants to share the screen, below that prompt if both are shown
    ScreenSharePicker {
        id: screenSharePicker
        parent: page.parent
        y: page.y + (permissionPrompt.visible ? permissionPrompt.height : 0)
        width: parent.width
        height: Math.min(implicitHeight, parent.height - y)
        site: page.url.toString()
    }

    // The window a full-screen page is shown in. Not tied to the app's window, so it gets a space of its own.
    Window {
        id: fullScreenWindow
        transientParent: null
        color: "black"
        title: page.title
        // Left another way, like the green button or swiping out of its space: the page leaves full screen too
        property bool entered: false
        onVisibilityChanged: {
            if (visibility === Window.FullScreen)
                entered = true
            else if (entered && page.isFullScreen) {
                entered = false
                page.triggerWebAction(WebEngineView.ExitFullScreen)
            }
        }
        onVisibleChanged: if (!visible) entered = false

        // Esc leaves full screen, as in a browser
        Shortcut {
            sequence: "Esc"
            onActivated: page.triggerWebAction(WebEngineView.ExitFullScreen)
        }
    }
}