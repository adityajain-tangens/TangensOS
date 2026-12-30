#include "WorkspaceModel.h"

#include "SaveManager.h"

#include <QUuid>

#include <algorithm>
#include <cstdlib>
#include <limits>

WorkspaceModel::WorkspaceModel(QObject *parent)
    : QAbstractListModel(parent)
{
    // Starts as it was saved last time, and is saved whenever it changes (SaveManager.cpp)
    SaveManager::instance()->watch(this);
}

int WorkspaceModel::rowCount(const QModelIndex &parent) const
{
    return parent.isValid() ? 0 : m_components.size();
}

QVariant WorkspaceModel::data(const QModelIndex &index, int role) const
{
    switch (role) {
    case AreaRole: return m_components.at(index.row());
    case ItemRole: return m_items.at(index.row());
    case FileRole: return m_files.at(index.row());
    case TextRole: return m_texts.at(index.row());
    case ScrollRole: return m_scrolls.at(index.row());
    case IdRole: return m_ids.at(index.row());
    case NameRole: return m_names.at(index.row());
    case StackedOnRole: return m_stackedOn.at(index.row());
    case StackOrderRole: return m_stackOrders.at(index.row());
    }
    return {};
}

// The names QML uses for each value
QHash<int, QByteArray> WorkspaceModel::roleNames() const
{
    return { { AreaRole, "area" }, { ItemRole, "item" }, { FileRole, "file" }, { TextRole, "text" }, { ScrollRole, "scroll" },
             { IdRole, "componentId" }, { NameRole, "customName" },
             { StackedOnRole, "stackedOn" }, { StackOrderRole, "stackOrder" } };
}

bool WorkspaceModel::addComponent(const QString &item, const QString &file, int x, int y, const QString &text,
                                  const QVariant &scroll)
{
    const QPoint spot(x, y);
    const QList<QRect> taken = laidOut();
    for (const QRect &other : taken) {
        if (other.contains(spot))
            return false;
    }

    const QRect component = nearestFreeSpot(QRect(x, y, newWidth, newHeight), taken);

    const int at = m_components.size();
    beginInsertRows({}, at, at);
    m_components.append(component);
    m_items.append(item);
    m_files.append(file);
    m_texts.append(text);
    m_scrolls.append(scroll);
    m_ids.append(newId());
    m_names.append(QString());
    m_stackedOn.append(QString());
    m_stackOrders.append(0);
    endInsertRows();
    emit boundsChanged();
    return true;
}

// A new component's id, unlike any other
QString WorkspaceModel::newId()
{
    return QUuid::createUuid().toString(QUuid::WithoutBraces);
}

void WorkspaceModel::replaceItem(int component, const QString &item, const QString &file)
{
    m_items[component] = item;
    m_files[component] = file;
    emit dataChanged(index(component), index(component), { ItemRole, FileRole });
}

void WorkspaceModel::setText(int component, const QString &text)
{
    if (m_texts.at(component) == text)
        return;
    m_texts[component] = text;
    emit dataChanged(index(component), index(component), { TextRole });
}

void WorkspaceModel::setScroll(int component, const QVariant &scroll)
{
    if (m_scrolls.at(component) == scroll)
        return;
    m_scrolls[component] = scroll;
    emit dataChanged(index(component), index(component), { ScrollRole });
}

void WorkspaceModel::setName(int component, const QString &name)
{
    if (m_names.at(component) == name)
        return;
    m_names[component] = name;
    emit dataChanged(index(component), index(component), { NameRole });
}

void WorkspaceModel::setComponentGap(int componentGap)
{
    if (gap == componentGap)
        return;
    gap = componentGap;
    emit componentGapChanged();
}

void WorkspaceModel::setGroupNames(const QVariantList &names)
{
    if (m_groupNames == names)
        return;
    m_groupNames = names;
    emit groupNamesChanged();
}

void WorkspaceModel::setMaximizedColumns(const QVariantList &columns)
{
    if (m_maximizedColumns == columns)
        return;
    m_maximizedColumns = columns;
    emit maximizedColumnsChanged();
}

void WorkspaceModel::setStackedOn(int component, const QString &host, int x, int y)
{
    const QString id = m_ids.at(component);
    if (host.isEmpty()) {
        m_components[component].moveTo(x, y);
        m_stackedOn[component] = QString();
    } else {
        // After the others in the fan: its own fanned ones (in their order), then it
        int next = 0;
        for (int i = 0; i < m_ids.size(); ++i)
            if (m_stackedOn.at(i) == host)
                next = qMax(next, m_stackOrders.at(i) + 1);
        for (int i = 0; i < m_ids.size(); ++i)
            if (m_stackedOn.at(i) == id) {
                m_stackedOn[i] = host;
                m_stackOrders[i] += next;
            }
        int last = next;
        for (int i = 0; i < m_ids.size(); ++i)
            if (m_stackedOn.at(i) == host)
                last = qMax(last, m_stackOrders.at(i) + 1);
        m_stackedOn[component] = host;
        m_stackOrders[component] = last;
    }
    emit dataChanged(index(0), index(m_components.size() - 1), { AreaRole, StackedOnRole, StackOrderRole });
    emit boundsChanged();
}

void WorkspaceModel::bringToFront(int component)
{
    const QString hostId = m_stackedOn.at(component);
    const int host = m_ids.indexOf(hostId);
    if (host < 0)
        return;
    const QString id = m_ids.at(component);
    // The old front one keeps its own size too, for when it comes back
    m_components[component].moveTopLeft(m_components.at(host).topLeft());
    for (int i = 0; i < m_ids.size(); ++i)
        if (m_stackedOn.at(i) == hostId)
            m_stackedOn[i] = id;
    m_stackedOn[host] = id;
    m_stackOrders[host] = m_stackOrders.at(component);
    m_stackedOn[component] = QString();
    emit dataChanged(index(0), index(m_components.size() - 1), { AreaRole, StackedOnRole, StackOrderRole });
    emit boundsChanged();
}

