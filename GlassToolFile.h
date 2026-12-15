#pragma once

#include <QObject>
#include <QtQml/qqmlregistration.h>

// For the glass tool (GlassTool.qml): copies text, and writes the tuned settings into a QML file in the
// source folder, like GlassButton.qml, replacing the lines between "// glass-tool: begin" and "// glass-tool: end".
// The snapping tool (SnappingTool.qml) uses it too, for LiftKeyframes.js.
class GlassToolFile : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON

public:
    using QObject::QObject;

    // Where the file with this name is in the source folder
    Q_INVOKABLE QString path(const QString &fileName) const;
    Q_INVOKABLE void copy(const QString &text);
    // Puts `lines` between the markers in the file with this name: "// glass-tool: begin" and "// glass-tool: end",
    // or with another tool's name in place of glass-tool (the snapping tool's, SnappingTool.qml).
    // Gives back an error, or "" if it worked.
    Q_INVOKABLE QString save(const QString &fileName, const QString &lines, const QString &tool = "glass-tool");
};
