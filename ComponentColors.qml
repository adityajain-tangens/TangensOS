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

    // The glow under a group's components on the workspace (ComponentFrame.qml), for each of them: the same hue, as
    // colourful as the prototype makes a group's glow (palette.js glow(), config.js SURFACE GROUP: as colourful as the
    // hue can be there, times 0.85 and at most 0.2, at whichever lightness from 0.68 to 0.82 allows most, in OKLab).
    // Worked out once from the colours above, with the prototype's own maths.
    readonly property color greenGlow: "#47d159"
    readonly property color orangeGlow: "#f3993e"
    readonly property color blueGlow: "#40aff2"
    readonly property color redGlow: "#f2616b"
    readonly property color purpleGlow: "#c869e9"
    readonly property color violetGlow: "#9a84f0"
    readonly property color yellowGlow: "#dfc446"
    // For white: the prototype's glow for a group with no colour, white with a hint of cold blue
    readonly property color whiteGlow: "#fafcff"

    // The glow for one of the colours above
    function glowOf(c) {
        const glows = [greenGlow, orangeGlow, blueGlow, redGlow, purpleGlow, violetGlow, yellowGlow, whiteGlow]
        for (let i = 0; i < all.length; ++i)
            if (Qt.colorEqual(all[i], c))
                return glows[i]
        return whiteGlow
    }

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
