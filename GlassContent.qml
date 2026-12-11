import QtQuick

// What goes inside a GlassButton, under its orb. Build button content on this, like CloseIcon.
// It's made to fill the space inside the button's padding, so it needs no size of its own.
Item {
    // Called by the GlassButton when the mouse comes over it (true) and leaves it (false).
    // Does nothing here; content that changes on hover gives its own version.
    function orbHovered(hovered: bool) {}
    // Called by the GlassButton when it's pressed (true) and let go (false). Like orbHovered(), does nothing here.
    function orbPressed(pressed: bool) {}
}
