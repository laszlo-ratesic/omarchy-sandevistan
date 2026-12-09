import QtQuick

// Everything a transition draws, independent of any window, so it can be
// rendered offscreen for testing (tools/render-frames.qml).
Item {
  id: stage

  property Item sourceItem: null
  property bool captured: false
  property string mode: ""
  property string phase: "idle"
  property real prog: 0
  property real cover: 0
  property real reveal: 0
  property real time: 0
  property var before: ({})
  property var after: ({})
  property bool showHud: true

  ShaderEffectSource {
    id: srcTex
    sourceItem: stage.sourceItem
    hideSource: true
    live: true
    visible: false
  }

  readonly property bool reduced: before && before.reduced === true

  ShaderEffect {
    anchors.fill: parent
    visible: stage.mode !== "" && !stage.reduced
    property var src: srcTex
    property real prog: stage.prog
    property real cover: stage.cover
    property real reveal: stage.reveal
    property real time: stage.time
    property real aspect: width / Math.max(1, height)
    property real captured: stage.captured ? 1 : 0
    property size res: Qt.size(width, height)
    fragmentShader: stage.mode === "stealth"
      ? Qt.resolvedUrl("shaders/stealth.frag.qsb")
      : Qt.resolvedUrl("shaders/sandevistan.frag.qsb")
    blending: true
  }

  // Reduced motion: a plain fade to the mode's darkness and back, over the
  // live desktop. No distortion, no flashes.
  Rectangle {
    anchors.fill: parent
    visible: stage.reduced && stage.mode !== ""
    color: stage.mode === "stealth" ? "#06080a" : "#0b0604"
    opacity: stage.phase === "revealing" ? 1 - stage.reveal : Math.min(1, stage.prog * 0.85 + stage.cover)
  }

  Hud {
    anchors.fill: parent
    visible: stage.showHud && stage.mode !== ""
    mode: stage.mode
    phase: stage.phase
    prog: stage.prog
    cover: stage.cover
    reveal: stage.reveal
    time: stage.time
    before: stage.before
    after: stage.after
  }
}
