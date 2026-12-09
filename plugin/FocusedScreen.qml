import QtQuick
import Quickshell.Hyprland

// The name of the monitor that has keyboard focus.
QtObject {
  readonly property string name: Hyprland.focusedMonitor ? Hyprland.focusedMonitor.name : ""
}
