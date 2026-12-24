#include "SaveManager.h"
#include "WorkspaceModel.h"

#include <QCoreApplication>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJSEngine>
#include <QJsonArray>
#include <QJsonDocument>
#include <QSaveFile>
#include <QStandardPaths>
#include <QUrl>

SaveManager::SaveManager(QObject *parent)
    : QObject(parent)
{
    m_saveTimer.setSingleShot(true);
    m_saveTimer.setInterval(500);
    connect(&m_saveTimer, &QTimer::timeout, this, &SaveManager::save);
    m_disk.setMaxThreadCount(1);
    // Anything not written yet is written before the app quits, and the app waits until it is
    connect(qApp, &QCoreApplication::aboutToQuit, this, [this] {
        if (m_saveTimer.isActive())
            save();
        m_disk.waitForDone();
    });
}

SaveManager *SaveManager::instance()
{
    static SaveManager *manager = new SaveManager(qApp);
    return manager;
}

SaveManager *SaveManager::create(QQmlEngine *, QJSEngine *)
{
    // The app owns it, not the QML engine, so the engine never deletes it
    QJSEngine::setObjectOwnership(instance(), QJSEngine::CppOwnership);
    return instance();
}

QString SaveManager::path() const
{
    return QStandardPaths::writableLocation(QStandardPaths::AppDataLocation) + "/workspace.json";
}

bool SaveManager::keepGrouped()
{
    // Never overwrites one that's there
    return QFile::copy(path(), QFileInfo(path()).path() + "/workspace-grouped.json");
}

void SaveManager::watch(WorkspaceModel *model)
{
    m_model = model;

    // The workspace saved last time, read in the background. With none, it stays empty.
    // Then back on the main thread, it goes in the model.
    m_disk.start([this, path = path()] {
        QFile saved(path);
        const QJsonObject json = saved.open(QIODevice::ReadOnly) ? QJsonDocument::fromJson(saved.readAll()).object()
                                                                 : QJsonObject();
        QMetaObject::invokeMethod(this, [this, json] {
            if (m_model != nullptr)
                fromJson(json);
            m_loaded = true;
            emit loadedChanged();
        }, Qt::QueuedConnection);
    });

    connect(model, &QAbstractItemModel::dataChanged, this, &SaveManager::saveLater);
    connect(model, &QAbstractItemModel::rowsInserted, this, &SaveManager::saveLater);
    connect(model, &QAbstractItemModel::rowsRemoved, this, &SaveManager::saveLater);
    connect(model, &WorkspaceModel::groupNamesChanged, this, &SaveManager::saveLater);
    connect(model, &WorkspaceModel::sideBySideChanged, this, &SaveManager::saveLater);
}

void SaveManager::saveLater()
{
    m_saveTimer.start();
}

void SaveManager::save()
{
    m_saveTimer.stop();
    if (m_model == nullptr || !m_loaded)
        return;
    // What to save is taken from the model here, on the main thread. Turning it into text and
    // writing it happen in the background.
    m_disk.start([json = toJson(), path = path()] {
        QDir().mkpath(QFileInfo(path).path());
        // Written to a temporary file first, then swapped in, so a crash never leaves half a file
        QSaveFile file(path);
        if (!file.open(QIODevice::WriteOnly))
            return;
        file.write(QJsonDocument(json).toJson());
        file.commit();
    });
}

// The whole workspace as JSON, like:
// { "components": [
//     { "type": "WebViewItem", "id": "1b4e28ba-2fa1-...", "x": 0, "y": 0, "width": 366, "height": 366,
//       "name": "My page",   (only when one was typed)
//       "url": "https://qt.io", "scroll": { "x": 0, "y": 120 } },
//     { "type": "TextFieldItem", ..., "text": "<html>...", "scroll": { "x": 0, "y": 0 } },
//     { "type": "CopyItem", ..., "text": "1b4e28ba-2fa1-..." },   (the id of the one it's a copy of)
//     { "type": "ImageItem", ..., "path": "/Users/me/photo.png" },
//     { "type": "VideoItem", ..., "path": "/Users/me/clip.mp4", "position": 12500 },   (how far it has played, in ms)
//     { "type": "PDFItem", ..., "path": "/Users/me/report.pdf", "scroll": { "x": 0, "y": 1840 } },   (in PDF points)
//     { "type": "GridItem", ..., "files": [ { "path": "/Users/me/a.png" },
//                                           { "path": "/Users/me/b.mp4", "position": 3000 },
//                                           { "path": "/Users/me/c.pdf", "scroll": { "x": 0, "y": 600 } } ] },
//     { "type": "AppSnapshotItem", ..., "window": { "pid": 812, "id": 4521, "app": "Safari" } },   (once one is chosen)
//     { "type": "DropZoneItem", ... }   (and "" for an empty one)
// ] }
// The type is the name of the item's .qml file. Files are saved as paths on disk, not URLs.
QJsonObject SaveManager::toJson() const
{
    const WorkspaceModel &model = *m_model;
    QJsonArray components;
    for (int i = 0; i < model.m_components.size(); ++i) {
        const QRect area = model.m_components.at(i);
        const QString item = model.m_items.at(i);
        const QString file = model.m_files.at(i);
        const QVariant scroll = model.m_scrolls.at(i);
        QJsonObject component {
            { "type", item },
            { "id", model.m_ids.at(i) },
            { "x", area.x() }, { "y", area.y() }, { "width", area.width() }, { "height", area.height() },
        };
        const QJsonObject point { { "x", scroll.toPointF().x() }, { "y", scroll.toPointF().y() } };

        if (item == "WebViewItem") {
            component["url"] = model.m_texts.at(i);
            component["scroll"] = point;
        } else if (item == "TextFieldItem") {
            component["text"] = model.m_texts.at(i);
            component["scroll"] = point;
        } else if (item == "CopyItem") {
            component["text"] = model.m_texts.at(i);
        } else if (item == "AppSnapshotItem") {
            // The item keeps its window as JSON text (see AppSnapshotItem.qml)
            if (!model.m_texts.at(i).isEmpty())
                component["window"] = QJsonDocument::fromJson(model.m_texts.at(i).toUtf8()).object();
        } else if (item == "GridItem") {
            // Each file's position is kept by its URL (see GridItem.qml)
            const QVariantMap scrolls = scroll.toMap();
            QJsonArray files;
            for (const QString &one : file.split('\n')) {
                QJsonObject json;
                writeFile(json, one, scrolls.value(one));
                files.append(json);
            }
            component["files"] = files;
        } else if (!file.isEmpty()) {
            writeFile(component, file, scroll);
        }
        if (!model.m_names.at(i).isEmpty())
            component["name"] = model.m_names.at(i);
        // Fanned behind another (WorkspaceModel setStackedOn())
        if (!model.m_stackedOn.at(i).isEmpty()) {
            component["stackedOn"] = model.m_stackedOn.at(i);
            component["stackOrder"] = model.m_stackOrders.at(i);
        }
        components.append(component);
    }
    // The names typed for groups, and the ones shown side by side (WorkspaceModel.h groupNames, sideBySide)
    return { { "components", components }, { "groupNames", QJsonArray::fromVariantList(model.m_groupNames) },
             { "sideBySide", QJsonArray::fromVariantList(model.m_sideBySide) } };
}

