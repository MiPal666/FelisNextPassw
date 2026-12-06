import QtQuick 2.0
import Sailfish.Silica 1.0
// Keep a Page alive until asynchronous server verification and existing navigation finish.
// A normal Dialog acceptance would pop it before the write result is available.
Column {
    id: header
    width: parent.width
    property string title: ""
    property string acceptText: qsTr("Save")
    property string cancelText: qsTr("Cancel")
    property bool acceptEnabled: true
    property bool cancelEnabled: true
    signal acceptRequested()
    signal cancelRequested()
    // Unlike native DialogHeader, our custom action row needs explicit safe-area padding.
    Item {
        width: parent.width
        height: {
            var cutout = Screen.topCutout
            return cutout && cutout.height > 0 ? Math.max(0, cutout.y || 0) + cutout.height + Theme.paddingSmall : Theme.paddingSmall
        }
    }
    Item {
        width: parent.width; height: Theme.itemSizeSmall
        Label { x: Theme.horizontalPageMargin; anchors.verticalCenter: parent.verticalCenter; width: parent.width/2 - x; text: "‹  " + header.cancelText; color: header.cancelEnabled ? Theme.highlightColor : Theme.secondaryColor; font.pixelSize: Theme.fontSizeMedium; truncationMode: TruncationMode.Fade }
        Label { anchors { right: parent.right; rightMargin: Theme.horizontalPageMargin; verticalCenter: parent.verticalCenter } width: parent.width/2 - Theme.horizontalPageMargin; horizontalAlignment: Text.AlignRight; text: header.acceptText + "  ›"; color: header.acceptEnabled ? Theme.highlightColor : Theme.secondaryColor; font.pixelSize: Theme.fontSizeMedium; truncationMode: TruncationMode.Fade }
        MouseArea {
            anchors.fill: parent
            property real startX: 0
            property real startY: 0
            preventStealing: true
            onPressed: { startX = mouse.x; startY = mouse.y }
            onReleased: {
                var dx = mouse.x - startX, dy = Math.abs(mouse.y - startY)
                if (dy > Theme.paddingLarge && Math.abs(dx) < 1.6 * dy) return
                // Native Sailfish direction: finger left accepts, finger right cancels.
                if (dx < -Theme.itemSizeSmall) { if (header.acceptEnabled) header.acceptRequested() }
                else if (dx > Theme.itemSizeSmall) { if (header.cancelEnabled) header.cancelRequested() }
                else if (Math.abs(dx) < Theme.paddingLarge && dy < Theme.paddingLarge) {
                    if (startX < width/2) { if (header.cancelEnabled) header.cancelRequested() }
                    else if (header.acceptEnabled) header.acceptRequested()
                }
            }
        }
    }
    PageHeader { title: header.title }
}
