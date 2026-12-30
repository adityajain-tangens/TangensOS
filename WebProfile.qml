pragma Singleton

import QtCore
import QtQuick
import QtWebEngine

// The browser memory every web page shares (WebViewItem): cookies, logins, the cache and site permissions,
// and the sites allowed to use the camera and microphone.
// Saved to disk, not forgotten when the app quits, so sites like Google remember it between launches.
// Kept in a folder named after storageName, the same for every build.
WebEngineProfile {
    storageName: "Tangens"
    // Off the record is Qt's private browsing, which keeps everything only in memory. It's on unless turned off.
    offTheRecord: false
    // Qt's default user agent names QtWebEngine, which Google treats as a bot and answers with a captcha.
    // It's replaced with Tangens' own name, as Google wants browsers to say who they are when signing in.
    Component.onCompleted: httpUserAgent = httpUserAgent.replace(/ QtWebEngine\/\S+/, "") + " Tangens/1.0"

    // A page sent a notification: macOS shows it
    onPresentNotification: (notification) => WebNotifications.show(notification)

    // A page downloads a file: it's saved to the Downloads folder, Qt's default, numbered if there's one with its name.
    // A link that opened a new page only to download leaves that one empty, so it closes.
    onDownloadRequested: (download) => {
        download.accept()
        const view = download.view
        if (view !== null && ["", "about:blank"].includes(view.url.toString()))
            Qt.callLater(() => view.windowCloseRequested())
    }

    // The sites allowed to use the camera and microphone, kept here because Qt doesn't remember those two. As JSON:
    //     { "https://meet.google.com/": ["camera", "microphone"] }
    // To make Tangens ask again for a site, take it out of this file while Tangens is closed.
    readonly property Settings saved: Settings {
        location: StandardPaths.writableLocation(StandardPaths.AppDataLocation) + "/allowed-sites.ini"
        property string allowedSites: "{}"
    }

    // Whether this site was allowed to use all of these devices ("camera", "microphone")
    function isAllowed(site, devices) {
        const allowed = JSON.parse(saved.allowedSites)[site] ?? []
        return devices.every(d => allowed.includes(d))
    }

    // Remembers that this site can use these devices, along with any it already could
    function allow(site, devices) {
        const sites = JSON.parse(saved.allowedSites)
        sites[site] = [...new Set([...(sites[site] ?? []), ...devices])]
        saved.allowedSites = JSON.stringify(sites)
    }
}
