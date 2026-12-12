import QtQuick

// The top of the deck: which personality is running, and what it is doing.
// SANDEVISTAN: chromatic split on the name, a sweep across the output gauge.
// STEALTH: thin type, one cold color, nothing moves.
Item {
  id: hero
  property var deck: null
  property var pal: null
  implicitHeight: col.implicitHeight

  readonly property var panel: deck.tele.panel || null
  readonly property var rates: {
    var c = deck.caps
    if (!c || !c.displays) return []
    for (var i = 0; i < c.displays.length; i++) if (c.displays[i].managed) return c.displays[i].rates
    return c.displays.length ? c.displays[0].rates : []
  }
  readonly property real maxHz: rates.length ? rates[rates.length - 1] : (panel ? panel.hz : 60)
  readonly property real hz: panel ? Number(panel.hz) : 0
  readonly property bool animated: hero.pal.hot && !hero.pal.calm && hero.deck.shown

  Column {
    id: col
    width: parent.width
    spacing: 0

    // Top strip
    Item {
      width: parent.width
      height: 16
      Row {
        spacing: 8
        anchors.verticalCenter: parent.verticalCenter
        Rectangle {
          width: 6; height: 6; anchors.verticalCenter: parent.verticalCenter
          color: hero.deck.switching ? hero.pal.warn : hero.pal.primary
          SequentialAnimation on opacity {
            running: hero.deck.switching && !hero.pal.calm
            loops: Animation.Infinite
            NumberAnimation { to: 0.2; duration: 280 }
            NumberAnimation { to: 1; duration: 280 }
          }
        }
        DeckText {
          pal: hero.pal; text: "SANDEVISTAN // CONTROL DECK"
          color: hero.pal.dim; font.pixelSize: 10; font.letterSpacing: 3; font.bold: true
        }
      }
      Row {
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        spacing: 10
        DeckText { pal: hero.pal; text: "v" + (hero.deck.caps ? hero.deck.caps.version : "0.2.0"); color: hero.pal.dim; font.pixelSize: 10 }
        Rectangle {
          id: closeBtn
          width: 22; height: 16
          color: closeArea.containsMouse ? hero.pal.raised : "transparent"
          border.width: 1; border.color: closeArea.containsMouse ? hero.pal.primary : hero.pal.line2
          activeFocusOnTab: true
          Accessible.role: Accessible.Button
          Accessible.name: "Close CONTROL DECK"
          Keys.onSpacePressed: hero.deck.close()
          Keys.onReturnPressed: hero.deck.close()
          DeckText { anchors.centerIn: parent; pal: hero.pal; text: "✕"; color: hero.pal.text; font.pixelSize: 9 }
          MouseArea { id: closeArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: hero.deck.close() }
          DeckFocus { pal: hero.pal }
        }
      }
    }

    Item { width: 1; height: 14 }

    // Mode name
    Item {
      id: nameBox
      width: parent.width
      height: nameText.implicitHeight
      readonly property string label: hero.deck.modeName(hero.deck.mode)
      Repeater {
        model: hero.pal.hot && !hero.pal.calm ? [{ c: hero.pal.secondary, dx: -2 }, { c: hero.pal.tertiary, dx: 2 }] : []
        DeckText {
          pal: hero.pal
          x: modelData.dx
          text: nameBox.label
          color: modelData.c
          opacity: 0.55
          font: nameText.font
        }
      }
      DeckText {
        id: nameText
        pal: hero.pal
        text: nameBox.label
        color: hero.pal.hot ? hero.pal.ink : hero.pal.primary
        font.pixelSize: Math.min(40, Math.max(26, hero.width / 13))
        font.bold: hero.pal.hot
        font.weight: hero.pal.hot ? Font.Black : Font.Light
        font.letterSpacing: hero.pal.hot ? 5 : 9
        width: parent.width
        elide: Text.ElideRight
      }
    }

    Item { width: 1; height: 4 }
    DeckText {
      pal: hero.pal
      width: parent.width
      elide: Text.ElideRight
      text: hero.deck.cfgValues ? String(hero.deck.cfgValues[hero.deck.mode].tagline) : ""
      visible: text !== ""
      color: hero.pal.hot ? hero.pal.secondary : hero.pal.text
      opacity: hero.pal.hot ? 1 : 0.8
      font.pixelSize: 11; font.letterSpacing: 3
    }

    Item { width: 1; height: 14 }

    // Output gauge: refresh rate against the panel's fastest.
    Item {
      width: parent.width
      height: 22
      DeckText {
        id: gaugeLabel
        pal: hero.pal
        anchors.verticalCenter: blocks.verticalCenter
        text: "OUTPUT"
        color: hero.pal.dim; font.pixelSize: 9; font.letterSpacing: 2; font.bold: true
      }
      Row {
        id: blocks
        anchors.left: gaugeLabel.right
        anchors.leftMargin: 10
        anchors.right: gaugeValue.left
        anchors.rightMargin: 10
        anchors.verticalCenter: parent.verticalCenter
        spacing: 2
        readonly property int count: 28
        readonly property int lit: hero.maxHz > 0 && hero.hz > 0 ? Math.max(1, Math.round(count * hero.hz / hero.maxHz)) : 0
        Repeater {
          model: blocks.count
          Rectangle {
            width: (blocks.width - (blocks.count - 1) * 2) / blocks.count
            height: index < blocks.lit ? 10 : 6
            anchors.verticalCenter: parent ? parent.verticalCenter : undefined
            color: index < blocks.lit ? hero.pal.primary : hero.pal.line2
            opacity: index < blocks.lit ? (0.45 + 0.55 * index / blocks.count) : 0.6
          }
        }
      }
      Rectangle {
        id: sweep
        visible: hero.animated
        property real run: -22
        x: blocks.x + run
        width: 22; height: 12
        y: blocks.y + (blocks.height - height) / 2
        gradient: Gradient {
          orientation: Gradient.Horizontal
          GradientStop { position: 0; color: "transparent" }
          GradientStop { position: 0.5; color: Qt.rgba(1, 1, 1, 0.6) }
          GradientStop { position: 1; color: "transparent" }
        }
        SequentialAnimation on run {
          running: sweep.visible
          loops: Animation.Infinite
          NumberAnimation { from: -22; to: blocks.width * blocks.lit / blocks.count - 11; duration: 900; easing.type: Easing.OutCubic }
          PauseAnimation { duration: 2600 }
        }
      }
      DeckText {
        id: gaugeValue
        pal: hero.pal
        anchors.right: parent.right
        anchors.verticalCenter: blocks.verticalCenter
        text: hero.hz > 0 ? Number(hero.hz).toFixed(0) + " HZ" : "— HZ"
        color: hero.pal.ink; font.pixelSize: 12; font.bold: true; font.letterSpacing: 1
      }
    }

    Item { width: 1; height: 12 }

    // Chips: policy, power source, transition.
    Flow {
      width: parent.width
      spacing: 6
      Repeater {
        model: {
          var d = hero.deck, out = []
          if (d.auto && d.held) out.push({ k: "warn", t: "AUTO · HELD", s: "until the power source changes" })
          else if (d.auto) out.push({ k: "ok", t: "AUTO", s: "follows power" })
          else out.push({ k: "info", t: "MANUAL", s: "stays put" })
          var t = d.tele
          if (t.ac === true) out.push({ k: "info", t: t.battery && t.battery.percent !== undefined ? "AC · " + t.battery.percent + "%" : "AC", s: "" })
          else if (t.ac === false) out.push({ k: "info", t: "BATTERY" + (t.battery && t.battery.percent !== undefined ? " · " + t.battery.percent + "%" : ""), s: t.battery && t.battery.watts ? Number(t.battery.watts).toFixed(1) + " W" : "" })
          if (d.switching) out.push({ k: "warn", t: "TRANSITION", s: "in progress" })
          if (d.status.last && d.status.last.ok === false) out.push({ k: "bad", t: "DEGRADED", s: "last switch" })
          return out
        }
        Rectangle {
          id: chip
          height: 22
          width: chipRow.implicitWidth + 16
          color: "transparent"
          border.width: 1
          border.color: modelData.k === "ok" ? hero.pal.primary : (modelData.k === "warn" ? hero.pal.warn : (modelData.k === "bad" ? hero.pal.bad : hero.pal.line2))
          Row {
            id: chipRow
            anchors.centerIn: parent
            spacing: 6
            DeckText {
              pal: hero.pal
              text: modelData.k === "ok" ? "■" : (modelData.k === "warn" ? "▲" : (modelData.k === "bad" ? "✕" : "·"))
              color: chip.border.color
              font.pixelSize: 8
              anchors.verticalCenter: parent.verticalCenter
            }
            DeckText { pal: hero.pal; text: modelData.t; color: hero.pal.ink; font.pixelSize: 10; font.bold: true; font.letterSpacing: 1.5; anchors.verticalCenter: parent.verticalCenter }
            DeckText { pal: hero.pal; visible: modelData.s !== ""; text: modelData.s; color: hero.pal.dim; font.pixelSize: 9; anchors.verticalCenter: parent.verticalCenter }
          }
        }
      }
    }
    DeckText {
      visible: hero.deck.loadError !== ""
      pal: hero.pal
      width: parent.width
      wrapMode: Text.WordWrap
      topPadding: 6
      text: "✕ " + hero.deck.loadError
      color: hero.pal.bad
      font.pixelSize: 10
    }
  }
}
