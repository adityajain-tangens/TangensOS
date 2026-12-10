pragma Singleton

import QtQuick

// How big components are when maximized (MaximizedViewItem). ComponentFrame lays each component out at the size it has
// maximized on its own (single()), so that's the size it's shown at there. Change the size here and both follow.
Item {
    // Of the window, how much of its width and its height the maximized components take, their tabs included
    readonly property real widthShare: 0.8
    readonly property real heightShare: 0.9

    // The space above each one for its tab, with its X button: the button, the size set in GlassButton.qml
    // (orbSize, read from this one, which isn't shown), and 10 pixels below it
    GlassButton { id: closeSizing; visible: false }
    readonly property real closeSpace: closeSizing.orbSize + 10

    // The size of a component of this shape (width divided by height) maximized on its own in a window this size:
    // the component only, not its tab above it
    function single(windowWidth, windowHeight, aspect) {
        const height = Math.min(windowHeight * heightShare - closeSpace, windowWidth * widthShare / aspect)
        return Qt.size(height * aspect, height)
    }
}
