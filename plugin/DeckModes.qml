import QtQuick

// 02 // MODES: each personality's settings. Every change is saved at once
// through `sdvctl config set` (validated; comments and the rest of the file
// kept). The running mode picks changes up at its next switch, or now with
// APPLY. Choices come from what this machine reports it can do.
Flickable {
  id: mo
  property var deck: null
  property var pal: null
  contentWidth: width
  contentHeight: col.implicitHeight + 12
  boundsBehavior: Flickable.StopAtBounds
  clip: true

  readonly property var d: deck
  property string editing: d.mode
  readonly property var v: d.cfgValues ? d.cfgValues[editing] : null
  readonly property var defs: d.cfgView ? d.cfgView.defaults[editing] : null
  readonly property var caps: d.caps
  readonly property var mc: d.modeColors[editing]
  property bool picking: false
  property bool confirmReset: false

  function k(key) { return editing + "." + key }
  function set(key, value) { d.setValue(editing, key, value) }

  readonly property var managed: {
    var out = []
    if (caps && caps.displays) for (var i = 0; i < caps.displays.length; i++) if (caps.displays[i].managed) out.push(caps.displays[i])
    return out
  }
  readonly property var rates: {
    var all = {}
    for (var i = 0; i < managed.length; i++) for (var j = 0; j < managed[i].rates.length; j++) all[managed[i].rates[j]] = true
    return Object.keys(all).map(Number).sort(function(a, b) { return a - b })
  }
  readonly property var changed: {
    var out = []
    if (!v || !defs) return out
    for (var key in defs) if (String(v[key]) !== String(defs[key]) || typeof v[key] !== typeof defs[key]) out.push(key)
    return out
  }
  readonly property var selectedTheme: {
    if (!v) return null
    for (var i = 0; i < d.themeList.length; i++) if (d.themeList[i].name === v.theme) return d.themeList[i]
    return null
  }

  Column {
    id: col
    width: mo.width - 6
    spacing: 16

    // Which personality is being edited.
    Row {
      width: parent.width
      spacing: 8
      Repeater {
        model: ["sandevistan", "stealth"]
        Rectangle {
          id: pick
          required property string modelData
          readonly property bool sel: mo.editing === modelData
          readonly property var c: mo.d.modeColors[modelData]
          width: (parent.width - 8) / 2
          height: 46
          color: sel ? mo.d.rgba(c.primary, 0.14) : (pickArea.containsMouse ? mo.pal.raised : "transparent")
          border.width: sel ? 2 : 1
          border.color: sel ? c.primary : mo.pal.line2
          activeFocusOnTab: true
          Accessible.role: Accessible.PageTab
          Accessible.name: "Edit " + mo.d.modeName(modelData)
          Keys.onSpacePressed: { mo.editing = modelData; mo.confirmReset = false }
          Keys.onReturnPressed: { mo.editing = modelData; mo.confirmReset = false }
          Row {
            anchors.verticalCenter: parent.verticalCenter
            x: 12
            spacing: 10
            DeckText { pal: mo.pal; text: pick.c.glyph; color: pick.c.primary; font.pixelSize: 16; anchors.verticalCenter: parent.verticalCenter }
            Column {
              anchors.verticalCenter: parent.verticalCenter
              DeckText { pal: mo.pal; text: mo.d.modeName(pick.modelData); color: pick.sel ? pick.c.ink : mo.pal.text; font.pixelSize: 13; font.bold: true; font.letterSpacing: 2 }
              DeckText {
                pal: mo.pal; font.pixelSize: 9; font.letterSpacing: 1.5
                text: mo.d.mode === pick.modelData ? "■ RUNNING" : "EDIT"
                color: mo.d.mode === pick.modelData ? pick.c.primary : mo.pal.dim
              }
            }
          }
          MouseArea { id: pickArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { mo.editing = pick.modelData; mo.confirmReset = false } }
          DeckFocus { pal: mo.pal }
        }
      }
    }
    DeckText {
      pal: mo.pal; width: parent.width; wrapMode: Text.WordWrap; font.pixelSize: 10; color: mo.pal.dim
      text: mo.editing === mo.d.mode
        ? "Changes save immediately. " + mo.d.modeName(mo.editing) + " is running: they take effect at its next switch, or now from OVERVIEW → APPLY NOW."
        : "Changes save immediately and take effect the next time " + mo.d.modeName(mo.editing) + " engages."
    }

    Item { width: 1; height: 1; visible: !mo.v }
    DeckText { visible: !mo.v; pal: mo.pal; text: "Reading the config…"; color: mo.pal.dim }

    Column {
      visible: !!mo.v
      width: parent.width
      spacing: 16

      // ---------------------------------------------------- identity
      DeckHeading { pal: mo.pal; index: "01"; title: "Identity" }
      DeckRow {
        pal: mo.pal; label: "Name"; help: "Shown in the transition, the bar and here. Up to 24 characters."
        DeckField {
          width: parent.width; pal: mo.pal; name: "Mode name"
          value: mo.v ? String(mo.v.name) : ""; maxLength: 24
          pending: mo.d.isPending(mo.k("name"))
          onCommitted: function(t) { if (t.trim() === "") mo.d.toast("warn", "A mode needs a name."); else mo.set("name", t) }
        }
      }
      DeckRow {
        pal: mo.pal; label: "Tagline"; help: "The line under the name in the transition. Up to 60 characters; empty for none."
        DeckField {
          width: parent.width; pal: mo.pal; name: "Tagline"
          value: mo.v ? String(mo.v.tagline) : ""; maxLength: 60
          pending: mo.d.isPending(mo.k("tagline"))
          onCommitted: function(t) { mo.set("tagline", t) }
        }
      }

      // ---------------------------------------------------- theme
      DeckHeading { pal: mo.pal; index: "02"; title: "Desktop theme"; aside: mo.d.themesLoading ? "SCANNING THEMES…" : (mo.d.themeList.length + " INSTALLED") }
      Item {
        width: parent.width
        height: current.height
        DeckThemeCard {
          id: current
          width: Math.min(parent.width * 0.52, 300)
          pal: mo.pal; deck: mo.d
          theme: mo.selectedTheme
          leave: mo.v ? mo.v.theme === "" : false
          missing: mo.v ? (mo.v.theme !== "" && !mo.selectedTheme && mo.d.themeList.length > 0) : false
          missingName: mo.v ? String(mo.v.theme) : ""
          selected: true
          interactive: false
        }
        Column {
          anchors.left: current.right
          anchors.leftMargin: 14
          anchors.right: parent.right
          anchors.verticalCenter: current.verticalCenter
          spacing: 8
          DeckText {
            pal: mo.pal; width: parent.width; wrapMode: Text.WordWrap; font.pixelSize: 10; color: mo.pal.dim
            text: mo.v && mo.v.theme === "" ? "This mode leaves whatever theme you have alone."
              : "Switched to when " + mo.d.modeName(mo.editing) + " engages, with Omarchy's own theme command. Your themes are never modified."
          }
          DeckButton {
            pal: mo.pal; text: mo.picking ? "Done" : "Choose theme"; glyph: mo.picking ? "▴" : "▾"
            compact: true
            onActivated: { mo.picking = !mo.picking; if (mo.picking && mo.d.themeList.length === 0) mo.d.readThemes() }
          }
        }
      }
      Grid {
        id: grid
        visible: mo.picking
        width: parent.width
        columns: width > 470 ? 3 : 2
        columnSpacing: 8
        rowSpacing: 8
        readonly property real cw: (width - (columns - 1) * 8) / columns
        DeckThemeCard {
          width: grid.cw; pal: mo.pal; deck: mo.d
          leave: true
          selected: mo.v ? mo.v.theme === "" : false
          pending: mo.d.isPending(mo.k("theme"))
          onChosen: mo.set("theme", "")
        }
        Repeater {
          model: mo.picking ? mo.d.themeList : []
          DeckThemeCard {
            required property var modelData
            width: grid.cw; pal: mo.pal; deck: mo.d
            theme: modelData
            selected: mo.v ? mo.v.theme === modelData.name : false
            pending: mo.d.isPending(mo.k("theme"))
            onChosen: mo.set("theme", modelData.name)
          }
        }
      }

      // ---------------------------------------------------- display
      DeckHeading { pal: mo.pal; index: "03"; title: "Display" }
      DeckRow {
        pal: mo.pal; label: "Refresh rate"
        help: mo.managed.length ? "For " + mo.managed.map(function(m) { return m.name }).join(", ") + ". Only rates the panel offers at its current resolution."
                                : ""
        note: !mo.caps ? "" : (mo.managed.length === 0 ? "No managed display is on right now (desktop, or lid closed). The setting is kept and used when one is."
              : (mo.rates.length < 2 ? "This panel offers a single rate, so refresh switching does nothing here." : ""))
        DeckChoice {
          width: parent.width; pal: mo.pal; name: "Refresh rate"
          current: mo.v ? mo.v.refresh : undefined
          pending: mo.d.isPending(mo.k("refresh"))
          options: {
            var out = [{ value: "max", label: "Max", sub: mo.rates.length ? mo.rates[mo.rates.length - 1] + " Hz" : "fastest" },
                       { value: "min", label: "Min", sub: mo.rates.length ? mo.rates[0] + " Hz" : "slowest" }]
            for (var i = 0; i < mo.rates.length; i++) out.push({ value: mo.rates[i], label: mo.rates[i] + " Hz", sub: "fixed" })
            var cur = mo.v ? mo.v.refresh : ""
            if (typeof cur === "number" && mo.rates.indexOf(cur) === -1) out.push({ value: cur, label: cur + " Hz", sub: "nearest offered" })
            out.push({ value: "", label: "Unchanged", sub: "leave alone" })
            return out
          }
          onPicked: function(val) { mo.set("refresh", val) }
        }
      }
      DeckRow {
        pal: mo.pal; label: "Brightness"
        help: "Set the backlight when this mode engages, or leave it where you put it."
        note: mo.caps && !mo.caps.backlight ? "No backlight on this machine (external displays only): this setting does nothing here."
            : (mo.caps && !mo.caps.tools.brightnessctl ? "brightnessctl isn't installed, so brightness is skipped." : "")
        noteKind: "info"
        enabled: !mo.caps || (mo.caps.backlight && mo.caps.tools.brightnessctl)
        Column {
          width: parent.width
          spacing: 8
          DeckSwitch {
            width: parent.width; pal: mo.pal
            label: "Manage brightness"
            checked: mo.v ? mo.v.brightness !== "" : false
            pending: mo.d.isPending(mo.k("brightness"))
            enabled: !mo.caps || (mo.caps.backlight && mo.caps.tools.brightnessctl)
            onToggled: function(on) { mo.set("brightness", on ? (mo.editing === "stealth" ? 40 : 80) : "") }
          }
          DeckSlider {
            visible: mo.v ? mo.v.brightness !== "" : false
            width: parent.width; pal: mo.pal; name: "Brightness"
            from: 1; to: 100; step: 1
            value: mo.v && mo.v.brightness !== "" ? Number(mo.v.brightness) : 50
            pending: mo.d.isPending(mo.k("brightness"))
            format: function(x) { return Math.round(x) + "%" }
            onCommitted: function(x) { mo.set("brightness", Math.round(x)) }
          }
        }
      }

      // ---------------------------------------------------- power
      DeckHeading { pal: mo.pal; index: "04"; title: "Power" }
      DeckRow {
        pal: mo.pal; label: "Power profile"
        help: "The power-profiles-daemon profile this mode selects."
        note: mo.caps && !mo.caps.profiles ? "power-profiles-daemon isn't running, so profiles are left alone. The setting is kept for when it is." : ""
        DeckChoice {
          width: parent.width; pal: mo.pal; name: "Power profile"
          current: mo.v ? mo.v.profile : undefined
          pending: mo.d.isPending(mo.k("profile"))
          options: {
            var known = ["power-saver", "balanced", "performance"]
            var offered = mo.caps && mo.caps.profiles ? mo.caps.profiles : null
            var out = known.map(function(p) {
              var on = !offered || offered.indexOf(p) !== -1
              return { value: p, label: p.replace("power-", ""), sub: on ? "" : "not offered", disabled: !on && !(mo.v && mo.v.profile === p) }
            })
            out.push({ value: "", label: "Unchanged", sub: "" })
            return out
          }
          onPicked: function(val) { mo.set("profile", val) }
        }
      }
      DeckRow {
        pal: mo.pal; label: "Discrete GPU"
        help: mo.caps && mo.caps.gpu ? mo.caps.gpu.name + ": hold it awake for instant response, or let it power down when idle."
                                     : "On hybrid-graphics laptops, the dGPU's power policy."
        noteKind: mo.caps && mo.caps.gpu && !mo.caps.gpu.writable ? "warn" : "info"
        note: !mo.caps ? "" : (!mo.caps.gpu ? "No hybrid graphics here: nothing to manage, and this setting is ignored."
          : (!mo.caps.gpu.writable ? "Saved, but not applied yet: switching the dGPU policy needs a one-time setup. Run `sdvctl setup-gpu` in a terminal (it shows the script and asks for sudo), then reboot. Everything else works normally meanwhile."
          : ""))
        DeckChoice {
          width: parent.width; pal: mo.pal; name: "Discrete GPU"
          enabled: !mo.caps || !!mo.caps.gpu
          current: mo.v ? mo.v.gpu : undefined
          pending: mo.d.isPending(mo.k("gpu"))
          options: [
            { value: "on", label: "Awake", sub: "held on" },
            { value: "auto", label: "Auto", sub: "may sleep" },
            { value: "", label: "Unchanged", sub: "" }
          ]
          onPicked: function(val) { mo.set("gpu", val) }
        }
      }

      // ---------------------------------------------------- look
      DeckHeading { pal: mo.pal; index: "05"; title: "Look & motion" }
      DeckSwitch {
        width: parent.width; pal: mo.pal
        label: "Hyprland look"
        help: "This mode's window borders and animations. Off: Hyprland keeps your own."
        checked: mo.v ? mo.v.look === true : false
        pending: mo.d.isPending(mo.k("look"))
        onToggled: function(on) { mo.set("look", on) }
      }
      DeckSwitch {
        width: parent.width; pal: mo.pal
        label: "Wallpaper motion"
        help: mo.caps && !mo.caps.tools.owe ? "Omarchy's wallpaper engine (owe) isn't installed: skipped." : "Let video wallpapers play. Off pauses them, which saves power."
        enabled: !mo.caps || mo.caps.tools.owe
        checked: mo.v ? mo.v.wallpaper_motion === true : false
        pending: mo.d.isPending(mo.k("wallpaper_motion"))
        onToggled: function(on) { mo.set("wallpaper_motion", on) }
      }

      // ---------------------------------------------------- restore
      DeckHeading { pal: mo.pal; index: "06"; title: "Signature defaults" }
      DeckText {
        pal: mo.pal; width: parent.width; wrapMode: Text.WordWrap; font.pixelSize: 10; color: mo.pal.dim
        text: mo.changed.length === 0 ? mo.d.modeName(mo.editing) + " matches its signature defaults."
          : "Changed from the signature: " + mo.changed.join(", ") + ". Restoring puts these back; the file is backed up first."
      }
      Row {
        spacing: 8
        DeckButton {
          visible: !mo.confirmReset
          pal: mo.pal; text: "Restore signature defaults"; glyph: "↺"
          enabled: mo.changed.length > 0
          busy: mo.d.isPending("reset." + mo.editing)
          onActivated: mo.confirmReset = true
        }
        DeckButton {
          visible: mo.confirmReset
          pal: mo.pal; kind: "danger"; text: "Restore " + mo.changed.length + " setting" + (mo.changed.length === 1 ? "" : "s")
          onActivated: { mo.confirmReset = false; mo.d.resetSection(mo.editing) }
        }
        DeckButton {
          visible: mo.confirmReset
          pal: mo.pal; text: "Cancel"
          onActivated: mo.confirmReset = false
        }
      }

      // ---------------------------------------------------- shared
      DeckHeading { pal: mo.pal; index: "07"; title: "Both modes"; aside: "GENERAL" }
      DeckRow {
        pal: mo.pal; label: "Managed display"
        help: "Whose refresh rate the modes change. The internal panel suits a laptop; pick a monitor on a desktop."
        DeckChoice {
          width: parent.width; pal: mo.pal; name: "Managed display"
          readonly property var g: mo.d.cfgValues ? mo.d.cfgValues.general : null
          current: g ? g.display : undefined
          pending: mo.d.isPending("general.display")
          options: {
            var out = [{ value: "internal", label: "Internal", sub: "laptop panel" }, { value: "all", label: "All", sub: "every display" }]
            var ds = mo.caps && mo.caps.displays ? mo.caps.displays : []
            for (var i = 0; i < ds.length; i++) out.push({ value: ds[i].name, label: ds[i].name, sub: ds[i].width + "×" + ds[i].height })
            var cur = g ? g.display : ""
            var known = out.some(function(o) { return o.value === cur })
            if (cur && !known) out.push({ value: cur, label: cur, sub: "not connected" })
            return out
          }
          onPicked: function(val) { mo.d.setValue("general", "display", val) }
        }
      }
      Item { width: 1; height: 4 }
    }
  }
}
