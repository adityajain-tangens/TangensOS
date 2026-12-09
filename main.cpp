#include <QGuiApplication>
#include <QQmlApplicationEngine>
#include <QtWebEngineQuick/qtwebenginequickglobal.h>

int main(int argc, char *argv[])
{
    // Web pages need their engine set up before anything else starts
    QtWebEngineQuick::initialize();
    QGuiApplication app(argc, argv);

    QQmlApplicationEngine engine;
    // If Main.qml has an error, quit instead of running with no window
    QObject::connect(
        &engine,
        &QQmlApplicationEngine::objectCreationFailed,
        &app,
        []() { QCoreApplication::exit(-1); },
        Qt::QueuedConnection);
    // Started with --glass-tool, it opens the glass button tool (GlassTool.qml) instead of Tangens
    const bool glassTool = QCoreApplication::arguments().contains("--glass-tool");
    engine.loadFromModule("Tangens", glassTool ? "GlassTool" : "Main");

    return QGuiApplication::exec();
}