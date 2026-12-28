#include "LiveWindow.h"

#include <QCoreApplication>
#include <QQuickWindow>
#include <QSGRendererInterface>
#include <QSGSimpleTextureNode>
#include <QTimer>

#include <functional>

#import <AppKit/AppKit.h>
#import <Metal/Metal.h>
#import <ScreenCaptureKit/ScreenCaptureKit.h>

// One picture of a window, as macOS gives it: in the graphics card's memory, never copied. macOS uses that memory again
// for a later picture once this is gone.
struct WindowPicture
{
    CVPixelBufferRef buffer;
    // The part of it the window is in, in its pixels
    QRectF inside;
    // The window's own size, and how many pixels one screen point has on its screen
    QSizeF windowSize;
    double density;

    ~WindowPicture() { CVPixelBufferRelease(buffer); }
};
using WindowPicturePtr = std::shared_ptr<WindowPicture>;

// Runs this on the main thread. macOS gives its answers and pictures on others.
static void onMain(std::function<void()> run)
{
    QMetaObject::invokeMethod(qApp, std::move(run), Qt::QueuedConnection);
}

// The pictures of one window, from start() to stop(). Used on the main thread, and calls these there.
@interface WindowStream : NSObject <SCStreamOutput, SCStreamDelegate>
@property (nonatomic) std::function<void(WindowPicturePtr)> pictured;
@property (nonatomic) std::function<void(QString)> failed;
@property (nonatomic) BOOL full;
- (instancetype)initWithPid:(int)pid window:(int)windowId;
- (void)start;
- (void)stop;
@end

@implementation WindowStream {
    int _pid;
    int _windowId;
    SCStream *_stream;
    // The window's size and density in the latest picture, for how large the next ones are
    QSizeF _size;
    double _density;
    // How many times the size has changed
    int _changes;
    BOOL _stopped;
}

- (instancetype)initWithPid:(int)pid window:(int)windowId
{
    self = [super init];
    _pid = pid;
    _windowId = windowId;
    return self;
}

- (void)start
{
    // Windows off screen count too: they can be on another desktop.
    [SCShareableContent getShareableContentExcludingDesktopWindows:YES onScreenWindowsOnly:NO
        completionHandler:^(SCShareableContent *content, NSError *error) {
        onMain([=] {
            if (self->_stopped)
                return;
            if (error) {
                self.failed("Allow Tangens in System Settings › Privacy & Security › Screen Recording, then try again.");
                return;
            }
            for (SCWindow *window in content.windows) {
                if (window.windowID == (CGWindowID)self->_windowId && window.owningApplication.processID == self->_pid) {
                    [self startWithWindow:window];
                    return;
                }
            }
            self.failed("This window isn't open anymore.");
        });
    }];
}

- (void)startWithWindow:(SCWindow *)window
{
    SCContentFilter *filter = [[SCContentFilter alloc] initWithDesktopIndependentWindow:window];
    _size = QSizeF::fromCGSize(filter.contentRect.size);
    _density = filter.pointPixelScale;
    _stream = [[SCStream alloc] initWithFilter:filter configuration:[self configuration] delegate:self];
    [_stream addStreamOutput:self type:SCStreamOutputTypeScreen
        sampleHandlerQueue:dispatch_queue_create("LiveWindow", DISPATCH_QUEUE_SERIAL) error:nil];
    [_stream startCaptureWithCompletionHandler:^(NSError *error) {
        if (!error)
            return;
        onMain([=] {
            if (!self->_stopped)
                self.failed("Couldn't show this window.");
        });
    }];
}

- (void)stop
{
    _stopped = YES;
    [_stream stopCaptureWithCompletionHandler:nil];
    _stream = nil;
}

// How large the pictures are, and how many come. None come while nothing changes in the window.
- (SCStreamConfiguration *)configuration
{
    SCStreamConfiguration *config = [[SCStreamConfiguration alloc] init];
    const double density = _full ? _density : 1;
    config.width = qRound(_size.width() * density);
    config.height = qRound(_size.height() * density);
    // As many as the screen shows, like 120 on a MacBook Pro. Tangens is always on the first one.
    config.minimumFrameInterval = CMTimeMake(1, _full ? (int)NSScreen.screens.firstObject.maximumFramesPerSecond : 15);
    config.pixelFormat = kCVPixelFormatType_32BGRA;
    config.showsCursor = NO;
    config.ignoreShadowsSingleWindow = YES;
    // Three are kept while they're drawn (PictureNode), and the next ones need somewhere to go
    config.queueDepth = 6;
    return config;
}

