import QtQuick
import Quickshell
import Quickshell.Wayland

// One screen's transition surface: a still of the screen taken the instant
// the window maps (before it draws anything, so it holds the real desktop),
// fed through the mode's shader, with the HUD above. It takes no input, so
// typing and clicks keep reaching the desktop all through the transition.
PanelWindow {
  id: win

  property var service: null
  property bool showHud: false

  color: "transparent"
  anchors { top: true; bottom: true; left: true; right: true }
  exclusionMode: ExclusionMode.Ignore
  mask: Region {}
  WlrLayershell.layer: WlrLayer.Overlay
  WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
  WlrLayershell.namespace: "sandevistan-fx"

  property bool captured: still.hasContent
  onCapturedChanged: if (captured && service) service.screenCaptured()

  ScreencopyView {
    id: still
    anchors.fill: parent
    captureSource: win.screen
    live: false
    paintCursor: false
  }

  Stage {
    anchors.fill: parent
    sourceItem: still
    captured: win.captured
    mode: win.service ? win.service.mode : ""
    phase: win.service ? win.service.phase : "idle"
    prog: win.service ? win.service.prog : 0
    cover: win.service ? win.service.cover : 0
    reveal: win.service ? win.service.reveal : 0
    time: win.service ? win.service.time : 0
    before: win.service ? win.service.before : ({})
    after: win.service ? win.service.after : ({})
    showHud: win.showHud
  }
}
