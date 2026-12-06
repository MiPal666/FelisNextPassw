import QtQuick 2.0
import Sailfish.Silica 1.0
import "folders.js" as Folders
Item {
    id: chip
    property string label: ""
    property string dotColor: ""
    property bool removable: false
    property real maximumWidth: 500
    signal removeRequested()
    width: Math.min(maximumWidth, dot.width + Theme.paddingSmall + tagLabel.implicitWidth + (removable ? removeAction.width + Theme.paddingSmall : 0))
    height: Math.max(Theme.itemSizeSmall, tagLabel.implicitHeight + 2*Theme.paddingSmall)
    Rectangle { id: dot; width: Theme.paddingMedium; height: width; radius: width/2; anchors.verticalCenter: parent.verticalCenter; color: Folders.validTagColor(chip.dotColor) ? chip.dotColor : Theme.secondaryColor; border.color: Theme.secondaryColor; border.width: 1 }
    Label { id: tagLabel; x: dot.width + Theme.paddingSmall; width: Math.max(0, parent.width - x - (chip.removable ? removeAction.width + Theme.paddingSmall : 0)); anchors.verticalCenter: parent.verticalCenter; text: chip.label; textFormat: Text.PlainText; wrapMode: Text.WrapAnywhere; font.pixelSize: Theme.fontSizeSmall }
    BackgroundItem { id: removeAction; visible: chip.removable; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; width: Theme.itemSizeSmall; height: width; Label { anchors.centerIn: parent; text: "×"; color: Theme.highlightColor; font.pixelSize: Theme.fontSizeLarge } onClicked: chip.removeRequested() }
}
