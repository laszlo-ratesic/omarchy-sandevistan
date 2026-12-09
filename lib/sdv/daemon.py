"""sdvd: the event side of SANDEVISTAN / STEALTH.

Listens, never polls:
  * UPower OnBattery            → sdvctl power-changed   (auto switching)
  * logind PrepareForSleep(off) → sdvctl power-changed   (power source may have changed while asleep)
  * Hyprland monitoradded/removed → sdvctl sync          (re-assert the internal panel's rate)
  * startup (login)             → sdvctl sync --boot

Each action runs sdvctl as a child process, so the daemon holds no hardware
state of its own and a failure in one switch can't take it down. sdvctl's lock
serialises everything; events that arrive during a switch are coalesced.
"""

from __future__ import annotations

import os
import shutil
import socket
import sys

import gi

gi.require_version("Gio", "2.0")
from gi.repository import Gio, GLib  # noqa: E402

from . import core  # noqa: E402

SDVCTL = shutil.which("sdvctl") or os.path.expanduser("~/.local/bin/sdvctl")


class Daemon:
    def __init__(self):
        self.loop = GLib.MainLoop()
        self.pending: dict[str, int] = {}
        self.running: Gio.Subprocess | None = None
        self.queue: list[list[str]] = []
        self.on_battery: bool | None = None

    # -- actions ------------------------------------------------------------
    def debounce(self, key: str, ms: int, args: list[str]) -> None:
        if key in self.pending:
            GLib.source_remove(self.pending[key])

        def fire():
            self.pending.pop(key, None)
            self.enqueue(args)
            return False

        self.pending[key] = GLib.timeout_add(ms, fire)

    def enqueue(self, args: list[str]) -> None:
        if args in self.queue:
            return
        self.queue.append(args)
        self.pump()

    def pump(self) -> None:
        if self.running or not self.queue:
            return
        args = self.queue.pop(0)
        core.log(f"sdvd: run sdvctl {' '.join(args)}")
        try:
            self.running = Gio.Subprocess.new([SDVCTL, *args], Gio.SubprocessFlags.STDOUT_SILENCE)
        except GLib.Error as e:
            core.log(f"sdvd: spawn failed: {e.message}")
            self.running = None
            return
        self.running.wait_async(None, self._done)

    def _done(self, proc, result):
        try:
            proc.wait_finish(result)
        except GLib.Error:
            pass
        rc = proc.get_exit_status() if proc.get_if_exited() else -1
        if rc not in (0, 75):
            core.log(f"sdvd: sdvctl exited {rc}")
        self.running = None
        self.pump()

    # -- UPower -------------------------------------------------------------
    def watch_upower(self, bus: Gio.DBusConnection) -> None:
        def changed(_c, _s, _p, _i, _sig, params):
            iface, props, _inv = params.unpack()
            if iface == "org.freedesktop.UPower" and "OnBattery" in props:
                ob = bool(props["OnBattery"])
                if ob != self.on_battery:
                    self.on_battery = ob
                    core.log(f"sdvd: power source → {'battery' if ob else 'AC'}")
                    # After Omarchy's own per-source profile switch has run.
                    self.debounce("power", 1500, ["power-changed"])

        bus.signal_subscribe("org.freedesktop.UPower", "org.freedesktop.DBus.Properties",
                             "PropertiesChanged", "/org/freedesktop/UPower", None,
                             Gio.DBusSignalFlags.NONE, changed)
        try:
            v = bus.call_sync("org.freedesktop.UPower", "/org/freedesktop/UPower",
                              "org.freedesktop.DBus.Properties", "Get",
                              GLib.Variant("(ss)", ("org.freedesktop.UPower", "OnBattery")),
                              None, Gio.DBusCallFlags.NONE, 2000, None)
            self.on_battery = bool(v.unpack()[0])
        except GLib.Error:
            pass

    # -- logind -------------------------------------------------------------
    def watch_sleep(self, bus: Gio.DBusConnection) -> None:
        def sleep(_c, _s, _p, _i, _sig, params):
            going_down = params.unpack()[0]
            if not going_down:
                core.log("sdvd: resumed")
                self.on_battery = None
                self.debounce("power", 2500, ["power-changed"])

        bus.signal_subscribe("org.freedesktop.login1", "org.freedesktop.login1.Manager",
                             "PrepareForSleep", "/org/freedesktop/login1", None,
                             Gio.DBusSignalFlags.NONE, sleep)

    # -- Hyprland -----------------------------------------------------------
    def watch_hyprland(self) -> None:
        sig = os.environ.get("HYPRLAND_INSTANCE_SIGNATURE")
        if not sig:
            core.log("sdvd: no Hyprland instance; monitor hotplug not watched")
            return
        path = core.RUNTIME_DIR / "hypr" / sig / ".socket2.sock"
        try:
            s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
            s.connect(str(path))
        except OSError as e:
            core.log(f"sdvd: hyprland socket: {e}")
            GLib.timeout_add_seconds(5, lambda: (self.watch_hyprland(), False)[1])
            return
        s.setblocking(False)
        buf = bytearray()

        def readable(fd, cond):
            if cond & (GLib.IO_HUP | GLib.IO_ERR):
                core.log("sdvd: hyprland socket closed")
                s.close()
                GLib.timeout_add_seconds(3, lambda: (self.watch_hyprland(), False)[1])
                return False
            try:
                data = s.recv(65536)
            except BlockingIOError:
                return True
            if not data:
                s.close()
                GLib.timeout_add_seconds(3, lambda: (self.watch_hyprland(), False)[1])
                return False
            buf.extend(data)
            while b"\n" in buf:
                line, _, rest = bytes(buf).partition(b"\n")
                buf[:] = rest
                ev = line.decode(errors="replace").split(">>", 1)[0]
                if ev in ("monitoradded", "monitoraddedv2", "monitorremoved", "monitorremovedv2"):
                    self.debounce("monitor", 1800, ["sync", "-q"])
            return True

        GLib.io_add_watch(s.fileno(), GLib.PRIORITY_DEFAULT, GLib.IO_IN | GLib.IO_HUP | GLib.IO_ERR, readable)

    # -----------------------------------------------------------------------
    def run(self) -> int:
        core.log("sdvd: starting")
        try:
            sysbus = Gio.bus_get_sync(Gio.BusType.SYSTEM, None)
            self.watch_upower(sysbus)
            self.watch_sleep(sysbus)
        except GLib.Error as e:
            core.log(f"sdvd: system bus unavailable: {e.message}")
        self.watch_hyprland()

        # Login: give the shell a moment to come up, then reconcile.
        def boot(tries=[0]):
            tries[0] += 1
            if core.overlay_available() or tries[0] > 20:
                self.enqueue(["sync", "--boot", "-q", "--wait", "10"])
                return False
            return True

        GLib.timeout_add(1000, boot)
        try:
            self.loop.run()
        except KeyboardInterrupt:
            pass
        return 0


def main() -> int:
    return Daemon().run()


if __name__ == "__main__":
    sys.exit(main())
