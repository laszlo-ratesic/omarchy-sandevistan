import QtQuick

// 03 // EFFECTS: the transition, its sound, accessibility, and previews.
// A preview is `sdvctl preview MODE`: the transition plays over the screen
// and nothing on the machine changes.
Flickable {
  id: fx
  property var deck: null
  property var pal: null
  contentWidth: width
  contentHeight: col.implicitHeight + 12
  boundsBehavior: Flickable.StopAtBounds
  clip: true

  readonly property var d: deck
  readonly property var g: d.cfgValues ? d.cfgValues.general : null
  readonly property var caps: d.caps
  readonly property bool canSound: !caps || caps.tools["pw-play"] || caps.tools["paplay"]
  readonly property bool overlay: !caps || caps.overlay === true
  function set(key, value) { d.setValue("general", key, value) }

  Column {
    id: col
    width: fx.width - 6
    spacing: 16

    // ---------------------------------------------------- previews
    DeckHeading { pal: fx.pal; index: "01"; title: "Preview" }
    Row {
      width: parent.width
      spacing: 10
      Repeater {
        model: ["sandevistan", "stealth"]
        Rectangle {
          id: pv
          required property string modelData
          readonly property var c: fx.d.modeColors[modelData]
          readonly property bool running: fx.d.isPending("preview")
          readonly property bool live: fx.overlay && !fx.d.switching && !running
          width: (parent.width - 10) / 2
          height: 92
          color: pvArea.containsMouse && live ? fx.d.rgba(c.primary, 0.10) : "transparent"
          border.width: 1
          border.color: pvArea.containsMouse && live ? c.primary : fx.pal.line2
          opacity: live || running ? 1 : 0.45
          activeFocusOnTab: true
          Accessible.role: Accessible.Button
          Accessible.name: "Preview the " + fx.d.modeName(modelData) + " transition. Nothing on the machine changes."
          Keys.onSpacePressed: if (live) fx.d.preview(modelData)
          Keys.onReturnPressed: if (live) fx.d.preview(modelData)
          // A play glyph inside a bracketed frame.
          Rectangle {
            x: 14; anchors.verticalCenter: parent.verticalCenter
            width: 42; height: 42
            color: "transparent"; border.width: 1; border.color: pv.c.primary
            DeckText { anchors.centerIn: parent; anchors.horizontalCenterOffset: 2; pal: fx.pal; text: "▶"; color: pv.c.primary; font.pixelSize: 16 }
          }
          Column {
            x: 70; anchors.verticalCenter: parent.verticalCenter
            width: parent.width - 80
            spacing: 3
            DeckText { pal: fx.pal; text: "PREVIEW"; color: fx.pal.dim; font.pixelSize: 9; font.bold: true; font.letterSpacing: 2 }
            DeckText {
              pal: fx.pal; width: parent.width; elide: Text.ElideRight
              text: fx.d.modeName(pv.modelData); color: pv.c.ink; font.pixelSize: 14
              font.bold: pv.modelData === "sandevistan"; font.weight: pv.modelData === "sandevistan" ? Font.Black : Font.Light
              font.letterSpacing: pv.modelData === "sandevistan" ? 2 : 4
            }
            DeckText { pal: fx.pal; text: pv.running ? "playing…" : "nothing changes"; color: pv.c.secondary; font.pixelSize: 9 }
          }
          MouseArea {
            id: pvArea; anchors.fill: parent; hoverEnabled: true
            enabled: pv.live
            cursorShape: pv.live ? Qt.PointingHandCursor : Qt.ArrowCursor
            onClicked: fx.d.preview(pv.modelData)
          }
          DeckFocus { pal: fx.pal }
        }
      }
    }
    DeckText {
      pal: fx.pal; width: parent.width; wrapMode: Text.WordWrap; font.pixelSize: 10; color: fx.pal.dim
      text: !fx.overlay ? "The transition overlay isn't loaded in the shell, so previews can't play (see SYSTEM)."
        : "Plays over everything, this deck included, with the current speed, sound and motion settings. No refresh, profile, theme or GPU change."
    }

    // ---------------------------------------------------- transition
    DeckHeading { pal: fx.pal; index: "02"; title: "Transition" }
    DeckSwitch {
      width: parent.width; pal: fx.pal
      label: "Play when I switch"
      help: "The cinematic transition on manual switches. Off: modes change instantly."
      checked: fx.g ? fx.g.animate === true : false
      pending: fx.d.isPending("general.animate")
      onToggled: function(on) { fx.set("animate", on) }
    }
    DeckSwitch {
      width: parent.width; pal: fx.pal
      label: "Play on automatic switches"
      help: "When plugging in or unplugging changes the mode."
      enabled: fx.g ? fx.g.animate === true : true
      checked: fx.g ? fx.g.animate_on_auto === true : false
      pending: fx.d.isPending("general.animate_on_auto")
      onToggled: function(on) { fx.set("animate_on_auto", on) }
    }
    DeckRow {
      pal: fx.pal; label: "Speed"
      help: "0.5× is slow and dramatic, 2× is quick."
      DeckSlider {
        width: parent.width; pal: fx.pal; name: "Transition speed"
        from: 0.5; to: 2.0; step: 0.1
        value: fx.g ? Number(fx.g.speed) : 1.0
        pending: fx.d.isPending("general.speed")
        format: function(x) { return x.toFixed(1) + "×" }
        onCommitted: function(x) { fx.set("speed", Math.round(x * 10) / 10) }
      }
    }

    // ---------------------------------------------------- accessibility
    DeckHeading { pal: fx.pal; index: "03"; title: "Accessibility" }
    DeckSwitch {
      width: parent.width; pal: fx.pal
      label: "Reduced motion"
      help: "A calm, brief fade instead of distortion, flicker and scramble. This deck stops its motion too. Omarchy's own animations-off setting does the same."
      checked: fx.g ? fx.g.reduced_motion === true : false
      pending: fx.d.isPending("general.reduced_motion")
      onToggled: function(on) { fx.set("reduced_motion", on) }
    }

    // ---------------------------------------------------- sound
    DeckHeading { pal: fx.pal; index: "04"; title: "Sound" }
    DeckSwitch {
      width: parent.width; pal: fx.pal
      label: "Transition sound"
      help: fx.canSound ? "Engage and reveal sounds with each transition." : "No audio player (pw-play or paplay) found: sound is skipped."
      enabled: fx.canSound
      checked: fx.g ? fx.g.sound === true : false
      pending: fx.d.isPending("general.sound")
      onToggled: function(on) { fx.set("sound", on) }
    }
    DeckRow {
      pal: fx.pal; label: "Volume"
      visible: fx.g ? fx.g.sound === true : false
      DeckSlider {
        width: parent.width; pal: fx.pal; name: "Transition volume"
        from: 0; to: 1.5; step: 0.05
        value: fx.g ? Number(fx.g.volume) : 0.55
        pending: fx.d.isPending("general.volume")
        format: function(x) { return Math.round(x * 100) + "%" }
        onCommitted: function(x) { fx.set("volume", Math.round(x * 100) / 100) }
      }
    }

    // ---------------------------------------------------- HUD
    DeckHeading { pal: fx.pal; index: "05"; title: "HUD & notices" }
    DeckSwitch {
      width: parent.width; pal: fx.pal
      label: "Show the machine model"
      help: "Prints the laptop's model name in the transition HUD. Off by default (screenshots stay anonymous)."
      checked: fx.g ? fx.g.hud_host === true : false
      pending: fx.d.isPending("general.hud_host")
      onToggled: function(on) { fx.set("hud_host", on) }
    }
    DeckRow {
      pal: fx.pal; label: "HUD font"
      help: "A font family for the transition HUD. Empty: JetBrainsMono Nerd Font."
      DeckField {
        width: parent.width; pal: fx.pal; name: "HUD font"
        value: fx.g ? String(fx.g.hud_font) : ""
        placeholder: "JetBrainsMono Nerd Font"
        maxLength: 79
        pending: fx.d.isPending("general.hud_font")
        onCommitted: function(t) { fx.set("hud_font", t) }
      }
    }
    DeckSwitch {
      width: parent.width; pal: fx.pal
      label: "Notify when a switch degrades"
      help: "A notification when a step of a switch fails (say, a theme that won't apply)."
      checked: fx.g ? fx.g.notify_errors === true : false
      pending: fx.d.isPending("general.notify_errors")
      onToggled: function(on) { fx.set("notify_errors", on) }
    }

    DeckHeading { pal: fx.pal; index: "06"; title: "Signature defaults" }
    Row {
      spacing: 8
      property bool confirm: false
      id: fxReset
      DeckButton {
        visible: !fxReset.confirm
        pal: fx.pal; text: "Restore effect defaults"; glyph: "↺"
        busy: fx.d.isPending("reset.general")
        hint: "Resets the general settings and the managed display; the file is backed up first"
        onActivated: fxReset.confirm = true
      }
      DeckButton { visible: fxReset.confirm; pal: fx.pal; kind: "danger"; text: "Restore all general settings"; onActivated: { fxReset.confirm = false; fx.d.resetSection("general") } }
      DeckButton { visible: fxReset.confirm; pal: fx.pal; text: "Cancel"; onActivated: fxReset.confirm = false }
    }
    DeckText {
      pal: fx.pal; width: parent.width; wrapMode: Text.WordWrap; font.pixelSize: 10; color: fx.pal.dim
      text: "Restores everything on this page and the managed display to the shipped values. AUTO switching and mode settings are untouched."
    }
    Item { width: 1; height: 4 }
  }
}