QList<QRect> WorkspaceModel::laidOut() const
{
    QList<QRect> out;
    for (int i = 0; i < m_components.size(); ++i)
        if (m_stackedOn.at(i).isEmpty())
            out.append(m_components.at(i));
    return out;
}

void WorkspaceModel::removeComponent(int component)
{
    // The ones fanned behind it are let out, each at the nearest free spot to where it was
    const QString id = m_ids.at(component);
    const QPoint at = m_components.at(component).topLeft();
    for (int i = 0; i < m_ids.size(); ++i)
        if (m_stackedOn.at(i) == id) {
            m_stackedOn[i] = QString();
            m_components[i] = nearestFreeSpot(QRect(at, m_components.at(i).size()), laidOut());
            emit dataChanged(index(i), index(i), { AreaRole, StackedOnRole });
        }

    // With a copy of it left (CopyItem, which has its id as its text), it goes to the first one's place instead, in its
    // fan too, and that copy is what's removed. So it's only gone once the last one is.
    for (int copy = 0; copy < m_ids.size(); ++copy) {
        if (m_items.at(copy) != "CopyItem" || m_texts.at(copy) != id)
            continue;
        for (QString &host : m_stackedOn)
            if (host == m_ids.at(copy))
                host = id;
        m_components[component] = m_components.at(copy);
        m_stackedOn[component] = m_stackedOn.at(copy);
        m_stackOrders[component] = m_stackOrders.at(copy);
        emit dataChanged(index(0), index(m_components.size() - 1), { AreaRole, StackedOnRole, StackOrderRole });
        component = copy;
        break;
    }

    takeOut(component);
    emit boundsChanged();
}

void WorkspaceModel::takeOut(int component)
{
    beginRemoveRows({}, component, component);
    m_components.removeAt(component);
    m_items.removeAt(component);
    m_files.removeAt(component);
    m_texts.removeAt(component);
    m_scrolls.removeAt(component);
    m_ids.removeAt(component);
    m_names.removeAt(component);
    m_stackedOn.removeAt(component);
    m_stackOrders.removeAt(component);
    endRemoveRows();
}

void WorkspaceModel::moveTo(const QList<int> &components, const QList<QPointF> &places)
{
    bool changed = false;
    for (qsizetype i = 0; i < components.size() && i < places.size(); ++i) {
        const QRect area = m_components.at(components.at(i));
        const QPoint to = places.at(i).toPoint();
        if (area.topLeft() == to)
            continue;
        place(components.at(i), QRect(to, area.size()));
        changed = true;
    }
    if (!changed)
        return;
    emit dataChanged(index(0), index(m_components.size() - 1), { AreaRole });
    emit boundsChanged();
}

void WorkspaceModel::place(int component, const QRect &area)
{
    const QPoint by = area.topLeft() - m_components.at(component).topLeft();
    m_components[component] = area;
    for (int i = 0; i < m_components.size(); ++i)
        if (m_stackedOn.at(i) == m_ids.at(component))
            m_components[i].translate(by);
}

void WorkspaceModel::startResize(int component)
{
    m_resizeStart = m_components.at(component);
}

// Moves one corner of a component by (dx, dy) from where it was when the resize started.
// The opposite corner stays put, and it never gets smaller than the minimum size.
void WorkspaceModel::resizeComponent(int component, bool atLeft, bool atTop, int dx, int dy)
{
    const QRect start = m_resizeStart;
    int left = start.x();
    int top = start.y();
    int right = start.x() + start.width();
    int bottom = start.y() + start.height();

    if (atLeft)
        left = qMin(left + dx, right - minWidth);
    else
        right = qMax(right + dx, left + minWidth);
    if (atTop)
        top = qMin(top + dy, bottom - minHeight);
    else
        bottom = qMax(bottom + dy, top + minHeight);

    place(component, QRect(left, top, right - left, bottom - top));
    emit dataChanged(index(0), index(m_components.size() - 1), { AreaRole });
    emit boundsChanged();
}

// The smallest rectangle holding every component
QRect WorkspaceModel::bounds() const
{
    QRect all;
    for (const QRect &component : laidOut())
        all |= component;
    return all;
}

// True when two components overlap, or are less than the gap apart
bool WorkspaceModel::tooClose(const QRect &a, const QRect &b) const
{
    return a.adjusted(-gap, -gap, gap, gap).intersects(b);
}

// The free spot of the same size that's closest to where the component is now.
// The closest spot either is where it is, or touches the gap around other components on one or two sides.
// So only these are tried: its own x and y, and the x and y that put it just left, right, above or below each other one.
QRect WorkspaceModel::nearestFreeSpot(const QRect &component, const QList<QRect> &taken) const
{
    QList<int> xs { component.x() };
    QList<int> ys { component.y() };
    for (const QRect &other : taken) {
        xs << other.x() - gap - component.width() << other.x() + other.width() + gap;
        ys << other.y() - gap - component.height() << other.y() + other.height() + gap;
    }

    QRect best;
    qint64 bestDistance = std::numeric_limits<qint64>::max();
    for (int x : xs) {
        for (int y : ys) {
            const QRect spot(x, y, component.width(), component.height());
            const qint64 dx = x - component.x();
            const qint64 dy = y - component.y();
            const qint64 distance = dx * dx + dy * dy;
            if (distance < bestDistance
                && std::none_of(taken.begin(), taken.end(), [&](const QRect &other) { return tooClose(other, spot); })) {
                best = spot;
                bestDistance = distance;
            }
        }
    }
    return best;
}
