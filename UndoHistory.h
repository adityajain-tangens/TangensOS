#pragma once

#include <QList>
#include <QObject>
#include <QPointer>
#include <QRect>
#include <QStringList>
#include <QTimer>
#include <QVariant>
#include <QtQml/qqmlregistration.h>

#include "WorkspaceModel.h"

// Undo and redo for the workspace (Main.qml has one). It remembers how the workspace was before each thing done to it, as
// a whole, so nothing that changes the workspace has to know about undoing.
// All that changes from one press of the mouse or a key to the next is one step. What changes by itself, like a component
// taking the shape of what's in it, goes with the step before it.
// In a note, what's typed without stopping for a second is one step, and so is each other change, like making text bold.
// How far a component is scrolled and the page a web page is on are remembered too, to put them back with it, but changing
// them isn't a step. The steps are forgotten when the app quits.
// There's one list of steps, undone in order. While a group is maximized, that only goes on as far as the steps that were
// done in it, now or an earlier time, as the others can't be seen. On the workspace, steps that can't be seen there, like
// resizing a column, are undone along with one that can.
class UndoHistory : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(WorkspaceModel *model READ model WRITE setModel)
    // The ids of the components shown maximized
    Q_PROPERTY(QStringList shown READ shown WRITE setShown)
    Q_PROPERTY(bool canUndo READ canUndo NOTIFY stepsChanged)
    Q_PROPERTY(bool canRedo READ canRedo NOTIFY stepsChanged)

public:
    explicit UndoHistory(QObject *parent = nullptr);

    WorkspaceModel *model() const { return m_model; }
    void setModel(WorkspaceModel *model);
    QStringList shown() const { return m_shown; }
    void setShown(const QStringList &shown);
    bool canUndo() const { return m_changed || canGo(m_undo); }
    bool canRedo() const { return !m_changed && canGo(m_redo); }

    Q_INVOKABLE void undo() { go(m_undo, m_redo); }
    Q_INVOKABLE void redo() { go(m_redo, m_undo); }

signals:
    void stepsChanged();
    // An undo or a redo has put the workspace back as it was. Only the components that weren't there then (`gone`, their
    // ids) are still there: they're deleted right after this.
    void restored(const QStringList &gone);
    // An undo or a redo has put this text back in the note with this id
    void textRestored(const QString &id, const QString &text);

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
        // The components that were shown maximized. In the lists below, those shown during the step. Empty: none, on the
        // workspace.
        QStringList shown;
    };

    // The workspace as it is now
    Snapshot take() const;
    // Changes the workspace back to this. Only what's different is touched, so web pages and videos go on as they are.
    void restore(const Snapshot &snapshot);
    // Whether these look different on the workspace: the columns only show while maximized
    static bool lookDifferent(const Snapshot &a, const Snapshot &b);
    static bool differ(const Snapshot &a, const Snapshot &b);

    // Something in the workspace changed: by typing in a note, or anything else
    void changed(bool typed);
    // Makes the texts of notes that changed by themselves, like by an answer from the AI, their texts in all steps too, so
    // undoing one doesn't take that away
    void keepTexts(const Snapshot &now);
    // Ends the step being done, if there's one
    void finishStep();
    // Whether the last of this list can be gone to from what's shown now
    bool canGo(const QList<Snapshot> &steps) const;
    // Goes to the last of one list, putting how it is now in the other
    void go(QList<Snapshot> &from, QList<Snapshot> &to);

    static constexpr int mostSteps = 100;

    QPointer<WorkspaceModel> m_model;
    // How the workspace was before each step, the last one last, and after each one undone
    QList<Snapshot> m_undo, m_redo;
    QStringList m_shown;
    // How it was when the last step ended
    Snapshot m_now;
    // Whether the user has pressed anything since then, and whether something has changed after that
    bool m_pressed = false;
    bool m_changed = false;
    // Whether the last press was a key that types something, and whether the step being done is typing
    bool m_typingKey = false;
    bool m_typing = false;
    // Ends the step once nothing has changed for a moment
    QTimer m_finish;
};
