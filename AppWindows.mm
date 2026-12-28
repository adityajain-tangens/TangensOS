#include "AppWindows.h"

#include <QCoreApplication>
#include <QPointer>


#import <AppKit/AppKit.h>
#import <ApplicationServices/ApplicationServices.h>

// The id of an Accessibility window, the same one CGWindowList and ScreenCaptureKit (LiveWindow.mm) use.
// Not in Apple's headers, but there's no public way to tell which window an AXUIElement is.
extern "C" AXError _AXUIElementGetWindow(AXUIElementRef element, CGWindowID *id);

// A CGImage as a PNG data: URL
static QString pngDataUrl(CGImageRef image)
{
    NSBitmapImageRep *bitmap = [[NSBitmapImageRep alloc] initWithCGImage:image];
    NSData *png = [bitmap representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
    return "data:image/png;base64," + QString::fromLatin1(QByteArray::fromNSData(png).toBase64());
}

// Every AppWindows there is, for the windows they show (shownWindow)
static QList<AppWindows *> all;

AppWindows::AppWindows(QObject *parent) : QObject(parent) { all.append(this); }
AppWindows::~AppWindows() { all.removeOne(this); }

// An app's icon, as a PNG data: URL. Empty if it has none.
static QString iconUrlOf(NSRunningApplication *app)
{
    NSRect size = NSMakeRect(0, 0, 128, 128);
    CGImageRef icon = [app.icon CGImageForProposedRect:&size context:nil hints:nil];
    return icon ? pngDataUrl(icon) : QString();
}

QString AppWindows::appIcon(int pid) const
{
    return iconUrlOf([NSRunningApplication runningApplicationWithProcessIdentifier:pid]);
}

QVariantList AppWindows::openWindows() const
{
    // Each app's windows, by pid, front to back. Small ones (palettes, tooltips) don't count.
    // Windows off screen can be on another desktop, but the ones without a title are only apps' hidden helpers.
    QHash<int, QList<QPair<int, QString>>> windows;
    NSArray *infos = CFBridgingRelease(CGWindowListCopyWindowInfo(
        kCGWindowListOptionAll | kCGWindowListExcludeDesktopElements, kCGNullWindowID));
    for (NSDictionary *info in infos) {
        CGRect frame = CGRectZero;
        CGRectMakeWithDictionaryRepresentation((__bridge CFDictionaryRef)info[(__bridge NSString *)kCGWindowBounds], &frame);
        const QString title = QString::fromNSString(info[(__bridge NSString *)kCGWindowName]);
        if ([info[(__bridge NSString *)kCGWindowLayer] intValue] != 0 || [info[(__bridge NSString *)kCGWindowAlpha] doubleValue] == 0
            || frame.size.width < 200 || frame.size.height < 120
            || (title.isEmpty() && ![info[(__bridge NSString *)kCGWindowIsOnscreen] boolValue]))
            continue;
        windows[[info[(__bridge NSString *)kCGWindowOwnerPID] intValue]].append(
            { [info[(__bridge NSString *)kCGWindowNumber] intValue], title });
    }

    QVariantList list;
    const pid_t self = NSProcessInfo.processInfo.processIdentifier;
    for (NSRunningApplication *app in NSWorkspace.sharedWorkspace.runningApplications) {
        // Only apps with a Dock icon, not background helpers, and with a window open
        if (app.activationPolicy != NSApplicationActivationPolicyRegular || app.processIdentifier == self
            || !windows.contains(app.processIdentifier))
            continue;
        const QString iconUrl = iconUrlOf(app);
        const QString name = QString::fromNSString(app.localizedName);
        for (const auto &[id, title] : windows.value(app.processIdentifier)) {
            list.append(QVariantMap{
                { "pid", app.processIdentifier },
                { "windowId", id },
                { "app", name },
                { "title", title.isEmpty() ? name : title },
                { "icon", iconUrl },
            });
        }
    }
    return list;
}

// The window with this id, of the app with this pid, or with windowId 0 the app's biggest one.
// Null if there isn't one. The caller releases it.
static AXUIElementRef findWindow(int pid, int windowId)
{
    AXUIElementRef app = AXUIElementCreateApplication(pid);
    // Don't hang for long when the app doesn't answer
    AXUIElementSetMessagingTimeout(app, 1);
    CFArrayRef windows = nullptr;
    AXUIElementCopyAttributeValue(app, kAXWindowsAttribute, (CFTypeRef *)&windows);
    CFRelease(app);
    if (!windows)
        return nullptr;

    AXUIElementRef window = nullptr;
    double biggest = 0;
    for (CFIndex i = 0; i < CFArrayGetCount(windows); ++i) {
        AXUIElementRef w = (AXUIElementRef)CFArrayGetValueAtIndex(windows, i);
        if (windowId != 0) {
            CGWindowID id = 0;
            if (_AXUIElementGetWindow(w, &id) == kAXErrorSuccess && id == (CGWindowID)windowId)
                window = w;
            continue;
        }
        AXValueRef value = nullptr;
        CGSize size = CGSizeZero;
        if (AXUIElementCopyAttributeValue(w, kAXSizeAttribute, (CFTypeRef *)&value) == kAXErrorSuccess) {
            AXValueGetValue(value, (AXValueType)kAXValueTypeCGSize, &size);
            CFRelease(value);
        }
        if (!window || size.width * size.height > biggest) {
            window = w;
            biggest = size.width * size.height;
        }
    }
    if (window)
        CFRetain(window);
    CFRelease(windows);
    return window;
}

// Moves and resizes a window. Returns whether it could be moved.
static bool setWindowRect(AXUIElementRef window, const QRect &rect)
{
    CGPoint position = CGPointMake(rect.x(), rect.y());
    CGSize size = CGSizeMake(rect.width(), rect.height());
    AXValueRef positionValue = AXValueCreate((AXValueType)kAXValueTypeCGPoint, &position);
    AXValueRef sizeValue = AXValueCreate((AXValueType)kAXValueTypeCGSize, &size);
    // Moved again after resizing, as some apps shift a window that's resized near a screen's edge
    AXUIElementSetAttributeValue(window, kAXPositionAttribute, positionValue);
    AXUIElementSetAttributeValue(window, kAXSizeAttribute, sizeValue);
    const bool placed = AXUIElementSetAttributeValue(window, kAXPositionAttribute, positionValue) == kAXErrorSuccess;
    CFRelease(positionValue);
    CFRelease(sizeValue);
    return placed;
}

bool AppWindows::fitWindow(int pid, int windowId, const QRect &rect)
{
    if (!AXIsProcessTrusted())
        return false;
    AXUIElementRef window = findWindow(pid, windowId);
    if (!window)
        return false;
    const bool placed = setWindowRect(window, rect);
    CFRelease(window);
    return placed;
}

void AppWindows::keepSize(int pid, int windowId, QSize size)
{
    m_size = size;
    if (m_sizing || !AXIsProcessTrusted())
        return;
    m_sizing = true;
    const QPointer<AppWindows> guard(this);
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INTERACTIVE, 0), ^{
        if (AXUIElementRef window = findWindow(pid, windowId)) {
            const CGSize points = size.toSizeF().toCGSize();
            AXValueRef value = AXValueCreate((AXValueType)kAXValueTypeCGSize, &points);
            AXUIElementSetAttributeValue(window, kAXSizeAttribute, value);
            CFRelease(value);
            CFRelease(window);
        }
        QMetaObject::invokeMethod(qApp, [=] {
            if (!guard)
                return;
            guard->m_sizing = false;
            if (guard->m_size != size)
                guard->keepSize(pid, windowId, guard->m_size);
        }, Qt::QueuedConnection);
    });
}