- (void)setFull:(BOOL)full
{
    if (_full == full)
        return;
    _full = full;
    [_stream updateConfiguration:[self configuration] completionHandler:nil];
}

// A new picture, on another thread
- (void)stream:(SCStream *)stream didOutputSampleBuffer:(CMSampleBufferRef)sample ofType:(SCStreamOutputType)type
{
    CVPixelBufferRef buffer = CMSampleBufferGetImageBuffer(sample);
    NSArray *all = (__bridge NSArray *)CMSampleBufferGetSampleAttachmentsArray(sample, false);
    NSDictionary *info = all.firstObject;
    // Nothing changed in the window: there's no picture
    if (!buffer || [info[SCStreamFrameInfoStatus] integerValue] != SCFrameStatusComplete)
        return;

    // Where the window is in it, in points, and how much smaller it's drawn than it is
    CGRect rect = CGRectZero;
    CGRectMakeWithDictionaryRepresentation((__bridge CFDictionaryRef)info[SCStreamFrameInfoContentRect], &rect);
    const double scale = [info[SCStreamFrameInfoContentScale] doubleValue];
    const double density = [info[SCStreamFrameInfoScaleFactor] doubleValue];
    if (CGRectIsEmpty(rect) || scale <= 0 || density <= 0)
        return;

    const QRectF inside(rect.origin.x * density, rect.origin.y * density, rect.size.width * density, rect.size.height * density);
    WindowPicturePtr picture(new WindowPicture { CVPixelBufferRetain(buffer), inside,
                                     QSizeF(rect.size.width / scale, rect.size.height / scale), density });
    onMain([=] { [self took:picture]; });
}

- (void)took:(WindowPicturePtr)picture
{
    if (_stopped)
        return;
    // The window was resized: the next pictures are as large as it is now
    const QSizeF change = picture->windowSize - _size;
    if (qAbs(change.width()) > 1 || qAbs(change.height()) > 1 || picture->density != _density) {
        _size = picture->windowSize;
        _density = picture->density;
        // Once it has kept that size for a moment, as macOS makes room for them anew each time. Until then, they're scaled
        // to fit.
        const int change = ++_changes;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 5), dispatch_get_main_queue(), ^{
            if (self->_changes == change)
                [self->_stream updateConfiguration:[self configuration] completionHandler:nil];
        });
    }
    self.pictured(picture);
}

// It ended by itself, like when the window is closed or the Mac sleeps: started again a moment later. A window that's
// gone isn't found then. Stopped from the menu bar, it stays off.
- (void)stream:(SCStream *)stream didStopWithError:(NSError *)error
{
    if (error.code == SCStreamErrorUserStopped)
        return;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        [self start];
    });
}
@end

// Draws the latest picture. The graphics card can still be drawing the two before it, so they're kept until it's done.
class PictureNode : public QSGSimpleTextureNode
{
public:
    PictureNode()
    {
        setOwnsTexture(true);
        setFiltering(QSGTexture::Linear);
    }
    ~PictureNode() override
    {
        const auto kept = m_drawn;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), dispatch_get_main_queue(), ^{ (void)kept; });
    }

    void show(const WindowPicturePtr &picture, QQuickWindow *window)
    {
        if (!m_drawn.isEmpty() && m_drawn.last().picture == picture)
            return;
        const QSize size(CVPixelBufferGetWidth(picture->buffer), CVPixelBufferGetHeight(picture->buffer));
        id<MTLDevice> device = (__bridge id<MTLDevice>)window->rendererInterface()->getResource(
            window, QSGRendererInterface::DeviceResource);
        MTLTextureDescriptor *description = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm
            width:size.width() height:size.height() mipmapped:NO];
        id<MTLTexture> texture = [device newTextureWithDescriptor:description
            iosurface:CVPixelBufferGetIOSurface(picture->buffer) plane:0];
        setTexture(QNativeInterface::QSGMetalTexture::fromNative(texture, window, size, QQuickWindow::TextureHasAlphaChannel));
        m_drawn.append({ picture, texture });
        if (m_drawn.size() > 3)
            m_drawn.removeFirst();
    }

