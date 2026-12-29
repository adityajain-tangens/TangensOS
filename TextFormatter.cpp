#include "TextFormatter.h"

#include <QAbstractTextDocumentLayout>
#include <QFontMetricsF>
#include <QGlyphRun>
#include <QGuiApplication>
#include <QPalette>
#include <QRegularExpression>
#include <QTextLayout>
#include <QTextBlock>
#include <QTextCursor>
#include <QTextDocument>
#include <QTextDocumentFragment>
#include <QTextList>
#include <QTextTable>

using Marker = QTextBlockFormat::MarkerType;

// A cursor that covers the whole lines from start to end
static QTextCursor linesCursor(QQuickTextDocument *document, int start, int end)
{
    QTextCursor cursor(document->textDocument());
    cursor.setPosition(start);
    cursor.movePosition(QTextCursor::StartOfBlock);
    cursor.setPosition(end, QTextCursor::KeepAnchor);
    cursor.movePosition(QTextCursor::EndOfBlock, QTextCursor::KeepAnchor);
    return cursor;
}

// Gives each line from the cursor's start to its end the font and size of the text it starts with, for its bullet,
// number or checkbox: Qt draws those in the line's own format, which otherwise stays at the default font and size.
// Empty lines are left alone: their own format is what's typed on them next.
static void matchMarkersOf(const QTextCursor &cursor)
{
    const QTextDocument *document = cursor.document();
    const QTextBlock last = document->findBlock(cursor.selectionEnd());
    for (QTextBlock block = document->findBlock(cursor.selectionStart());
         block.isValid() && block.blockNumber() <= last.blockNumber(); block = block.next()) {
        if (block.length() <= 1)
            continue;
        // The format at a position is the one of the character before it
        QTextCursor first(block);
        first.setPosition(block.position() + 1);
        const QTextCharFormat text = first.charFormat();
        QTextCharFormat line = block.charFormat();
        for (const int property : { QTextFormat::FontFamilies, QTextFormat::FontPointSize }) {
            if (text.hasProperty(property))
                line.setProperty(property, text.property(property));
            else
                line.clearProperty(property);
        }
        QTextCursor(block).setBlockCharFormat(line);
    }
}

// Makes the lines into a list of this style, or back into plain lines if they already are one
static void toggleList(QTextCursor cursor, QTextListFormat::Style style, bool checkboxes)
{
    QTextList *list = cursor.currentList();
    const bool hadCheckboxes = cursor.blockFormat().marker() != Marker::NoMarker;
    const bool alreadyThis = list && list->format().style() == style && hadCheckboxes == checkboxes;

    QTextBlockFormat marker;
    marker.setMarker(checkboxes && !alreadyThis ? Marker::Unchecked : Marker::NoMarker);

    cursor.beginEditBlock();
    cursor.mergeBlockFormat(marker);
    if (alreadyThis) {
        const QTextDocument *document = cursor.document();
        QTextBlock block = document->findBlock(cursor.selectionStart());
        const QTextBlock last = document->findBlock(cursor.selectionEnd());
        while (block.isValid() && block.blockNumber() <= last.blockNumber()) {
            if (QTextList *itsList = block.textList()) {
                // Taken out of its list, Qt keeps the line indented as far as the list was: undo that, so it goes
                // back to the left
                const int listIndent = itsList->format().indent();
                itsList->remove(block);
                QTextBlockFormat line = block.blockFormat();
                line.setIndent(qMax(0, line.indent() - listIndent));
                QTextCursor(block).setBlockFormat(line);
            }
            block = block.next();
        }
    } else {
        cursor.createList(style);
        matchMarkersOf(cursor);
    }
    cursor.endEditBlock();
}

void TextFormatter::toggleBullets(QQuickTextDocument *document, int start, int end)
{
    toggleList(linesCursor(document, start, end), QTextListFormat::ListDisc, false);
}

void TextFormatter::toggleNumbers(QQuickTextDocument *document, int start, int end)
{
    toggleList(linesCursor(document, start, end), QTextListFormat::ListDecimal, false);
}

void TextFormatter::toggleCheckboxes(QQuickTextDocument *document, int start, int end)
{
    toggleList(linesCursor(document, start, end), QTextListFormat::ListDisc, true);
}

