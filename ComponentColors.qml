pragma Singleton

import QtQuick

// The colours a component's tab bar can have when it's expanded (ExpandedNavigationContainerItem). Add new ones here
// and to `all`.
QtObject {
    // All light, about as light as the green
    readonly property color green: "#a6eea9"
    readonly property color orange: "#ffc99a"
    readonly property color blue: "#a6d4f5"
    readonly property color red: "#f5a8a8"
    readonly property color purple: "#dba8ee"
    readonly property color violet: "#bbb0f5"
    readonly property color yellow: "#f7e7a1"
    // White, a very light grey: for content with hardly any colour
    readonly property color white: "#f2f2f4"

    // Every one of them, in order
    readonly property list<color> all: [green, orange, blue, red, purple, violet, yellow, white]

    // The one of them nearest in hue to this colour (ContentColor.of()). White when it's transparent: no colour to go by.
    function nearest(c) {
        if (c.a === 0)
            return white
        let best = white
        let bestDistance = Infinity
        for (const option of all) {
            // White has next to no hue to compare
            if (option.hsvSaturation < 0.05)
                continue
            const d = Math.abs(option.hsvHue - c.hsvHue)
            const distance = Math.min(d, 1 - d)
            if (distance < bestDistance) {
                best = option
                bestDistance = distance
            }
        }
        return best
    }
}
