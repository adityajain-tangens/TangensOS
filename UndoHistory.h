#pragma once

#include <QList>
#include <QObject>
#include <QPointer>
#include <QRect>
#include <QString>
#include <QTimer>
#include <QVariant>
#include <QtQml/qqmlregistration.h>

#include "WorkspaceModel.h"

// Undo and redo for the workspace (Main.qml has one). It remembers how the workspace was before each thing done to it, as
// a whole, so nothing that changes the workspace has to know about undoing.
// All that changes from one press of the mouse or a key to the next is one step. What changes by itself, like a component
// taking the shape of what's in it, goes with the step before it.
// What's typed in a component, how far it's scrolled and its maximized columns are remembered too, to put them back with
// it, but changing them isn't a step. The steps are forgotten when the app quits.
class UndoHistory : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(WorkspaceModel *model READ model WRITE setModel)
    Q_PROPERTY(bool canUndo READ canUndo NOTIFY stepsChanged)
    Q_PROPERTY(bool canRedo READ canRedo NOTIFY stepsChanged)

public:
    explicit UndoHistory(QObject *parent = nullptr);

    WorkspaceModel *model() const { return m_model; }
    void setModel(WorkspaceModel *model);
    bool canUndo() const { return !m_undo.isEmpty(); }
    bool canRedo() const { return !m_redo.isEmpty(); }

    Q_INVOKABLE void undo() { step(m_undo, m_redo); }
    Q_INVOKABLE void redo() { step(m_redo, m_undo); }

signals:
    void stepsChanged();
    // The workspace has just been put back as it was, by an undo or a redo
    void restored();

protected:
    // Sees every press before the app does
    bool eventFilter(QObject *object, QEvent *event) override;

private:
    struct Component {
        QString id, item, file, text, name, stackedOn;
        QRect area;
        QVariant scroll;
        int stackOrder;
    };
    struct Snapshot {
        QList<Component> components;
        QVariantList groupNames, maximizedColumns;
    };

    // The workspace as it is now
    Snapshot take() const;
    // Changes the workspace back to this. Only what's different is touched, so web pages and videos go on as they are.
    // The text of what's still there is kept.
    void restore(const Snapshot &snapshot);
    // Whether going from one to the other is a step
    static bool differ(const Snapshot &a, const Snapshot &b);

    // Something in the workspace changed
    void changed();
    // Ends the step being done, if there's one
    void finishStep();
    // Goes to the last of one list, putting how it is now in the other
    void step(QList<Snapshot> &from, QList<Snapshot> &to);

    static constexpr int mostSteps = 100;

    QPointer<WorkspaceModel> m_model;
    // How the workspace was before each step, the last one last, and after each one undone
    QList<Snapshot> m_undo, m_redo;
    // How it was when the last step ended
    Snapshot m_now;
    // Whether the user has pressed anything since then, and whether something has changed after that
    bool m_pressed = false;
    bool m_changed = false;
    // Ends the step once nothing has changed for a moment
    QTimer m_finish;
};