QSize AppWindows::smallestSize(int pid, int windowId) const
{
    const QRect before = windowRect(pid, windowId);
    AXUIElementRef window = before.isEmpty() ? nullptr : findWindow(pid, windowId);
    if (!window)
        return QSize(0, 0);
    setWindowRect(window, QRect(before.topLeft(), QSize(1, 1)));
    const QSize smallest = windowRect(pid, windowId).size();
    setWindowRect(window, before);
    CFRelease(window);
    return smallest;
}

QRect AppWindows::windowBounds(int windowId) const
{
    const void *ids[] = { (const void *)(uintptr_t)windowId };
    CFArrayRef wanted = CFArrayCreate(nullptr, ids, 1, nullptr);
    NSArray *infos = CFBridgingRelease(CGWindowListCreateDescriptionFromArray(wanted));
    CFRelease(wanted);
    if (infos.count == 0)
        return {};
    CGRect frame = CGRectZero;
    CGRectMakeWithDictionaryRepresentation((__bridge CFDictionaryRef)infos[0][(__bridge NSString *)kCGWindowBounds], &frame);
    return QRect(qRound(frame.origin.x), qRound(frame.origin.y), qRound(frame.size.width), qRound(frame.size.height));
}

void AppWindows::raiseWindow(int pid, int windowId)
{
    if (!AXIsProcessTrusted())
        return;
    AXUIElementRef window = findWindow(pid, windowId);
    if (!window)
        return;
    AXUIElementPerformAction(window, kAXRaiseAction);
    CFRelease(window);
}

bool AppWindows::placeWindow(int pid, int windowId, const QRect &rect)
{
    // Asks for the Accessibility permission the first time
    NSDictionary *options = @{ (__bridge NSString *)kAXTrustedCheckOptionPrompt: @YES };
    if (!AXIsProcessTrustedWithOptions((__bridge CFDictionaryRef)options))
        return false;

    AXUIElementRef window = findWindow(pid, windowId);
    if (!window)
        return false;

    const bool placed = setWindowRect(window, rect);
    AXUIElementPerformAction(window, kAXRaiseAction);
    [[NSRunningApplication runningApplicationWithProcessIdentifier:pid] activateWithOptions:0];
    CFRelease(window);
    return placed;
}