QString TextFormatter::listKind(QQuickTextDocument *document, int position)
{
    const QTextBlock block = document->textDocument()->findBlock(position);
    const QTextList *list = block.textList();
    if (!list)
        return QString();
    if (block.blockFormat().marker() != Marker::NoMarker)
        return QStringLiteral("checkboxes");
    return list->format().style() == QTextListFormat::ListDecimal ? QStringLiteral("numbers") : QStringLiteral("bullets");
}

void TextFormatter::matchMarkers(QQuickTextDocument *document, int start, int end)
{
    matchMarkersOf(linesCursor(document, start, end));
}

QVariantList TextFormatter::checkboxes(QQuickTextDocument *document)
{
    const QTextDocument *text = document->textDocument();
    QVariantList lines;
    for (QTextBlock block = text->begin(); block.isValid(); block = block.next()) {
        const Marker marker = block.blockFormat().marker();
        if (marker == Marker::NoMarker || !block.textList() || block.layout()->lineCount() == 0)
            continue;

        // Where Qt Quick draws its box, worked out the way it does (QQuickTextNodeEngine::addTextBlock): the box
        // character in the line's own format, its right edge a space's width left of the text, on the first row's
        // baseline. The character often comes from another font, taller than the line, so it can reach above it.
        const QTextLine firstLine = block.layout()->lineAt(0);
        const QPointF textStart = text->documentLayout()->blockBoundingRect(block).topLeft()
                                  + firstLine.naturalTextRect().topLeft();
        const QFont font = block.charFormat().font();
        const QFontMetricsF metrics(font);
        const qreal space = metrics.horizontalAdvance(QLatin1Char(' '));
        const QString box(QChar(marker == Marker::Checked ? 0x2612 : 0x2610));
        QTextLayout boxLayout(box, font);
        boxLayout.beginLayout();
        QTextLine boxLine = boxLayout.createLine();
        boxLine.setPosition(QPointF(0, 0));
        boxLayout.endLayout();
        const QPointF boxOrigin = textStart + QPointF(-space - metrics.horizontalAdvance(box),
                                                      firstLine.ascent() - boxLine.ascent());
        QRectF ink;
        for (const QGlyphRun &run : boxLayout.glyphRuns())
            ink |= run.boundingRect();
        ink.translate(boxOrigin);

        // Our box goes in the middle of where the box character goes, ticked or not, and halfway up the text's
        // capital letters
        const qreal widest = qMax(metrics.horizontalAdvance(QChar(0x2610)), metrics.horizontalAdvance(QChar(0x2612)));
        lines.append(QVariantMap{
            { "start", block.position() },
            { "checked", marker == Marker::Checked },
            { "cover", ink },
            { "center", QPointF(textStart.x() - space - widest / 2,
                                textStart.y() + firstLine.ascent() - metrics.capHeight() / 2) },
            { "size", metrics.height() },
        });
    }
    return lines;
}

QColor TextFormatter::highlight(QQuickTextDocument *document, int start, int end)
{
    // The format of the character before the cursor: the first one selected, or the one before the cursor
    QTextCursor cursor(document->textDocument());
    cursor.setPosition(start < end ? start + 1 : start);
    const QBrush background = cursor.charFormat().background();
    return background.style() == Qt::NoBrush ? QColor(Qt::transparent) : background.color();
}

void TextFormatter::setHighlight(QQuickTextDocument *document, int start, int end, const QColor &color)
{
    QTextCursor cursor(document->textDocument());
    cursor.setPosition(start);
    cursor.setPosition(end, QTextCursor::KeepAnchor);
    QTextCharFormat words;
    words.setBackground(color.alpha() == 0 ? QBrush() : QBrush(color));
    cursor.mergeCharFormat(words);
}

void TextFormatter::flipCheckbox(QQuickTextDocument *document, int position)
{
    QTextCursor cursor(document->textDocument());
    cursor.setPosition(position);
    QTextBlockFormat line = cursor.blockFormat();
    if (line.marker() == Marker::NoMarker)
        return;
    line.setMarker(line.marker() == Marker::Checked ? Marker::Unchecked : Marker::Checked);
    cursor.setBlockFormat(line);
}

