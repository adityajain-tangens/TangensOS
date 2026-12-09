#pragma once

#include <QObject>
#include <QtQml/qqmlregistration.h>

// For the glass tool (GlassTool.qml): copies text, and writes the tuned settings into GlassButton.qml
// in the source folder, replacing the lines between "// glass-tool: begin" and "// glass-tool: end".
class GlassToolFile : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    // The GlassButton.qml it writes to
    Q_PROPERTY(QString path READ path CONSTANT)

public:
    using QObject::QObject;

    QString path() const;
    Q_INVOKABLE void copy(const QString &text);
    // Puts `lines` between the markers. Gives back an error, or "" if it worked.
    Q_INVOKABLE QString save(const QString &lines);
};
