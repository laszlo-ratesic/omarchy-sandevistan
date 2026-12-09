import QtQuick

// A section heading: "// 02  DISPLAY" over a hairline with a lit segment.
Item {
  id: h
  property var pal: null
  property string index: ""
  property string title: ""
  property string aside: ""
  width: parent ? parent.width : 300
  implicitHeight: 26
  Row {
    spacing: 8
    anchors.bottom: rule.top
    anchors.bottomMargin: 6
    DeckText { pal: h.pal; text: "//"; color: h.pal.primary; font.pixelSize: 11; font.bold: true }
    DeckText { pal: h.pal; visible: h.index !== ""; text: h.index; color: h.pal.dim; font.pixelSize: 11 }
    DeckText { pal: h.pal; caps: true; text: h.title; color: h.pal.ink; font.pixelSize: 11; font.bold: true; font.letterSpacing: 3 }
  }
  DeckText {
    pal: h.pal; text: h.aside; visible: h.aside !== ""
    anchors.right: parent.right; anchors.bottom: rule.top; anchors.bottomMargin: 6
    color: h.pal.dim; font.pixelSize: 10
  }
  Rectangle { id: rule; anchors.bottom: parent.bottom; width: parent.width; height: 1; color: h.pal.line }
  Rectangle { anchors.bottom: parent.bottom; width: 28; height: 1; color: h.pal.primary }
}
