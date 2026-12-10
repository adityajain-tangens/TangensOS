#pragma once

#include <QCursor>
#include <QObject>
#include <QPoint>
#include <QtQml/qqmlregistration.h>

// Where the mouse is on the screen, wherever it is, without a HoverHandler (which would take the hovering
// from the ones under it). GlassButton reads it to lean toward the mouse while it's near but outside the button.
class MousePosition : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON

public:
    using QObject::QObject;

    // In screen coordinates, for Item.mapFromGlobal()
    Q_INVOKABLE QPoint position() const { return QCursor::pos(); }
};
