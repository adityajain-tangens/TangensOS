pragma Singleton

import QtQuick
import QtWebEngine

// The browser memory every web page shares (WebViewItem): cookies, logins, the cache and site permissions.
// Saved to disk, not forgotten when the app quits, so sites like Google remember it between launches.
// Kept in a folder named after storageName, the same for every build.
WebEngineProfile {
    storageName: "Tangens"
    // Off the record is Qt's private browsing, which keeps everything only in memory. It's on unless turned off.
    offTheRecord: false
    // Qt's default user agent names QtWebEngine, which Google treats as a bot and answers with a captcha.
    // Dropping that word leaves a plain Chrome user agent, still with the Chrome version Qt really runs.
    Component.onCompleted: httpUserAgent = httpUserAgent.replace(/ QtWebEngine\/\S+/, "")
}
