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
        anchors.fill: parent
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
        onLoadingChanged: (loading) => {
            if (loading.status === WebEngineView.LoadSucceededStatus)
                web.contentShown()
            if (loading.status !== WebEngineView.LoadSucceededStatus || web.pendingScroll === null)
                return
            rescroll.left = 10
            rescroll.start()
        }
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