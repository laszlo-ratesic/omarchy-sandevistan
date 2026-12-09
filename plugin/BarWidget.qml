import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Bridge.js" as Bridge

// Bar indicator for SANDEVISTAN / STEALTH.
//   left click    switch modes (with the transition)
//   middle click  automatic switching on/off
//   right click   telemetry card, with the way into CONTROL DECK
// Idle cost: one file watch. Telemetry is polled only while the card is open.
BarWidget {
  id: root
  moduleName: "sandevistan.core"
  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  property string mode: "sandevistan"
  property var status: ({})
  property bool popupOpen: false
  property bool switching: false
  function close() { popupOpen = false }

  readonly property bool hot: mode !== "stealth"
  readonly property bool auto: status.auto === true
  readonly property bool overridden: status.override === true
  readonly property var tele: status.telemetry || ({})
  readonly property string stateDir: (Quickshell.env("XDG_STATE_HOME") || (Quickshell.env("HOME") + "/.local/state")) + "/sandevistan"
  readonly property string sdvctl: Quickshell.env("HOME") + "/.local/bin/sdvctl"

  FileView {
    id: stateFile
    path: root.stateDir + "/state.json"
    watchChanges: true
    onFileChanged: reload()
    onLoaded: {
      try {
        const s = JSON.parse(text())
        if (s.mode === "sandevistan" || s.mode === "stealth") root.mode = s.mode
      } catch (e) {}
      statusProc.running = true
    }
  }

  Process {
    id: statusProc
    command: [root.sdvctl, "status", "--json"]
    stdout: StdioCollector {
      onStreamFinished: {
        try {
          const s = JSON.parse(text)
          if (s && typeof s === "object") {
            root.status = s
            if (s.mode === "sandevistan" || s.mode === "stealth") root.mode = s.mode
          }
        } catch (e) {}
      }
    }
  }
  Timer { interval: 2000; repeat: true; running: root.popupOpen; triggeredOnStart: true; onTriggered: statusProc.running = true }

  Process {
    id: actionProc
    onExited: { root.switching = false; statusProc.running = true }
  }
  function action(args) {
    if (actionProc.running) return
    root.switching = args[0] === "toggle"
    actionProc.command = [root.sdvctl].concat(args)
    actionProc.running = true
  }

  // CONTROL DECK through the plugin's own overlay host; `sdvctl panel` if
  // the host isn't there (it then reports why).
  function openDeck() {
    root.popupOpen = false
    var api = Bridge.current()
    if (api) api.open()
    else Quickshell.execDetached([root.sdvctl, "panel", "open"])
  }

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    // md-lightning_bolt / md-incognito
    text: root.hot ? "\u{F140B}" : "\u{F05F9}"
    foreground: root.hot ? Commons.Color.accent : (root.bar ? root.bar.barForeground : Commons.Color.foreground)
    dimmed: !root.hot
    tooltipText: (root.status.name ? String(root.status.name).substring(0, 24)
        : (root.hot ? strings.t("mode.sandevistan") : strings.t("mode.stealth"))) + "  ·  "
      + (root.auto ? (root.overridden ? strings.t("policy.overridden") : strings.t("policy.auto")) : strings.t("policy.manual"))
      + "\n" + strings.t("tooltip.hint")
    opacity: root.switching ? 0.5 : 1
    Behavior on opacity { NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic } }
    onPressed: function(mouseButton) {
      if (mouseButton === Qt.RightButton) root.popupOpen = !root.popupOpen
      else if (mouseButton === Qt.MiddleButton) root.action(["auto", "toggle"])
      else { root.popupOpen = false; root.action(["toggle"]) }
    }
  }

  PopupCard {
    id: popup
    anchorItem: root
    bar: root.bar
    owner: root
    open: root.popupOpen
    contentWidth: popup.fittedContentWidth(Style.space(330))
    contentHeight: popup.fittedContentHeight(column.implicitHeight)

    component Line: Row {
      property string label: ""
      property string value: ""
      spacing: Style.space(10)
      Text {
        width: Style.space(78)
        textFormat: Text.PlainText
        text: parent.label
        color: Commons.Color.popups.text
        opacity: 0.55
        font.family: Style.font.family; font.pixelSize: Style.font.body
      }
      Text {
        textFormat: Text.PlainText
        text: parent.value
        color: Commons.Color.popups.text
        font.family: Style.font.family; font.pixelSize: Style.font.body
      }
    }

    Column {
      id: column
      width: parent.width
      spacing: Style.space(6)

      Text {
        textFormat: Text.PlainText
        text: String(root.status.name || (root.hot ? "SANDEVISTAN" : "STEALTH")).substring(0, 24)
        color: Commons.Color.accent
        font.family: Style.font.family; font.pixelSize: Style.font.subtitle; font.bold: true
        font.letterSpacing: Style.space(3)
      }
      Text {
        textFormat: Text.PlainText
        text: root.auto ? (root.overridden ? strings.t("policy.overridden") : strings.t("policy.auto")) : strings.t("policy.manual")
        color: Commons.Color.popups.text
        opacity: 0.7
        font.family: Style.font.family; font.pixelSize: Style.font.body
      }
      Item { width: 1; height: Style.space(4) }

      Line {
        label: strings.t("row.panel")
        value: root.tele.panel ? (Number(root.tele.panel.hz).toFixed(0) + " Hz  ·  ×" + root.tele.panel.scale) : "—"
      }
      Line { label: strings.t("row.profile"); value: String(root.tele.profile || "—") }
      Line {
        label: "dGPU"
        value: root.tele.gpu ? (String(root.tele.gpu.name) + "  ·  " + String(root.tele.gpu.state) + " " + String(root.tele.gpu.runtime)) : "—"
      }
      Line {
        label: "CPU"
        value: (root.tele.cpu_temp !== undefined && root.tele.cpu_temp !== null ? Number(root.tele.cpu_temp).toFixed(0) + " °C" : "—")
          + (root.tele.cpu_mhz ? "  ·  " + (Number(root.tele.cpu_mhz) / 1000).toFixed(2) + " GHz" : "")
      }
      Line {
        label: strings.t("row.power")
        value: root.tele.ac ? ("AC  ·  " + (root.tele.battery ? root.tele.battery.percent + "%" : ""))
          : (root.tele.battery ? (root.tele.battery.percent + "%" + (root.tele.battery.watts ? "  ·  " + Number(root.tele.battery.watts).toFixed(1) + " W" : "")) : "—")
      }

      Item { width: 1; height: Style.space(6) }
      Button {
        text: "CONTROL DECK  ›"
        bordered: true
        onClicked: root.openDeck()
      }
      Row {
        spacing: Style.space(8)
        Button {
          text: root.hot ? strings.t("action.stealth") : strings.t("action.sandevistan")
          bordered: true
          onClicked: { root.popupOpen = false; root.action(["toggle"]) }
        }
        Button {
          text: root.auto ? strings.t("action.autoOff") : strings.t("action.autoOn")
          bordered: true
          onClicked: root.action(["auto", root.auto ? "off" : "on"])
        }
      }
    }
  }
}
