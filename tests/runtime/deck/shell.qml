import QtQuick
import Quickshell
import "plugin"

// Runtime harness for tests/deck-focus-grab.sh (issue #1). Builds CONTROL DECK
// the way DeckHost's LazyLoader does, with a stub host, and checks two things:
//   1. after it opens, the deck stays open;
//   2. closed and reopened 30 ms later, while it is still sliding away (so its
//      window is still mapped), it stays open again.
// Nothing here sends input, so any close the deck asks for itself is a failure.
ShellRoot {
  QtObject {
    id: stubHost
    property bool wanted: true
    property int section: 0
    property var deckCache: ({})
    property var service: null
    property string phase: "open"
    property double since: 0
    function request(action) {
      if (action === "close" && wanted) {
        wanted = false
        console.warn("SDV-TEST: RESULT self-closed in phase '" + phase + "' "
          + (since ? Date.now() - since : -1) + " ms after it opened")
        Qt.quit()
      }
      return wanted ? "open" : "closed"
    }
    function closed() {}
  }
  Deck {
    id: deck
    host: stubHost
    // The script names the headless output shaped like the reporter's panel.
    screenName: Quickshell.env("SDV_TEST_SCREEN") || (Quickshell.screens.length ? Quickshell.screens[0].name : "")
    Component.onCompleted: console.warn("SDV-TEST: deck built on " + (screen ? screen.name : "no screen")
      + " " + screenW + "x" + screenH + " panelW " + panelW)
    onEnteredChanged: if (entered) { stubHost.since = Date.now(); openHold.start() }
  }
  Timer {
    id: openHold
    interval: 2000
    onTriggered: {
      console.warn("SDV-TEST: phase 'open' stayed open 2000 ms")
      stubHost.phase = "reopen during exit"
      stubHost.wanted = false        // closed by its owner, as Esc or sdvctl would
      reopen.start()
    }
  }
  Timer {
    id: reopen
    interval: 30                     // well inside the exit animation: still mapped
    onTriggered: { stubHost.since = Date.now(); stubHost.wanted = true; reopenHold.start() }
  }
  Timer {
    id: reopenHold
    interval: 1500
    onTriggered: {
      console.warn("SDV-TEST: phase 'reopen during exit' stayed open 1500 ms")
      console.warn("SDV-TEST: RESULT stayed open in every phase")
      Qt.quit()
    }
  }
  Timer { interval: 20000; running: true; onTriggered: { console.warn("SDV-TEST: RESULT never entered"); Qt.quit() } }
}
