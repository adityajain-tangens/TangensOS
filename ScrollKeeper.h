#pragma once

#include <QCoreApplication>
#include <QPointer>
#include <QQuickItem>
#include <QQuickWindow>
#include <QTimer>
#include <QWheelEvent>
#include <QtQml/qqmlregistration.h>

// Keeps a trackpad scroll on the Flickable it's put in (Workspace.qml) once that's moving, like on an iPhone. Qt gives
// each bit of a scroll to whatever is under the pointer then, so a component sliding under it would take over the rest.
// Fingers put down again while it's still moving, or just after, scroll it too.
class ScrollKeeper : public QQuickItem
{
    Q_OBJECT
    QML_ELEMENT
    // The Flickable to keep scrolling
    Q_PROPERTY(QQuickItem *flickable MEMBER m_flickable)
    // True from when it starts moving until just after the fingers are up and it has stopped gliding
    Q_PROPERTY(bool active READ active NOTIFY activeChanged)

public:
    ScrollKeeper()
    {
        m_later.setSingleShot(true);
        m_later.setInterval(300);
        connect(&m_later, &QTimer::timeout, this, [this] { setActive(false); });
        // Sees the window's scrolls before anything in it does
        connect(this, &QQuickItem::windowChanged, this, [this](QQuickWindow *window) {
            if (m_window)
                m_window->removeEventFilter(this);
            m_window = window;
            if (window)
                window->installEventFilter(this);
        });
    }

    bool active() const { return m_active; }

signals:
    void activeChanged();

protected:
    bool eventFilter(QObject *, QEvent *event) override
    {
        if (event->type() != QEvent::Wheel || !m_flickable || !m_flickable->isEnabled())
            return false;
        auto *wheel = static_cast<QWheelEvent *>(event);
        // A mouse wheel has no phase: it zooms instead
        if (wheel->phase() == Qt::NoScrollPhase)
            return false;
        if (m_flickable->property("moving").toBool())
            setActive(true);
        if (!m_active)
            return false;

        // The glide after the fingers are up is part of the same scroll: it ends after that
        if (wheel->phase() == Qt::ScrollEnd)
            m_later.start();
        else
            m_later.stop();
        QWheelEvent copy(m_flickable->mapFromScene(wheel->position()), wheel->globalPosition(), wheel->pixelDelta(),
                         wheel->angleDelta(), wheel->buttons(), wheel->modifiers(), wheel->phase(), wheel->inverted(),
                         wheel->source(), wheel->pointingDevice());
        copy.setTimestamp(wheel->timestamp());
        QCoreApplication::sendEvent(m_flickable, &copy);
        return true;
    }

private:
    void setActive(bool active)
    {
        if (m_active == active)
            return;
        m_active = active;
        emit activeChanged();
    }

    QQuickItem *m_flickable = nullptr;
    QPointer<QQuickWindow> m_window;
    QTimer m_later;
    bool m_active = false;
};
