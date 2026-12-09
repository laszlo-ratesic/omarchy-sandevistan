import QtQuick

// A telemetry readout: caps label, a large value, a small line of context,
// and an optional history trace. mark: "ok" | "bad" adds a symbol, so state
// never rests on color alone.
Rectangle {
  id: tile
  property var pal: null
  property string label: ""
  property string value: ""
  property string sub: ""
  property string mark: ""
  property var history: []
  implicitHeight: 74
  color: Qt.rgba(pal.surface.r, pal.surface.g, pal.surface.b, 0.8)
  border.width: 1
  border.color: pal.line
  Accessible.role: Accessible.StaticText
  Accessible.name: label + ": " + value + ". " + sub

  Rectangle { width: 10; height: 1; color: tile.pal.primary }
  Rectangle { width: 1; height: 10; color: tile.pal.primary }

  // History trace (CPU temperature), redrawn only when a sample arrives.
  Canvas {
    id: trace
    visible: tile.history.length > 1
    anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
    anchors.margins: 1
    height: 26
    opacity: 0.5
    property var points: tile.history
    property color stroke: tile.pal.primary
    onPointsChanged: requestPaint()
    onStrokeChanged: requestPaint()
    onPaint: {
      var c = getContext("2d")
      c.reset()
      var p = points
      if (!p || p.length < 2) return
      var lo = Math.min.apply(null, p) - 2, hi = Math.max.apply(null, p) + 2
      var n = 48
      c.strokeStyle = stroke
      c.lineWidth = 1
      c.beginPath()
      for (var i = 0; i < p.length; i++) {
        var x = width - (p.length - 1 - i) * (width / (n - 1))
        var y = height - (p[i] - lo) / Math.max(1, hi - lo) * (height - 2) - 1
        if (i === 0) c.moveTo(x, y); else c.lineTo(x, y)
      }
      c.stroke()
    }
  }

  Column {
    anchors.fill: parent
    anchors.margins: 9
    spacing: 3
    Row {
      spacing: 6
      DeckText { pal: tile.pal; caps: true; text: tile.label; color: tile.pal.dim; font.pixelSize: 9; font.bold: true; font.letterSpacing: 1.8 }
      DeckText {
        pal: tile.pal; visible: tile.mark !== ""
        text: tile.mark === "ok" ? "✓" : "✕"
        color: tile.mark === "ok" ? tile.pal.ok : tile.pal.bad
        font.pixelSize: 9; font.bold: true
      }
    }
    DeckText {
      pal: tile.pal; width: parent.width; elide: Text.ElideRight
      text: tile.value; color: tile.pal.ink; font.pixelSize: 17; font.bold: true
    }
    DeckText {
      pal: tile.pal; width: parent.width; elide: Text.ElideRight
      text: tile.sub; color: tile.pal.dim; font.pixelSize: 9
    }
  }
}
