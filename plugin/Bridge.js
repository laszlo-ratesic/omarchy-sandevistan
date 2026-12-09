// Shared between Service.qml and BarWidget.qml. `.pragma library` makes this
// one instance per QML engine, so the bar widget reaches the service that
// hosts CONTROL DECK without an IPC round trip. The service publishes a
// small facade (open/close/toggle), never itself.
.pragma library

var api = null

function publish(value) { api = value || null }
function unpublish(value) { if (api === value) api = null }
function current() { return api }
