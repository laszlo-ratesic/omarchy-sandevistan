import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons

// SANDEVISTAN // transition service.
//
// Purely visual: sdvctl owns the machine. It calls begin(), waits for phase()
// to read "covered", reconfigures the system underneath the cover, then calls
// reveal() with what it measured afterwards. The overlay windows exist only
// while a transition runs, so an idle service costs nothing.
//
// Every phase has a failsafe, so a caller that dies can never leave the screen
// covered: capture gives up after 450ms, a cover held longer than holdLimit
// reveals by itself, and abort() drops everything at once.
Item {
  id: root

  property var shell: null
  property var manifest: null

  // idle | capturing | charging | covering | covered | revealing
  property string phase: "idle"
  property string mode: ""
  property var before: ({})
  property var after: ({})
  property bool revealQueued: false
  property bool active: false
  property int captureCount: 0
  property int screenCount: Quickshell.screens.length

  property real prog: 0
  property real cover: 0
  property real reveal: 0
  property real time: 0
  property double startedAt: 0
  property double coveredAt: 0

  readonly property bool sandevistan: mode === "sandevistan"
  // general.speed: 0.5 (slower) – 2.0 (faster). Reduced motion keeps it brief.
  readonly property real speed: {
    var s = Number(before.speed)
    return (s >= 0.5 && s <= 2.0) ? s : 1.0
  }
  readonly property bool reduced: before.reduced === true
  // The HUD goes on the screen sdvctl named (internal panel, else the focused
  // monitor), or the first screen if that name isn't one of ours.
  readonly property string hudScreen: {
    var want = String(before.monitor || "")
    var screens = Quickshell.screens
    for (let i = 0; i < screens.length; i++) if (screens[i].name === want) return want
    return screens.length > 0 ? screens[0].name : ""
  }
  readonly property int chargeMs: Math.round((reduced ? 260 : (sandevistan ? 640 : 900)) / speed)
  readonly property int coverMs: Math.round((reduced ? 120 : (sandevistan ? 260 : 300)) / speed)
  readonly property int revealMs: Math.round((reduced ? 320 : (sandevistan ? 760 : 820)) / speed)
  readonly property int minHoldMs: 260
  // Longer than the slowest step sdvctl runs under the cover (theme: 12 s).
  readonly property int holdLimitMs: 16000

  readonly property string pluginDir: {
    var u = Qt.resolvedUrl(".").toString()
    return u.indexOf("file://") === 0 ? decodeURIComponent(u.substring(7)) : u
  }

  function parse(payload) {
    try { const v = JSON.parse(payload || "{}"); return (v && typeof v === "object") ? v : ({}) }
    catch (e) { return ({}) }
  }

  function play(name) {
    var s = before.sound
    if (!s || s.enabled !== true) return
    var vol = Number(s.volume)
    if (!(vol >= 0 && vol <= 1.5)) vol = 0.6
    var file = pluginDir + "/sounds/" + name + ".wav"
    // pw-play (PipeWire), else paplay; silently nothing without either.
    Quickshell.execDetached(["sh", "-c",
      'if command -v pw-play >/dev/null; then exec pw-play --volume "$1" "$2"; ' +
      'elif command -v paplay >/dev/null; then exec paplay "$2"; fi', "sh", String(vol), file])
  }

  function start(newMode, payload) {
    if (newMode !== "sandevistan" && newMode !== "stealth") return "error: unknown mode"
    if (active) finish()
    mode = newMode
    before = parse(payload)
    after = ({})
    revealQueued = false
    prog = 0; cover = 0; reveal = 0; time = 0
    captureCount = 0
    startedAt = Date.now()
    phase = "capturing"
    active = true
    captureTimeout.restart()
    holdFailsafe.restart()
    return "ok"
  }

  function screenCaptured() {
    captureCount++
    if (phase === "capturing" && captureCount >= screenCount) beginCharge()
  }

  function beginCharge() {
    if (phase !== "capturing") return
    captureTimeout.stop()
    phase = "charging"
    play(mode + "-engage")
    chargeAnim.duration = chargeMs
    chargeAnim.easing.type = (sandevistan && !reduced) ? Easing.InQuad : Easing.InOutSine
    chargeAnim.restart()
  }

  function beginCover() {
    phase = "covering"
    coverAnim.duration = coverMs
    coverAnim.restart()
  }

  function covered() {
    phase = "covered"
    coveredAt = Date.now()
    if (revealQueued) holdThenReveal()
  }

  function holdThenReveal() {
    var waited = Date.now() - coveredAt
    if (waited >= minHoldMs) { beginReveal(); return }
    minHold.interval = minHoldMs - waited
    minHold.restart()
  }

  function requestReveal(payload) {
    if (!active) return
    after = parse(payload)
    revealQueued = true
    if (phase === "covered") holdThenReveal()
  }

  function beginReveal() {
    if (!active || phase === "revealing") return
    chargeAnim.stop(); coverAnim.stop()
    prog = 1; cover = 1
    phase = "revealing"
    play(mode + "-reveal")
    revealAnim.duration = revealMs
    revealAnim.restart()
  }

  function finish() {
    chargeAnim.stop(); coverAnim.stop(); revealAnim.stop()
    captureTimeout.stop(); holdFailsafe.stop(); minHold.stop()
    active = false
    phase = "idle"
  }

  NumberAnimation {
    id: chargeAnim
    target: root; property: "prog"; from: 0; to: 1
    onFinished: if (root.phase === "charging") root.beginCover()
  }
  NumberAnimation {
    id: coverAnim
    target: root; property: "cover"; from: 0; to: 1
    easing.type: Easing.InCubic
    onFinished: if (root.phase === "covering") root.covered()
  }
  NumberAnimation {
    id: revealAnim
    target: root; property: "reveal"; from: 0; to: 1
    onFinished: root.finish()
  }

  // A screen that never delivers its still doesn't hold the rest back.
  Timer { id: captureTimeout; interval: 450; onTriggered: root.beginCharge() }
  // Let the cover be read for a beat even when the work was instant.
  Timer { id: minHold; onTriggered: root.beginReveal() }
  // A caller that died mid-transition can't strand the screen.
  Timer {
    id: holdFailsafe
    interval: root.holdLimitMs
    onTriggered: if (root.active) root.beginReveal()
  }

  FrameAnimation {
    running: root.active
    onTriggered: root.time = (Date.now() - root.startedAt) / 1000
  }

  LazyLoader {
    active: root.active
    Variants {
      model: Quickshell.screens
      Overlay {
        required property var modelData
        screen: modelData
        service: root
        showHud: modelData.name === root.hudScreen
      }
    }
  }

  ShellIpc {
    target: "sandevistan"

    function begin(mode: string, payload: string): string { return root.start(mode, payload) }
    function reveal(payload: string): void { root.requestReveal(payload) }
    function abort(): void { root.finish() }
    function phase(): string { return root.phase }
  }
}
