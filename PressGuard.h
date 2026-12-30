#pragma once

#include <QMouseEvent>
#include <QPointer>
#include <QQuickItem>
#include <QQuickWindow>
#include <QtQml/qqmlregistration.h>

// Says when the mouse is pressed on it, before anything in the window gets that press. What's behind it can be turned off
// meanwhile (Main.qml): Qt gives a press to the pointer handlers of everything under the mouse, covered or not.
class PressGuard : public QQuickItem
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(bool pressed READ pressed NOTIFY pressedChanged)

public:
    PressGuard()
    {
        connect(this, &QQuickItem::windowChanged, this, [this](QQuickWindow *window) {
            if (m_window)
                m_window->removeEventFilter(this);
            m_window = window;
            if (window)
                window->installEventFilter(this);
        });
    }

    bool pressed() const { return m_pressed; }

signals:
    void pressedChanged();

protected:
    bool eventFilter(QObject *, QEvent *event) override
    {
        if (event->type() == QEvent::MouseButtonPress && !m_pressed)
            setPressed(isVisible() && contains(mapFromScene(static_cast<QMouseEvent *>(event)->scenePosition())));
        // Once the release has been given out too
        else if (event->type() == QEvent::MouseButtonRelease && static_cast<QMouseEvent *>(event)->buttons() == Qt::NoButton)
            QMetaObject::invokeMethod(this, [this] { setPressed(false); }, Qt::QueuedConnection);
        return false;
    }

private:
    void setPressed(bool pressed)
    {
        if (m_pressed == pressed)
            return;
        m_pressed = pressed;
        emit pressedChanged();
    }

    QPointer<QQuickWindow> m_window;
    bool m_pressed = false;
};
