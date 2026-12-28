#include "WindowBehind.h"

#include <QCursor>
#include <QElapsedTimer>
#include <QTimer>

#import <AppKit/AppKit.h>
#import <ApplicationServices/ApplicationServices.h>

// Another app's window, on screen
struct OtherWindow
{
    int id;
    int pid;
    QRectF area;
};

// The ordinary windows of the other apps on screen, front to back. Tiny ones don't count.
static QList<OtherWindow> otherWindows()
{
    QList<OtherWindow> list;
    NSArray *infos = CFBridgingRelease(CGWindowListCopyWindowInfo(
        kCGWindowListOptionOnScreenOnly | kCGWindowListExcludeDesktopElements, kCGNullWindowID));
    for (NSDictionary *info in infos) {
        CGRect area = CGRectZero;
        CGRectMakeWithDictionaryRepresentation((__bridge CFDictionaryRef)info[(__bridge NSString *)kCGWindowBounds], &area);
        const int pid = [info[(__bridge NSString *)kCGWindowOwnerPID] intValue];
        if (pid == NSProcessInfo.processInfo.processIdentifier || [info[(__bridge NSString *)kCGWindowLayer] intValue] != 0
            || [info[(__bridge NSString *)kCGWindowAlpha] doubleValue] == 0 || area.size.width < 80 || area.size.height < 48)
            continue;
        list.append({ [info[(__bridge NSString *)kCGWindowNumber] intValue], pid,
                      QRectF(area.origin.x, area.origin.y, area.size.width, area.size.height) });
    }
    return list;
}

// All of them together: there's one Tangens window, and one pointer
class WindowsBehind
{
public:
    QList<WindowBehind *> all;

    WindowsBehind()
    {
        // Which app is being used, and which windows are open, looked at ten times a second while one is open
        m_look.setInterval(100);
        QObject::connect(&m_look, &QTimer::timeout, [this] { arrange(); });
        // Where the pointer is: often, so a click right after it gets to an app goes to that app
        m_point.setInterval(8);
        m_point.setTimerType(Qt::PreciseTimer);
        QObject::connect(&m_point, &QTimer::timeout, [this] {
            // A drag stays with the one it started in
            if (NSEvent.pressedMouseButtons == 0)
                letThrough(appUnderPointer() != nullptr);
        });
        // Right away when another app is switched to
        [NSWorkspace.sharedWorkspace.notificationCenter addObserverForName:NSWorkspaceDidActivateApplicationNotification
            object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *) { arrange(); }];
    }

    // Puts Tangens in front of the other windows, or behind those of the app being used
    void arrange()
    {
        QList<WindowBehind *> open;
        for (WindowBehind *one : std::as_const(all))
            if (one->m_open && one->m_window)
                open.append(one);
        if (open.isEmpty()) {
            m_look.stop();
            m_point.stop();
            letThrough(false);
            // Back to an ordinary window, still in front of the app that was open
            if (m_inFront) {
                m_inFront = false;
                m_ours.level = NSNormalWindowLevel;
                [m_ours orderFrontRegardless];
            }
            return;
        }

        m_ours = ((__bridge NSView *)reinterpret_cast<void *>(open.first()->m_window->winId())).window;
        m_others = otherWindows();
        if (!m_look.isActive()) {
            m_look.start();
            m_point.start();
        }

        const int active = NSWorkspace.sharedWorkspace.frontmostApplication.processIdentifier;
        bool ours = active == NSProcessInfo.processInfo.processIdentifier;
        for (const WindowBehind *one : std::as_const(open))
            ours = ours || one->m_pid == active;
        // Not for one that's only there for a moment
        if (!showsAnother(open, active))
            m_another.invalidate();
        else if (!m_another.isValid())
            m_another.start();

        if (ours && !(m_another.isValid() && m_another.elapsed() >= 150)) {
            m_inFront = true;
            if (m_ours.level != NSNormalWindowLevel + 1)
                m_ours.level = NSNormalWindowLevel + 1;
        } else if (m_inFront) {
            m_inFront = false;
            letThrough(false);
            // Right behind the windows the app being used has in front
            int last = 0;
            for (const OtherWindow &other : std::as_const(m_others)) {
                if (other.pid != active)
                    break;
                last = other.id;
            }
            m_ours.level = NSNormalWindowLevel;
            if (last != 0)
                [m_ours orderWindow:NSWindowBelow relativeTo:last];
        }
    }

