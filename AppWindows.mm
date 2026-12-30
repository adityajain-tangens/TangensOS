#include "AppWindows.h"

#include <QCoreApplication>
#include <QPointer>
#include <QTimer>

#include <algorithm>

#import <AppKit/AppKit.h>
#import <ApplicationServices/ApplicationServices.h>

// The id of an Accessibility window, the same one CGWindowList and ScreenCaptureKit (LiveWindow.mm) use.
// Not in Apple's headers, but there's no public way to tell which window an AXUIElement is.
extern "C" AXError _AXUIElementGetWindow(AXUIElementRef element, CGWindowID *id);

// An icon as a PNG image. Empty if there's none.
static QByteArray pngOf(NSImage *icon)
{
    NSRect size = NSMakeRect(0, 0, 128, 128);
    CGImageRef image = [icon CGImageForProposedRect:&size context:nil hints:nil];
    if (!image)
        return {};
    NSBitmapImageRep *bitmap = [[NSBitmapImageRep alloc] initWithCGImage:image];
    return QByteArray::fromNSData([bitmap representationUsingType:NSBitmapImageFileTypePNG properties:@{}]);
}

AppWindows::AppWindows(QObject *parent) : QObject(parent) {}

// An app's icon, as a PNG data: URL. Empty if it has none.
static QString iconUrlOf(NSRunningApplication *app)
{
    const QByteArray png = pngOf(app.icon);
    return png.isEmpty() ? QString() : "data:image/png;base64," + QString::fromLatin1(png.toBase64());
}

QString AppWindows::appIcon(int pid) const
{
    return iconUrlOf([NSRunningApplication runningApplicationWithProcessIdentifier:pid]);
}

// Each app's windows, by pid, front to back, each as its id and title. Small ones (palettes, tooltips) don't count.
// Windows off screen can be on another desktop, but the ones without a title are only apps' hidden helpers.
static QHash<int, QList<QPair<int, QString>>> windowsByPid()
{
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
    return windows;
}

