import QtQuick

// A row of mutually exclusive choices. options: [{ value, label, sub, disabled }].
// The selected chip is filled and marked with a square, so it reads without color.
Flow {
  id: choice
  property var pal: null
  property var options: []
  property var current: undefined
  property bool pending: false
  property string name: ""
  signal picked(var value)
  spacing: 6

  function same(a, b) { return a !== undefined && a !== null && String(a) === String(b) }

  Repeater {
    model: choice.options
    Rectangle {
      id: chip
      required property var modelData
      required property int index
      readonly property bool selected: choice.same(modelData.value, choice.current)
      readonly property bool off: modelData.disabled === true || !choice.enabled
      height: modelData.sub ? 40 : 28
      width: Math.max(56, Math.max(lab.implicitWidth, sub.implicitWidth) + 30)
      color: selected ? Qt.rgba(choice.pal.primary.r, choice.pal.primary.g, choice.pal.primary.b, 0.16)
           : (area.containsMouse && !off ? choice.pal.raised : "transparent")
      border.width: 1
      border.color: selected ? choice.pal.primary : choice.pal.line2
      opacity: off ? 0.38 : 1
      activeFocusOnTab: !off
      Accessible.role: Accessible.RadioButton
      Accessible.name: (choice.name ? choice.name + ": " : "") + modelData.label + (modelData.sub ? ", " + modelData.sub : "")
      Accessible.checkable: true
      Accessible.checked: selected
      Keys.onSpacePressed: chip.pick()
      Keys.onReturnPressed: chip.pick()
      function pick() { if (!off && !choice.pending && !selected) choice.picked(modelData.value) }

      Rectangle {
        visible: chip.selected
        width: 5; height: 5
        color: choice.pal.primary
        x: 6; anchors.verticalCenter: parent.verticalCenter
      }
      Column {
        anchors.centerIn: parent
        anchors.horizontalCenterOffset: 3
        spacing: 1
        DeckText {
          id: lab
          pal: choice.pal
          anchors.horizontalCenter: parent.horizontalCenter
          text: chip.modelData.label
          caps: true
          font.pixelSize: 11
          font.bold: chip.selected
          color: chip.selected ? choice.pal.ink : choice.pal.text
        }
        DeckText {
          id: sub
          pal: choice.pal
          anchors.horizontalCenter: parent.horizontalCenter
          visible: !!chip.modelData.sub
          text: chip.modelData.sub || ""
          font.pixelSize: 9
          color: chip.selected ? choice.pal.secondary : choice.pal.dim
        }
      }
      MouseArea {
        id: area
        anchors.fill: parent
        hoverEnabled: true
        enabled: !chip.off && !choice.pending
        cursorShape: Qt.PointingHandCursor
        onClicked: chip.pick()
      }
      DeckFocus { pal: choice.pal }
    }
  }
}
