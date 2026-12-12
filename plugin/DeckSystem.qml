import QtQuick

// 04 // SYSTEM: updates (DeckUpdate), then `sdvctl doctor`, in words. A warning only switches one
// feature off; the rest keeps working, and it says so. Privileged setup is
// explained, never run from here.
Flickable {
  id: sy
  objectName: "deckSystem"
  property var deck: null
  property var pal: null
  contentWidth: width
  contentHeight: col.implicitHeight + 12
  boundsBehavior: Flickable.StopAtBounds
  clip: true

  readonly property var d: deck
  readonly property var caps: d.caps
  readonly property var checks: d.doctor ? d.doctor.checks : []
  readonly property int fails: checks.filter(function(c) { return c.status === "fail" }).length
  readonly property int warns: checks.filter(function(c) { return c.status === "warn" }).length
  readonly property bool gpuSetupNeeded: !!(caps && caps.gpu && (!caps.gpu.writable || (caps.gpu.nvidia && String(caps.gpu.rtd3).toLowerCase().indexOf("enabled") !== 0)))

  Column {
    id: col
    width: sy.width - 6
    spacing: 16

    // ---------------------------------------------------- summary
    Rectangle {
      width: parent.width
      height: 78
      color: "transparent"
      border.width: 1
      border.color: sy.fails ? sy.pal.bad : (sy.warns ? sy.pal.line2 : sy.pal.primary)
      Rectangle { width: 4; height: parent.height; color: sy.fails ? sy.pal.bad : (sy.warns ? sy.pal.warn : sy.pal.ok) }
      Column {
        x: 18; anchors.verticalCenter: parent.verticalCenter
        width: parent.width - 30
        spacing: 4
        DeckText {
          pal: sy.pal
          text: !sy.d.doctor ? (sy.d.doctorLoading ? "RUNNING DIAGNOSTICS…" : "NO DATA")
            : (sy.fails ? "✕ " + sy.fails + " PROBLEM" + (sy.fails > 1 ? "S" : "")
              : (sy.warns ? "▲ OPERATIONAL · " + sy.warns + " NOTE" + (sy.warns > 1 ? "S" : "") : "■ ALL SYSTEMS NOMINAL"))
          color: sy.fails ? sy.pal.bad : sy.pal.ink
          font.pixelSize: 15; font.bold: true; font.letterSpacing: 2
        }
        DeckText {
          pal: sy.pal; width: parent.width; wrapMode: Text.WordWrap; font.pixelSize: 10; color: sy.pal.dim
          text: sy.fails ? "Something SANDEVISTAN relies on is missing. Details below; `sdvctl doctor` in a terminal shows the same."
            : (sy.warns ? "Everything works. The notes below are features this machine can't use, or one-time setups you haven't run."
              : "Every check passes.")
        }
        DeckText { pal: sy.pal; text: "SANDEVISTAN " + (sy.caps ? sy.caps.version : "") + "  ·  config " + (sy.d.cfgView && sy.d.cfgView.warnings.length ? "has problems" : "valid"); color: sy.pal.text; font.pixelSize: 9 }
      }
    }
    Row {
      spacing: 8
      DeckButton {
        pal: sy.pal; text: "Copy report"; glyph: "⧉"; kind: "primary"
        busy: sy.d.isPending("report")
        hint: "Copies a sanitized diagnostic report for a GitHub issue: no usernames, hostnames, home paths or config values"
        onActivated: sy.d.copyReport()
      }
      DeckButton { pal: sy.pal; text: "Open log"; glyph: "≡"; hint: "Opens the SANDEVISTAN log in your editor"; onActivated: sy.d.openLog() }
      DeckButton { pal: sy.pal; text: "Re-check"; glyph: "↻"; busy: sy.d.doctorLoading; onActivated: { sy.d.readDoctor(); sy.d.readCaps() } }
    }
    DeckText {
      pal: sy.pal; width: parent.width; wrapMode: Text.WordWrap; font.pixelSize: 10; color: sy.pal.dim
      text: "The report lists versions, these checks, hardware capabilities, which settings differ from the defaults (not their values), the last switch and the log tail, with usernames, hostnames, home paths, machine ids and network addresses removed. Read it before you post it."
    }

    DeckUpdate { width: col.width; deck: sy.d; pal: sy.pal }

    // ---------------------------------------------------- checks
    Repeater {
      model: [{ g: "integration", t: "Integration" }, { g: "capabilities", t: "Capabilities" }]
      Column {
        id: grp
        required property var modelData
        required property int index
        width: col.width
        spacing: 2
        DeckHeading { pal: sy.pal; index: "0" + (grp.index + 1); title: grp.modelData.t; aside: grp.index === 1 ? "A MISSING ONE ONLY DISABLES THAT FEATURE" : "" }
        Item { width: 1; height: 6 }
        Repeater {
          model: sy.checks.filter(function(c) { return c.group === grp.modelData.g })
          Item {
            required property var modelData
            width: grp.width
            height: line.implicitHeight + 8
            Accessible.role: Accessible.StaticText
            Accessible.name: (modelData.status === "ok" ? "OK: " : (modelData.status === "warn" ? "Note: " : "Problem: ")) + modelData.label + ". " + modelData.detail + " " + modelData.help
            Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: sy.pal.line; opacity: 0.6 }
            Row {
              id: line
              y: 4
              width: parent.width
              spacing: 10
              Rectangle {
                width: 30; height: 16
                color: "transparent"
                border.width: 1
                border.color: modelData.status === "ok" ? sy.pal.ok : (modelData.status === "warn" ? sy.pal.warn : sy.pal.bad)
                DeckText {
                  anchors.centerIn: parent; pal: sy.pal
                  text: modelData.status === "ok" ? "OK" : (modelData.status === "warn" ? "NOTE" : "FAIL")
                  color: parent.border.color; font.pixelSize: 8; font.bold: true
                }
              }
              Column {
                width: parent.width - 40
                spacing: 2
                DeckText { pal: sy.pal; width: parent.width; wrapMode: Text.WordWrap; text: modelData.label; color: sy.pal.ink; font.pixelSize: 11 }
                DeckText { pal: sy.pal; width: parent.width; wrapMode: Text.WrapAnywhere; visible: modelData.detail !== ""; text: modelData.detail; color: sy.pal.dim; font.pixelSize: 9 }
                DeckText { pal: sy.pal; width: parent.width; wrapMode: Text.WordWrap; visible: modelData.help !== ""; text: modelData.help; color: modelData.status === "fail" ? sy.pal.bad : sy.pal.text; font.pixelSize: 10 }
              }
            }
          }
        }
      }
    }

    // ---------------------------------------------------- hardware
    DeckHeading { pal: sy.pal; index: "03"; title: "Hardware" }
    Repeater {
      model: sy.caps ? sy.caps.displays : []
      DeckTile {
        width: col.width
        pal: sy.pal
        label: "Display " + modelData.name + (modelData.internal ? " · internal" : "") + (modelData.managed ? " · managed" : "")
        value: modelData.width + "×" + modelData.height + " @ " + Number(modelData.hz).toFixed(0) + " Hz"
        sub: "scale ×" + modelData.scale + " · offers " + modelData.rates.map(function(r) { return r + " Hz" }).join(", ")
      }
    }
    DeckTile {
      width: col.width; pal: sy.pal; label: "Power profiles"
      value: sy.caps && sy.caps.profiles ? sy.caps.profiles.join(" · ") : "unavailable"
      sub: sy.caps && sy.caps.profiles ? "from power-profiles-daemon" : "power-profiles-daemon isn't running; profiles are left alone"
    }
    DeckTile {
      width: col.width; pal: sy.pal; label: "Hybrid graphics"
      readonly property var g: sy.caps ? sy.caps.gpu : null
      value: g ? g.vendor + " " + g.name : "none"
      sub: g ? "policy " + g.control + " · " + g.runtime + " · " + g.state + " · RTD3 " + g.rtd3 : "single GPU: the GPU steps are skipped"
    }

    // The dGPU one-time setup: explained, with the exact command to copy.
    Rectangle {
      visible: sy.gpuSetupNeeded
      width: parent.width
      height: gpuCol.implicitHeight + 24
      color: "transparent"
      border.width: 1; border.color: sy.pal.warn
      Column {
        id: gpuCol
        x: 12; y: 12
        width: parent.width - 24
        spacing: 8
        DeckText { pal: sy.pal; text: "▲ DGPU POWER MANAGEMENT · OPTIONAL"; color: sy.pal.warn; font.pixelSize: 10; font.bold: true; font.letterSpacing: 2 }
        DeckText {
          pal: sy.pal; width: parent.width; wrapMode: Text.WordWrap; font.pixelSize: 10; color: sy.pal.text
          text: "The discrete GPU can't be told to power down between uses yet, so STEALTH saves a little less battery. Everything else works normally.\n\n"
            + "The fix is a one-time setup that needs your password, so it only runs from a terminal: it prints the exact script, asks before running it with sudo, and is undone by `sdvctl remove-gpu`. Reboot afterwards."
        }
        Row {
          spacing: 8
          Rectangle {
            height: 26; width: cmd.implicitWidth + 20
            color: sy.pal.surface; border.width: 1; border.color: sy.pal.line2
            DeckText { id: cmd; anchors.centerIn: parent; pal: sy.pal; text: "sdvctl setup-gpu"; color: sy.pal.ink; font.pixelSize: 11 }
          }
          DeckButton { pal: sy.pal; compact: true; text: "Copy command"; onActivated: sy.d.copyText("sdvctl setup-gpu") }
        }
      }
    }

    // ---------------------------------------------------- integration
    DeckHeading { pal: sy.pal; index: "04"; title: "Access" }
    DeckText {
      pal: sy.pal; width: parent.width; wrapMode: Text.WordWrap; font.pixelSize: 10; color: sy.pal.text
      text: "Open this deck from the bar (right-click the mode icon → CONTROL DECK), the app launcher (Sandevistan Control Deck), Omarchy menu → Setup → Sandevistan, or `sdvctl panel`."
        + "\nEverything here is also `sdvctl`: status, set, auto, config, preview, doctor, report."
    }
    Item { width: 1; height: 4 }
  }
}