private:
    struct Drawn
    {
        WindowPicturePtr picture;
        id<MTLTexture> texture;
    };
    QList<Drawn> m_drawn;
};

struct LiveWindow::Private
{
    WindowStream *stream = nil;
    WindowPicturePtr picture;
    bool full = false;
    QSizeF part;
    // True once the first picture of the window it shows has come
    bool started = false;
    // True while it keeps the picture it has, and the latest one that came meanwhile
    bool held = false;
    WindowPicturePtr latest;
};

LiveWindow::LiveWindow(QQuickItem *parent) : QQuickItem(parent), d(new Private)
{
    setFlag(ItemHasContents);
}

LiveWindow::~LiveWindow()
{
    [d->stream stop];
}

void LiveWindow::show(int pid, int windowId)
{
    [d->stream stop];
    WindowStream *stream = d->stream = [[WindowStream alloc] initWithPid:pid window:windowId];
    stream.full = d->full;

    // It's stopped before this is deleted, and then calls none of these
    d->started = false;
    d->held = false;
    d->latest = nullptr;
    stream.pictured = [this](WindowPicturePtr picture) {
        if (d->held) {
            d->latest = picture;
            return;
        }
        // macOS tells an app to stop drawing while its window is completely covered. A window that's the least bit
        // see-through doesn't count as covering it.
        if (window() && window()->opacity() == 1)
            window()->setOpacity(0.999);
        const QSizeF before = windowSize();
        d->picture = picture;
        update();
        if (windowSize() != before)
            emit windowSizeChanged();
        if (!std::exchange(d->started, true))
            emit started();
    };
    stream.failed = [this](const QString &error) { emit failed(error); };
    [stream start];
}

void LiveWindow::hold(int time)
{
    d->held = true;
    QTimer::singleShot(time, this, [this] {
        d->held = false;
        if (const auto latest = std::exchange(d->latest, nullptr))
            d->stream.pictured(latest);
    });
}

QSizeF LiveWindow::windowSize() const
{
    return d->picture ? d->picture->windowSize : QSizeF();
}

bool LiveWindow::full() const
{
    return d->full;
}

void LiveWindow::setFull(bool full)
{
    if (d->full == full)
        return;
    d->full = full;
    d->stream.full = full;
    emit fullChanged();
}

QSizeF LiveWindow::part() const
{
    return d->part;
}

void LiveWindow::setPart(const QSizeF &part)
{
    if (d->part == part)
        return;
    d->part = part;
    update();
    emit partChanged();
}

void LiveWindow::geometryChange(const QRectF &now, const QRectF &before)
{
    QQuickItem::geometryChange(now, before);
    update();
}

QSGNode *LiveWindow::updatePaintNode(QSGNode *old, UpdatePaintNodeData *)
{
    auto *node = static_cast<PictureNode *>(old);
    if (!d->picture || width() <= 0 || height() <= 0) {
        delete node;
        return nullptr;
    }
    if (!node)
        node = new PictureNode;
    node->show(d->picture, window());

    const QRectF inside = d->picture->inside;
    if (d->part.isEmpty()) {
        // Fills the item, keeping its shape: what doesn't fit is cut off, the same on both sides
        const QSizeF fitting = size().scaled(inside.size(), Qt::KeepAspectRatio);
        node->setRect(boundingRect());
        node->setSourceRect(QRectF(inside.center() - QPointF(fitting.width() / 2, fitting.height() / 2), fitting));
    } else {
        // At the window's own size. A smaller window doesn't reach the item's right or bottom edge.
        const QSizeF shown = d->part.boundedTo(d->picture->windowSize);
        const double pixels = inside.width() / d->picture->windowSize.width();
        node->setRect(0, 0, width() * shown.width() / d->part.width(), height() * shown.height() / d->part.height());
        node->setSourceRect(QRectF(inside.topLeft(), shown * pixels));
    }
    return node;
}
