import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtWebEngine

// A web page with back, forward and reload buttons and an address field.
// Works inside a component or anywhere else. Its own bar can be hidden (showBar) when they're shown elsewhere,
// like on a maximized component's tab (MaximizedViewItem), which works the page through `page`.
Item {
    id: web

    // What to open first, opened like what's typed in the address field. ComponentFrame fills it in.
    // Afterwards it follows the page that's open, so it can be saved.
    property string text
    // The page's own title, for the component's title on the workspace (Workspace.qml componentTitle())
    readonly property string title: page.title
    // The site's icon, for the component's label (ComponentFrame). Empty when it has none, or until it's loaded.
    readonly property url ownIcon: page.icon
    // False to hide the bar across the top; the page then fills all of it
    property bool showBar: true
    // The page, for buttons kept outside it
    property alias page: page
    // How much it's shrunk where it's shown (ComponentFrame's shrink): 1 when shown at the size it's laid out at.
    // The page is painted at the size it's shown at and zoomed out by this much instead of painted full size and
    // shrunk as a picture, which would blur it. Web pages can only zoom between 0.25 and 5.
    property real shrink: 1
    readonly property real pageZoom: Math.min(5, Math.max(0.25, shrink))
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
        // In the page's own pixels, which are zoomed by pageZoom
        const at = page.mapFromItem(web, point)
        at.x /= page.zoomFactor
        at.y /= page.zoomFactor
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

    // Opens what was typed: a web address (like apple.com or chrome://gpu), or a Google search for anything else
    function go(typed) {
        const text = typed.trim()
        if (text === "")
            return
        if (text.includes("://") || text.includes(".") && !text.includes(" "))
            page.url = text.includes("://") ? text : "https://" + text
        else
            page.url = "https://www.google.com/search?q=" + encodeURIComponent(text)
    }

    // The bar across the top
    RowLayout {
        id: bar
        visible: web.showBar
        width: parent.width
        spacing: 2

        ToolButton {
            text: "‹"
            enabled: page.canGoBack
            onClicked: page.goBack()
        }
        ToolButton {
            text: "›"
            enabled: page.canGoForward
            onClicked: page.goForward()
        }
        ToolButton {
            text: "↻"
            onClicked: page.reload()
        }
        TextField {
            Layout.fillWidth: true
            text: page.url
            selectByMouse: true
            onAccepted: web.go(text)
        }
    }

    // The page itself, filling the space below the bar
    // It's pageZoom times its space's size and grown back by as much, so it's painted at the size it's shown at.
    // While a page is full screen (like a YouTube video), it's moved into a window of its own, which macOS shows
    // full screen in a space of its own, as browsers do, and fills it at its own size.
    WebEngineView {
        id: page
        parent: isFullScreen ? fullScreenWindow.contentItem : web
        y: isFullScreen ? 0 : web.showBar ? bar.height + 4 : 0
        width: isFullScreen ? parent.width : web.width * web.pageZoom
        height: isFullScreen ? parent.height : (web.height - y) * web.pageZoom
        scale: isFullScreen ? 1 : 1 / web.pageZoom
        transformOrigin: Item.TopLeft
        zoomFactor: isFullScreen ? 1 : web.pageZoom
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
        onLoadingChanged: (loading) => {
            // The page that asked is gone
            if (loading.status === WebEngineView.LoadStartedStatus) {
                permissionPrompt.clear()
                screenSharePicker.cancel()
            }
            if (loading.status === WebEngineView.LoadSucceededStatus)
                web.contentShown()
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