import QtQuick

// A command button. kind: "primary" (filled), "ghost" (outlined), "danger".
// busy shows a running bar and blocks input until the command finishes.
Rectangle {
  id: btn
  property var pal: null
  property string text: ""
  property string glyph: ""
  property string kind: "ghost"
  property bool busy: false
  property bool compact: false
  property string hint: ""
  signal activated()

  readonly property bool live: enabled && !busy
  readonly property color tone: kind === "danger" ? pal.bad : pal.primary
  implicitHeight: compact ? 26 : 32
  implicitWidth: label.implicitWidth + (glyph ? 22 : 0) + (compact ? 20 : 28)
  color: kind === "primary" ? Qt.rgba(tone.r, tone.g, tone.b, area.pressed ? 0.75 : (area.containsMouse ? 0.95 : 0.85))
       : Qt.rgba(tone.r, tone.g, tone.b, area.pressed ? 0.22 : (area.containsMouse ? 0.12 : 0.04))
  border.width: kind === "primary" ? 0 : 1
  border.color: Qt.rgba(tone.r, tone.g, tone.b, live ? (area.containsMouse ? 0.9 : 0.5) : 0.25)
  opacity: enabled ? 1 : 0.4
  activeFocusOnTab: true
  Accessible.role: Accessible.Button
  Accessible.name: text + (hint ? ". " + hint : "")
  Accessible.onPressAction: if (live) btn.activated()
  Keys.onSpacePressed: if (live) btn.activated()
  Keys.onReturnPressed: if (live) btn.activated()
  Keys.onEnterPressed: if (live) btn.activated()

  Row {
    anchors.centerIn: parent
    spacing: 8
    DeckText {
      pal: btn.pal
      visible: btn.glyph !== ""
      text: btn.glyph
      color: btn.kind === "primary" ? btn.pal.bg : btn.tone
      font.pixelSize: btn.compact ? 12 : 14
      anchors.verticalCenter: parent.verticalCenter
    }
    DeckText {
      id: label
      pal: btn.pal
      caps: true
      text: btn.text
      color: btn.kind === "primary" ? btn.pal.bg : btn.pal.ink
      font.pixelSize: btn.compact ? 10 : 11
      font.bold: true
      anchors.verticalCenter: parent.verticalCenter
    }
  }
  // Running: a bar that sweeps along the bottom edge (still under reduced motion).
  Rectangle {
    visible: btn.busy
    height: 2
    width: parent.width * 0.3
    y: parent.height - 2
    color: btn.kind === "primary" ? btn.pal.bg : btn.tone
    SequentialAnimation on x {
      running: btn.busy && !btn.pal.calm
      loops: Animation.Infinite
      NumberAnimation { from: 0; to: btn.width * 0.7; duration: 700; easing.type: Easing.InOutSine }
      NumberAnimation { from: btn.width * 0.7; to: 0; duration: 700; easing.type: Easing.InOutSine }
    }
  }
  MouseArea {
    id: area
    anchors.fill: parent
    hoverEnabled: true
    enabled: btn.live
    cursorShape: btn.live ? Qt.PointingHandCursor : Qt.ArrowCursor
    onClicked: btn.activated()
  }
  DeckFocus { pal: btn.pal }
}
