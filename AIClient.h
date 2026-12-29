#pragma once

#include <QNetworkAccessManager>
#include <QObject>
#include <QVariantMap>
#include <QtQml/qqmlregistration.h>

// Asks the AI (Groq) something and hands back its answer as plain text. It searches the web when it needs to.
// With `tables` on, a table in the answer comes as a markdown one, for TextFormatter.addAnswer() to draw.
// It can also be asked about something, like what's in a component: its `context`, as the items' askContext() give it
// (TextFieldItem), with the selected text (`selected`), the text around it (`around`) and an image (`image`: a file on this
// computer, or one on the web by its address), each only if there is one.
// The key comes from the GROQ_API_KEY environment variable.
class AIClient : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    // True while waiting for an answer
    Q_PROPERTY(bool busy READ busy NOTIFY busyChanged)
    Q_PROPERTY(bool tables MEMBER m_tables)

public:
    bool busy() const { return m_busy; }
    Q_INVOKABLE void ask(const QString &question, const QVariantMap &context = {});

signals:
    void busyChanged();
    void replyReady(const QString &text);
    void failed(const QString &error);

private:
    QNetworkAccessManager m_network;
    bool m_busy = false;
    bool m_tables = false;
};
