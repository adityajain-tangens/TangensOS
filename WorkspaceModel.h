#pragma once

#include <QAbstractListModel>
#include <QHash>
#include <QRect>
#include <QtQml/qqmlregistration.h>

// The components on the workspace and where each one sits on it.
// Positions and sizes are in pixels, at full size. The workspace has no end in any direction, so a
// position can be negative. Components keep a small gap between them, except for a moment while being dragged.
// SaveManager saves it whenever it changes, and loads it when the app starts.
class WorkspaceModel : public QAbstractListModel
{
    Q_OBJECT
    QML_ELEMENT
    // The smallest rectangle holding every component
    Q_PROPERTY(QRect bounds READ bounds NOTIFY boundsChanged)
    // The space kept between components, for QML to snap them together with (Workspace.qml). Set from the snapping
    // tool's gap (Main.qml, LiftKeyframes.js).
    Q_PROPERTY(int componentGap READ componentGap WRITE setComponentGap NOTIFY componentGapChanged)
    // The names typed for groups, each with the ids of the components it was given to, like
    // [{ "name": "Video chat", "ids": ["1b4e…", "9c2f…"] }]. Groups aren't kept here (they're worked out from where
    // components are), so Workspace.qml decides which group each name belongs to, and keeps this up to date.
    Q_PROPERTY(QVariantList groupNames READ groupNames WRITE setGroupNames NOTIFY groupNamesChanged)
    // The columns components were last put in while maximized, like [{ "width": 1, "ids": ["1b4e…", "9c2f…"], "heights":
    // [0.5, 0.5] }], in order (MaximizedViewItem.qml columns). Those of all groups together: each shows its own.
    Q_PROPERTY(QVariantList maximizedColumns READ maximizedColumns WRITE setMaximizedColumns NOTIFY maximizedColumnsChanged)

public:
    enum Role { AreaRole = Qt::UserRole, ItemRole, FileRole, TextRole, ScrollRole, IdRole, NameRole, StackedOnRole, StackOrderRole };

    explicit WorkspaceModel(QObject *parent = nullptr);

    int rowCount(const QModelIndex &parent = {}) const override;
    QVariant data(const QModelIndex &index, int role) const override;
    QHash<int, QByteArray> roleNames() const override;

    // Called from QML: when a move or resize starts, and each time it changes.
    // A resize moves the corner given by atLeft and atTop by (dx, dy) from where it started.
    Q_INVOKABLE void startChange();
    // Moves these components together by (dx, dy) from where they were when the move started, like a group. Others in
    // the way aren't pushed aside, so for a moment they can overlap. The ones fanned behind them go with them.
    Q_INVOKABLE void moveComponents(const QList<int> &components, int dx, int dy);
    Q_INVOKABLE void resizeComponent(int component, bool atLeft, bool atTop, int dx, int dy);

    // Called from QML when something is dropped on the workspace, or a note is added. Adds a component
    // holding this item and file (or starting text, and how far it's scrolled), with its top-left corner at
    // (x, y) or at the nearest free spot to it. Does nothing and returns false if (x, y) is already on a component.
    Q_INVOKABLE bool addComponent(const QString &item, const QString &file, int x, int y, const QString &text = {},
                                  const QVariant &scroll = {});

    // Called from QML when a file is dropped on a DropZoneItem: the component
    // now holds this item showing this file instead
    Q_INVOKABLE void replaceItem(int component, const QString &item, const QString &file);

    // Called from QML when a component's X button is clicked: takes it off the workspace; or while
    // there are copies of it, moves it to the place of one of them
    Q_INVOKABLE void removeComponent(int component);

    // Called from QML when what's inside a component changes: the text typed in a TextFieldItem
    // (as rich text, with its formatting), or the page a WebViewItem shows. And when it's scrolled: a point,
    // or for a GridItem, a point for each of its files that has one, by the file's URL.
    Q_INVOKABLE void setText(int component, const QString &text);
    Q_INVOKABLE void setScroll(int component, const QVariant &scroll);
    // Called from QML when a component on its own has its title edited: its own name. Empty for none.
    Q_INVOKABLE void setName(int component, const QString &name);

    // Called from QML when a component is dragged onto another: it's fanned behind that one (host, by its id), after
    // the others already there, and any fanned behind it go with it. Empty: pulled out of the fan again, its top-left
    // corner at (x, y), as it's dragged out (it goes back if let go over others, SnapManager.qml).
    // Fanned, it takes no space on the workspace, but keeps its place, to go back to when the fan is spread out.
    Q_INVOKABLE void setStackedOn(int component, const QString &host, int x = 0, int y = 0);
    // Called from QML when a fanned component is clicked: it takes the place of the one it's fanned behind, at its
    // own size, with the same top-left corner, and that one takes its place in the fan, with the others. The ones now in
    // its way aren't moved: Workspace.qml does that (makeRoom()).
    Q_INVOKABLE void bringToFront(int component);

    QVariantList groupNames() const { return m_groupNames; }
    void setGroupNames(const QVariantList &names);
    QVariantList maximizedColumns() const { return m_maximizedColumns; }
    void setMaximizedColumns(const QVariantList &columns);

    QRect bounds() const;
    int componentGap() const { return gap; }
    void setComponentGap(int componentGap);

signals:
    void boundsChanged();
    void groupNamesChanged();
    void maximizedColumnsChanged();
    void componentGapChanged();

private:
    // Reads and writes the lists below when saving and loading
    friend class SaveManager;

    // Puts resized components at their new rectangles, pushing the others out of their way (WorkspaceModel.cpp)
    void place(const QHash<int, QRect> &moved);
    // Moves the ones fanned behind another as far as that one has moved since the change started, so they keep their
    // places round it, for when the fan is spread out (Workspace.qml spreadFans())
    void moveFanned();
    bool tooClose(const QRect &a, const QRect &b) const;
    QRect nearestFreeSpot(const QRect &component, const QList<QRect> &taken) const;

    // The space kept between components
    int gap = 12;
    // The smallest a component can be
    static constexpr int minWidth = 114;
    static constexpr int minHeight = 72;
    // The size of a new component
    static constexpr int newWidth = 240;
    static constexpr int newHeight = 240;

    // Where each component is, as a rectangle
    QList<QRect> m_components;
    // Where every component was when the change started
    QList<QRect> m_atStart;
    // What sits inside each component, in the same order as m_components
    QList<QString> m_items;
    // The file each component's item shows, if it shows one (like ImageItem), in the same order
    QList<QString> m_files;
    // The text each component's item starts with, if it holds text (like TextFieldItem), in the same order
    QList<QString> m_texts;
    // How far each component's item is scrolled, if it scrolls (like WebViewItem), in the same order.
    // For a VideoItem, how far it has played in milliseconds, as y. For a GridItem, a map from each
    // file's URL to its own. Empty when there's none.
    QList<QVariant> m_scrolls;
    // Each component's id, in the same order: made when it's added, kept while it exists and saved with it, never
    // reused. Unlike its index, it doesn't change when others are added or removed, so it can be remembered.
    QList<QString> m_ids;
    static QString newId();
    // The name typed for each component, in the same order. Empty for none.
    QList<QString> m_names;
    // The id of the component each one is fanned behind, in the same order. Empty for none.
    QList<QString> m_stackedOn;
    // Where each fanned one is in its fan: higher ones were added later
    QList<int> m_stackOrders;
    // The places of the components not fanned behind another, the ones that take space on the workspace
    QList<QRect> laidOut() const;
    QVariantList m_groupNames;
    QVariantList m_maximizedColumns;
};
