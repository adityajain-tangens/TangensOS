import QtQuick

// A copy of another component: a live picture of it, so it always shows what that one does. Clicked, the one it's a copy
// of is opened in its place (MaximizedViewItem.qml toShow()), and goes back to its own place after.
Item {
    id: copy

    // The id of the one it's a copy of (ComponentFrame componentId), kept as this one's text so it's saved with it
    property string text
    // The one it's a copy of (ComponentFrame fills it in); null when it's gone
    property ComponentFrame original: null
    // Its site's or app's icon, for the label when zoomed out
    readonly property var ownIcon: original?.loadedItem?.ownIcon ?? ""

    clip: true

    // Keeps its shape: as big as it takes to fill the copy, what doesn't fit cut off at the bottom or the right
    ShaderEffectSource {
        readonly property real shape: sourceItem !== null && sourceItem.height > 0 ? sourceItem.width / sourceItem.height : 1
        width: Math.max(copy.width, copy.height * shape)
        height: width / shape
        sourceItem: copy.original?.loadedItem ?? null
        mipmap: true
    }
}