// Puts a file's path in `json`, and how far it has played (a video) or is scrolled (a PDF), if it's known
void SaveManager::writeFile(QJsonObject &json, const QString &file, const QVariant &scroll)
{
    json["path"] = QUrl(file).toLocalFile();
    if (!scroll.isValid())
        return;
    const QPointF point = scroll.toPointF();
    if (file.endsWith(".pdf", Qt::CaseInsensitive))
        json["scroll"] = QJsonObject { { "x", point.x() }, { "y", point.y() } };
    else
        json["position"] = qRound64(point.y());
}

// How far what `json` describes is scrolled, or none. A video's position is kept as its scroll, like VideoItem does.
QVariant SaveManager::readScroll(const QJsonObject &json)
{
    if (json.contains("position"))
        return QPointF(0, json["position"].toDouble());
    if (json.contains("scroll"))
        return QPointF(json["scroll"]["x"].toDouble(), json["scroll"]["y"].toDouble());
    return {};
}

// Puts back a workspace saved by toJson(), in place of whatever the model has
void SaveManager::fromJson(const QJsonObject &json)
{
    WorkspaceModel &model = *m_model;
    model.beginResetModel();
    model.m_components.clear();
    model.m_items.clear();
    model.m_files.clear();
    model.m_texts.clear();
    model.m_scrolls.clear();
    model.m_ids.clear();
    model.m_names.clear();
    model.m_stackedOn.clear();
    model.m_stackOrders.clear();
    for (const QJsonValue &value : json["components"].toArray()) {
        const QJsonObject component = value.toObject();
        model.m_names.append(component["name"].toString());
        model.m_stackedOn.append(component["stackedOn"].toString());
        model.m_stackOrders.append(component["stackOrder"].toInt());
        // Saved before components had ids: a new one
        const QString id = component["id"].toString();
        model.m_ids.append(id.isEmpty() ? WorkspaceModel::newId() : id);
        model.m_components.append(QRect(component["x"].toInt(), component["y"].toInt(),
                                        component["width"].toInt(), component["height"].toInt()));
        // AI chats, saved before their answers went in notes, are notes now
        const QString type = component["type"].toString();
        model.m_items.append(type == "AIChatItem" ? "TextFieldItem" : type);
        if (component.contains("url"))
            model.m_texts.append(component["url"].toString());
        else if (component.contains("window"))
            model.m_texts.append(QString::fromUtf8(QJsonDocument(component["window"].toObject()).toJson(QJsonDocument::Compact)));
        else
            model.m_texts.append(component["text"].toString());

        if (component.contains("files")) {
            // A grid: its files, and each one's position by its URL
            QStringList files;
            QVariantMap scrolls;
            for (const QJsonValue &fileValue : component["files"].toArray()) {
                const QString file = QUrl::fromLocalFile(fileValue["path"].toString()).toString();
                files.append(file);
                const QVariant scroll = readScroll(fileValue.toObject());
                if (scroll.isValid())
                    scrolls[file] = scroll;
            }
            model.m_files.append(files.join('\n'));
            model.m_scrolls.append(scrolls);
        } else {
            model.m_files.append(component.contains("path") ? QUrl::fromLocalFile(component["path"].toString()).toString() : QString());
            model.m_scrolls.append(readScroll(component));
        }
    }
    model.m_atStart = model.m_components;
    model.m_groupNames = json["groupNames"].toArray().toVariantList();
    model.m_sideBySide = json["sideBySide"].toArray().toVariantList();
    model.endResetModel();
    emit model.boundsChanged();
    emit model.groupNamesChanged();
    emit model.sideBySideChanged();
}
