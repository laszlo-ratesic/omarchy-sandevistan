import QtQuick
import Quickshell
import qs.Commons
import "Bridge.js" as Bridge

// CONTROL DECK's entry point (the plugin's "overlay"). The shell keeps this
// stand-in loaded; the deck itself is built only when summoned and destroyed
// once it has slid away, so a closed deck runs nothing: no window, no
// timers, no polling. deckCache keeps the last data the deck read, so a
// reopen draws at once and then refreshes.
//
// Reached three ways, all ending in open()/close()/toggle():
//   omarchy-shell sandevistan-deck open|close|toggle|status   (sdvctl panel)
//   omarchy-shell shell toggle sandevistan.core                 (the shell's own)
//   the bar widget, through Bridge.js
Item {
  id: deckHost

  property string omarchyPath: ""
  property var shell: null
  property var manifest: null
  property var service: null       // the plugin's transition service

  property bool wanted: false
  property bool built: false
  property string screenName: ""
  property var deckCache: ({})
  // A section to land on: overview | modes | effects | system.
  property int section: 0
  readonly property var sections: ["overview", "modes", "effects", "system"]
  function show(name) {
    var i = deckHost.sections.indexOf(String(name))
    if (i === -1) return "error: unknown section " + name
    deckHost.section = -1
    deckHost.section = i
    return deckHost.request("open")
  }
  readonly property bool opened: wanted

  function open(payloadJson) { return deckHost.request("open") }
  function close() { return deckHost.request("close") }
  function toggle() { return deckHost.request("toggle") }
  function request(action) {
    if (action === "status") return deckHost.wanted ? "open" : "closed"
    if (action !== "open" && action !== "close" && action !== "toggle") return "error: unknown action " + action
    var want = action === "toggle" ? !deckHost.wanted : action === "open"
    if (want && !deckHost.wanted) deckHost.screenName = focusedScreen.name
    deckHost.wanted = want
    if (want) deckHost.built = true
    return want ? "open" : "closed"
  }
  // The deck calls this once its exit animation has finished.
  function closed() { if (!deckHost.wanted) deckHost.built = false }

  FocusedScreen { id: focusedScreen }

  readonly property var api: ({
    open: function() { return deckHost.request("open") },
    close: function() { return deckHost.request("close") },
    toggle: function() { return deckHost.request("toggle") }
  })
  Component.onCompleted: Bridge.publish(deckHost.api)
  Component.onDestruction: Bridge.unpublish(deckHost.api)

  LazyLoader {
    active: deckHost.built
    Deck { host: deckHost; screenName: deckHost.screenName }
  }

  ShellIpc {
    target: "sandevistan-deck"
    function open(): string { return deckHost.request("open") }
    function close(): string { return deckHost.request("close") }
    function toggle(): string { return deckHost.request("toggle") }
    function status(): string { return deckHost.request("status") }
    function show(section: string): string { return deckHost.show(section) }
  }
}
