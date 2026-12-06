import QtQuick 2.0
import Sailfish.Silica 1.0
Canvas {
    property string kind: "list"
    property color ink: Theme.highlightColor
    onKindChanged: requestPaint()
    onInkChanged: requestPaint()
    onWidthChanged: requestPaint()
    onHeightChanged: requestPaint()
    onPaint: {
        var c = getContext("2d")
        c.clearRect(0,0,width,height)
        c.save(); c.scale(width/24,height/24)
        c.strokeStyle = ink; c.fillStyle = ink; c.lineWidth = 1.7; c.lineJoin = "round"; c.lineCap = "round"
        c.beginPath()
        if (kind === "folder") { c.moveTo(2,7); c.lineTo(2,4); c.lineTo(9,4); c.lineTo(12,7); c.lineTo(22,7); c.lineTo(22,20); c.lineTo(2,20); c.closePath(); c.stroke() }
        else if (kind === "tag") { c.moveTo(3,3); c.lineTo(13,3); c.lineTo(22,12); c.lineTo(12,22); c.lineTo(3,13); c.closePath(); c.stroke(); c.beginPath(); c.arc(8,8,1.3,0,Math.PI*2); c.fill() }
        else if (kind === "trash") { c.moveTo(3,6); c.lineTo(21,6); c.moveTo(9,6); c.lineTo(9,3); c.lineTo(15,3); c.lineTo(15,6); c.moveTo(6,7); c.lineTo(7,21); c.lineTo(17,21); c.lineTo(18,7); c.moveTo(10,10); c.lineTo(10,18); c.moveTo(14,10); c.lineTo(14,18); c.stroke() }
        else if (kind === "star") { for (var i=0;i<10;i++) { var a=-Math.PI/2+i*Math.PI/5, r=i%2 ? 4.5 : 10; var x=12+r*Math.cos(a), y=12+r*Math.sin(a); if(i===0)c.moveTo(x,y);else c.lineTo(x,y) } c.closePath(); c.stroke() }
        else { for(var j=0;j<3;j++) { var y0=5+j*7; c.moveTo(3,y0); c.lineTo(5,y0); c.moveTo(9,y0); c.lineTo(21,y0) } c.stroke() }
        c.restore()
    }
}