QRect AppWindows::windowRect(int pid, int windowId) const
{
    if (!AXIsProcessTrusted())
        return {};
    AXUIElementRef window = findWindow(pid, windowId);
    if (!window)
        return {};

    CGPoint position = CGPointZero;
    CGSize size = CGSizeZero;
    AXValueRef value = nullptr;
    if (AXUIElementCopyAttributeValue(window, kAXPositionAttribute, (CFTypeRef *)&value) == kAXErrorSuccess) {
        AXValueGetValue(value, (AXValueType)kAXValueTypeCGPoint, &position);
        CFRelease(value);
    }
    if (AXUIElementCopyAttributeValue(window, kAXSizeAttribute, (CFTypeRef *)&value) == kAXErrorSuccess) {
        AXValueGetValue(value, (AXValueType)kAXValueTypeCGSize, &size);
        CFRelease(value);
    }
    CFRelease(window);
    return QRect(qRound(position.x), qRound(position.y), qRound(size.width), qRound(size.height));
}

// Puts `ours` behind the window with this id and the other `shown` ones next to it. Returns false, and does nothing, if
// any other window is between them: that one would be uncovered too. With a pid, not for that app's windows.
static bool orderBehind(NSWindow *ours, int windowId, const QSet<int> &shown, int pastPid = 0)
{
    // The last one that can be in front of ours, and whether the one asked for is among them
    int last = 0;
    bool found = false, blocked = false;
    NSArray *behind = CFBridgingRelease(CGWindowListCopyWindowInfo(
        kCGWindowListOptionOnScreenBelowWindow, (CGWindowID)ours.windowNumber));
    for (NSDictionary *info in behind) {
        if ([info[(__bridge NSString *)kCGWindowLayer] intValue] != 0 || [info[(__bridge NSString *)kCGWindowAlpha] doubleValue] == 0)
            continue;
        const int id = [info[(__bridge NSString *)kCGWindowNumber] intValue];
        if (id == windowId && blocked)
            return false;
        if (id == windowId || shown.contains(id)) {
            if (!blocked)
                last = id;
            found = found || id == windowId;
        } else if (pastPid == 0 || [info[(__bridge NSString *)kCGWindowOwnerPID] intValue] != pastPid) {
            blocked = true;
        }
    }
    // Not found: in front of ours already, or not on screen
    if (found)
        [ours orderWindow:NSWindowBelow relativeTo:last];
    return true;
}

// The windows every component shows now
static QSet<int> shownWindows()
{
    QSet<int> ids;
    for (const AppWindows *one : std::as_const(all)) {
        if (const int id = one->property("shownWindow").toInt())
            ids.insert(id);
    }
    return ids;
}

static NSWindow *nativeWindow(QWindow *window)
{
    return ((__bridge NSView *)reinterpret_cast<void *>(window->winId())).window;
}

bool AppWindows::keepBehind(QWindow *window, int pid, int windowId, bool pastItsOwn) const
{
    return orderBehind(nativeWindow(window), windowId, shownWindows(), pastItsOwn ? pid : 0);
}

void AppWindows::cover(QWindow *window) const
{
    [nativeWindow(window) orderFrontRegardless];
}

void AppWindows::bringForward(QWindow *window, int pid, int windowId)
{
    // What's waiting for the other app, then Tangens, to become active; nil when nothing is being brought forward
    static id waiting = nil;
    if (waiting || !NSApp.active || !AXIsProcessTrusted())
        return;

    NSWindow *ours = nativeWindow(window);
    NSNotificationCenter *center = NSWorkspace.sharedWorkspace.notificationCenter;
    auto stop = [center] {
        [center removeObserver:waiting];
        waiting = nil;
    };
    waiting = [center addObserverForName:NSWorkspaceDidActivateApplicationNotification object:nil queue:NSOperationQueue.mainQueue
        usingBlock:^(NSNotification *note) {
        const pid_t active = [note.userInfo[NSWorkspaceApplicationKey] processIdentifier];
        if (active == pid) {
            [NSApp activateIgnoringOtherApps:YES];
            return;
        }
        // Tangens is back, in front of it, with nothing between them now. Or the user went to another app: leave it.
        stop();
        if (active == NSProcessInfo.processInfo.processIdentifier)
            orderBehind(ours, windowId, shownWindows());
    }];
    // Never left waiting, like for an app that doesn't answer
    id thisOne = waiting;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        if (waiting == thisOne)
            stop();
    });

    // Made the app's main window first, as only that one comes forward with the app, not its others
    if (AXUIElementRef target = findWindow(pid, windowId)) {
        AXUIElementSetAttributeValue(target, kAXMainAttribute, kCFBooleanTrue);
        AXUIElementPerformAction(target, kAXRaiseAction);
        CFRelease(target);
    }
    NSRunningApplication *app = [NSRunningApplication runningApplicationWithProcessIdentifier:pid];
    if (@available(macOS 14, *))
        [NSApp yieldActivationToApplication:app];
    [app activateWithOptions:0];
}

QRect AppWindows::freeArea() const
{
    NSScreen *screen = NSScreen.screens.firstObject;
    const NSRect area = screen.visibleFrame;
    // macOS measures up from the bottom of the main screen, Qt down from its top
    return QRectF(area.origin.x, NSMaxY(screen.frame) - NSMaxY(area), area.size.width, area.size.height).toRect();
}
