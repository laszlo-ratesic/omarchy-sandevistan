import QtQuick

// The transition HUD. Both modes share one layout, one type system and one
// grid, so they read as the same machine, but each has its own temperament:
// Sandevistan snaps in hot and kinetic, Stealth settles in cold and still.
// Every figure on it is measured by sdvctl (before) and re-measured after the
// change (after); nothing here is invented.
Item {
  id: hud

  property string mode: "sandevistan"
  property string phase: "idle"
  property real prog: 0
  property real cover: 0
  property real reveal: 0
  property real time: 0
  property var before: ({})
  property var after: ({})

  readonly property bool hot: mode !== "stealth"
  readonly property color primary: hot ? "#ff4d00" : "#6fa3b0"
  readonly property color secondary: hot ? "#00e5ff" : "#8fc1cc"
  readonly property color tertiary: hot ? "#ff3388" : "#5d6874"
  readonly property color ink: hot ? "#f5f7fc" : "#c8d1da"
  readonly property color dim: hot ? "#8a96b0" : "#5d6874"
  readonly property string font: before.font || "JetBrainsMono Nerd Font"
  readonly property real u: Math.max(0.75, Math.min(width / 2000, height / 1250))
  // Reduced motion: no flicker, no glyph scramble, no chromatic ghosts.
  readonly property bool calm: before.reduced === true

  function sstep(a, b, x) { var t = Math.max(0, Math.min(1, (x - a) / (b - a))); return t * t * (3 - 2 * t) }
  function rnd(n) { var x = Math.sin(n * 12.9898) * 43758.5453; return x - Math.floor(x) }

  // Envelope: how present the HUD is right now.
  readonly property real presence: {
    var inn = hot ? sstep(0.12, 0.45, prog) : sstep(0.0, 0.35, prog) * 0.9
    var out = hot ? 1 - sstep(0.08, 0.55, reveal) : 1 - sstep(0.0, 0.45, reveal)
    return inn * out
  }
  // Sandevistan flickers as it charges; Stealth never does.
  readonly property real flicker: {
    if (!hot || calm || phase === "covered") return 1
    var f = Math.floor(time * 30)
    var p = prog < 1 ? prog : (1 - reveal)
    return rnd(f) < 0.10 * p ? 0.35 : 1
  }
  opacity: presence * flicker

  // Glyph scramble: resolve `target` left to right as `t` goes 0→1.
  readonly property string glyphs: hot ? "ｱｲｳｴｵｶｷｸｹｺ0123456789#%&@$/<>=+*" : "·:░▒01"
  function scramble(target, t, salt) {
    target = String(target || "")
    if (calm) return t > 0 ? target : ""
    var n = Math.floor(target.length * Math.max(0, Math.min(1, t)))
    var out = target.substring(0, n)
    var f = Math.floor(time * 24)
    for (let i = n; i < target.length; i++) {
      if (target[i] === " ") { out += " "; continue }
      out += glyphs[Math.floor(rnd(f * 31 + i * 7 + salt) * glyphs.length)]
    }
    return out
  }

  readonly property string title: String(before.name || (hot ? "SANDEVISTAN" : "STEALTH")).substring(0, 24)
  readonly property string subtitle: before.tagline !== undefined ? String(before.tagline).substring(0, 60)
    : (hot ? "神経加速  //  NEURAL ACCELERATION" : "光学迷彩  //  SIGNATURE SUPPRESSION")
  readonly property string status: {
    if (phase === "revealing") return hot ? "ONLINE" : "UNDETECTED"
    if (phase === "covered" || phase === "covering") return hot ? "SYNCHRONIZING" : "GOING DARK"
    return hot ? "ENGAGING" : "POWERING DOWN"
  }

  // ---- frame brackets ------------------------------------------------------
  Repeater {
    model: 4
    Item {
      required property int index
      readonly property bool isRight: index % 2 === 1
      readonly property bool isBottom: index >= 2
      readonly property real inset: (hud.hot ? 34 * hud.sstep(0, 0.6, hud.prog) : 34) * hud.u
      readonly property real len: (hud.hot ? 70 : 54) * hud.u
      x: isRight ? hud.width - inset - len : inset
      y: isBottom ? hud.height - inset - len : inset
      width: len; height: len
      Rectangle { x: parent.isRight ? parent.len - width : 0; y: parent.isBottom ? parent.len - height : 0
        width: parent.len; height: Math.max(1, 2 * hud.u); color: hud.primary }
      Rectangle { x: parent.isRight ? parent.len - width : 0; y: parent.isBottom ? parent.len - height : 0
        width: Math.max(1, 2 * hud.u); height: parent.len; color: hud.primary }
    }
  }

  // ---- top left: designation ---------------------------------------------
  Column {
    x: 64 * hud.u; y: 60 * hud.u
    spacing: 6 * hud.u
    Text {
      textFormat: Text.PlainText
      text: hud.scramble(hud.title + (hud.hot ? "  ACTIVE" : "  ACTIVE"), hud.sstep(0.1, 0.6, hud.prog), 3)
      color: hud.primary
      font.family: hud.font; font.pixelSize: 15 * hud.u; font.bold: true
      font.letterSpacing: 4 * hud.u
    }
    Text {
      textFormat: Text.PlainText
      text: hud.subtitle
      color: hud.dim
      font.family: hud.font; font.pixelSize: 12 * hud.u
      font.letterSpacing: 2 * hud.u
    }
  }

  // ---- top right: host ------------------------------------------------------
  Column {
    anchors.right: parent.right; anchors.rightMargin: 64 * hud.u
    y: 60 * hud.u
    spacing: 6 * hud.u
    Text {
      anchors.right: parent.right
      textFormat: Text.PlainText
      text: String(hud.before.host || "").toUpperCase()
      color: hud.ink; opacity: 0.85
      font.family: hud.font; font.pixelSize: 12 * hud.u; font.letterSpacing: 2 * hud.u
    }
    Text {
      anchors.right: parent.right
      textFormat: Text.PlainText
      text: String(hud.before.display || "")
      color: hud.dim
      font.family: hud.font; font.pixelSize: 12 * hud.u; font.letterSpacing: 2 * hud.u
    }
  }

  // ---- centre: title ---------------------------------------------------------
  Item {
    id: centre
    anchors.centerIn: parent
    width: parent.width; height: 220 * hud.u

    readonly property real spacingNow: hud.hot
      ? (46 - 32 * hud.sstep(0, 1, hud.prog)) * hud.u           // compresses: acceleration
      : (14 + 14 * hud.sstep(0, 1, hud.prog)) * hud.u           // spreads out: dispersal
    readonly property real ca: hud.hot ? (2 + 7 * hud.prog * (1 - hud.reveal)) * hud.u : 0

    Repeater {
      // Chromatic ghosts behind the title (Sandevistan only).
      model: hud.hot && !hud.calm ? [ { c: "#00e5ff", dx: -1 }, { c: "#ff3388", dx: 1 } ] : []
      Text {
        required property var modelData
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.horizontalCenterOffset: modelData.dx * centre.ca + modelData.dx * (hud.rnd(Math.floor(hud.time * 20)) > 0.8 ? 6 * hud.u : 0)
        y: 0
        textFormat: Text.PlainText
        text: hud.title
        color: modelData.c
        opacity: 0.55
        font.family: hud.font; font.pixelSize: 72 * hud.u; font.bold: true
        font.letterSpacing: centre.spacingNow
      }
    }
    Text {
      id: titleText
      anchors.horizontalCenter: parent.horizontalCenter
      y: 0
      textFormat: Text.PlainText
      text: hud.title
      color: hud.hot ? hud.ink : hud.primary
      font.family: hud.font; font.pixelSize: (hud.hot ? 72 : 60) * hud.u
      font.bold: hud.hot; font.weight: hud.hot ? Font.Black : Font.Light
      font.letterSpacing: centre.spacingNow
    }

    // Progress: Sandevistan fills and then races; Stealth drains to a point.
    Item {
      id: bar
      anchors.horizontalCenter: parent.horizontalCenter
      y: titleText.height + 22 * hud.u
      width: 520 * hud.u; height: Math.max(1, 2 * hud.u)
      Rectangle { anchors.fill: parent; color: hud.primary; opacity: 0.18 }
      Rectangle {
        visible: hud.hot
        height: parent.height
        width: hud.phase === "covered" ? parent.width * 0.22 : parent.width * Math.min(1, hud.prog * 0.75 + hud.cover * 0.25)
        x: hud.phase === "covered" ? (parent.width - width) * (0.5 + 0.5 * Math.sin(hud.time * 9)) : 0
        color: hud.primary
      }
      Rectangle {
        visible: !hud.hot
        height: parent.height
        width: parent.width * Math.max(0.02, 1 - hud.prog * 0.85 - hud.cover * 0.15)
        x: (parent.width - width) / 2
        color: hud.primary
        opacity: hud.phase === "covered" ? 0.5 + 0.5 * Math.sin(hud.time * 2.2) : 1
      }
    }
    Text {
      anchors.horizontalCenter: parent.horizontalCenter
      y: bar.y + 18 * hud.u
      textFormat: Text.PlainText
      text: hud.scramble(hud.status, hud.phase === "charging" ? hud.sstep(0.2, 0.7, hud.prog) : 1, 11)
      color: hud.hot ? hud.secondary : hud.ink
      opacity: 0.9
      font.family: hud.font; font.pixelSize: 15 * hud.u
      font.letterSpacing: 7 * hud.u
    }
  }

  // ---- bottom left: telemetry ------------------------------------------------
  Rectangle {
    x: 40 * hud.u; y: tele.y - 18 * hud.u
    width: tele.width + 48 * hud.u; height: tele.height + 36 * hud.u
    gradient: Gradient {
      orientation: Gradient.Horizontal
      GradientStop { position: 0; color: Qt.rgba(0, 0, 0, 0.55) }
      GradientStop { position: 1; color: Qt.rgba(0, 0, 0, 0.0) }
    }
  }
  Column {
    id: tele
    x: 64 * hud.u
    anchors.bottom: parent.bottom; anchors.bottomMargin: 72 * hud.u
    spacing: 7 * hud.u

    Text {
      textFormat: Text.PlainText
      text: hud.hot ? "TELEMETRY  //  LIVE" : "TELEMETRY  //  SUPPRESSED"
      color: hud.primary
      font.family: hud.font; font.pixelSize: 11 * hud.u; font.letterSpacing: 3 * hud.u
    }
    Repeater {
      model: Array.isArray(hud.before.rows) ? hud.before.rows.slice(0, 8) : []
      Row {
        id: row
        required property var modelData
        required property int index
        readonly property var measured: (hud.after && hud.after.rows) ? hud.after.rows[modelData.key] : undefined
        readonly property real appear: hud.sstep(0.15 + index * 0.06, 0.45 + index * 0.06, hud.prog)
        spacing: 14 * hud.u
        opacity: hud.hot ? appear : appear * (1 - 0.5 * hud.sstep(0.6 + index * 0.04, 0.9, hud.prog))
        Text {
          width: 96 * hud.u
          textFormat: Text.PlainText
          text: String(row.modelData.label || "")
          color: hud.dim
          font.family: hud.font; font.pixelSize: 13 * hud.u; font.letterSpacing: 2 * hud.u
        }
        Text {
          width: 170 * hud.u
          textFormat: Text.PlainText
          text: String(row.modelData.from || "—")
          color: hud.ink; opacity: 0.6
          font.family: hud.font; font.pixelSize: 13 * hud.u
          elide: Text.ElideRight
        }
        Text {
          textFormat: Text.PlainText
          text: "→"
          color: hud.primary
          font.family: hud.font; font.pixelSize: 13 * hud.u
        }
        Text {
          width: 230 * hud.u
          textFormat: Text.PlainText
          // The target scrambles until the post-change measurement lands.
          text: row.measured !== undefined
            ? String(row.measured.value || "—") + (row.measured.ok === false ? "  ✕" : "")
            : (hud.calm ? String(row.modelData.to || "") : hud.scramble(row.modelData.to || "", 0, row.index * 5))
          color: row.measured !== undefined
            ? (row.measured.ok === false ? "#ff5c5c" : (hud.hot ? hud.secondary : hud.bright))
            : hud.ink
          font.family: hud.font; font.pixelSize: 13 * hud.u; font.bold: row.measured !== undefined
          elide: Text.ElideRight
        }
      }
    }
    Text {
      visible: !!(hud.after && hud.after.note)
      textFormat: Text.PlainText
      text: String((hud.after && hud.after.note) || "")
      color: hud.hot ? "#ffb627" : "#c2a46a"
      font.family: hud.font; font.pixelSize: 12 * hud.u; font.letterSpacing: 1 * hud.u
    }
  }
  readonly property color bright: "#e1e7ed"

  // ---- bottom right: real elapsed time ----------------------------------------
  Column {
    anchors.right: parent.right; anchors.rightMargin: 64 * hud.u
    anchors.bottom: parent.bottom; anchors.bottomMargin: 72 * hud.u
    spacing: 6 * hud.u
    Text {
      anchors.right: parent.right
      textFormat: Text.PlainText
      text: "T+" + hud.time.toFixed(3) + "s"
      color: hud.ink
      font.family: hud.font; font.pixelSize: 22 * hud.u; font.letterSpacing: 2 * hud.u
    }
    Text {
      anchors.right: parent.right
      textFormat: Text.PlainText
      text: (hud.hot ? "MODE 01  //  UNLEASHED" : "MODE 00  //  COVERT")
      color: hud.primary
      font.family: hud.font; font.pixelSize: 11 * hud.u; font.letterSpacing: 3 * hud.u
    }
  }
}
