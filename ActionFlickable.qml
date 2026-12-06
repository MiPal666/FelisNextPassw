import QtQuick 2.0
import Sailfish.Silica 1.0
import "folders.js" as Folders

// Dialog-like gestures without automatically closing an asynchronous editor.
// A horizontal drag is committed only on release; vertical scrolling is not an action.
SilicaFlickable {
    id: view
    property bool gestureMode: true
    property bool gestureEnabled: gestureMode
    property bool acceptEnabled: true
    property bool cancelEnabled: true
    readonly property real horizontalInset: gestureMode ? 2 * Theme.itemSizeLarge : 0
    property bool tracking: false
    property real startY: 0
    property real verticalDistance: 0
    signal acceptRequested()
    signal cancelRequested()
    clip: true
    contentWidth: width + 2 * horizontalInset
    flickableDirection: gestureEnabled ? Flickable.HorizontalAndVerticalFlick : Flickable.VerticalFlick
    boundsBehavior: Flickable.StopAtBounds
    function recenter() {
        if (Math.abs(contentX - horizontalInset) > 0.5) {
            cancelFlick()
            contentX = horizontalInset
        }
    }
    Component.onCompleted: contentX = horizontalInset
    onHorizontalInsetChanged: recenter()
    onGestureEnabledChanged: if (!gestureEnabled) {
        tracking = false; gestureRelease.stop(); recenter()
    }
    onDraggingChanged: {
        if (dragging) {
            gestureRelease.stop()
            tracking = gestureEnabled
            startY = contentY; verticalDistance = 0
        } else if (tracking) {
            tracking = false
            gestureRelease.action = Folders.dialogSwipe(contentX - horizontalInset,
                Math.max(verticalDistance, Math.abs(contentY - startY)), Theme.itemSizeSmall)
            gestureRelease.restart()
        }
    }
    onContentYChanged: if (tracking && dragging) verticalDistance = Math.max(verticalDistance, Math.abs(contentY - startY))
    onMovementEnded: if (!dragging && !gestureRelease.running) recenter()
    Timer {
        id: gestureRelease; interval: 1; repeat: false
        property int action: 0
        onTriggered: {
            view.recenter()
            var requested = action; action = 0
            if (!view.gestureEnabled || !Qt.application.active) return
            if (requested === 1 && view.acceptEnabled) view.acceptRequested()
            else if (requested === -1 && view.cancelEnabled) view.cancelRequested()
        }
    }
}
