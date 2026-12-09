#include "GlassToolFile.h"

#include <QClipboard>
#include <QFile>
#include <QGuiApplication>

QString GlassToolFile::path() const
{
    // Set in CMakeLists.txt
    return QStringLiteral(GLASS_BUTTON_SOURCE);
}

void GlassToolFile::copy(const QString &text)
{
    QGuiApplication::clipboard()->setText(text);
}

QString GlassToolFile::save(const QString &lines)
{
    QFile file(path());
    if (!file.open(QIODevice::ReadOnly | QIODevice::Text))
        return "Can't read " + path();
    QString text = QString::fromUtf8(file.readAll());
    file.close();

    const QString beginMarker = "// glass-tool: begin";
    const QString endMarker = "// glass-tool: end";
    const qsizetype begin = text.indexOf(beginMarker);
    const qsizetype end = text.indexOf(endMarker);
    if (begin < 0 || end < begin)
        return "Couldn't find the glass-tool lines in " + path();

    // Keep the marker lines and the end marker's indent as they are
    const qsizetype afterBegin = text.indexOf('\n', begin) + 1;
    const qsizetype endLineStart = text.lastIndexOf('\n', end) + 1;
    text.replace(afterBegin, endLineStart - afterBegin, lines.endsWith('\n') ? lines : lines + '\n');

    if (!file.open(QIODevice::WriteOnly | QIODevice::Text | QIODevice::Truncate))
        return "Can't write " + path();
    file.write(text.toUtf8());
    return {};
}
