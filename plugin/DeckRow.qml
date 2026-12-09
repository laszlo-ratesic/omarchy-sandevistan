import QtQuick

// One setting: a caps label, a plain-language line, a note when something
// limits it, and the control beneath.
Column {
  id: row
  property var pal: null
  property string label: ""
  property string help: ""
  property string note: ""
  property string noteKind: "info"   // info | warn
  default property alias content: slot.data
  spacing: 6
  width: parent ? parent.width : 300

  DeckText { pal: row.pal; caps: true; text: row.label; color: row.pal.ink; font.pixelSize: 11; font.bold: true; font.letterSpacing: 2.2 }
  DeckText {
    pal: row.pal; visible: row.help !== ""; text: row.help
    color: row.pal.dim; font.pixelSize: 11; width: row.width; wrapMode: Text.WordWrap
  }
  Item {
    id: slot
    width: row.width
    implicitHeight: childrenRect.height
    height: childrenRect.height
  }
  Row {
    visible: row.note !== ""
    spacing: 6
    width: row.width
    DeckText {
      pal: row.pal
      text: row.noteKind === "warn" ? "!" : "i"
      color: row.noteKind === "warn" ? row.pal.warn : row.pal.secondary
      font.bold: true; font.pixelSize: 11
    }
    DeckText {
      pal: row.pal; text: row.note
      color: row.noteKind === "warn" ? row.pal.warn : row.pal.text
      font.pixelSize: 11; width: row.width - 14; wrapMode: Text.WordWrap
    }
  }
}
