import QtQuick

// One installed Omarchy theme: its wallpaper (a small cached thumbnail,
// decoded off the UI thread at card size), its palette, and tags. `leave`
// is the "don't change the theme" card. Nothing here reads or writes a theme
// beyond showing its files.
Rectangle {
  id: card
  property var pal: null
  property var deck: null
  property var theme: null
  property bool leave: false
  property bool missing: false
  property string missingName: ""
  property bool selected: false
  property bool pending: false
  property bool interactive: true
  signal chosen()

  readonly property var p: theme && theme.palette ? theme.palette : ({})
  readonly property var swatches: {
    var keys = ["background", "foreground", "accent", "red", "yellow", "green", "cyan", "blue", "magenta"]
    var out = []
    for (var i = 0; i < keys.length; i++) if (p[keys[i]]) out.push(p[keys[i]])
    return out
  }
  readonly property string src: theme ? (theme.thumb || theme.image || "") : ""
  readonly property string title: leave ? "Leave unchanged" : (missing ? missingName : (theme ? theme.title : "—"))

  implicitHeight: art.height + info.implicitHeight + 16
  color: selected ? deck.rgba(pal.primary, 0.12) : (area.containsMouse && interactive ? pal.raised : pal.surface)
  border.width: selected ? 2 : 1
  border.color: selected ? pal.primary : (area.containsMouse && interactive ? pal.line2 : pal.line)
  activeFocusOnTab: interactive
  Accessible.role: Accessible.RadioButton
  Accessible.name: "Theme " + title + (theme && theme.bundled ? ", SANDEVISTAN signature" : "") + (selected ? ", selected" : "")
  Accessible.checkable: true
  Accessible.checked: selected
  Keys.onSpacePressed: if (interactive && !selected && !pending) card.chosen()
  Keys.onReturnPressed: if (interactive && !selected && !pending) card.chosen()

  Item {
    id: art
    x: 4; y: 4
    width: parent.width - 8
    height: Math.round(width * 9 / 16)
    clip: true
    // Fallback: the theme's own colors, or a hatched field.
    Rectangle {
      anchors.fill: parent
      color: card.p.background || card.pal.bg
      gradient: card.p.accent ? grad : null
      Gradient {
        id: grad
        orientation: Gradient.Horizontal
        GradientStop { position: 0; color: card.p.background || "#000000" }
        GradientStop { position: 1; color: card.p.accent || "#222222" }
      }
    }
    Image {
      id: img
      anchors.fill: parent
      visible: status === Image.Ready
      source: card.src ? "file://" + card.src.split("/").map(encodeURIComponent).join("/") : ""
      sourceSize.width: 384
      asynchronous: true
      cache: true
      fillMode: Image.PreserveAspectCrop
      smooth: true
    }
    // Leave-unchanged card: crossed frame.
    Canvas {
      visible: card.leave
      anchors.fill: parent
      onPaint: {
        var c = getContext("2d"); c.reset()
        c.strokeStyle = String(card.pal.line2); c.lineWidth = 1
        c.beginPath(); c.moveTo(0, 0); c.lineTo(width, height); c.moveTo(width, 0); c.lineTo(0, height); c.stroke()
      }
    }
    DeckText {
      anchors.centerIn: parent
      visible: card.leave || card.missing || (!card.leave && img.status !== Image.Ready && card.theme && (card.theme.video_only || !card.src))
      pal: card.pal
      text: card.leave ? "∅  CURRENT THEME STAYS" : (card.missing ? "NOT INSTALLED" : (card.theme && card.theme.video_only ? "VIDEO WALLPAPER" : "NO PREVIEW"))
      color: card.pal.ink
      style: Text.Outline; styleColor: card.pal.bg
      font.pixelSize: 9; font.bold: true; font.letterSpacing: 1.5
    }
    // Tags
    Row {
      x: 6; y: 6
      spacing: 4
      Repeater {
        model: {
          var t = []
          if (card.theme && card.theme.bundled) t.push(card.theme.bundled === "stealth" ? "STEALTH SIGNATURE" : "SANDEVISTAN SIGNATURE")
          if (card.theme && card.theme.current) t.push("ON SCREEN")
          return t
        }
        Rectangle {
          height: 15; width: tag.implicitWidth + 10
          color: Qt.rgba(0, 0, 0, 0.72)
          border.width: 1; border.color: card.pal.primary
          DeckText { id: tag; anchors.centerIn: parent; pal: card.pal; text: modelData; color: card.pal.ink; font.pixelSize: 8; font.bold: true; font.letterSpacing: 1 }
        }
      }
    }
  }

  Column {
    id: info
    anchors.top: art.bottom
    anchors.topMargin: 6
    x: 6
    width: parent.width - 12
    spacing: 5
    Row {
      spacing: 1
      visible: card.swatches.length > 0
      Repeater {
        model: card.swatches
        Rectangle { width: Math.min(16, (info.width - 8) / 9); height: 5; color: modelData }
      }
    }
    Row {
      width: parent.width
      spacing: 6
      DeckText {
        pal: card.pal
        visible: card.selected
        text: "■"; color: card.pal.primary; font.pixelSize: 9
        anchors.verticalCenter: parent.verticalCenter
      }
      DeckText {
        pal: card.pal
        width: parent.width - (card.selected ? 16 : 0)
        elide: Text.ElideRight
        text: card.pending && card.selected ? "saving…" : card.title
        color: card.selected ? card.pal.ink : card.pal.text
        font.pixelSize: 11; font.bold: card.selected
      }
    }
    DeckText {
      pal: card.pal
      visible: !!card.theme && card.theme.name !== card.title.toLowerCase().replace(/ /g, "-")
      width: parent.width; elide: Text.ElideRight
      text: card.theme ? card.theme.name + " · " + card.theme.source : ""
      color: card.pal.dim; font.pixelSize: 9
    }
  }

  MouseArea {
    id: area
    anchors.fill: parent
    hoverEnabled: card.interactive
    enabled: card.interactive && !card.pending
    cursorShape: card.interactive ? Qt.PointingHandCursor : Qt.ArrowCursor
    onClicked: if (!card.selected) card.chosen()
  }
  DeckFocus { pal: card.pal }
}
