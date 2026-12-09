import QtQuick

// A text setting. Saves on Enter or when focus leaves; Escape puts back what
// is saved. Long input is cut at maxLength before it is ever sent.
Item {
  id: fld
  property var pal: null
  property string value: ""
  property int maxLength: 60
  property string placeholder: ""
  property bool pending: false
  property string name: ""
  signal committed(string text)

  implicitHeight: 30
  implicitWidth: 260
  opacity: enabled ? 1 : 0.4
  onValueChanged: if (!input.activeFocus) input.text = value
  Component.onCompleted: input.text = value

  function commit() {
    var t = input.text
    if (t !== fld.value) fld.committed(t)
  }

  Rectangle {
    anchors.fill: parent
    color: input.activeFocus ? fld.pal.raised : "transparent"
    border.width: 1
    border.color: input.activeFocus ? fld.pal.secondary : fld.pal.line2
  }
  TextInput {
    id: input
    anchors.fill: parent
    anchors.leftMargin: 10
    anchors.rightMargin: 44
    verticalAlignment: TextInput.AlignVCenter
    color: fld.pal.ink
    selectionColor: fld.pal.primary
    selectedTextColor: fld.pal.bg
    font.family: fld.pal.font
    font.pixelSize: 12
    maximumLength: fld.maxLength
    clip: true
    readOnly: fld.pending || !fld.enabled
    activeFocusOnTab: true
    Accessible.role: Accessible.EditableText
    Accessible.name: fld.name
    Keys.onReturnPressed: { fld.commit(); focus = false }
    Keys.onEnterPressed: { fld.commit(); focus = false }
    Keys.onEscapePressed: function(e) { text = fld.value; focus = false; e.accepted = true }
    onActiveFocusChanged: if (!activeFocus) fld.commit()
  }
  DeckText {
    anchors.left: input.left
    anchors.verticalCenter: parent.verticalCenter
    visible: input.text === "" && !input.activeFocus
    pal: fld.pal
    text: fld.placeholder
    color: fld.pal.dim
    font.italic: true
  }
  DeckText {
    anchors.right: parent.right
    anchors.rightMargin: 8
    anchors.verticalCenter: parent.verticalCenter
    pal: fld.pal
    text: fld.pending ? "··" : (input.length + "/" + fld.maxLength)
    color: fld.pal.dim
    font.pixelSize: 9
  }
}
