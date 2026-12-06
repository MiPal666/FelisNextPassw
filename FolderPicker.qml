import QtQuick 2.0
import Sailfish.Silica 1.0
import "folders.js" as Folders
Column {
    id: picker
    property var folders: []
    property var allowed: []
    property string selectedId: Folders.rootId
    property var expanded: []
    signal picked(string folderId)
    onVisibleChanged: {
        expanded = visible ? Folders.revealSelection(folders, [Folders.rootId], selectedId) : []
    }
    Repeater {
        model: picker.visible ? Folders.pickerRows(picker.folders, picker.allowed, picker.expanded) : []
        delegate: Item {
            id: entryRow
            width: picker.width; height: Theme.itemSizeSmall
            property var entry: modelData
            BackgroundItem {
                anchors { left: parent.left; right: expandButton.left; top: parent.top; bottom: parent.bottom }
                ScopeIcon { id: folderGlyph; x: Theme.horizontalPageMargin + Math.min(entryRow.entry.depth,6)*Theme.paddingLarge; anchors.verticalCenter: parent.verticalCenter; width: Theme.iconSizeSmall; height: width; kind: "folder"; ink: entryRow.entry.id === picker.selectedId ? Theme.highlightColor : Theme.secondaryColor }
                Label { anchors { left: folderGlyph.right; leftMargin: Theme.paddingSmall; right: checkMark.left; rightMargin: Theme.paddingSmall; verticalCenter: parent.verticalCenter } text: entryRow.entry.id === Folders.rootId ? qsTr("Root folder") : entryRow.entry.label; textFormat: Text.PlainText; truncationMode: TruncationMode.Fade; font.pixelSize: Theme.fontSizeSmall; color: entryRow.entry.id === picker.selectedId ? Theme.highlightColor : Theme.primaryColor }
                Label { id: checkMark; anchors { right: parent.right; rightMargin: Theme.paddingSmall; verticalCenter: parent.verticalCenter } text: entryRow.entry.id === picker.selectedId ? "✓" : ""; color: Theme.highlightColor }
                onClicked: picker.picked(entryRow.entry.id)
            }
            BackgroundItem { id: expandButton; anchors { right: parent.right; top: parent.top; bottom: parent.bottom } width: Theme.itemSizeSmall; enabled: entryRow.entry.branch; Label { anchors.centerIn: parent; visible: entryRow.entry.branch; text: entryRow.entry.expanded ? "▾" : "▸"; color: Theme.highlightColor } onClicked: picker.expanded = Folders.toggleBranch(picker.expanded, entryRow.entry.id) }
        }
    }
}