// A markdown table as a real one: as wide as the note, with thin lines around its cells
static QTextDocumentFragment tableFrom(QString markdown)
{
    // Qt stops at any HTML in a table: new lines in a cell, written <br>, become line separators, the rest stays as text
    static const QRegularExpression lineBreak("<br\\s*/?>", QRegularExpression::CaseInsensitiveOption);
    markdown.replace(lineBreak, QString(QChar(QChar::LineSeparator)));
    QTextDocument document;
    document.setMarkdown(markdown, QTextDocument::MarkdownFeatures(QTextDocument::MarkdownDialectGitHub) | QTextDocument::MarkdownNoHTML);
    for (QTextFrame *frame : document.rootFrame()->childFrames()) {
        if (QTextTable *table = qobject_cast<QTextTable *>(frame)) {
            QTextTableFormat format = table->format();
            format.setWidth(QTextLength(QTextLength::PercentageLength, 100));
            format.setBorder(1);
            format.setBorderStyle(QTextFrameFormat::BorderStyle_Solid);
            format.setBorderBrush(QColor("#dddad3"));
            format.setBorderCollapse(true);
            format.setCellSpacing(0);
            format.setCellPadding(6);
            format.setTopMargin(8);
            format.setBottomMargin(8);
            table->setFormat(format);
            // Qt lines up only the rows under the header: line each header up with its column
            for (int column = 0; table->rows() > 1 && column < table->columns(); ++column) {
                QTextBlockFormat line;
                line.setAlignment(table->cellAt(1, column).firstCursorPosition().blockFormat().alignment());
                table->cellAt(0, column).firstCursorPosition().mergeBlockFormat(line);
            }
        }
    }
    // Links are underlined, as they are once the note is saved and opened again
    for (QTextBlock block = document.begin(); block.isValid(); block = block.next()) {
        for (const QTextLayout::FormatRange &part : block.textFormats()) {
            if (!part.format.isAnchor())
                continue;
            QTextCursor link(block);
            link.setPosition(block.position() + part.start);
            link.setPosition(block.position() + part.start + part.length, QTextCursor::KeepAnchor);
            QTextCharFormat underlined;
            underlined.setFontUnderline(true);
            link.mergeCharFormat(underlined);
        }
    }
    return QTextDocumentFragment(&document);
}

// Adds a line as plain text, with its markdown links as real ones, looking like the ones in tables
static void insertLine(QTextCursor &cursor, const QString &line)
{
    static const QRegularExpression link("\\[([^\\[\\]]+)\\]\\((https?://[^\\s()]+)\\)");
    qsizetype done = 0;
    for (const QRegularExpressionMatch &match : link.globalMatch(line)) {
        cursor.insertText(line.mid(done, match.capturedStart() - done), QTextCharFormat());
        QTextCharFormat format;
        format.setAnchor(true);
        format.setAnchorHref(match.captured(2));
        format.setFontUnderline(true);
        format.setForeground(QGuiApplication::palette().link());
        cursor.insertText(match.captured(1), format);
        done = match.capturedEnd();
    }
    cursor.insertText(line.mid(done), QTextCharFormat());
}

void TextFormatter::addAnswer(QQuickTextDocument *document, const QString &text)
{
    QTextCursor cursor(document->textDocument());
    cursor.movePosition(QTextCursor::End);
    cursor.beginEditBlock();
    // Plain, whatever the line before it is, like the question in bold
    cursor.insertBlock(QTextBlockFormat(), QTextCharFormat());

    // A table is a row with a | in it, a row of dashes, then every row with a | after those
    static const QRegularExpression dashes("^\\s*\\|?\\s*:?-+:?\\s*(\\|\\s*:?-+:?\\s*)*\\|?\\s*$");
    const QStringList lines = text.split('\n');
    bool newLine = false;
    for (int i = 0; i < lines.size(); ++i) {
        if (lines[i].contains('|') && i + 1 < lines.size() && lines[i + 1].contains('|') && dashes.match(lines[i + 1]).hasMatch()) {
            QStringList table;
            while (i < lines.size() && lines[i].contains('|'))
                table.append(lines[i++].trimmed());
            --i;
            cursor.insertFragment(tableFrom(table.join('\n')));
            // On to the line Qt keeps after a table
            cursor.movePosition(QTextCursor::End);
            newLine = false;
            continue;
        }
        if (newLine)
            cursor.insertBlock(QTextBlockFormat(), QTextCharFormat());
        insertLine(cursor, lines[i]);
        newLine = true;
    }
    cursor.endEditBlock();
}
