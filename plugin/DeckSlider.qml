import QtQuick

// A slider that saves only when let go (or a moment after the last arrow
// key), so dragging never runs a command per step. Ticks make it a gauge.
Item {
  id: sl
  property var pal: null
  property real from: 0
  property real to: 1
  property real step: 0.1
  property real value: 0
  property bool pending: false
  property string name: ""
  property var format: function(v) { return v.toFixed(1) }
  signal committed(real value)

  property real shown: value
  property bool dragging: false
  onValueChanged: if (!dragging && !commitTimer.running) shown = value

  readonly property real frac: (shown - from) / Math.max(0.0001, to - from)
  function snap(v) { return Math.max(from, Math.min(to, Math.round((v - from) / step) * step + from)) }

  implicitHeight: 34
  implicitWidth: 260
  opacity: enabled ? 1 : 0.4
  activeFocusOnTab: true
  Accessible.role: Accessible.Slider
  Accessible.name: name
  Accessible.description: format(shown)
  Keys.onLeftPressed: { shown = snap(shown - step); commitTimer.restart() }
  Keys.onRightPressed: { shown = snap(shown + step); commitTimer.restart() }
  Keys.onDownPressed: { shown = snap(shown - step); commitTimer.restart() }
  Keys.onUpPressed: { shown = snap(shown + step); commitTimer.restart() }
  Timer { id: commitTimer; interval: 650; onTriggered: if (Math.abs(sl.shown - sl.value) > 1e-6) sl.committed(sl.shown) }

  DeckText {
    id: readout
    pal: sl.pal
    anchors.right: parent.right
    anchors.verticalCenter: track.verticalCenter
    width: 56
    horizontalAlignment: Text.AlignRight
    text: sl.pending ? "··" : sl.format(sl.shown)
    color: sl.pal.ink
    font.pixelSize: 12; font.bold: true
  }
  Item {
    id: track
    anchors.left: parent.left
    anchors.right: readout.left
    anchors.rightMargin: 12
    anchors.verticalCenter: parent.verticalCenter
    height: 22
    Rectangle { anchors.verticalCenter: parent.verticalCenter; width: parent.width; height: 1; color: sl.pal.line2 }
    Rectangle {
      anchors.verticalCenter: parent.verticalCenter
      width: parent.width * sl.frac; height: 3
      color: sl.pal.primary
    }
    Repeater {
      model: 11
      Rectangle {
        x: Math.round((track.width - 1) * index / 10)
        y: index % 5 === 0 ? 3 : 6
        width: 1; height: index % 5 === 0 ? 16 : 10
        color: index / 10 <= sl.frac ? sl.pal.primary : sl.pal.line2
        opacity: index % 5 === 0 ? 0.9 : 0.55
      }
    }
    Rectangle {
      x: Math.round(track.width * sl.frac) - 2
      anchors.verticalCenter: parent.verticalCenter
      width: 5; height: 20
      color: sl.pal.ink
      border.width: 1; border.color: sl.pal.primary
    }
    MouseArea {
      anchors.fill: parent
      anchors.margins: -6
      enabled: sl.enabled && !sl.pending
      cursorShape: Qt.PointingHandCursor
      preventStealing: true
      function at(mx) { return sl.snap(sl.from + Math.max(0, Math.min(1, (mx - 6) / track.width)) * (sl.to - sl.from)) }
      onPressed: function(m) { sl.dragging = true; sl.shown = at(m.x); sl.forceActiveFocus() }
      onPositionChanged: function(m) { if (pressed) sl.shown = at(m.x) }
      onReleased: { sl.dragging = false; if (Math.abs(sl.shown - sl.value) > 1e-6) sl.committed(sl.shown) }
      onCanceled: { sl.dragging = false; sl.shown = sl.value }
    }
  }
  DeckFocus { pal: sl.pal }
}
