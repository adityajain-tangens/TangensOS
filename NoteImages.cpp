#include "NoteImages.h"

#include <QAbstractTextDocumentLayout>
#include <QBuffer>
#include <QDir>
#include <QFile>
#include <QImageReader>
#include <QNetworkReply>
#include <QPointer>
#include <QStandardPaths>
#include <QTextBlock>
#include <QTextCursor>
#include <QTextDocument>
#include <QTextImageFormat>
#include <QTextLayout>
#include <QTextTable>
#include <QUuid>

#include <ImageIO/ImageIO.h>

// Images are kept no bigger than this, in pixels: as wide as a big note on a Retina screen
static constexpr int largest = 2400;

// Saves a copy of this image, and returns its path and its size in pixels, or an empty path if it isn't an image.
// macOS reads it, as Qt can't read them all (WebP, HEIC), and turns photos the right way up. It's saved as one Qt can.
static QString saveCopy(const QByteArray &data, QSize &size)
{
    const QString folder = QStandardPaths::writableLocation(QStandardPaths::AppDataLocation) + "/images";
    QDir().mkpath(folder);
    const QString path = folder + "/" + QUuid::createUuid().toString(QUuid::WithoutBraces);

    // macOS doesn't read SVGs, but Qt does: kept as they are
    QBuffer buffer;
    buffer.setData(data);
    QImageReader reader(&buffer);
    if (reader.format() == "svg") {
        size = reader.size();
        QFile file(path + ".svg");
        return file.open(QIODevice::WriteOnly) && file.write(data) == data.size() ? file.fileName() : QString();
    }

    QString saved;
    const CFDataRef bytes = data.toRawCFData();
    if (const CGImageSourceRef source = CGImageSourceCreateWithData(bytes, nullptr)) {
        const CFNumberRef most = CFNumberCreate(nullptr, kCFNumberIntType, &largest);
        const void *keys[] = { kCGImageSourceCreateThumbnailFromImageAlways, kCGImageSourceCreateThumbnailWithTransform,
                               kCGImageSourceThumbnailMaxPixelSize };
        const void *values[] = { kCFBooleanTrue, kCFBooleanTrue, most };
        const CFDictionaryRef options = CFDictionaryCreate(nullptr, keys, values, 3, &kCFTypeDictionaryKeyCallBacks,
                                                           &kCFTypeDictionaryValueCallBacks);
        if (const CGImageRef image = CGImageSourceCreateThumbnailAtIndex(source, 0, options)) {
            // JPEG for photos, which are far bigger as PNG; PNG for the rest, which can be see-through
            const CGImageAlphaInfo alpha = CGImageGetAlphaInfo(image);
            const bool solid = alpha == kCGImageAlphaNone || alpha == kCGImageAlphaNoneSkipLast || alpha == kCGImageAlphaNoneSkipFirst;
            const QString name = path + (solid ? ".jpg" : ".png");
            const CFURLRef url = QUrl::fromLocalFile(name).toCFURL();
            if (const CGImageDestinationRef file = CGImageDestinationCreateWithURL(url, solid ? CFSTR("public.jpeg") : CFSTR("public.png"), 1, nullptr)) {
                CGImageDestinationAddImage(file, image, nullptr);
                if (CGImageDestinationFinalize(file))
                    saved = name;
                CFRelease(file);
            }
            size = QSize(int(CGImageGetWidth(image)), int(CGImageGetHeight(image)));
            CFRelease(url);
            CGImageRelease(image);
        }
        CFRelease(options);
        CFRelease(most);
        CFRelease(source);
    }
    CFRelease(bytes);
    return saved;
}

// The space for an image here: the note's width, or a table cell's
static qreal roomAt(const QTextCursor &cursor)
{
    const QTextDocument *text = cursor.document();
    const QAbstractTextDocumentLayout *layout = text->documentLayout();
    QTextTable *table = cursor.currentTable();
    if (!table)
        return text->textWidth() - 2 * text->documentMargin();
    // To where the next cell's text starts, less the space round both, or in the last column to the table's edge. Its lines
    // don't tell: Qt makes those as wide as an image that's too big for the cell.
    const auto textLeft = [&](const QTextTableCell &cell) { return layout->blockBoundingRect(cell.firstCursorPosition().block()).left(); };
    const QTextTableCell cell = table->cellAt(cursor);
    const int next = cell.column() + cell.columnSpan();
    const qreal space = table->format().cellPadding() + table->format().border();
    const qreal right = next < table->columns() ? textLeft(table->cellAt(cell.row(), next)) - space
                                                : layout->frameBoundingRect(table).right();
    return right - space - textLeft(cell);
}

// A cursor with the image at this position selected. Its format is the image's, if there is one there.
static QTextCursor imageCursor(QTextDocument *text, int position)
{
    QTextCursor cursor(text);
    cursor.setPosition(position);
    cursor.setPosition(position + 1, QTextCursor::KeepAnchor);
    return cursor;
}

// Makes the image at this position smaller if it's wider than the space there, undone together with the last change. Done
// after that change, as only then a table cell has grown to fit the image, as far as the others in its table let it.
static void fit(QTextDocument *text, int position)
{
    QTextCursor cursor = imageCursor(text, position);
    QTextImageFormat image = cursor.charFormat().toImageFormat();
    const qreal room = qMax(24.0, roomAt(cursor));
    if (image.width() <= room)
        return;
    image.setWidth(room);
    cursor.joinPreviousEditBlock();
    cursor.setCharFormat(image);
    cursor.endEditBlock();
}

