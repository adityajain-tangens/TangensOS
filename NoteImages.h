#pragma once

#include <QNetworkAccessManager>
#include <QObject>
#include <QQuickTextDocument>
#include <QtQml/qqmlregistration.h>

// Puts images in notes (TextFieldItem). A copy of each is kept in the app's own data folder, next to the saved workspace,
// so the note still has it once the file it came from, or the web page, is gone.
class NoteImages : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON

public:
    // Puts the image at this address, a file on this computer or one on the web, in the text at this position, as soon as
    // it's been read. If it can't be, its address goes there instead.
    Q_INVOKABLE void add(QQuickTextDocument *document, int position, const QUrl &address);

    // Saves a copy of each image in the text that's only an address on the web, as in the AI's answers, and shows that instead.
    // One that can't be read stays as it is.
    Q_INVOKABLE void keepCopies(QQuickTextDocument *document);

    // The images in the text, each with its place in it (`position`), its file (`source`), and where it's drawn (`rect`),
    // in the document's coordinates
    Q_INVOKABLE QVariantList images(QQuickTextDocument *document);
    // Makes the one at this position this wide, its height following. Not wider than fits. With `more`, it's undone
    // together with the last change, as when it's being dragged.
    Q_INVOKABLE void resize(QQuickTextDocument *document, int position, qreal width, bool more);
    // Moves the one at this position to another, and returns the position it's at then
    Q_INVOKABLE int move(QQuickTextDocument *document, int position, int to);

private:
    QNetworkAccessManager m_network;
};