private:
    // Whether the app being used has a window in front of its open one that isn't in the picture, like a dialog
    bool showsAnother(const QList<WindowBehind *> &open, int active) const
    {
        for (const WindowBehind *one : open) {
            if (one->m_pid != active || one->m_area.isEmpty())
                continue;
            for (const OtherWindow &other : m_others) {
                if (other.id == one->m_windowId)
                    break;
                const bool isOpen = std::any_of(open.begin(), open.end(), [&](auto *o) { return o->m_windowId == other.id; });
                if (other.pid == active && !isOpen && other.area.intersects(one->m_area))
                    return true;
            }
        }
        return false;
    }

    // The app the mouse should go to where the pointer is; null for Tangens
    WindowBehind *appUnderPointer()
    {
        if (!m_inFront)
            return nullptr;
        const QPointF at = QCursor::pos();
        WindowBehind *hit = nullptr;
        for (WindowBehind *one : std::as_const(all)) {
            if (one->m_inFront && one->m_inFront->isVisible()) {
                const QPointF in = one->m_inFront->mapFromGlobal(at);
                if (one->m_inFront->childAt(in.x(), in.y()))
                    return nullptr;
            }
            // Its edges and bottom corners stay Tangens', which is what resizes it
            const QRectF area = one->m_area;
            if (one->m_open && area.adjusted(5, 5, -5, -5).contains(at)
                && !(at.y() > area.bottom() - 24 && (at.x() < area.left() + 24 || at.x() > area.right() - 24)))
                hit = one;
        }
        if (!hit || popupOpen(hit->m_window))
            return nullptr;

        // The frontmost window there has to be that app's, or a click would go to another one
        for (const OtherWindow &other : std::as_const(m_others)) {
            if (!other.area.contains(at))
                continue;
            if (other.pid == hit->m_pid)
                return hit;
            // Asked for now and then, and only if we're allowed to move it
            if (AXIsProcessTrusted() && (!m_asked.isValid() || m_asked.elapsed() > 2000)) {
                m_asked.start();
                emit hit->covered();
            }
            return nullptr;
        }
        return nullptr;
    }

    // Whether a menu or card of Tangens is open: a click anywhere closes it. Qt keeps them in an item that's only visible then.
    static bool popupOpen(QQuickWindow *window)
    {
        for (const QQuickItem *item : window->contentItem()->childItems())
            if (item->inherits("QQuickOverlay") && item->isVisible())
                return true;
        return false;
    }

    // Lets the mouse through Tangens, or not
    void letThrough(bool through)
    {
        if (m_through == through)
            return;
        m_through = through;
        m_ours.ignoresMouseEvents = through;
    }

    QTimer m_look;
    QTimer m_point;
    NSWindow *m_ours = nil;
    QList<OtherWindow> m_others;
    // Whether Tangens is in front of ordinary windows, and whether the mouse goes through it
    bool m_inFront = false;
    bool m_through = false;
    // Since when the app shows another window, and when one was last asked to be brought back
    QElapsedTimer m_another;
    QElapsedTimer m_asked;
};

static WindowsBehind &windows()
{
    static WindowsBehind *one = new WindowsBehind;
    return *one;
}

WindowBehind::WindowBehind(QObject *parent) : QObject(parent)
{
    windows().all.append(this);
    connect(this, &WindowBehind::changed, this, [] { windows().arrange(); });
}

WindowBehind::~WindowBehind()
{
    windows().all.removeOne(this);
    windows().arrange();
}

bool WindowBehind::pressed() const
{
    return NSEvent.pressedMouseButtons != 0;
}
