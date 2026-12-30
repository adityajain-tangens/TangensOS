#pragma once

#include <QObject>
#include <QQuickImageProvider>
#include <QRect>
#include <QVariantList>
#include <QtQml/qqmlregistration.h>

// The apps on this Mac, and the windows of the open ones (macOS only, see AppWindows.mm). LiveWindow shows what's in one.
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

    // The other apps on this Mac, the ones with no window open, by name, each as { path, app, title, icon }. The title is the
    // app's name, and the icon a URL an Image can show (AppIcons). Background helpers are left out.
    Q_INVOKABLE QVariantList otherApps() const;

    // Opens the app at this path, behind Tangens if the app lets it, and waits for it to show a window: opened(), or
    // openFailed() if it doesn't in half a minute. One that's running already makes a new window.
    Q_INVOKABLE void openApp(const QString &path);

    // The icon of the app with this pid, as a data: URL like those. Empty if it isn't running.
    Q_INVOKABLE QString appIcon(int pid) const;

    // Moves and resizes the window with this id, of the app with this pid, to `rect`, in screen points,
    // and brings it to the front. With windowId 0, it's the app's biggest window. Needs the Accessibility permission: the first time, macOS asks
    // for it and this does nothing. Returns whether it worked.
    Q_INVOKABLE bool placeWindow(int pid, int windowId, const QRect &rect);

    // Where that same window is, in screen points.
    // Empty without the Accessibility permission, or if there's no such window.
    Q_INVOKABLE QRect windowRect(int pid, int windowId) const;

    // Moves and resizes that window to `rect`, in screen points, without bringing it to the front. The app may end up
    // another size (see windowRect()). Never asks for the Accessibility permission: without it, this does nothing.
    // Returns whether the window could be told to.
    Q_INVOKABLE bool fitWindow(int pid, int windowId, const QRect &rect);

    // Gives that window this size, in the background, so a slow app doesn't hold Tangens up. Called again before it's done,
    // like while a component is resized, the latest size is next and the ones between are skipped. Like fitWindow(),
    // without the Accessibility permission, this does nothing.
    Q_INVOKABLE void keepSize(int pid, int windowId, QSize size);

    // The smallest that window gets, in screen points. macOS doesn't say, so it's made tiny for a moment, to see where the
    // app stops. Empty without the Accessibility permission.
    Q_INVOKABLE QSize smallestSize(int pid, int windowId) const;

    // The part of the main screen the menu bar and the Dock leave free, in screen points
    Q_INVOKABLE QRect freeArea() const;

signals:
    void opened(int pid, int windowId);
    void openFailed(const QString &error);

private:
    // Looks for a window of this app now, and this many times more, twice a second
    void waitForWindow(int pid, int tries);

    // The latest size asked for (keepSize()), and whether the app is being given one
    QSize m_size;
    bool m_sizing = false;
};

// Loads the icons of otherApps(), each only once it's shown: there can be a hundred
class AppIcons : public QQuickImageProvider
{
public:
    AppIcons() : QQuickImageProvider(QQuickImageProvider::Image) {}
    QImage requestImage(const QString &id, QSize *size, const QSize &requestedSize) override;
};
