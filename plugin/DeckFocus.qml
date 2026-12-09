import QtQuick

// The keyboard focus ring: a bracketed outline in the mode's secondary color,
// shown only for keyboard focus.
Rectangle {
  property var pal: null
  property Item target: parent
  anchors.fill: target
  anchors.margins: -3
  color: "transparent"
  radius: 0
  border.width: 1
  border.color: pal ? pal.secondary : "#00e5ff"
  visible: target && target.activeFocus
  z: 50
  Repeater {
    model: 4
    Rectangle {
      readonly property bool atRight: index % 2 === 1
      readonly property bool atBottom: index >= 2
      x: atRight ? parent.width - 6 : -1
      y: atBottom ? parent.height - 2 : -1
      width: 7; height: 3
      color: pal ? pal.secondary : "#00e5ff"
    }
  }
}
