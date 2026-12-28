#pragma once

#include <QObject>
#include <QRect>
#include <QVariantList>
#include <QWindow>
#include <QtQml/qqmlregistration.h>

// The apps open on this Mac, and their windows (macOS only, see AppWindows.mm). LiveWindow shows what's in one.
class AppWindows : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    // The window it's showing in front of Tangens, 0 for none. Every AppWindows knows the others', so the windows of
    // several components stay in front together (keepBehind()).
    Q_PROPERTY(int shownWindow MEMBER m_shownWindow)

public:
    explicit AppWindows(QObject *parent = nullptr);
    ~AppWindows() override;

    // The windows of the apps open right now, other than this one, each as { pid, windowId, app, title, icon }.
    // The title is the app's name if the window has none, or without the Screen Recording permission.
    // Apps with no window open are left out.
    // The icon is the app's, a PNG image as a data: URL an Image can show.
    Q_INVOKABLE QVariantList openWindows() const;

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
    // another size (see windowBounds()). Never asks for the Accessibility permission: without it, this does nothing.
    // Returns whether the window could be told to.
    Q_INVOKABLE bool fitWindow(int pid, int windowId, const QRect &rect);

    // Gives that window this size, in the background, so a slow app doesn't hold Tangens up. Called again before it's done,
    // like while a component is resized, the latest size is next and the ones between are skipped. Like fitWindow(),
    // without the Accessibility permission, this does nothing.
    Q_INVOKABLE void keepSize(int pid, int windowId, QSize size);

    // The smallest that window gets, in screen points. macOS doesn't say, so it's made tiny for a moment, to see where the
    // app stops. Empty without the Accessibility permission.
    Q_INVOKABLE QSize smallestSize(int pid, int windowId) const;

    // Where the window with this id is, in screen points; empty if it's gone. Asks macOS rather than the app, so it
    // needs no permission and never waits for an app that's busy.
    Q_INVOKABLE QRect windowBounds(int windowId) const;

    // Brings that window to the front without making its app the active one, so typing stays where it was
    Q_INVOKABLE void raiseWindow(int pid, int windowId);

    // Puts `window`, one of ours, behind that same window and the other ones shown (shownWindow) next to it, unless any
    // other window is between them: then it does nothing and returns false, and bringForward() is needed.
    // With `pastItsOwn`, its app's other windows can be between them, like a dialog that always stays in front of it.
    Q_INVOKABLE bool keepBehind(QWindow *window, int pid, int windowId, bool pastItsOwn) const;

    // Puts `window`, one of ours, in front of every other app's windows, even while another app is the active one, which
    // stays active
    Q_INVOKABLE void cover(QWindow *window) const;

    // Brings that same window in front of `window`, one of ours, past the other apps' windows between them. macOS only
    // does that for the active app, so its app is made active for a moment, then Tangens again. Only while Tangens is
    // the active app, and one at a time: otherwise this does nothing.
    Q_INVOKABLE void bringForward(QWindow *window, int pid, int windowId);

    // Hides the Dock while Tangens is the active app. macOS shows it again for other apps.
    Q_INVOKABLE void hideDock() const;

    // How tall the menu bar is on the main screen, in screen points
    Q_INVOKABLE int menuBarHeight() const;

private:
    int m_shownWindow = 0;
    // The latest size asked for (keepSize()), and whether the app is being given one
    QSize m_size;
    bool m_sizing = false;
};
