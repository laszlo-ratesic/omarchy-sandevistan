import QtQuick

// An on/off setting: label, a line of plain explanation, and a switch that
// says ON or OFF in words, not color alone. pending: saving, input held.
Item {
  id: sw
  property var pal: null
  property string label: ""
  property string help: ""
  property bool checked: false
  property bool pending: false
  signal toggled(bool value)

  readonly property bool live: enabled && !pending
  implicitHeight: Math.max(texts.implicitHeight, 22) + 6
  implicitWidth: 300
  opacity: enabled ? 1 : 0.45
  activeFocusOnTab: true
  Accessible.role: Accessible.CheckBox
  Accessible.name: label
  Accessible.description: help
  Accessible.checkable: true
  Accessible.checked: checked
  Accessible.onToggleAction: if (live) sw.toggled(!checked)
  Keys.onSpacePressed: if (live) sw.toggled(!checked)
  Keys.onReturnPressed: if (live) sw.toggled(!checked)

  Column {
    id: texts
    anchors.left: parent.left
    anchors.right: track.left
    anchors.rightMargin: 14
    anchors.verticalCenter: parent.verticalCenter
    spacing: 2
    DeckText { pal: sw.pal; text: sw.label; color: sw.pal.ink; font.pixelSize: 12; width: parent.width; elide: Text.ElideRight }
    DeckText {
      pal: sw.pal; text: sw.help; visible: text !== ""
      color: sw.pal.dim; font.pixelSize: 11; width: parent.width; wrapMode: Text.WordWrap
    }
  }
  Rectangle {
    id: track
    anchors.right: parent.right
    anchors.verticalCenter: parent.verticalCenter
    width: 54; height: 20
    color: sw.checked ? Qt.rgba(sw.pal.primary.r, sw.pal.primary.g, sw.pal.primary.b, 0.18) : "transparent"
    border.width: 1
    border.color: sw.checked ? sw.pal.primary : sw.pal.line2
    Rectangle {
      id: knob
      width: 22; height: 14
      y: 3
      x: sw.checked ? track.width - width - 3 : 3
      color: sw.checked ? sw.pal.primary : sw.pal.dim
      Behavior on x { NumberAnimation { duration: sw.pal.calm ? 0 : 140; easing.type: Easing.OutCubic } }
    }
    DeckText {
      pal: sw.pal
      text: sw.pending ? "··" : (sw.checked ? "ON" : "OFF")
      font.pixelSize: 9; font.bold: true; font.letterSpacing: 1
      color: sw.checked ? sw.pal.primary : sw.pal.dim
      x: sw.checked ? 5 : track.width - width - 5
      anchors.verticalCenter: parent.verticalCenter
    }
  }
  MouseArea {
    anchors.fill: parent
    enabled: sw.live
    cursorShape: Qt.PointingHandCursor
    onClicked: sw.toggled(!sw.checked)
  }
  DeckFocus { pal: sw.pal }
}
