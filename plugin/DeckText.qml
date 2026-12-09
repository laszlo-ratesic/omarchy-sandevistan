import QtQuick

// Every string in CONTROL DECK goes through this: plain text only, so a theme
// name or a log line shaped like markup is shown, never interpreted.
Text {
  property var pal: null
  property bool caps: false
  textFormat: Text.PlainText
  color: pal ? pal.text : "#d4dbe8"
  font.family: pal ? pal.font : "JetBrainsMono Nerd Font"
  font.pixelSize: 12
  font.letterSpacing: caps ? 2 : 0
  font.capitalization: caps ? Font.AllUppercase : Font.MixedCase
  renderType: Text.NativeRendering
}
