pragma Singleton

import QtQuick

// How big components are when maximized (MaximizedViewItem). ComponentFrame lays each component out at the size it has
// maximized on its own (single()), so that's the size it's shown at there. Change the size here and both follow.
Item {
    // Where maximized components go in the window, their tabs included, like the prototype's (config.js FOCUS): nearly
    // all of it, 24 pixels in from the left and right, 39 from the top, and ending 115 above the bottom (room for the
    // scrollbar and the bar at the bottom, 24 pixels between each)
    readonly property real sideMargin: 24
    readonly property real topMargin: 39
    readonly property real bottomMargin: 115
    // Two side by side: this far apart (config.js SPLIT GAP)
    readonly property real splitGap: 12
    // That place, in a window this size
    function area(windowWidth, windowHeight) {
        return Qt.rect(sideMargin, topMargin, Math.max(1, windowWidth - 2 * sideMargin),
                       Math.max(1, windowHeight - topMargin - bottomMargin))
    }

    // The space above each one for its tab, with its X button
    readonly property real closeSpace: 48
    // How big the X button and the one next to it are, and the X button shown on the workspace (ComponentFrame)
    readonly property real buttonSize: 25
    // The space the X button and the two to its left (fill the window, picture in picture) take beside the tab: all three, this
    // far apart, and 10 pixels
    readonly property real buttonGap: 8
    readonly property real buttonsSpace: 3 * buttonSize + 2 * buttonGap + 10

    // The size of a component of this shape (width divided by height) maximized on its own in a window this size:
    // the component only, not its tab above it
    function single(windowWidth, windowHeight, aspect) {
        const place = area(windowWidth, windowHeight)
        const height = Math.min(place.height - closeSpace, place.width / aspect)
        return Qt.size(height * aspect, height)
    }
    // The shapes a component can have to be no smaller than this there, as far as it fits: from the narrowest to the widest
    function shapesFor(windowWidth, windowHeight, smallest) {
        const place = area(windowWidth, windowHeight), height = place.height - closeSpace
        return { from: Math.min(smallest.width, place.width) / height, to: place.width / Math.max(1, Math.min(smallest.height, height)) }
    }
}
