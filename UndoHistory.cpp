#include "UndoHistory.h"

#include <QGuiApplication>
#include <QKeyEvent>

#include <algorithm>
#include <tuple>

static bool isNote(const QString &item)
{
    return item == "TextFieldItem";
}

UndoHistory::UndoHistory(QObject *parent)
    : QObject(parent)
{
    m_finish.setSingleShot(true);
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
    const auto change = [this] { changed(false); };
    connect(model, &WorkspaceModel::rowsInserted, this, change);
    connect(model, &WorkspaceModel::rowsRemoved, this, change);
    connect(model, &WorkspaceModel::groupNamesChanged, this, change);
    connect(model, &WorkspaceModel::maximizedColumnsChanged, this, change);
    connect(model, &WorkspaceModel::dataChanged, this, [this](const QModelIndex &first, const QModelIndex &, const QList<int> &roles) {
        const bool text = roles == QList<int> { WorkspaceModel::TextRole };
        // A playing video says how far it is all the time, and a web page's text is where it is
        if (roles != QList<int> { WorkspaceModel::ScrollRole } && (!text || isNote(m_model->m_items.at(first.row()))))
            changed(text && m_typingKey);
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

void UndoHistory::setShown(const QStringList &shown)
{
    // What was done before they were maximized, or while they were, is a step of its own
    if (m_shown.isEmpty() != shown.isEmpty())
        finishStep();
    m_shown = shown;
    if (!m_changed)
        m_now.shown = shown;
    emit stepsChanged();
}

bool UndoHistory::eventFilter(QObject *object, QEvent *event)
{
    // A shortcut's keys are only seen as ShortcutOverride. A drop can come from another app, with no press here.
    const bool press = event->type() == QEvent::MouseButtonPress || event->type() == QEvent::KeyPress
                       || event->type() == QEvent::ShortcutOverride || event->type() == QEvent::Drop;
    // Accents, emoji and dictation come as InputMethod, straight to what's being typed in
    const bool typed = event->type() == QEvent::InputMethod;
    // Windows get it first, then what's in them
    if ((press && object->isWindowType()) || typed) {
        const bool key = event->type() == QEvent::KeyPress || event->type() == QEvent::ShortcutOverride;
        m_typingKey = typed || (key && !(static_cast<QKeyEvent *>(event)->modifiers() & (Qt::ControlModifier | Qt::MetaModifier)));
        // Typing goes on, and a key pressed in the middle of a drag doesn't end it
        if (m_changed && !(m_typing && m_typingKey)
            && (event->type() == QEvent::MouseButtonPress || QGuiApplication::mouseButtons() == Qt::NoButton))
            finishStep();
        m_pressed = true;
    }
    return false;
}

void UndoHistory::changed(bool typed)
{
    m_typing = typed;
    m_finish.start(typed ? 1000 : 300);
    if (m_changed || !m_pressed)
        return;
    m_changed = true;
    emit stepsChanged();
}

void UndoHistory::finishStep()
{
    m_finish.stop();
    const Snapshot now = take();
    if (m_changed && differ(m_now, now)) {
        // The ones shown before it, and after
        m_now.shown += m_shown;
        m_undo.append(m_now);
        if (m_undo.size() > mostSteps)
            m_undo.removeFirst();
        m_redo.clear();
        m_pressed = false;
    } else {
        keepTexts(now);
    }
    m_changed = false;
    m_now = now;
    emit stepsChanged();
}

void UndoHistory::keepTexts(const Snapshot &now)
{
    for (const Component &was : std::as_const(m_now.components)) {
        const auto is = std::find_if(now.components.begin(), now.components.end(), [&](const Component &c) { return c.id == was.id; });
        if (is == now.components.end() || is->text == was.text || !isNote(was.item))
            continue;
        for (QList<Snapshot> *steps : { &m_undo, &m_redo })
            for (Snapshot &step : *steps)
                for (Component &component : step.components)
                    if (component.id == was.id && component.text == was.text)
                        component.text = is->text;
    }
}

// Whether any of these are in both
static bool meet(const QStringList &a, const QStringList &b)
{
    return std::any_of(a.begin(), a.end(), [&](const QString &id) { return b.contains(id); });
}

bool UndoHistory::canGo(const QList<Snapshot> &steps) const
{
    if (m_shown.isEmpty())
        return std::any_of(steps.begin(), steps.end(), [this](const Snapshot &step) { return lookDifferent(step, m_now); });
    // One of the shown ones has to be there after it too
    return !steps.isEmpty() && meet(m_shown, steps.last().shown)
           && std::any_of(steps.last().components.begin(), steps.last().components.end(),
                          [this](const Component &component) { return m_shown.contains(component.id); });
}

void UndoHistory::go(QList<Snapshot> &from, QList<Snapshot> &to)
{
    // Not in the middle of a drag
    if (QGuiApplication::mouseButtons() != Qt::NoButton)
        return;
    finishStep();
    if (!canGo(from))
        return;
    // This press was only for this
    m_pressed = false;
    const Snapshot start = m_now;
    bool further;
    do {
        const Snapshot next = from.takeLast();
        m_now.shown = next.shown;
        to.append(m_now);
        restore(next);
        m_now = take();
        // On the workspace, on to one that can be seen there, and past the ones after it in the same group that can't
        further = m_shown.isEmpty() && !from.isEmpty()
                  && (!lookDifferent(start, m_now) || (!lookDifferent(from.last(), m_now) && meet(from.last().shown, next.shown)));
    } while (further);
    emit stepsChanged();
}

UndoHistory::Snapshot UndoHistory::take() const
{
    const WorkspaceModel &model = *m_model;
    Snapshot now { {}, model.m_groupNames, model.m_maximizedColumns, m_shown };
    for (int i = 0; i < model.m_ids.size(); ++i)
        now.components.append({ model.m_ids.at(i), model.m_items.at(i), model.m_files.at(i), model.m_texts.at(i), model.m_names.at(i),
                                model.m_stackedOn.at(i), model.m_components.at(i), model.m_scrolls.at(i), model.m_stackOrders.at(i) });
    return now;
}

bool UndoHistory::lookDifferent(const Snapshot &a, const Snapshot &b)
{
    const auto same = [](const Component &a, const Component &b) {
        return std::tie(a.id, a.item, a.file, a.name, a.stackedOn, a.area, a.stackOrder)
               == std::tie(b.id, b.item, b.file, b.name, b.stackedOn, b.area, b.stackOrder)
               && (a.text == b.text || !isNote(a.item));
    };
    return a.groupNames != b.groupNames
           || !std::equal(a.components.begin(), a.components.end(), b.components.begin(), b.components.end(), same);
}

bool UndoHistory::differ(const Snapshot &a, const Snapshot &b)
{
    return lookDifferent(a, b) || a.maximizedColumns != b.maximizedColumns;
}

void UndoHistory::restore(const Snapshot &snapshot)
{
    WorkspaceModel &model = *m_model;
    // The deleted ones first, as others may be fanned behind them. Each where it was in the order: after the one before it.
    int at = 0;
    for (const Component &component : snapshot.components) {
        if (const int there = model.m_ids.indexOf(component.id); there >= 0) {
            at = there + 1;
            continue;
        }
        model.beginInsertRows({}, at, at);
        model.m_ids.insert(at, component.id);
        model.m_items.insert(at, component.item);
        model.m_files.insert(at, component.file);
        model.m_texts.insert(at, component.text);
        model.m_names.insert(at, component.name);
        model.m_stackedOn.insert(at, component.stackedOn);
        model.m_components.insert(at, component.area);
        model.m_scrolls.insert(at, component.scroll);
        model.m_stackOrders.insert(at, component.stackOrder);
        ++at;
        model.endInsertRows();
    }
    for (const Component &component : snapshot.components) {
        const int at = model.m_ids.indexOf(component.id);
        // Something else was put in it, like a file dropped on a DropZoneItem
        if (model.m_items.at(at) != component.item || model.m_files.at(at) != component.file) {
            model.setScroll(at, component.scroll);
            model.replaceItem(at, component.item, component.file);
        }
        if (isNote(component.item) && model.m_texts.at(at) != component.text) {
            model.setText(at, component.text);
            emit textRestored(component.id, component.text);
        }
        model.m_names[at] = component.name;
        model.m_stackedOn[at] = component.stackedOn;
        model.m_components[at] = component.area;
        model.m_stackOrders[at] = component.stackOrder;
    }
    if (!model.m_ids.isEmpty())
        emit model.dataChanged(model.index(0), model.index(model.m_ids.size() - 1),
                               { WorkspaceModel::AreaRole, WorkspaceModel::NameRole, WorkspaceModel::StackedOnRole, WorkspaceModel::StackOrderRole });
    model.setGroupNames(snapshot.groupNames);
    model.setMaximizedColumns(snapshot.maximizedColumns);
    // Then the ones that weren't there yet, with nothing fanned behind them any more
    QStringList gone = model.m_ids;
    for (const Component &component : snapshot.components)
        gone.removeOne(component.id);
    emit restored(gone);
    for (const QString &id : gone)
        model.takeOut(model.m_ids.indexOf(id));
    emit model.boundsChanged();
}
