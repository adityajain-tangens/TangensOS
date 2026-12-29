#pragma once

#include <QColor>
#include <QObject>
#include <QQuickTextDocument>
#include <QtQml/qqmlregistration.h>

// Line formatting for text fields: bullet and numbered lists, checkboxes.
// QML can't do these on its own. Bold, italics and underline are done in QML.
// Each one changes the lines from start to end, which are cursor positions in the text.
class TextFormatter : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON

public:
    Q_INVOKABLE void toggleBullets(QQuickTextDocument *document, int start, int end);
    Q_INVOKABLE void toggleNumbers(QQuickTextDocument *document, int start, int end);
    Q_INVOKABLE void toggleCheckboxes(QQuickTextDocument *document, int start, int end);
    // What kind of list the line with this position is in: "bullets", "numbers", "checkboxes", or "" for none
    Q_INVOKABLE QString listKind(QQuickTextDocument *document, int position);
    // Makes the bullets, numbers and checkboxes on the lines the same font and size as the text they start with.
    // Done when the lines become a list; call it again when their text's font or size changes.
    Q_INVOKABLE void matchMarkers(QQuickTextDocument *document, int start, int end);
    // The highlight behind the text from start to end (the colour of its first character), or transparent for none.
    // QML's TextSelection has the text's colour but not this.
    Q_INVOKABLE QColor highlight(QQuickTextDocument *document, int start, int end);
    // Highlights the text from start to end in this colour; a fully transparent one takes the highlight off
    Q_INVOKABLE void setHighlight(QQuickTextDocument *document, int start, int end, const QColor &color);

    // The lines with a checkbox, for drawing our own box over Qt's (TextFieldItem), in the document's coordinates:
    // for each, where it starts (`start`), whether it's ticked (`checked`), the rectangle Qt's box is drawn in
    // (`cover`), where the middle of ours goes (`center`), and the height of its text's font (`size`)
    Q_INVOKABLE QVariantList checkboxes(QQuickTextDocument *document);
    // Ticks or unticks the checkbox on the line at this position, if it has one
    Q_INVOKABLE void flipCheckbox(QQuickTextDocument *document, int position);

    // Adds the AI's answer to the end of a note, on a new line: as plain text, except markdown tables and links, which become real ones
    Q_INVOKABLE void addAnswer(QQuickTextDocument *document, const QString &text);
};
