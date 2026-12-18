#pragma once

#include <QHash>
#include <QObject>
#include <QWebEngineNotification>
#include <QtQml/qqmlregistration.h>

// Shows the notifications web pages send as macOS ones (macOS only, see WebNotifications.mm).
// macOS asks whether Tangens can send notifications the first time. Which sites can is asked before (PermissionPrompt.qml).
class WebNotifications : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON

public:
    explicit WebNotifications(QObject *parent = nullptr);

    // Shows it, instead of the one it replaces if the page gave both the same tag. Clicking it tells the page.
    Q_INVOKABLE void show(QWebEngineNotification *notification);

    // The notification with this id was clicked
    void clicked(const QString &id);

private:
    // The ones shown, by the id macOS knows them by, until they're clicked or the page closes them
    QHash<QString, QWebEngineNotification *> m_shown;
};
