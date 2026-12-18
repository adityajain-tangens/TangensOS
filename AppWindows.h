#pragma once

#include <QObject>
#include <QRect>
#include <QVariantList>
#include <QWindow>
#include <QtQml/qqmlregistration.h>

// The apps open on this Mac, and pictures of their windows (macOS only, see AppWindows.mm).
// Taking a picture needs the Screen Recording permission: macOS asks for it the first time.
class AppWindows : public QObject
{
    Q_OBJECT
    QML_ELEMENT

public:
    explicit AppWindows(QObject *parent = nullptr);

    // The windows of the apps open right now, other than this one, each as { pid, windowId, app, title, icon }.
    // The title is the app's name if the window has none, or without the Screen Recording permission.
    // Apps with no window open are left out.
    // The icon is the app's, a PNG image as a data: URL an Image can show.
    Q_INVOKABLE QVariantList openWindows() const;

    // Takes a picture of the window with this id, if it's one of the app with this pid, or else of the
    // app's biggest window. Sends captured() with it as a data: URL, and the id of the window it shows
    // (which stays the same as long as the window is open), or failed() with why it couldn't.
    Q_INVOKABLE void capture(int pid, int windowId = 0);

    // Moves and resizes the window with this id, of the app with this pid, to `rect`, in screen points,
    // and brings it to the front. With windowId 0, it's the app's biggest window. Needs the Accessibility permission: the first time, macOS asks
    // for it and this does nothing. Returns whether it worked.
    Q_INVOKABLE bool placeWindow(int pid, int windowId, const QRect &rect);

    // Where that same window is, in screen points.
    // Empty without the Accessibility permission, or if there's no such window.
    Q_INVOKABLE QRect windowRect(int pid, int windowId) const;

    // Puts `window`, one of ours, right behind that same window, unless another app's window is between them.
    Q_INVOKABLE void keepBehind(QWindow *window, int pid, int windowId) const;

    // Hides the Dock while Tangens is the active app. macOS shows it again for other apps.
    Q_INVOKABLE void hideDock() const;

    // How tall the menu bar is on the main screen, in screen points
    Q_INVOKABLE int menuBarHeight() const;

signals:
    void captured(const QString &image, int windowId);
    void failed(const QString &error);
};
