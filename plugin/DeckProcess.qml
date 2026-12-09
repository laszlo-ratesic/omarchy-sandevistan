import QtQuick
import Quickshell.Io

// One sdvctl run: argv only (never a shell), stdout/stderr collected, then
// handler(code, out, err). start() refuses while a run is in flight.
Process {
  id: p
  property var handler: null
  stdout: StdioCollector { id: out; waitForEnd: true }
  stderr: StdioCollector { id: err; waitForEnd: true }
  onExited: function(code, status) {
    var h = p.handler
    p.handler = null
    if (h) h(code, String(out.text || ""), String(err.text || ""))
  }
  function start(cmd, h) {
    if (running) return false
    command = cmd
    handler = h
    running = true
    return true
  }
}
