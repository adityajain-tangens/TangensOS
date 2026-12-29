#include "AIClient.h"

#include <QFile>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QMimeDatabase>
#include <QNetworkReply>
#include <QRegularExpression>

static const char *serverUrl = "https://api.groq.com/openai/v1/chat/completions";
static const char *modelName = "openai/gpt-oss-120b";
// The one that can see images. It can't search the web.
static const char *visionModel = "qwen/qwen3.8-27b";
static const char *systemPrompt = "Answer briefly, in plain text with no markdown. Search the web when it needs current facts.";
static const char *tablesPrompt = " The one exception: when asked for a table, write it as a markdown table, with a header row.";

// The AI cites the pages it read like 【1†L43-L45】: page 1, lines 43 to 45. Makes these markdown links named after the
// page's site, or takes them out when there are no links wanted or the page isn't known.
// The number counts the pages the AI was shown, from 0, in the order its tools showed them: lists of search results, which
// have no address of their own to link to, and pages it opened, with theirs as their one result.
static QString withLinks(const QString &answer, const QJsonArray &tools, bool links)
{
    // What it was shown has numbered lines ("L0: …"). A tool that failed showed nothing, so it isn't counted.
    static const QRegularExpression numberedLine("^L\\d+:");
    static const QRegularExpression citation("[ \\x{00A0}\\x{202F}]*【(\\d+)?[^】]*】");
    QList<QUrl> pages;
    for (const QJsonValue &tool : tools) {
        if (!tool["output"].toString().contains(numberedLine))
            continue;
        const QJsonArray results = tool["search_results"]["results"].toArray();
        const bool opened = tool["name"].toString() == "browser.open" && results.size() == 1;
        pages.append(opened ? QUrl(results[0]["url"].toString()) : QUrl());
    }

    QString text;
    qsizetype done = 0;
    for (const QRegularExpressionMatch &match : citation.globalMatch(answer)) {
        text += answer.mid(done, match.capturedStart() - done);
        done = match.capturedEnd();
        const QUrl page = match.hasCaptured(1) ? pages.value(match.captured(1).toInt()) : QUrl();
        if (!links || !page.scheme().startsWith("http") || page.host().isEmpty())
            continue;
        QString site = page.host(), address = page.toString(QUrl::FullyEncoded);
        if (site.startsWith("www."))
            site.remove(0, 4);
        // These would end the link, or the table cell it's in
        address.replace('(', "%28").replace(')', "%29").replace('|', "%7C");
        const QString link = " [" + site + "](" + address + ")";
        // The same page cited twice in a row is one link
        if (!text.endsWith(link))
            text += link;
    }
    return text + answer.mid(done);
}

void AIClient::ask(const QString &question, const QVariantMap &context)
{
    const QByteArray key = qgetenv("GROQ_API_KEY");
    if (key.isEmpty()) {
        emit failed("GROQ_API_KEY is not set");
        return;
    }

    // The text it's about, if any, goes before the question
    const QString selected = context["selected"].toString(), around = context["around"].toString();
    QString prompt = question;
    if (!around.isEmpty())
        prompt = (selected.isEmpty() ? "The text:\n" : "The selected part:\n" + selected + "\n\nThe text around it:\n")
                 + around + "\n\nQuestion: " + question;

    // With an image, the prompt goes with it. One on this computer is sent as data, one on the web by its address.
    const QUrl image(context["image"].toString());
    QJsonValue content = prompt;
    if (!image.isEmpty()) {
        QString imageUrl = image.toString();
        if (image.isLocalFile()) {
            QFile file(image.toLocalFile());
            if (!file.open(QIODevice::ReadOnly)) {
                emit failed("Couldn't read the image");
                return;
            }
            imageUrl = "data:" + QMimeDatabase().mimeTypeForFile(file.fileName()).name() + ";base64," + file.readAll().toBase64();
        }
        content = QJsonArray {
            QJsonObject { { "type", "text" }, { "text", prompt } },
            QJsonObject { { "type", "image_url" }, { "image_url", QJsonObject { { "url", imageUrl } } } }
        };
    }

    QNetworkRequest request { QUrl(serverUrl) };
    request.setHeader(QNetworkRequest::ContentTypeHeader, "application/json");
    request.setRawHeader("Authorization", "Bearer " + key);
    QJsonObject body {
        { "model", image.isEmpty() ? modelName : visionModel },
        { "reasoning_effort", "low" },
        { "messages", QJsonArray {
            QJsonObject { { "role", "system" }, { "content", QString(systemPrompt) + (m_formatted ? tablesPrompt : "") } },
            QJsonObject { { "role", "user" }, { "content", content } }
        } }
    };
    if (image.isEmpty())
        body["tools"] = QJsonArray { QJsonObject { { "type", "browser_search" } } };
    else
        // Leaves its thinking out of the answer
        body["reasoning_format"] = "hidden";

    m_busy = true;
    emit busyChanged();
    QNetworkReply *reply = m_network.post(request, QJsonDocument(body).toJson());
    connect(reply, &QNetworkReply::finished, this, [this, reply]() {
        reply->deleteLater();
        m_busy = false;
        emit busyChanged();
        const QJsonObject answer = QJsonDocument::fromJson(reply->readAll()).object();
        if (reply->error() != QNetworkReply::NoError) {
            const QString error = answer["error"]["message"].toString();
            emit failed(error.isEmpty() ? reply->errorString() : error);
            return;
        }
        const QJsonValue message = answer["choices"][0]["message"];
        emit replyReady(withLinks(message["content"].toString(), message["executed_tools"].toArray(), m_formatted));
    });
}
