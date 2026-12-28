#pragma once

#include <QObject>
#include <QQuickItem>
#include <QQuickWindow>
#include <QRectF>
#include <QtQml/qqmlregistration.h>

// Lets another app be used through Tangens (macOS only, see WindowBehind.mm). Its real window is right behind the live
// picture of it (LiveWindow), and where the pointer is over that, Tangens lets the mouse through to it. So what's seen is
// always Tangens, and the clicks, the wheel and the typing go to the real app.
// While one is open, Tangens stays in front of ordinary windows, except:
//  - while another app is being used, one that isn't open here: Tangens is behind it, like any window
//  - while the app shows a window of its own that isn't in the picture, like a dialog: the app is in front until it's gone
class WindowBehind : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    // Tangens' window
    Q_PROPERTY(QQuickWindow *window MEMBER m_window NOTIFY changed)
    // The app and its window
    Q_PROPERTY(int pid MEMBER m_pid NOTIFY changed)
    Q_PROPERTY(int windowId MEMBER m_windowId NOTIFY changed)
    // True while its component is open, even when it can't be used, like while it slides
    Q_PROPERTY(bool open MEMBER m_open NOTIFY changed)
    // Where it can be used, in screen points: where its real window is. Empty while it can't be.
    Q_PROPERTY(QRectF area MEMBER m_area NOTIFY changed)
    // Something of Tangens that can be over the apps, and keeps the mouse there. Doesn't need an app.
    Q_PROPERTY(QQuickItem *inFront MEMBER m_inFront NOTIFY changed)

public:
    explicit WindowBehind(QObject *parent = nullptr);
    ~WindowBehind() override;

    // True while a mouse button is held, anywhere
    Q_INVOKABLE bool pressed() const;

signals:
    void changed();
    // The pointer is over it, but another app's window has come between: it has to be brought back
    void covered();

private:
    friend class WindowsBehind;
    QQuickWindow *m_window = nullptr;
    int m_pid = 0;
    int m_windowId = 0;
    bool m_open = false;
    QRectF m_area;
    QQuickItem *m_inFront = nullptr;
};
