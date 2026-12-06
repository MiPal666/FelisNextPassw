import QtQuick 2.0
import Sailfish.Silica 1.0
Label {
    x: Theme.horizontalPageMargin
    width: parent.width - 2*x
    font.pixelSize: Theme.fontSizeSmall
    color: Theme.highlightColor
    textFormat: Text.PlainText
    wrapMode: Text.Wrap
}