// Puts an image in the text, no wider than the space there. In a narrow column, still big enough to see. fit() it after.
static void insertImage(QTextCursor &cursor, QTextImageFormat image)
{
    image.setWidth(qMin(image.width(), qMax(120.0, roomAt(cursor))));
    cursor.insertImage(image);
}

QVariantList NoteImages::images(QQuickTextDocument *document)
{
    QTextDocument *text = document->textDocument();
    QAbstractTextDocumentLayout *layout = text->documentLayout();
    QVariantList found;
    for (QTextBlock block = text->begin(); block.isValid(); block = block.next()) {
        for (const QTextLayout::FormatRange &part : block.textFormats()) {
            if (!part.format.isImageFormat())
                continue;
            const QPointF blockAt = layout->blockBoundingRect(block).topLeft() - block.layout()->boundingRect().topLeft();
            // The same image twice in a row is one part
            for (int i = part.start; i < part.start + part.length; ++i) {
                const QTextLine line = block.layout()->lineForTextPosition(i);
                if (!line.isValid())
                    continue;
                const int position = block.position() + i;
                const QSizeF size = layout->handlerForObject(QTextFormat::ImageObject)->intrinsicSize(text, position, part.format);
                // It stands on the line its text does
                const QPointF at = blockAt + QPointF(line.cursorToX(i), line.y() + line.ascent() - size.height());
                found.append(QVariantMap {
                    { "position", position },
                    { "source", part.format.toImageFormat().name() },
                    { "rect", QRectF(at, size) },
                });
            }
        }
    }
    return found;
}

void NoteImages::resize(QQuickTextDocument *document, int position, qreal width, bool more)
{
    QTextCursor cursor = imageCursor(document->textDocument(), position);
    if (!cursor.charFormat().isImageFormat())
        return;
    QTextImageFormat image = cursor.charFormat().toImageFormat();
    image.setWidth(qMax(24.0, width));
    if (more)
        cursor.joinPreviousEditBlock();
    else
        cursor.beginEditBlock();
    cursor.setCharFormat(image);
    cursor.endEditBlock();
    fit(document->textDocument(), position);
}

int NoteImages::move(QQuickTextDocument *document, int position, int to)
{
    QTextCursor from = imageCursor(document->textDocument(), position);
    if (!from.charFormat().isImageFormat() || to == position || to == position + 1)
        return position;
    QTextCursor cursor(document->textDocument());
    cursor.setPosition(to);
    cursor.beginEditBlock();
    insertImage(cursor, from.charFormat().toImageFormat());
    from.removeSelectedText();
    cursor.endEditBlock();
    fit(document->textDocument(), cursor.position() - 1);
    return cursor.position() - 1;
}

void NoteImages::add(QQuickTextDocument *document, int position, const QUrl &address)
{
    // Keeps its place in the text while that's typed in
    QTextCursor cursor(document->textDocument());
    cursor.setPosition(position);
    const QPointer<QTextDocument> text = document->textDocument();

    // Reads files on this computer too, and images written out in their address (data:)
    QNetworkReply *reply = m_network.get(QNetworkRequest(address));
    connect(reply, &QNetworkReply::finished, this, [reply, cursor, text, address]() mutable {
        reply->deleteLater();
        // The note was deleted meanwhile
        if (!text)
            return;
        QSize size;
        const QString path = reply->error() == QNetworkReply::NoError ? saveCopy(reply->readAll(), size) : QString();
        if (path.isEmpty()) {
            if (address.scheme() != "data")
                cursor.insertText(address.toString());
            return;
        }
        QTextImageFormat image;
        image.setName(QUrl::fromLocalFile(path).toString(QUrl::FullyEncoded));
        image.setWidth(size.width());
        // Never wider than the note
        image.setMaximumWidth(QTextLength(QTextLength::PercentageLength, 100));
        insertImage(cursor, image);
        fit(text, cursor.position() - 1);
    });
}

void NoteImages::keepCopies(QQuickTextDocument *document)
{
    const QPointer<QTextDocument> text = document->textDocument();
    for (const QVariant &found : images(document)) {
        const QString address = found.toMap()["source"].toString();
        if (!address.startsWith("http"))
            continue;
        // Stays in front of the image while the text around it changes
        QTextCursor before(text);
        before.setPosition(found.toMap()["position"].toInt());

        QNetworkReply *reply = m_network.get(QNetworkRequest(QUrl(address)));
        connect(reply, &QNetworkReply::finished, this, [reply, before, text, address] {
            reply->deleteLater();
            if (!text || reply->error() != QNetworkReply::NoError || before.atEnd())
                return;
            QTextCursor cursor = imageCursor(text, before.position());
            QTextImageFormat image = cursor.charFormat().toImageFormat();
            // It was deleted or moved meanwhile
            if (image.name() != address)
                return;
            QSize size;
            const QString path = saveCopy(reply->readAll(), size);
            if (path.isEmpty())
                return;
            image.setName(QUrl::fromLocalFile(path).toString(QUrl::FullyEncoded));
            image.setMaximumWidth(QTextLength(QTextLength::PercentageLength, 100));
            // One that was resized keeps its size
            const bool sized = image.width() > 0;
            if (!sized)
                image.setWidth(qMin(qreal(size.width()), qMax(120.0, roomAt(cursor))));
            cursor.setCharFormat(image);
            if (!sized)
                fit(text, before.position());
        });
    }
}
