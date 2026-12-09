import QtQuick

// 01 // OVERVIEW: engage a mode, choose how modes are chosen, and read the
// machine. The words under each control say what pressing it will do, in
// the same terms as `sdvctl set` and `sdvctl auto`.
Flickable {
  id: ov
  property var deck: null
  property var pal: null
  contentWidth: width
  contentHeight: col.implicitHeight + 12
  boundsBehavior: Flickable.StopAtBounds
  clip: true

  readonly property var d: deck
  readonly property bool onAc: d.tele.ac !== false
  readonly property bool hasBattery: d.caps ? d.caps.battery === true : !!(d.tele.battery && d.tele.battery.percent !== undefined)

  function summary(m) {
    var v = d.cfgValues ? d.cfgValues[m] : null
    if (!v) return ""
    var parts = []
    if (v.refresh !== "") parts.push(v.refresh === "max" ? "max Hz" : (v.refresh === "min" ? "min Hz" : v.refresh + " Hz"))
    if (v.profile !== "") parts.push(v.profile)
    if (v.gpu !== "" && d.caps && d.caps.gpu) parts.push("dGPU " + v.gpu)
    return parts.join(" · ")
  }
  // What pressing a mode's card will do, given the policy.
  function consequence(m) {
    if (m === d.mode) return "Running now."
    if (!d.auto) return "Switches now. Stays until you change it."
    if (m === d.autoTarget) return "Switches now and goes back to following power."
    return "Switches now. Held until you plug in or unplug, then AUTO takes over."
  }

  Column {
    id: col
    width: ov.width - 6
    spacing: 14

    DeckHeading { pal: ov.pal; index: "01"; title: "Engage" }

    Row {
      width: parent.width
      spacing: 10
      Repeater {
        model: ["sandevistan", "stealth"]
        Rectangle {
          id: card
          required property string modelData
          readonly property var mc: ov.d.modeColors[modelData]
          readonly property bool active: ov.d.mode === modelData
          readonly property bool engaging: ov.d.isPending("switch") && !active
          readonly property bool live: !ov.d.switching && !ov.d.isPending("switch") && !active
          width: (parent.width - 10) / 2
          height: 138
          color: active ? ov.d.rgba(mc.primary, 0.14) : (cardArea.containsMouse && live ? ov.d.rgba(mc.primary, 0.07) : "transparent")
          border.width: active ? 2 : 1
          border.color: active || (cardArea.containsMouse && live) ? mc.primary : ov.pal.line2
          activeFocusOnTab: true
          Accessible.role: Accessible.Button
          Accessible.name: (active ? "Active: " : "Engage ") + ov.d.modeName(modelData) + ". " + ov.consequence(modelData)
          Keys.onSpacePressed: if (live) ov.d.engage(modelData)
          Keys.onReturnPressed: if (live) ov.d.engage(modelData)

          // Corner notch
          Rectangle { x: parent.width - 14; y: 0; width: 14; height: 2; color: card.mc.primary; visible: card.active }
          Rectangle { x: parent.width - 2; y: 0; width: 2; height: 14; color: card.mc.primary; visible: card.active }

          Column {
            anchors.fill: parent
            anchors.margins: 12
            spacing: 4
            Row {
              spacing: 8
              DeckText { pal: ov.pal; text: card.mc.glyph; color: card.mc.primary; font.pixelSize: 18 }
              DeckText {
                pal: ov.pal
                anchors.verticalCenter: parent.verticalCenter
                text: card.active ? "■ ACTIVE" : (card.engaging ? "ENGAGING" : (ov.d.switching ? "BUSY" : "ENGAGE ›"))
                color: card.active ? card.mc.primary : (card.live ? ov.pal.ink : ov.pal.dim)
                font.pixelSize: 10; font.bold: true; font.letterSpacing: 2
              }
            }
            DeckText {
              pal: ov.pal
              width: parent.width
              elide: Text.ElideRight
              text: ov.d.modeName(card.modelData)
              color: card.active ? card.mc.ink : ov.pal.text
              font.pixelSize: 17
              font.bold: card.modelData === "sandevistan"
              font.weight: card.modelData === "sandevistan" ? Font.Black : Font.Light
              font.letterSpacing: card.modelData === "sandevistan" ? 2 : 4
            }
            DeckText {
              pal: ov.pal; width: parent.width; elide: Text.ElideRight
              text: ov.summary(card.modelData)
              color: card.active ? card.mc.secondary : ov.pal.dim
              font.pixelSize: 10
            }
            Item { width: 1; height: 2 }
            DeckText {
              pal: ov.pal; width: parent.width; wrapMode: Text.WordWrap; maximumLineCount: 3
              text: ov.consequence(card.modelData)
              color: ov.pal.dim; font.pixelSize: 10
            }
          }
          Rectangle {
            visible: card.engaging
            height: 2; width: parent.width * 0.35; y: parent.height - 2
            color: card.mc.primary
            SequentialAnimation on x {
              running: card.engaging && !ov.pal.calm
              loops: Animation.Infinite
              NumberAnimation { from: 0; to: card.width * 0.65; duration: 650; easing.type: Easing.InOutSine }
              NumberAnimation { from: card.width * 0.65; to: 0; duration: 650; easing.type: Easing.InOutSine }
            }
          }
          MouseArea {
            id: cardArea
            anchors.fill: parent
            hoverEnabled: true
            enabled: card.live
            cursorShape: card.live ? Qt.PointingHandCursor : Qt.ArrowCursor
            onClicked: ov.d.engage(card.modelData)
          }
          DeckFocus { pal: ov.pal }
        }
      }
    }

    DeckHeading { pal: ov.pal; index: "02"; title: "Switching" }

    DeckChoice {
      pal: ov.pal
      width: parent.width
      name: "Switching"
      current: ov.d.auto ? "auto" : "manual"
      pending: ov.d.isPending("auto")
      enabled: !ov.d.switching
      options: [
        { value: "auto", label: "Auto", sub: ov.hasBattery ? "follows power" : "AC mode (no battery)" },
        { value: "manual", label: "Manual", sub: "stays put" }
      ]
      onPicked: function(v) { ov.d.setAuto(v === "auto") }
    }
    DeckText {
      pal: ov.pal
      width: parent.width
      wrapMode: Text.WordWrap
      font.pixelSize: 11
      color: ov.pal.text
      text: {
        var hot = ov.d.modeName("sandevistan"), cold = ov.d.modeName("stealth")
        if (!ov.d.auto) {
          var t = "The mode stays where you put it; plugging in or unplugging changes nothing."
          if (ov.d.mode !== ov.d.autoTarget) t += " Choosing AUTO switches to " + ov.d.modeName(ov.d.autoTarget) + " now (" + (ov.onAc ? "on AC" : "on battery") + ")."
          return t
        }
        if (ov.d.held) return "Holding " + ov.d.modeName(ov.d.mode) + " for now. The next plug-in, unplug or reboot hands control back to AUTO."
        return ov.hasBattery ? "Plugged in → " + hot + ". On battery → " + cold + ". Picking a mode above holds it until the power source changes."
                             : "No battery: AUTO keeps " + hot + ". Picking " + cold + " holds it until the next reboot."
      }
    }
    DeckButton {
      visible: ov.d.auto && ov.d.held
      pal: ov.pal
      text: "Resume auto · " + ov.d.modeName(ov.d.autoTarget)
      glyph: "↺"
      enabled: !ov.d.switching
      busy: ov.d.isPending("switch")
      hint: "Switches to the mode AUTO wants now and drops the hold"
      onActivated: ov.d.engage(ov.d.autoTarget)
    }
    // Saved changes to the running mode wait for its next switch.
    Rectangle {
      visible: ov.d.applyDue[ov.d.mode] === true
      width: parent.width
      height: applyRow.implicitHeight + 16
      color: "transparent"
      border.width: 1; border.color: ov.pal.warn
      Row {
        id: applyRow
        anchors.verticalCenter: parent.verticalCenter
        x: 10
        spacing: 10
        DeckText {
          width: col.width - applyBtn.width - 40
          anchors.verticalCenter: parent.verticalCenter
          pal: ov.pal; wrapMode: Text.WordWrap; font.pixelSize: 11; color: ov.pal.ink
          text: "▲ " + ov.d.modeName(ov.d.mode) + " settings changed. They take effect at the next switch, or now:"
        }
        DeckButton {
          id: applyBtn
          pal: ov.pal; compact: true; kind: "primary"; text: "Apply now"
          enabled: !ov.d.switching; busy: ov.d.isPending("switch")
          hint: "Re-applies the running mode with the transition"
          onActivated: ov.d.reapply()
        }
      }
    }

    DeckHeading { pal: ov.pal; index: "03"; title: "Telemetry"; aside: ov.d.shown ? "LIVE · 2 s" : "" }

    Grid {
      id: tiles
      width: parent.width
      columns: 3
      columnSpacing: 8
      rowSpacing: 8
      readonly property real tw: (width - 16) / 3
      readonly property var t: ov.d.tele

      DeckTile {
        pal: ov.pal; width: tiles.tw; label: "Refresh"
        value: tiles.t.panel ? Number(tiles.t.panel.hz).toFixed(0) + " Hz" : "—"
        sub: tiles.t.panel ? tiles.t.panel.name + " · ×" + tiles.t.panel.scale : "no managed display"
      }
      DeckTile {
        pal: ov.pal; width: tiles.tw; label: "Profile"
        value: tiles.t.profile ? String(tiles.t.profile) : "—"
        sub: ov.d.caps && ov.d.caps.profiles ? "power-profiles-daemon" : "unavailable"
      }
      DeckTile {
        pal: ov.pal; width: tiles.tw; label: "CPU"
        value: typeof tiles.t.cpu_temp === "number" ? Number(tiles.t.cpu_temp).toFixed(0) + " °C" : "—"
        sub: typeof tiles.t.cpu_mhz === "number" ? (Number(tiles.t.cpu_mhz) / 1000).toFixed(2) + " GHz · load " + Number(tiles.t.load || 0).toFixed(2) : "no sensor"
        history: ov.d.cpuHistory
      }
      DeckTile {
        pal: ov.pal; width: tiles.tw; label: ov.hasBattery ? "Battery" : "Power"
        value: ov.hasBattery && tiles.t.battery && tiles.t.battery.percent !== undefined ? tiles.t.battery.percent + "%" : (ov.hasBattery ? "—" : "AC")
        sub: ov.hasBattery ? (tiles.t.ac ? "on AC · " + String(tiles.t.battery && tiles.t.battery.status || "").toLowerCase()
                                         : (tiles.t.battery && tiles.t.battery.watts ? Number(tiles.t.battery.watts).toFixed(1) + " W draw" : "on battery"))
                           : "desktop · no battery"
      }
      DeckTile {
        pal: ov.pal; width: tiles.tw; label: "dGPU"
        readonly property var g: tiles.t.gpu
        value: g ? (g.runtime === "suspended" ? "asleep" : "awake") : "none"
        sub: !g ? "no hybrid graphics"
           : g.writable ? g.name + " · " + (g.control === "on" ? "held on" : "may sleep")
           : (g.control === "on" ? "held on" : "may sleep") + " · see SYSTEM"
        mark: g ? (g.runtime === "suspended" ? "ok" : "") : ""
      }
      DeckTile {
        pal: ov.pal; width: tiles.tw; label: "Daemon"
        readonly property string st: ov.d.caps ? ov.d.caps.daemon : ""
        value: st === "active" ? "online" : (st ? st : "—")
        sub: st === "active" ? "sdvd · power & resume" : "auto switching paused"
        mark: st === "active" ? "ok" : (st ? "bad" : "")
      }
    }

    DeckText {
      pal: ov.pal
      width: parent.width
      wrapMode: Text.WordWrap
      font.pixelSize: 10
      color: ov.d.status.last && ov.d.status.last.ok === false ? ov.pal.warn : ov.pal.dim
      visible: !!ov.d.status.last
      text: {
        var l = ov.d.status.last
        if (!l) return ""
        var when = l.at ? Qt.formatTime(new Date(l.at * 1000), "hh:mm") : ""
        var head = "LAST SWITCH  " + (l.ok ? "✓ ok" : "✕ degraded") + " · " + Number(l.elapsed || 0).toFixed(2) + " s · "
          + String(ov.d.status.source || "") + (l.animated ? " · animated" : "") + (when ? " · " + when : "")
        if (!l.ok && l.failures && l.failures.length) head += "\n" + l.failures.slice(0, 3).join("\n")
        if (l.gpu_holders && l.gpu_holders.length) head += "\ndGPU in use by " + l.gpu_holders.map(function(h) { return h.name }).join(", ")
        return head
      }
    }
  }
}
