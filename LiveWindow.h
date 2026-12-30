#pragma once

#include <QQuickItem>
#include <QtQml/qqmlregistration.h>

#include <memory>

// A live picture of another app's window, filling this item (macOS only, see LiveWindow.mm). It's only a picture: the
// window itself stays where it is. It can be behind other windows, but not minimized.
// Needs the Screen Recording permission: macOS asks for it the first time.
class LiveWindow : public QQuickItem
{
    Q_OBJECT
    QML_ELEMENT
    // The window's own size, in screen points, as in the latest picture. Empty until the first one.
    Q_PROPERTY(QSizeF windowSize READ windowSize NOTIFY windowSizeChanged)
    // True for all of the window's detail and as many pictures a second as the screen shows.
    // False for less of both, which is enough while it's small.
    Q_PROPERTY(bool full READ full WRITE setFull NOTIFY fullChanged)
    // How much of the window, from its top left corner, this item shows, in screen points: this item's size on screen,
    // while the window is right behind it, so each thing in it is seen where it is. Empty: all of it, stretched to this item.
    Q_PROPERTY(QSizeF part READ part WRITE setPart NOTIFY partChanged)

public:
    explicit LiveWindow(QQuickItem *parent = nullptr);
    ~LiveWindow() override;

    // Shows the window with this id, of the app with this pid, from now on. Sends started() with its first picture, or
    // failed() with why there's none.
    Q_INVOKABLE void show(int pid, int windowId);
    // Keeps showing the picture it has for this long (ms), like while something is tried with the window
    Q_INVOKABLE void hold(int time);

    QSizeF windowSize() const;
    bool full() const;
    void setFull(bool full);
    QSizeF part() const;
    void setPart(const QSizeF &part);

signals:
    void started();
    void failed(const QString &error);
    void windowSizeChanged();
    void fullChanged();
    void partChanged();

protected:
    QSGNode *updatePaintNode(QSGNode *old, UpdatePaintNodeData *) override;
    void geometryChange(const QRectF &now, const QRectF &before) override;

private:
    struct Private;
    std::unique_ptr<Private> d;
};
