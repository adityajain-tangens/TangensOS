#include "WebNotifications.h"

#include <QPointer>
#include <QUrl>
#include <QUuid>

#import <UserNotifications/UserNotifications.h>

// What macOS tells about the notifications. It can come on another thread: it's handed back to the main one.
@interface NotificationDelegate : NSObject <UNUserNotificationCenterDelegate>
@property QPointer<WebNotifications> notifications;
@end

@implementation NotificationDelegate
// Shown even while Tangens is the active app, as browsers do: the page can be out of sight
- (void)userNotificationCenter:(UNUserNotificationCenter *)center
       willPresentNotification:(UNNotification *)notification
         withCompletionHandler:(void (^)(UNNotificationPresentationOptions))done
{
    done(UNNotificationPresentationOptionBanner | UNNotificationPresentationOptionList | UNNotificationPresentationOptionSound);
}

- (void)userNotificationCenter:(UNUserNotificationCenter *)center
    didReceiveNotificationResponse:(UNNotificationResponse *)response
             withCompletionHandler:(void (^)(void))done
{
    const QString id = QString::fromNSString(response.notification.request.identifier);
    dispatch_async(dispatch_get_main_queue(), ^{
        if (self.notifications)
            self.notifications->clicked(id);
        done();
    });
}
@end

WebNotifications::WebNotifications(QObject *parent) : QObject(parent)
{
    // macOS doesn't keep the delegate alive, so this does
    static NotificationDelegate *delegate = [[NotificationDelegate alloc] init];
    delegate.notifications = this;
    UNUserNotificationCenter.currentNotificationCenter.delegate = delegate;
}

void WebNotifications::show(QWebEngineNotification *notification)
{
    // Having a parent keeps QML from deleting it
    notification->setParent(this);

    // One that replaces another takes its id, so macOS replaces it too
    QString id = QUuid::createUuid().toString();
    for (auto it = m_shown.cbegin(); it != m_shown.cend(); ++it) {
        if (it.value()->matches(notification)) {
            id = it.key();
            it.value()->deleteLater();
            break;
        }
    }
    m_shown[id] = notification;

    // The page closed it
    connect(notification, &QWebEngineNotification::closed, this, [this, id, notification] {
        if (m_shown.value(id) != notification)
            return;
        m_shown.remove(id);
        notification->deleteLater();
        [UNUserNotificationCenter.currentNotificationCenter removeDeliveredNotificationsWithIdentifiers:@[ id.toNSString() ]];
    });

    UNMutableNotificationContent *content = [[UNMutableNotificationContent alloc] init];
    content.title = notification->title().toNSString();
    // Says which site it's from, so it can't pass for another one's
    content.subtitle = notification->origin().host().toNSString();
    content.body = notification->message().toNSString();
    content.sound = UNNotificationSound.defaultSound;
    UNNotificationRequest *request = [UNNotificationRequest requestWithIdentifier:id.toNSString() content:content trigger:nil];

    // Only asks the first time
    [UNUserNotificationCenter.currentNotificationCenter
        requestAuthorizationWithOptions:UNAuthorizationOptionAlert | UNAuthorizationOptionSound
        completionHandler:^(BOOL granted, NSError *) {
        if (granted)
            [UNUserNotificationCenter.currentNotificationCenter addNotificationRequest:request withCompletionHandler:nil];
    }];
    notification->show();
}

void WebNotifications::clicked(const QString &id)
{
    // Not there if it's from before Tangens was last opened
    QWebEngineNotification *notification = m_shown.take(id);
    if (!notification)
        return;
    notification->click();
    notification->close();
    notification->deleteLater();
}
