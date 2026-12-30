#include <QGuiApplication>
#include <QQmlApplicationEngine>
#include <QtWebEngineQuick/qtwebenginequickglobal.h>

#include "AppWindows.h"

int main(int argc, char *argv[])
{
    // Web pages need their engine set up before anything else starts
    QtWebEngineQuick::initialize();
    QGuiApplication app(argc, argv);

    QQmlApplicationEngine engine;
    // image://apps/… (AppWindows.mm)
    engine.addImageProvider("apps", new AppIcons);
    // If Main.qml has an error, quit instead of running with no window
    QObject::connect(
        &engine,
        &QQmlApplicationEngine::objectCreationFailed,
        &app,
        []() { QCoreApplication::exit(-1); },
        Qt::QueuedConnection);
    // Started with --glass-tool or --snapping-tool, it opens that tool (GlassTool.qml, SnappingTool.qml) instead of Tangens
    const QStringList arguments = QCoreApplication::arguments();
    const char *window = arguments.contains("--glass-tool")      ? "GlassTool"
                         : arguments.contains("--snapping-tool") ? "SnappingTool"
                                                                 : "Main";
    engine.loadFromModule("Tangens", window);

    return QGuiApplication::exec();
}