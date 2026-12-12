import QtQuick
import Quickshell
import Quickshell.Io
import "plugin"

// Harness for tests/deck-update-handoff.sh: the INSTALLED plugin's CONTROL DECK
// (./plugin links to the sandbox install, so a restart loads what the update
// installed), hosted the way DeckHost hosts it, plus a stand-in for the Omarchy
// shell's IPC socket so `sdvctl` can find, reopen and query the deck exactly as
// it does in a real session. It sends no input; the test drives the deck's own
// update functions through the "sdv-test" target.
ShellRoot {
  id: root
  QtObject {
    id: stubHost
    property bool wanted: Quickshell.env("SDV_TEST_OPEN") === "1"
    property bool built: wanted
    property int section: 3
    property var deckCache: ({})
    property var service: null
    readonly property var sections: ["overview", "modes", "effects", "system"]
    function request(action) {
      if (action === "status") return wanted ? "open" : "closed"
      var want = action === "toggle" ? !wanted : action === "open"
      wanted = want
      if (want) built = true
      console.warn("SDV-TEST: deck " + (want ? "open" : "closed"))
      return want ? "open" : "closed"
    }
    function show(name) {
      var i = sections.indexOf(String(name))
      if (i === -1) return "error: unknown section " + name
      section = -1
      section = i
      return request("open")
    }
    function closed() { if (!wanted) built = false }
  }
  LazyLoader {
    id: loader
    active: stubHost.built
    Deck { host: stubHost; screenName: Quickshell.env("SDV_TEST_SCREEN") || "" }
  }
  function find(item, name) {
    if (!item) return null
    if (item.objectName === name) return item
    var kids = item.children || []
    for (var i = 0; i < kids.length; i++) { var f = find(kids[i], name); if (f) return f }
    if (item.contentItem) { var g = find(item.contentItem, name); if (g) return g }
    return null
  }
  function handle(f) {
    var target = f[0], method = f[1], arg = f.length > 2 ? f[2] : ""
    var d = loader.item
    if (target === "sandevistan-deck") {
      if (method === "show") return stubHost.show(arg)
      return stubHost.request(method)
    }
    if (target !== "sdv-test") return null
    if (method === "state") return JSON.stringify({
      open: stubHost.wanted, built: !!d, shown: d ? d.shown : false,
      screen: d && d.screen ? d.screen.name : "", width: d ? d.width : 0,
      check: d && d.updateCheck ? { installed: d.updateCheck.installed, latest: d.updateCheck.latest, available: d.updateCheck.available } : null,
      checking: d ? d.updateChecking : false, error: d ? d.updateError : "",
      run: d && d.updateRun ? { state: d.updateRun.state, to: d.updateRun.to, message: d.updateRun.message } : null,
      program: d && d.versionInfo && d.versionInfo.components ? d.versionInfo.components.program : null,
      caps: d && d.caps ? d.caps.version : null
    })
    if (!d) return "error: deck not built"
    if (method === "check") { d.checkUpdate(); return "checking" }
    if (method === "install") {
      if (!d.updateCheck || !d.updateCheck.available) return "error: nothing to install"
      d.installUpdate(d.updateCheck.latest)
      return "installing " + d.updateCheck.latest
    }
    if (method === "reveal") {
      var c = d.contentItem || d, up = find(c, "deckUpdate"), sys = find(c, "deckSystem")
      if (up && sys) sys.contentY = Math.max(0, up.y - 8)
      return up && sys ? "revealed" : "error: SOFTWARE not found"
    }
    return "error: unknown method " + method
  }
  SocketServer {
    active: true
    path: Quickshell.env("SDV_TEST_IPC")
    handler: Component {
      Socket {
        id: conn
        parser: SplitParser {
          splitMarker: "\x1e"
          onRead: data => {
            var r = root.handle(String(data).split("\x1f"))
            conn.write(r === null ? "SKIP\x1e" : "OK\x1f" + r + "\x1e")
            conn.flush()
          }
        }
      }
    }
  }
  Component.onCompleted: console.warn("SDV-TEST: harness up, deck " + (stubHost.wanted ? "open" : "closed"))
}
