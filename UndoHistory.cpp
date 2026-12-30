#include "UndoHistory.h"

#include <QEvent>
#include <QGuiApplication>

#include <algorithm>
#include <tuple>

UndoHistory::UndoHistory(QObject *parent)
    : QObject(parent)
{
    m_finish.setSingleShot(true);
    m_finish.setInterval(300);
    connect(&m_finish, &QTimer::timeout, this, [this] {
        // Not while something is held still in the middle of a drag
        if (QGuiApplication::mouseButtons() == Qt::NoButton)
            finishStep();
        else
            m_finish.start();
    });
    qApp->installEventFilter(this);
}

void UndoHistory::setModel(WorkspaceModel *model)
{
    m_model = model;
    m_now = take();
    connect(model, &WorkspaceModel::rowsInserted, this, &UndoHistory::changed);
    connect(model, &WorkspaceModel::rowsRemoved, this, &UndoHistory::changed);
    connect(model, &WorkspaceModel::groupNamesChanged, this, &UndoHistory::changed);
    connect(model, &WorkspaceModel::maximizedColumnsChanged, this, &UndoHistory::changed);
    connect(model, &WorkspaceModel::dataChanged, this, [this](const QModelIndex &, const QModelIndex &, const QList<int> &roles) {
        // A playing video says how far it is all the time
        if (roles != QList<int> { WorkspaceModel::ScrollRole } && roles != QList<int> { WorkspaceModel::TextRole })
            changed();
    });
    // One that's being deleted comes back with what was in it now
    connect(model, &WorkspaceModel::rowsAboutToBeRemoved, this, [this](const QModelIndex &, int row) {
        for (Component &component : m_now.components) {
            if (component.id != m_model->m_ids.at(row))
                continue;
            component.text = m_model->m_texts.at(row);
            component.scroll = m_model->m_scrolls.at(row);
        }
    });
    // The saved workspace was loaded: that can't be undone
    connect(model, &WorkspaceModel::modelReset, this, [this] {
        m_undo.clear();
        m_redo.clear();
        m_now = take();
        emit stepsChanged();
    });
}

bool UndoHistory::eventFilter(QObject *object, QEvent *event)
{
    // A shortcut's keys are only seen as ShortcutOverride. A drop can come from another app, with no press here.
    const bool press = event->type() == QEvent::MouseButtonPress || event->type() == QEvent::KeyPress
                       || event->type() == QEvent::ShortcutOverride || event->type() == QEvent::Drop;
    // Windows get it first, then what's in them
    if (press && object->isWindowType()) {
        // A key pressed in the middle of a drag doesn't end it
        if (m_changed && (event->type() == QEvent::MouseButtonPress || QGuiApplication::mouseButtons() == Qt::NoButton))
            finishStep();
        m_pressed = true;
    }
    return false;
}

void UndoHistory::changed()
{
    m_changed = m_changed || m_pressed;
    m_finish.start();
}

void UndoHistory::finishStep()
{
    m_finish.stop();
    const Snapshot now = take();
    if (m_changed && differ(m_now, now)) {
        m_undo.append(m_now);
        if (m_undo.size() > mostSteps)
            m_undo.removeFirst();
        m_redo.clear();
        m_pressed = false;
    }
    m_changed = false;
    m_now = now;
    emit stepsChanged();
}

void UndoHistory::step(QList<Snapshot> &from, QList<Snapshot> &to)
{
    // Not in the middle of a drag
    if (QGuiApplication::mouseButtons() != Qt::NoButton)
        return;
    finishStep();
    if (from.isEmpty())
        return;
    to.append(m_now);
    // This press was only for this
    m_pressed = false;
    restore(from.takeLast());
    m_now = take();
    emit stepsChanged();
    emit restored();
}

UndoHistory::Snapshot UndoHistory::take() const
{
    const WorkspaceModel &model = *m_model;
    Snapshot now { {}, model.m_groupNames, model.m_maximizedColumns };
    for (int i = 0; i < model.m_ids.size(); ++i)
        now.components.append({ model.m_ids.at(i), model.m_items.at(i), model.m_files.at(i), model.m_texts.at(i), model.m_names.at(i),
                                model.m_stackedOn.at(i), model.m_components.at(i), model.m_scrolls.at(i), model.m_stackOrders.at(i) });
    return now;
}

bool UndoHistory::differ(const Snapshot &a, const Snapshot &b)
{
    const auto same = [](const Component &a, const Component &b) {
        return std::tie(a.id, a.item, a.file, a.name, a.stackedOn, a.area, a.stackOrder)
               == std::tie(b.id, b.item, b.file, b.name, b.stackedOn, b.area, b.stackOrder);
    };
    return a.groupNames != b.groupNames
           || !std::equal(a.components.begin(), a.components.end(), b.components.begin(), b.components.end(), same);
}

void UndoHistory::restore(const Snapshot &snapshot)
{
    WorkspaceModel &model = *m_model;
    // The deleted ones first, as others may be fanned behind them
    for (const Component &component : snapshot.components) {
        if (model.m_ids.contains(component.id))
            continue;
        const int at = model.m_ids.size();
        model.beginInsertRows({}, at, at);
        model.m_ids.append(component.id);
        model.m_items.append(component.item);
        model.m_files.append(component.file);
        model.m_texts.append(component.text);
        model.m_names.append(component.name);
        model.m_stackedOn.append(component.stackedOn);
        model.m_components.append(component.area);
        model.m_scrolls.append(component.scroll);
        model.m_stackOrders.append(component.stackOrder);
        model.endInsertRows();
    }
    for (const Component &component : snapshot.components) {
        const int at = model.m_ids.indexOf(component.id);
        // Something else was put in it, like a file dropped on a DropZoneItem
        if (model.m_items.at(at) != component.item || model.m_files.at(at) != component.file) {
            model.setScroll(at, component.scroll);
            model.replaceItem(at, component.item, component.file);
        }
        model.m_names[at] = component.name;
        model.m_stackedOn[at] = component.stackedOn;
        model.m_components[at] = component.area;
        model.m_stackOrders[at] = component.stackOrder;
    }
    if (!model.m_ids.isEmpty())
        emit model.dataChanged(model.index(0), model.index(model.m_ids.size() - 1),
                               { WorkspaceModel::AreaRole, WorkspaceModel::NameRole, WorkspaceModel::StackedOnRole, WorkspaceModel::StackOrderRole });
    // Then the ones that weren't there yet, with nothing fanned behind them any more
    for (int i = model.m_ids.size() - 1; i >= 0; --i) {
        const QString id = model.m_ids.at(i);
        if (std::none_of(snapshot.components.begin(), snapshot.components.end(), [&](const Component &c) { return c.id == id; }))
            model.takeOut(i);
    }
    emit model.boundsChanged();
    model.setGroupNames(snapshot.groupNames);
    model.setMaximizedColumns(snapshot.maximizedColumns);
}