QVariantList AppWindows::openWindows() const
{
    const auto windows = windowsByPid();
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

// Adds the apps in this folder to `found`, and those in the folders in it (`deeper`), like Utilities. Not the ones whose
// bundle ids are in `skip`, which each one added goes in too.
static void findApps(NSURL *folder, bool deeper, NSMutableSet<NSString *> *skip, QVariantList &found)
{
    NSArray<NSURL *> *files = [NSFileManager.defaultManager contentsOfDirectoryAtURL:folder includingPropertiesForKeys:nil
                                                                             options:NSDirectoryEnumerationSkipsHiddenFiles error:nil];
    for (NSURL *file in files) {
        if (![file.pathExtension isEqualToString:@"app"]) {
            if (deeper)
                findApps(file, false, skip, found);
            continue;
        }
        NSBundle *bundle = [NSBundle bundleWithURL:file];
        NSString *identifier = bundle.bundleIdentifier;
        // Background helpers have no Dock icon
        if (identifier == nil || [skip containsObject:identifier] || [[bundle objectForInfoDictionaryKey:@"LSUIElement"] boolValue]
            || [[bundle objectForInfoDictionaryKey:@"LSBackgroundOnly"] boolValue])
            continue;
        [skip addObject:identifier];
        QString name = QString::fromNSString([NSFileManager.defaultManager displayNameAtPath:file.path]);
        if (name.endsWith(".app"))
            name.chop(4);
        const QString path = QString::fromNSString(file.path);
        found.append(QVariantMap{
            { "path", path },
            { "app", name },
            { "title", name },
            // Encoded, as a path can have characters a URL can't
            { "icon", "image://apps/" + QString::fromLatin1(path.toUtf8().toBase64(QByteArray::Base64UrlEncoding | QByteArray::OmitTrailingEquals)) },
        });
    }
}

QVariantList AppWindows::otherApps() const
{
    const auto windows = windowsByPid();
    NSMutableSet<NSString *> *skip = [NSMutableSet set];
    for (NSRunningApplication *app in NSWorkspace.sharedWorkspace.runningApplications)
        if (app.bundleIdentifier != nil
            && (windows.contains(app.processIdentifier) || app.processIdentifier == NSProcessInfo.processInfo.processIdentifier))
            [skip addObject:app.bundleIdentifier];

    QVariantList list;
    // The last one is where macOS keeps Safari
    for (NSString *folder in @[ @"/Applications", [NSHomeDirectory() stringByAppendingPathComponent:@"Applications"],
                                @"/System/Applications", @"/System/Cryptexes/App/System/Applications" ])
        findApps([NSURL fileURLWithPath:folder], true, skip, list);
    std::sort(list.begin(), list.end(), [](const QVariant &a, const QVariant &b) {
        return QString::localeAwareCompare(a.toMap()["title"].toString(), b.toMap()["title"].toString()) < 0;
    });
    return list;
}

QImage AppIcons::requestImage(const QString &id, QSize *size, const QSize &)
{
    const QString path = QString::fromUtf8(QByteArray::fromBase64(id.toLatin1(), QByteArray::Base64UrlEncoding));
    const QImage icon = QImage::fromData(pngOf([NSWorkspace.sharedWorkspace iconForFile:path.toNSString()]));
    *size = icon.size();
    return icon;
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

// Whether a window is one of an app's usual ones, not a splash screen or a dialog. True without the Accessibility
// permission, as that can't be told then.
static bool isUsual(int pid, int windowId)
{
    if (!AXIsProcessTrusted())
        return true;
    AXUIElementRef window = findWindow(pid, windowId);
    if (!window)
        return false;
    CFTypeRef kind = nullptr;
    AXUIElementCopyAttributeValue(window, kAXSubroleAttribute, &kind);
    CFRelease(window);
    const bool usual = kind && CFEqual(kind, kAXStandardWindowSubrole);
    if (kind)
        CFRelease(kind);
    return usual;
}

void AppWindows::openApp(const QString &path)
{
    NSWorkspaceOpenConfiguration *how = [NSWorkspaceOpenConfiguration configuration];
    how.activates = NO;
    const QPointer<AppWindows> guard(this);
    [NSWorkspace.sharedWorkspace openApplicationAtURL:[NSURL fileURLWithPath:path.toNSString()] configuration:how
                                    completionHandler:^(NSRunningApplication *app, NSError *error) {
        const int pid = app ? app.processIdentifier : 0;
        const QString problem = QString::fromNSString(error.localizedDescription);
        // This is on another thread
        QMetaObject::invokeMethod(qApp, [=] {
            if (!guard)
                return;
            if (pid == 0)
                emit guard->openFailed(problem);
            else
                guard->waitForWindow(pid, 60);
        }, Qt::QueuedConnection);
    }];
}

void AppWindows::waitForWindow(int pid, int tries)
{
    // At the end, any window will do
    const auto windows = windowsByPid().value(pid);
    const auto found = std::find_if(windows.begin(), windows.end(), [=](const auto &window) { return tries == 0 || isUsual(pid, window.first); });
    if (found != windows.end()) {
        // Some apps come to the front anyway
        if ([NSRunningApplication runningApplicationWithProcessIdentifier:pid].active) {
            [NSRunningApplication.currentApplication activateWithOptions:0];
            for (NSWindow *window in NSApp.windows)
                if (window.visible)
                    [window orderFrontRegardless];
        }
        emit opened(pid, found->first);
    } else if (tries == 0) {
        emit openFailed("It didn't open a window.");
    } else {
        QTimer::singleShot(500, this, [=] { waitForWindow(pid, tries - 1); });
    }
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

QRect AppWindows::freeArea() const
{
    NSScreen *screen = NSScreen.screens.firstObject;
    const NSRect area = screen.visibleFrame;
    // macOS measures up from the bottom of the main screen, Qt down from its top
    return QRectF(area.origin.x, NSMaxY(screen.frame) - NSMaxY(area), area.size.width, area.size.height).toRect();
}
