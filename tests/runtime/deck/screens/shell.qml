import QtQuick
import Quickshell
import "plugin"

// Screenshot harness for tools/deck-screenshots.sh: CONTROL DECK on SYSTEM,
// scrolled to SOFTWARE, in one update state (SDV_SHOT). Fixtures only.
ShellRoot {
  QtObject {
    id: stubHost
    property bool wanted: true
    property int section: 3
    property var deckCache: ({})
    property var service: null
    function request(action) { return wanted ? "open" : "closed" }
    function closed() {}
  }
  function find(item, name) {
    if (!item) return null
    if (item.objectName === name) return item
    var kids = item.children || []
    for (var i = 0; i < kids.length; i++) { var f = find(kids[i], name); if (f) return f }
    var data = item.contentItem ? [item.contentItem] : []
    for (var j = 0; j < data.length; j++) { var g = find(data[j], name); if (g) return g }
    return null
  }
  Deck {
    id: deck
    host: stubHost
    screenName: Quickshell.env("SDV_TEST_SCREEN") || ""
    onEnteredChanged: if (entered) arrange.start()
  }
  Timer {
    id: arrange
    interval: 1500
    onTriggered: {
      var root = deck.contentItem || deck
      var up = find(root, "deckUpdate"), sys = find(root, "deckSystem")
      if (Quickshell.env("SDV_SHOT") === "available") {
        deck.checkUpdate()
      }
      if (Quickshell.env("SDV_SHOT") === "confirm") { deck.checkUpdate(); confirmLater.start() }
      if (Quickshell.env("SDV_SHOT") === "checkfailed") deck.checkUpdate()
      if (sys && up) sys.contentY = Math.max(0, up.y - 8)
      console.warn("SDV-SHOT: arranged " + (up ? "update" : "NO-UPDATE") + " " + (sys ? "system" : "NO-SYSTEM"))
      shoot.start()
    }
  }
  Timer {
    id: confirmLater; interval: 600
    onTriggered: {
      var root = deck.contentItem || deck
      var up = find(root, "deckUpdate"), sys = find(root, "deckSystem")
      if (up) up.confirming = true
      if (up && sys) Qt.callLater(function() { sys.contentY = Math.max(0, up.y + up.implicitHeight - sys.height - 60) })
    }
  }
  Timer { id: shoot; interval: 2200; onTriggered: { console.warn("SDV-SHOT: ready"); done.start() } }
  Timer { id: done; interval: 2500; onTriggered: Qt.quit() }
}
