#include "GlassToolFile.h"

#include <QClipboard>
#include <QFile>
#include <QGuiApplication>

QString GlassToolFile::path(const QString &fileName) const
{
    // SOURCE_FOLDER is set in CMakeLists.txt
    return QStringLiteral(SOURCE_FOLDER) + '/' + fileName;
}

void GlassToolFile::copy(const QString &text)
{
    QGuiApplication::clipboard()->setText(text);
}

QString GlassToolFile::save(const QString &fileName, const QString &lines, const QString &tool)
{
    QFile file(path(fileName));
    if (!file.open(QIODevice::ReadOnly | QIODevice::Text))
        return "Can't read " + file.fileName();
    QString text = QString::fromUtf8(file.readAll());
    file.close();

    const QString beginMarker = "// " + tool + ": begin";
    const QString endMarker = "// " + tool + ": end";
    const qsizetype begin = text.indexOf(beginMarker);
    const qsizetype end = text.indexOf(endMarker);
    if (begin < 0 || end < begin)
        return "Couldn't find the " + tool + " lines in " + file.fileName();

    // Keep the marker lines and the end marker's indent as they are
    const qsizetype afterBegin = text.indexOf('\n', begin) + 1;
    const qsizetype endLineStart = text.lastIndexOf('\n', end) + 1;
    text.replace(afterBegin, endLineStart - afterBegin, lines.endsWith('\n') ? lines : lines + '\n');

    if (!file.open(QIODevice::WriteOnly | QIODevice::Text | QIODevice::Truncate))
        return "Can't write " + file.fileName();
    file.write(text.toUtf8());
    return {};
}
