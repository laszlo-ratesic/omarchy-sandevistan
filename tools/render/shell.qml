import QtQuick
import Quickshell

// Offscreen renderer for transition frames: QT_QPA_PLATFORM=offscreen qs -p .
// Env: OLD (still of the "old" desktop), NEW (what the reveal uncovers),
// MODE, FRAMES ("prog,cover,reveal,time;..."), OUT (directory).
ShellRoot {
  FloatingWindow {
    id: w
    implicitWidth: 1600; implicitHeight: 1000
    color: "black"
    Item {
      id: root
      anchors.fill: parent
      Image { anchors.fill: parent; source: "file://" + Quickshell.env("NEW") }
      Image { id: old; anchors.fill: parent; source: "file://" + Quickshell.env("OLD") }
      Stage {
        id: stage
        anchors.fill: parent
        sourceItem: old
        captured: true
        mode: Quickshell.env("MODE")
        before: ({ host: "", display: "eDP-1  2880×1800  ×1.5", rows: [
          { key: "hz", label: "PANEL", from: "60 Hz", to: "165 Hz" },
          { key: "profile", label: "PROFILE", from: "power-saver", to: "performance" },
          { key: "gpu", label: "dGPU", from: "RTX 4060 · D3cold", to: "RTX 4060 · D0" },
          { key: "cpu", label: "CPU", from: "58 °C · 1.2 GHz", to: "" },
          { key: "power", label: "DRAW", from: "AC · 21.4 W", to: "" } ] })
      }
    }
    property var frames: Quickshell.env("FRAMES").split(";")
    property int i: 0
    Timer {
      interval: 400; running: true; repeat: true
      onTriggered: {
        if (w.i >= w.frames.length) { Qt.quit(); return }
        var f = w.frames[w.i].split(",").map(Number)
        stage.prog = f[0]; stage.cover = f[1]; stage.reveal = f[2]; stage.time = f[3]
        stage.phase = f[2] > 0 ? "revealing" : (f[1] >= 1 ? "covered" : "charging")
        if (f[2] > 0.3) stage.after = ({ rows: { hz: { value: "165 Hz", ok: true }, profile: { value: "performance", ok: true }, gpu: { value: "RTX 4060 · D0 active", ok: true } } })
        var idx = w.i
        w.i++
        Qt.callLater(() => root.grabToImage(r => r.saveToFile(Quickshell.env("OUT") + "/" + Quickshell.env("MODE") + "-" + idx + ".png")))
      }
    }
  }
}
