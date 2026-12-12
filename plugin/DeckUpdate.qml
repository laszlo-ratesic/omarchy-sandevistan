import QtQuick

// 00 // SOFTWARE: `sdvctl version`, `sdvctl update --check` and the last
// `sdvctl update`, shown. Every decision is sdvctl's (lib/sdv/update.py):
// this only maps its states to words and hands an install off to it. The
// confirm step is the consent; the version shown is the version installed.
Column {
  id: su
  objectName: "deckUpdate"
  property var deck: null
  property var pal: null
  spacing: 10

  readonly property var d: deck
  readonly property var chk: d.updateCheck
  readonly property var run: d.updateRun
  readonly property var ver: d.versionInfo
  readonly property var comp: ver ? ver.components : null
  readonly property var steps: ["downloading", "verifying", "installing", "checking-install"]
  readonly property var stepNames: ["DOWNLOAD", "VERIFY", "INSTALL", "CHECK"]
  readonly property string runState: run ? String(run.state) : ""
  readonly property int step: steps.indexOf(runState)
  readonly property bool working: d.updateStarting || step >= 0 || runState === "rolling-back" || runState === "reverting"
  readonly property bool finished: ["done", "rolled-back", "reverted", "failed", "interrupted"].indexOf(runState) >= 0
  readonly property bool available: !!(chk && chk.available)
  property bool confirming: false
  onWorkingChanged: if (working) confirming = false

  function when(t) {
    if (!t) return ""
    var dt = new Date(t * 1000)
    return Qt.formatDateTime(dt, "yyyy-MM-dd hh:mm")
  }

  DeckHeading { pal: su.pal; index: "00"; title: "Software"; aside: "CHECKS ONLY WHEN YOU ASK" }

  Row {
    width: parent.width
    spacing: 8
    DeckTile {
      width: (parent.width - 8) / 2
      pal: su.pal
      label: "Installed"
      value: su.comp ? (su.comp.program || su.ver.version) : (su.d.caps ? su.d.caps.version : "…")
      mark: su.comp ? (su.comp.consistent ? "ok" : "bad") : ""
      sub: !su.comp ? "" : (su.comp.consistent ? "program · CLI · plugin agree"
        : "pieces disagree: CLI " + (su.comp.cli || "–") + " · plugin " + (su.comp.plugin || "–"))
    }
    DeckTile {
      width: (parent.width - 8) / 2
      pal: su.pal
      label: "Latest stable"
      value: su.chk && su.chk.latest ? su.chk.latest : "—"
      sub: su.chk ? "checked " + su.when(su.chk.checked) : "not checked: nothing checks on its own"
    }
  }

  // ------------------------------------------------ availability
  Rectangle {
    width: parent.width
    height: 40
    color: "transparent"
    border.width: 1
    readonly property color tone: su.d.updateError ? su.pal.bad : (su.available ? su.pal.primary : ((su.chk || su.runState === "done") ? su.pal.ok : su.pal.line2))
    border.color: tone
    Rectangle { width: 4; height: parent.height; color: parent.tone }
    Accessible.role: Accessible.StaticText
    Accessible.name: avail.text + ". " + availSub.text
    Column {
      x: 16; anchors.verticalCenter: parent.verticalCenter
      width: parent.width - 28
      DeckText {
        id: avail
        pal: su.pal
        font.pixelSize: 12; font.bold: true; font.letterSpacing: 2
        color: parent.parent.tone === su.pal.line2 ? su.pal.text : parent.parent.tone
        text: su.d.updateChecking ? "◇ ASKING GITHUB…"
          : su.d.updateError ? "✕ CHECK FAILED"
          : su.available ? "▲ UPDATE AVAILABLE · " + su.chk.installed + " → " + su.chk.latest
          : su.chk ? "■ UP TO DATE"
          : su.runState === "done" ? "■ UPDATED · " + su.run.to : "◇ NOT CHECKED"
      }
      DeckText {
        id: availSub
        pal: su.pal; width: parent.width; elide: Text.ElideRight; font.pixelSize: 9; color: su.pal.dim
        text: su.d.updateError ? su.d.updateError + (/nothing was changed/i.test(su.d.updateError) ? "" : " Nothing was changed.")
          : su.available ? "Published " + String(su.chk.published || "").substring(0, 10) + ". Read the notes, then install when you're ready."
          : su.chk ? "Stable releases only; drafts and pre-releases are never offered."
          : su.runState === "done" ? "Check again any time; nothing checks on its own."
          : "Asks GitHub's release list once, when you press the button. Nothing is sent about you or this machine."
      }
    }
  }

  // Trust: which key a download must be signed with, from sdvctl's check.
  Row {
    visible: !!(su.chk && su.chk.keys && su.chk.keys.length)
    spacing: 8
    Rectangle {
      width: 46; height: 16; color: "transparent"; border.width: 1; border.color: su.pal.ok
      anchors.verticalCenter: parent.verticalCenter
      DeckText { anchors.centerIn: parent; pal: su.pal; text: "TRUST"; color: su.pal.ok; font.pixelSize: 8; font.bold: true; font.letterSpacing: 1 }
    }
    DeckText {
      anchors.verticalCenter: parent.verticalCenter
      pal: su.pal; font.pixelSize: 9; color: su.pal.dim
      text: su.chk && su.chk.keys && su.chk.keys.length
        ? "installs only what is signed with release key " + String(su.chk.keys[0]).substring(0, 19) + "…" : ""
    }
  }

  Flow {
    width: parent.width
    spacing: 8
    DeckButton {
      pal: su.pal; text: "Check for updates"; glyph: "↻"
      kind: su.available ? "ghost" : "primary"
      busy: su.d.updateChecking
      enabled: !su.working
      hint: "Asks GitHub for the latest stable release. Installs nothing."
      onActivated: su.d.checkUpdate()
    }
    DeckButton {
      visible: su.available && !su.working
      enabled: !!su.chk && su.chk.signer === true
      pal: su.pal; kind: "primary"; glyph: "⇣"
      text: "Install " + (su.chk ? su.chk.latest : "") + "…"
      hint: "Shows what will happen and asks before anything changes"
      onActivated: su.confirming = true
    }
    DeckButton {
      visible: !!(su.chk && su.chk.url) || !!(su.run && su.run.url)
      pal: su.pal; glyph: "↗"; text: "Release page"
      hint: "Opens the release on GitHub"
      onActivated: su.d.openRelease(su.chk && su.chk.url ? su.chk.url : su.run.url)
    }
  }

  DeckText {
    visible: su.available && su.chk.signer !== true
    pal: su.pal; width: parent.width; wrapMode: Text.WordWrap; font.pixelSize: 10; color: su.pal.warn
    text: "▲ This install has no release key to check a download against, so it won't install one. Update once by hand (README → Updating); from then on this button works."
  }

  // ------------------------------------------------ release notes
  Rectangle {
    visible: su.available && !!su.chk.notes
    width: parent.width
    height: Math.min(notes.implicitHeight + 20, 190)
    color: Qt.rgba(su.pal.surface.r, su.pal.surface.g, su.pal.surface.b, 0.8)
    border.width: 1; border.color: su.pal.line
    Rectangle { width: 10; height: 1; color: su.pal.primary }
    Rectangle { width: 1; height: 10; color: su.pal.primary }
    Flickable {
      id: notesView
      anchors.fill: parent; anchors.margins: 10
      contentHeight: notes.implicitHeight
      clip: true
      boundsBehavior: Flickable.StopAtBounds
      activeFocusOnTab: true
      Accessible.role: Accessible.StaticText
      Accessible.name: "Release notes. " + notes.text
      Keys.onDownPressed: contentY = Math.min(contentY + 30, Math.max(0, contentHeight - height))
      Keys.onUpPressed: contentY = Math.max(0, contentY - 30)
      DeckText {
        id: notes
        width: notesView.width
        pal: su.pal; wrapMode: Text.WordWrap; font.pixelSize: 10; color: su.pal.text
        text: su.chk && su.chk.notes ? su.chk.notes : ""
      }
    }
  }

  // ------------------------------------------------ consent
  Rectangle {
    visible: su.confirming && su.available && !su.working
    width: parent.width
    height: conf.implicitHeight + 24
    color: "transparent"
    border.width: 1; border.color: su.pal.primary
    Column {
      id: conf
      x: 12; y: 12
      width: parent.width - 24
      spacing: 10
      DeckText {
        pal: su.pal; font.pixelSize: 11; font.bold: true; font.letterSpacing: 2; color: su.pal.primary
        text: "INSTALL SANDEVISTAN " + (su.chk ? su.chk.latest : "") + "?"
      }
      DeckText {
        pal: su.pal; width: parent.width; wrapMode: Text.WordWrap; font.pixelSize: 10; color: su.pal.text
        text: "1  Downloads the release archive from GitHub (no films, no extras).\n"
          + "2  Checks it is signed with SANDEVISTAN's release key and matches its checksum. If not, it stops: nothing changes.\n"
          + "3  Saves " + (su.chk ? su.chk.installed : "this version") + " so it can be put back.\n"
          + "4  Runs that release's installer. Your config, themes, shortcuts and choices are kept.\n"
          + "5  Checks every piece reports the new version. If anything fails, " + (su.chk ? su.chk.installed : "this version") + " is put back.\n\n"
          + "The shell restarts once (about a second): this deck closes and comes back here with the result."
      }
      Row {
        spacing: 8
        DeckButton {
          pal: su.pal; kind: "primary"; glyph: "⇣"
          text: "Install " + (su.chk ? su.chk.latest : "")
          busy: su.d.updateStarting
          onActivated: su.d.installUpdate(su.chk.latest)
        }
        DeckButton { pal: su.pal; text: "Not now"; onActivated: su.confirming = false }
      }
    }
  }

  // ------------------------------------------------ progress
  Column {
    visible: su.working
    width: parent.width
    spacing: 6
    Row {
      width: parent.width
      spacing: 4
      Repeater {
        model: su.stepNames
        Item {
          required property int index
          required property string modelData
          readonly property bool done: su.step > index
          readonly property bool active: su.step === index || (su.d.updateStarting && index === 0 && su.step < 0)
          width: (parent.width - 12) / 4
          height: 30
          Accessible.role: Accessible.StaticText
          Accessible.name: modelData + (done ? ": done" : (active ? ": in progress" : ": waiting"))
          Rectangle {
            id: bar
            width: parent.width; height: 3
            color: parent.done ? su.pal.primary : su.pal.line
          }
          // The running step: a segment that sweeps the bar (held still under
          // reduced motion, where it is simply lit).
          Rectangle {
            visible: parent.active
            height: 3
            color: su.pal.primary
            width: su.d.calm ? parent.width : parent.width * 0.35
            SequentialAnimation on x {
              running: parent.visible && !su.d.calm
              loops: Animation.Infinite
              NumberAnimation { from: 0; to: bar.width * 0.65; duration: 700; easing.type: Easing.InOutQuad }
              NumberAnimation { from: bar.width * 0.65; to: 0; duration: 700; easing.type: Easing.InOutQuad }
            }
          }
          DeckText {
            y: 8; pal: su.pal; font.pixelSize: 9; font.letterSpacing: 2
            text: (parent.done ? "✓ " : (parent.active ? "▸ " : "")) + modelData
            color: parent.done || parent.active ? su.pal.ink : su.pal.dim
          }
        }
      }
    }
    DeckText {
      pal: su.pal; width: parent.width; wrapMode: Text.WordWrap; font.pixelSize: 10; color: su.pal.text
      text: su.runState === "rolling-back" ? "Something failed; putting " + su.run.from + " back… " + (su.run.message || "")
        : su.runState === "reverting" ? "Going back to " + su.run.to + "…"
        : (su.run && su.step >= 0 ? (su.run.from + " → " + su.run.to + " · " + su.run.message) : "starting…")
    }
  }

  // ------------------------------------------------ result
  Rectangle {
    visible: su.finished && !su.working
    width: parent.width
    height: res.implicitHeight + 24
    color: "transparent"
    border.width: 1
    // A rollback you asked for is neither a success to celebrate nor a failure.
    readonly property color tone: su.runState === "done" ? su.pal.ok : su.runState === "reverted" ? su.pal.secondary
      : (su.runState === "interrupted" ? su.pal.warn : su.pal.bad)
    border.color: tone
    Rectangle { width: 4; height: parent.height; color: parent.tone }
    Column {
      id: res
      x: 16; y: 12
      width: parent.width - 28
      spacing: 6
      DeckText {
        pal: su.pal; font.pixelSize: 12; font.bold: true; font.letterSpacing: 2; color: parent.parent.tone
        text: !su.run ? "" : su.runState === "done" ? "■ UPDATED TO " + su.run.to
          : su.runState === "rolled-back" ? "✕ UPDATE FAILED · " + su.run.from + " PUT BACK"
          : su.runState === "reverted" ? "↶ ROLLED BACK TO " + su.run.to
          : su.runState === "interrupted" ? "▲ UPDATE INTERRUPTED" : "✕ UPDATE FAILED"
      }
      DeckText {
        pal: su.pal; width: parent.width; wrapMode: Text.WordWrap; font.pixelSize: 10; color: su.pal.text
        text: su.run ? String(su.run.message || "") + (su.run.finished ? "  (" + su.when(su.run.finished) + ")" : "") : ""
      }
      DeckText {
        visible: !!(su.run && su.run.verified)
        pal: su.pal; width: parent.width; elide: Text.ElideRight; font.pixelSize: 9; color: su.pal.dim
        text: su.run && su.run.verified ? "✓ signed by " + su.run.verified.signature + " · sha256 " + String(su.run.verified.sha256).substring(0, 16) + "…" : ""
      }
      DeckText {
        visible: su.runState === "done"
        pal: su.pal; width: parent.width; wrapMode: Text.WordWrap; font.pixelSize: 9; color: su.pal.dim
        text: (su.comp && su.comp.consistent ? "✓ program, CLI, plugin and install record all report " + su.comp.program
          : "checking the installed pieces…") + "\n✓ your config, themes, shortcuts and choices were kept"
      }
      Flow {
        width: parent.width
        spacing: 8
        DeckButton { pal: su.pal; compact: true; glyph: "≡"; text: "Update log"; onActivated: su.d.openUpdateLog() }
        DeckButton {
          visible: su.runState === "done" || su.runState === "interrupted"
          pal: su.pal; compact: true; glyph: "⧉"; text: "Copy rollback command"
          hint: "sdvctl update --rollback: goes back to the version before this update"
          onActivated: su.d.copyText("sdvctl update --rollback")
        }
      }
    }
  }

  DeckText {
    pal: su.pal; width: parent.width; wrapMode: Text.WordWrap; font.pixelSize: 10; color: su.pal.dim
    text: "Everything here is `sdvctl update`: --check, --dry-run, --rollback, --status. Before an update changes anything, the installed version is saved; if the update fails it is put back, and `sdvctl update --rollback` returns to it later. Recovery without this deck: README → Updating."
  }
}
