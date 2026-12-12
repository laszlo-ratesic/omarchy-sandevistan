import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import qs.Commons

// SANDEVISTAN // CONTROL DECK
//
// A thin presentation layer over sdvctl: everything it shows comes from
// `sdvctl status|config show|capabilities|themes|doctor --json`, and
// everything it changes goes through sdvctl (validated config writes, the
// switch lock, the transition). It never writes a file or touches hardware
// itself, and it runs nothing privileged.
//
// Built by Service.qml when summoned and destroyed after it slides out, so
// nothing here runs while the deck is closed.
PanelWindow {
  id: deckRoot

  property var host: null
  property string screenName: ""
  readonly property var service: host ? host.service : null

  // ------------------------------------------------------------- lifetime
  property bool entered: false
  readonly property bool shown: entered && host !== null && host.wanted
  Component.onCompleted: {
    if (host && host.section > 0) go(host.section)
    refreshAll()
    readUpdateStatus()
    enterFallback.start()
  }
  // The entrance waits for the fresh config (about 60 ms), so a reduced-motion
  // setting changed while the deck was closed is honoured on this very open;
  // the fallback keeps it prompt if sdvctl is slow.
  function enter() { if (!entered) { enterFallback.stop(); Qt.callLater(function() { deckRoot.entered = true }) } }
  Timer { id: enterFallback; interval: 250; onTriggered: deckRoot.enter() }
  onShownChanged: {
    if (shown) { closeTimer.stop(); keys.forceActiveFocus() }
    else if (entered) closeTimer.restart()
  }
  Timer { id: closeTimer; interval: deckRoot.outMs + 40; onTriggered: if (deckRoot.host) deckRoot.host.closed() }
  function close() { if (host) host.request("close") }

  // ------------------------------------------------------------- window
  screen: {
    var s = Quickshell.screens
    for (var i = 0; i < s.length; i++) if (s[i].name === deckRoot.screenName) return s[i]
    return s.length > 0 ? s[0] : null
  }
  readonly property real screenW: screen ? screen.width : 1280
  readonly property real screenH: screen ? screen.height : 800
  readonly property int panelW: Math.round(Math.max(Math.min(screenW * 0.32, 580), Math.min(460, screenW - 24)))
  readonly property int gap: 8

  anchors { top: true; bottom: true; right: true }
  margins { top: gap; bottom: gap; right: gap }
  implicitWidth: panelW
  color: "transparent"
  // Sits beside the bar and over windows; never reserves space, so tiled
  // windows don't move when the deck opens.
  exclusionMode: ExclusionMode.Normal
  WlrLayershell.namespace: "sandevistan-deck"
  WlrLayershell.layer: WlrLayer.Overlay
  // Keyboard focus is fixed for the window's whole life: this window exists
  // only while the deck is open or sliding away. Hyprland ends any focus grab
  // when a mapped layer turns Exclusive, so a deck that switched its keyboard
  // focus while shown, or when reopened mid-exit, lost its grab and closed
  // itself as it opened (issue #1; tests/deck-focus-grab.sh). The keyboard
  // returns when the window is destroyed after its exit animation.
  WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

  // A click anywhere outside the deck closes it, as Omarchy's own popups do.
  // A grab the compositor clears within moments of opening was not a click:
  // say so in the shell log, so a deck that closes itself is never silent.
  property double grabbedAt: 0
  HyprlandFocusGrab {
    active: deckRoot.shown
    windows: [deckRoot]
    onActiveChanged: if (active) deckRoot.grabbedAt = Date.now()
    onCleared: {
      var ms = Date.now() - deckRoot.grabbedAt
      if (ms < 300) console.warn("sandevistan: CONTROL DECK's focus grab was cleared " + ms + " ms after opening, without a click; closing")
      deckRoot.close()
    }
  }

  // ------------------------------------------------------------- motion
  // Reduced motion: SANDEVISTAN's own setting, or Omarchy's animations off.
  readonly property bool calm: (cfgValues && cfgValues.general && cfgValues.general.reduced_motion === true) || Style.duration(100) === 0
  readonly property int inMs: calm ? 0 : 260
  readonly property int outMs: calm ? 0 : 170

  // ------------------------------------------------------------- palette
  // Two personalities of one instrument: the colors come from the bundled
  // themes and the transition HUD, so the deck looks the same under any
  // Omarchy theme the user picks.
  Item {
    id: pp
    visible: false
    readonly property bool hot: deckRoot.mode !== "stealth"
    readonly property bool calm: deckRoot.calm
    readonly property string font: "JetBrainsMono Nerd Font"
    property color bg: hot ? "#080c18" : "#0a0d10"
    property color surface: hot ? "#0d1324" : "#0f1418"
    property color raised: hot ? "#141c33" : "#151c22"
    property color line: hot ? "#1a2340" : "#1c242b"
    property color line2: hot ? "#2a3658" : "#2b343d"
    property color ink: hot ? "#f5f7fc" : "#e1e7ed"
    property color text: hot ? "#d4dbe8" : "#b4bec8"
    property color dim: hot ? "#7d89a6" : "#7b8692"
    property color primary: hot ? "#ff4d00" : "#6fa3b0"
    property color secondary: hot ? "#00e5ff" : "#8fc1cc"
    property color tertiary: hot ? "#ff3388" : "#5d6874"
    property color warn: hot ? "#ffb627" : "#c2a46a"
    property color ok: hot ? "#3ddc84" : "#72a58c"
    property color bad: hot ? "#ff5c5c" : "#d07a80"
    Behavior on bg { ColorAnimation { duration: deckRoot.calm ? 0 : 600 } }
    Behavior on surface { ColorAnimation { duration: deckRoot.calm ? 0 : 600 } }
    Behavior on raised { ColorAnimation { duration: deckRoot.calm ? 0 : 600 } }
    Behavior on line { ColorAnimation { duration: deckRoot.calm ? 0 : 600 } }
    Behavior on line2 { ColorAnimation { duration: deckRoot.calm ? 0 : 600 } }
    Behavior on ink { ColorAnimation { duration: deckRoot.calm ? 0 : 600 } }
    Behavior on text { ColorAnimation { duration: deckRoot.calm ? 0 : 600 } }
    Behavior on dim { ColorAnimation { duration: deckRoot.calm ? 0 : 600 } }
    Behavior on primary { ColorAnimation { duration: deckRoot.calm ? 0 : 600 } }
    Behavior on secondary { ColorAnimation { duration: deckRoot.calm ? 0 : 600 } }
    Behavior on tertiary { ColorAnimation { duration: deckRoot.calm ? 0 : 600 } }
  }
  // The fixed colors of each mode, for things that always show both.
  readonly property var modeColors: ({
    sandevistan: { primary: "#ff4d00", secondary: "#00e5ff", ink: "#f5f7fc", glyph: "\u{F140B}" },
    stealth: { primary: "#6fa3b0", secondary: "#8fc1cc", ink: "#e1e7ed", glyph: "\u{F05F9}" }
  })

  // ------------------------------------------------------------- data
  readonly property string home: Quickshell.env("HOME")
  readonly property string sdvctl: home + "/.local/bin/sdvctl"
  readonly property string configPath: (Quickshell.env("XDG_CONFIG_HOME") || (home + "/.config")) + "/sandevistan/config.toml"
  readonly property string statePath: (Quickshell.env("XDG_STATE_HOME") || (home + "/.local/state")) + "/sandevistan/state.json"
  readonly property string logPath: (Quickshell.env("XDG_STATE_HOME") || (home + "/.local/state")) + "/sandevistan/sandevistan.log"

  property var status: (host && host.deckCache.status) || ({})
  property var cfgView: (host && host.deckCache.cfg) || null
  property var caps: (host && host.deckCache.caps) || null
  property var themeList: (host && host.deckCache.themes) || []
  property var doctor: (host && host.deckCache.doctor) || null
  property var cpuHistory: (host && host.deckCache.cpu) || []
  property bool themesLoading: false
  property bool doctorLoading: false
  property string loadError: ""

  readonly property var cfgValues: cfgView ? cfgView.values : null
  readonly property var tele: status.telemetry || ({})
  readonly property string mode: status.mode === "stealth" ? "stealth" : "sandevistan"
  readonly property bool auto: status.auto === true
  readonly property bool held: status.override === true
  readonly property string autoTarget: status.auto_target === "stealth" ? "stealth" : "sandevistan"
  readonly property bool transitioning: service ? service.active === true : false
  readonly property bool switching: busyKey === "switch" || transitioning
  function modeName(m) { return cfgValues ? String(cfgValues[m].name) : (m === "stealth" ? "STEALTH" : "SANDEVISTAN") }

  function remember(key, value) {
    if (!host) return
    var c = ({})
    for (var k in host.deckCache) c[k] = host.deckCache[k]
    c[key] = value
    host.deckCache = c
  }
  function rgba(c, a) { var k = Qt.darker(c, 1.0); return Qt.rgba(k.r, k.g, k.b, a) }
  function parse(text) {
    try { var v = JSON.parse(text); return (v && typeof v === "object") ? v : null } catch (e) { return null }
  }
  function lastLine(text) {
    var lines = String(text || "").trim().split("\n")
    return lines.length ? lines[lines.length - 1].substring(0, 220) : ""
  }

  DeckProcess { id: statusProc }
  DeckProcess { id: cfgProc }
  DeckProcess { id: capsProc }
  DeckProcess { id: themesProc }
  DeckProcess { id: doctorProc }

  function readStatus() {
    statusProc.start([sdvctl, "status", "--json"], function(code, out, err) {
      var v = code === 0 ? parse(out) : null
      if (!v) { deckRoot.loadError = "sdvctl status failed: " + lastLine(err || out); return }
      deckRoot.loadError = ""
      deckRoot.status = v
      deckRoot.remember("status", v)
      var t = v.telemetry && v.telemetry.cpu_temp
      if (typeof t === "number") {
        var h = deckRoot.cpuHistory.slice(-47)
        h.push(t)
        deckRoot.cpuHistory = h
        deckRoot.remember("cpu", h)
      }
    })
  }
  function readConfig() {
    cfgProc.start([sdvctl, "config", "show", "--json"], function(code, out, err) {
      var v = code === 0 ? parse(out) : null
      if (v && v.values) { deckRoot.cfgView = v; deckRoot.remember("cfg", v) }
      else deckRoot.toast("bad", "Couldn't read the config: " + lastLine(err || out))
      deckRoot.enter()
    })
  }
  function readCaps() {
    capsProc.start([sdvctl, "capabilities", "--json"], function(code, out, err) {
      var v = code === 0 ? parse(out) : null
      if (v) { deckRoot.caps = v; deckRoot.remember("caps", v) }
    })
  }
  // Themes come twice: at once without thumbnails, then with them once the
  // small cached copies exist (made at low priority, the first time only).
  function readThemes() {
    themesLoading = true
    themesProc.start([sdvctl, "themes", "--json"], function(code, out) {
      var v = code === 0 ? parse(out) : null
      if (Array.isArray(v)) { deckRoot.themeList = v; deckRoot.remember("themes", v) }
      themesProc.start([sdvctl, "themes", "--json", "--thumbs"], function(code2, out2) {
        var w = code2 === 0 ? parse(out2) : null
        if (Array.isArray(w)) { deckRoot.themeList = w; deckRoot.remember("themes", w) }
        deckRoot.themesLoading = false
      })
    })
  }
  function readDoctor() {
    doctorLoading = true
    doctorProc.start([sdvctl, "doctor", "--json"], function(code, out) {
      var v = parse(out)
      if (v && v.checks) { deckRoot.doctor = v; deckRoot.remember("doctor", v) }
      deckRoot.doctorLoading = false
    })
  }
  function refreshAll() {
    readStatus(); readConfig(); readCaps()
    if (visited[1]) readThemes()
    if (visited[3]) { readDoctor(); readVersion() }
  }

  // ------------------------------------------------------------- updates
  // A thin layer over `sdvctl update`: the deck asks, shows and hands off.
  // Checking, downloading, verifying, installing and rolling back are all
  // sdvctl's; nothing here decides what is safe. Nothing is checked unless
  // the button is pressed. An install runs outside the shell (it may restart
  // it), and reports through update.json, which is watched, not polled.
  readonly property string updatePath: (Quickshell.env("XDG_STATE_HOME") || (home + "/.local/state")) + "/sandevistan/update.json"
  readonly property string updateLogPath: (Quickshell.env("XDG_STATE_HOME") || (home + "/.local/state")) + "/sandevistan/update.log"
  property var versionInfo: (host && host.deckCache.version) || null
  property var updateCheck: (host && host.deckCache.update) || null
  property var updateRun: null
  property bool updateChecking: false
  property bool updateStarting: false
  property string updateError: ""
  DeckProcess { id: versionProc }
  DeckProcess { id: updateCheckProc }
  DeckProcess { id: updateRunProc }
  DeckProcess { id: updateStatusProc }
  function readVersion() {
    versionProc.start([sdvctl, "version", "--json"], function(code, out) {
      var v = code === 0 ? parse(out) : null
      if (v && v.components) { deckRoot.versionInfo = v; deckRoot.remember("version", v) }
    })
  }
  function checkUpdate() {
    updateChecking = true
    updateError = ""
    updateCheckProc.start([sdvctl, "update", "--check", "--json"], function(code, out, err) {
      deckRoot.updateChecking = false
      var v = parse(out)
      if (v && v.error) deckRoot.updateError = String(v.error.message || "the check failed")
      else if (code === 0 && v && v.installed !== undefined) { deckRoot.updateCheck = v; deckRoot.remember("update", v) }
      else deckRoot.updateError = lastLine(err || out) || "the check failed"
    })
  }
  function installUpdate(version) {
    updateStarting = true
    updateRunProc.start([sdvctl, "update", "--yes", "--version", String(version), "--background", "--json"], function(code, out, err) {
      deckRoot.updateStarting = false
      if (code !== 0) deckRoot.toast("bad", lastLine(err || out) || "The update didn't start.")
    })
  }
  function readUpdateStatus() {
    updateStatusProc.start([sdvctl, "update", "--status", "--json"], function(code, out) {
      var v = code === 0 ? parse(out) : null
      deckRoot.updateRun = (v && v.state && v.state !== "none") ? v : null
      if (v && v.state === "done") readVersion()
    })
  }
  function openUpdateLog() {
    Quickshell.execDetached(["omarchy-launch-editor", deckRoot.updateLogPath])
    close()
  }
  // Only this project's release pages open from here.
  function openRelease(url) {
    var u = String(url || "")
    if (/^https:\/\/github\.com\/laszlo-ratesic\/omarchy-sandevistan\/releases(\/tag\/v[0-9]+\.[0-9]+\.[0-9]+)?$/.test(u)) {
      Qt.openUrlExternally(u)
      close()
    }
  }
  FileView {
    path: deckRoot.updatePath
    watchChanges: true
    printErrors: false
    onFileChanged: { reload(); updateDebounce.restart() }
  }
  Timer { id: updateDebounce; interval: 120; onTriggered: deckRoot.readUpdateStatus() }


  // Live: telemetry while the deck is open (faster on OVERVIEW, where it is
  // shown), and the config and state files watched for changes made from the
  // CLI, the daemon or a hotkey.
  Timer {
    interval: deckRoot.tab === 0 ? 2000 : 5000
    repeat: true
    running: deckRoot.shown
    onTriggered: deckRoot.readStatus()
  }
  FileView {
    path: deckRoot.configPath
    watchChanges: true
    printErrors: false
    onFileChanged: { reload(); cfgDebounce.restart() }
  }
  FileView {
    path: deckRoot.statePath
    watchChanges: true
    printErrors: false
    onFileChanged: { reload(); stateDebounce.restart() }
  }
  Timer { id: cfgDebounce; interval: 150; onTriggered: { deckRoot.readConfig(); deckRoot.readStatus() } }
  Timer { id: stateDebounce; interval: 150; onTriggered: deckRoot.readStatus() }
  // When a transition ends, the switch has written its result: read it.
  onTransitioningChanged: if (!transitioning) { readStatus(); readCaps() }

  // ------------------------------------------------------------- commands
  // One sdvctl command at a time, in order. A control shows itself pending
  // until its command has finished, and only then shows the new value: the
  // file it changed is read back, never assumed.
  DeckProcess { id: mutator }
  property var queue: []
  property string busyKey: ""
  property var pendingKeys: ({})
  property var applyDue: ({})

  function isPending(key) { return busyKey === key || pendingKeys[key] === true }
  function mutate(key, args, okText, after) {
    var p = ({}); for (var k in pendingKeys) p[k] = pendingKeys[k]
    p[key] = true; pendingKeys = p
    queue = queue.concat([{ key: key, args: args, ok: okText, after: after }])
    pump()
  }
  function pump() {
    if (mutator.running || queue.length === 0) return
    var job = queue[0]
    queue = queue.slice(1)
    busyKey = job.key
    mutator.start([sdvctl].concat(job.args), function(code, out, err) {
      var p = ({}); for (var k in deckRoot.pendingKeys) if (k !== job.key) p[k] = deckRoot.pendingKeys[k]
      deckRoot.pendingKeys = p
      deckRoot.busyKey = ""
      if (code === 0) {
        if (job.ok) deckRoot.toast("ok", typeof job.ok === "function" ? job.ok(out) : job.ok)
      } else if (code === 75) {
        deckRoot.toast("warn", "A transition is running. Nothing changed; try again in a moment.")
      } else {
        deckRoot.toast("bad", deckRoot.lastLine(err) || deckRoot.lastLine(out) || ("sdvctl exited with " + code))
      }
      if (job.after) job.after(code, out, err)
      deckRoot.readConfig()
      deckRoot.readStatus()
      deckRoot.pump()
    })
  }

  // A setting. Saved at once through `sdvctl config set` (validated, written
  // atomically, comments kept); the active mode picks it up at its next
  // switch, or now with APPLY.
  function setValue(section, key, value) {
    var full = section + "." + key
    var text = typeof value === "boolean" ? (value ? "true" : "false") : String(value)
    mutate(full, ["config", "set", full, "--", text], null, function(code) {
      if (code === 0 && section === deckRoot.mode) {
        var a = ({}); for (var k in deckRoot.applyDue) a[k] = deckRoot.applyDue[k]
        a[section] = true; deckRoot.applyDue = a
      }
    })
  }
  function engage(m) {
    if (switching) return
    mutate("switch", ["set", m], null, function(code, out) {
      if (code === 1) deckRoot.toast("warn", "Switched, with steps that didn't apply. See SYSTEM, or run sdvctl doctor.")
      var a = ({}); for (var k in deckRoot.applyDue) a[k] = deckRoot.applyDue[k]
      a[m] = false; deckRoot.applyDue = a
    })
  }
  function reapply() {
    if (switching) return
    var m = mode
    mutate("switch", ["set", m, "--force"], "Re-applied " + modeName(m) + " with its current settings.", function() {
      var a = ({}); for (var k in deckRoot.applyDue) a[k] = deckRoot.applyDue[k]
      a[m] = false; deckRoot.applyDue = a
    })
  }
  function setAuto(on) {
    mutate("auto", ["auto", on ? "on" : "off"], on ? "AUTO: plugged in → " + modeName("sandevistan") + ", battery → " + modeName("stealth") + "."
                                                   : "MANUAL: the mode stays where you put it.")
  }
  function preview(m) {
    if (switching) return
    mutate("preview", ["preview", m], null)
  }
  function resetSection(section) {
    mutate("reset." + section, ["config", "reset", section], function(out) { return deckRoot.lastLine(out) })
  }
  function copyReport() {
    mutate("report", ["report", "--copy"], "Sanitized report copied: no usernames, hostnames, home paths, addresses or config values.")
  }
  function copyText(text) {
    Quickshell.execDetached(["wl-copy", "--type", "text/plain", "--", text])
    toast("ok", "Copied: " + text)
  }
  function openLog() {
    Quickshell.execDetached(["omarchy-launch-editor", deckRoot.logPath])
    close()
  }

  // ------------------------------------------------------------- toast
  property string toastKind: ""
  property string toastText: ""
  function toast(kind, text) {
    toastKind = kind
    toastText = String(text || "").substring(0, 240)
    toastTimer.restart()
  }
  Timer { id: toastTimer; interval: deckRoot.toastKind === "bad" ? 9000 : 4500; onTriggered: deckRoot.toastText = "" }

  // ------------------------------------------------------------- tabs
  Connections {
    target: deckRoot.host
    function onSectionChanged() { if (deckRoot.host.section >= 0) deckRoot.go(deckRoot.host.section) }
  }
  property int tab: 0
  property var visited: [true, false, false, false]
  readonly property var tabs: ["OVERVIEW", "MODES", "EFFECTS", "SYSTEM"]
  function go(i) {
    if (i < 0 || i > 3) return
    if (!visited[i]) {
      var v = visited.slice(); v[i] = true; visited = v
      if (i === 1 && themeList.length === 0) readThemes()
      else if (i === 1) readThemes()
      if (i === 3) { readDoctor(); readVersion() }
    } else if (i === 3) { readDoctor(); readVersion() }
    tab = i
  }

  // ============================================================= drawing
  Item {
    id: keys
    anchors.fill: parent
    focus: true
    Keys.onPressed: function(e) {
      if (e.key === Qt.Key_Escape) { deckRoot.close(); e.accepted = true; return }
      if (e.key >= Qt.Key_1 && e.key <= Qt.Key_4) { deckRoot.go(e.key - Qt.Key_1); keys.forceActiveFocus(); e.accepted = true; return }
      if ((e.modifiers & Qt.ControlModifier) && e.key === Qt.Key_PageDown) { deckRoot.go((deckRoot.tab + 1) % 4); e.accepted = true; return }
      if ((e.modifiers & Qt.ControlModifier) && e.key === Qt.Key_PageUp) { deckRoot.go((deckRoot.tab + 3) % 4); e.accepted = true; return }
      if ((e.modifiers & Qt.ControlModifier) && e.key === Qt.Key_R) { deckRoot.refreshAll(); e.accepted = true }
    }

    Item {
      id: panel
      width: deckRoot.panelW
      height: parent.height
      x: deckRoot.shown ? 0 : deckRoot.panelW + 24
      opacity: deckRoot.shown ? 1 : 0
      Behavior on x { NumberAnimation { duration: deckRoot.shown ? deckRoot.inMs : deckRoot.outMs; easing.type: Easing.OutCubic } }
      Behavior on opacity { NumberAnimation { duration: deckRoot.shown ? Math.round(deckRoot.inMs * 0.7) : deckRoot.outMs; easing.type: Easing.OutCubic } }

      // Body
      Rectangle {
        id: body
        anchors.fill: parent
        color: pp.bg
        border.width: 1
        border.color: pp.line
      }
      // Left spine: the mode's light, fading out down the panel.
      Rectangle {
        x: 0; y: 0; width: 2; height: parent.height
        gradient: Gradient {
          GradientStop { position: 0.0; color: pp.primary }
          GradientStop { position: 0.45; color: Qt.rgba(pp.primary.r, pp.primary.g, pp.primary.b, 0.35) }
          GradientStop { position: 1.0; color: Qt.rgba(pp.primary.r, pp.primary.g, pp.primary.b, 0.06) }
        }
      }
      // Ruler ticks along the spine.
      Column {
        x: 6; y: 0
        spacing: 0
        Repeater {
          model: Math.floor(panel.height / 16)
          Item {
            width: 8; height: 16
            Rectangle { y: 0; width: index % 5 === 0 ? 7 : 3; height: 1; color: pp.line2; opacity: index % 5 === 0 ? 0.9 : 0.5 }
          }
        }
      }
      // Corner brackets, as in the transition HUD.
      Repeater {
        model: 4
        Item {
          readonly property bool r: index % 2 === 1
          readonly property bool b: index >= 2
          x: r ? panel.width - 18 : 0
          y: b ? panel.height - 18 : 0
          width: 18; height: 18
          Rectangle { x: r ? 4 : 0; y: b ? 16 : 0; width: 14; height: 2; color: pp.primary }
          Rectangle { x: r ? 16 : 0; y: b ? 4 : 0; width: 2; height: 14; color: pp.primary }
        }
      }
      // Serial along the spine.
      DeckText {
        pal: pp
        text: "SDV-CD // " + (deckRoot.caps ? deckRoot.caps.version : "0.2.0") + " // " + (pp.hot ? "神経加速" : "光学迷彩")
        rotation: -90
        transformOrigin: Item.TopLeft
        x: 16; y: panel.height - 30
        color: pp.dim; opacity: 0.55
        font.pixelSize: 9; font.letterSpacing: 3
      }

      // ------------------------------------------------------- content
      Item {
        id: content
        anchors.fill: parent
        anchors.leftMargin: 34
        anchors.rightMargin: 24
        anchors.topMargin: 18
        anchors.bottomMargin: 14

        DeckHero { id: hero; deck: deckRoot; pal: pp; width: parent.width }

        // Tabs
        Row {
          id: tabRow
          anchors.top: hero.bottom
          anchors.topMargin: 16
          width: parent.width
          Repeater {
            model: deckRoot.tabs
            Item {
              id: tabItem
              required property string modelData
              required property int index
              readonly property bool current: deckRoot.tab === index
              width: tabRow.width / 4
              height: 36
              activeFocusOnTab: true
              Accessible.role: Accessible.PageTab
              Accessible.name: modelData
              Keys.onSpacePressed: deckRoot.go(index)
              Keys.onReturnPressed: deckRoot.go(index)
              Column {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                spacing: 2
                DeckText { pal: pp; text: "0" + (tabItem.index + 1); color: tabItem.current ? pp.primary : pp.dim; font.pixelSize: 9; font.bold: true }
                DeckText {
                  pal: pp; caps: true; text: tabItem.modelData
                  color: tabItem.current ? pp.ink : (tabArea.containsMouse ? pp.text : pp.dim)
                  font.pixelSize: 11; font.bold: tabItem.current; font.letterSpacing: 2.4
                }
              }
              Rectangle {
                anchors.bottom: parent.bottom
                width: parent.width - 6; height: tabItem.current ? 2 : 1
                color: tabItem.current ? pp.primary : pp.line2
              }
              MouseArea { id: tabArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: deckRoot.go(tabItem.index) }
              DeckFocus { pal: pp }
            }
          }
        }

        // Sections: each is built the first time it is visited.
        Item {
          id: pages
          anchors.top: tabRow.bottom
          anchors.topMargin: 14
          anchors.bottom: footer.top
          anchors.bottomMargin: 8
          width: parent.width
          clip: true
          Loader { anchors.fill: parent; active: deckRoot.visited[0]; visible: deckRoot.tab === 0; sourceComponent: Component { DeckOverview { deck: deckRoot; pal: pp } } }
          Loader { anchors.fill: parent; active: deckRoot.visited[1]; visible: deckRoot.tab === 1; sourceComponent: Component { DeckModes { deck: deckRoot; pal: pp } } }
          Loader { anchors.fill: parent; active: deckRoot.visited[2]; visible: deckRoot.tab === 2; sourceComponent: Component { DeckEffects { deck: deckRoot; pal: pp } } }
          Loader { anchors.fill: parent; active: deckRoot.visited[3]; visible: deckRoot.tab === 3; sourceComponent: Component { DeckSystem { deck: deckRoot; pal: pp } } }
        }

        // Footer: the toast, else the key hints.
        Item {
          id: footer
          anchors.bottom: parent.bottom
          width: parent.width
          height: Math.max(26, toastLine.implicitHeight + 10)
          Rectangle { width: parent.width; height: 1; color: pp.line }
          Row {
            visible: deckRoot.toastText === ""
            anchors.verticalCenter: parent.verticalCenter
            anchors.verticalCenterOffset: 2
            spacing: 14
            Repeater {
              model: [["ESC", "close"], ["1–4", "sections"], ["TAB", "move"], ["SPACE", "select"]]
              Row {
                spacing: 5
                DeckText { pal: pp; text: modelData[0]; color: pp.secondary; font.pixelSize: 9; font.bold: true }
                DeckText { pal: pp; text: modelData[1]; color: pp.dim; font.pixelSize: 9 }
              }
            }
          }
          Row {
            visible: deckRoot.toastText !== ""
            anchors.verticalCenter: parent.verticalCenter
            anchors.verticalCenterOffset: 2
            width: parent.width
            spacing: 8
            DeckText {
              pal: pp
              text: deckRoot.toastKind === "ok" ? "✓" : (deckRoot.toastKind === "warn" ? "!" : "✕")
              color: deckRoot.toastKind === "ok" ? pp.ok : (deckRoot.toastKind === "warn" ? pp.warn : pp.bad)
              font.bold: true; font.pixelSize: 11
            }
            DeckText {
              id: toastLine
              pal: pp
              width: parent.width - 20
              text: deckRoot.toastText
              color: pp.ink
              font.pixelSize: 11
              wrapMode: Text.WordWrap
              maximumLineCount: 3
              elide: Text.ElideRight
            }
          }
        }
      }
      // Clicks inside the deck stay in the deckRoot.
      MouseArea { anchors.fill: parent; z: -1; onClicked: keys.forceActiveFocus() }
    }
  }
}
