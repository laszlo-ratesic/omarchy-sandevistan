"""Rapid power events, end to end and in the daemon's event loop.

1. Many `sdvctl power-changed` processes race while the (simulated) power
   source flips: once the storm settles, the recorded mode must match the
   final power source, and nothing may crash or deadlock.
2. The real sdvd Daemon coalesces a burst of events into few runs, and the
   last run always starts after the last event (no lost final transition).

Simulated hardware only (SDV_ROOT); no real tool is reachable.
"""
import json
import os
import subprocess
import sys
import tempfile
import time
import unittest
from pathlib import Path

LIB = Path(__file__).resolve().parent.parent / "lib"


def env_for(root: Path) -> dict:
    (root / "run").mkdir(exist_ok=True)
    (root / "home").mkdir(exist_ok=True)
    return {
        "SDV_ROOT": str(root / "sys-root"),
        "XDG_CONFIG_HOME": str(root / "config"),
        "XDG_STATE_HOME": str(root / "state"),
        "XDG_DATA_HOME": str(root / "data"),
        "XDG_RUNTIME_DIR": str(root / "run"),
        "HOME": str(root / "home"),
        "OMARCHY_PATH": str(root / "no-omarchy"),
        "PATH": str(root / "nobin"),
        "PYTHONPATH": str(LIB),
        "NO_COLOR": "1",
    }


def set_power(root: Path, on_ac: bool):
    base = root / "sys-root/sys/class/power_supply"
    for name, typ, attrs in (("BAT0", "Battery", {"status": "Charging" if on_ac else "Discharging", "scope": "System"}),
                             ("AC", "Mains", {"online": "1" if on_ac else "0"})):
        d = base / name
        d.mkdir(parents=True, exist_ok=True)
        (d / "type").write_text(typ)
        for k, v in attrs.items():
            # Atomic, like sysfs: a reader never sees a half-written value.
            tmp = d / f".{k}.tmp"
            tmp.write_text(v)
            os.replace(tmp, d / k)


class PowerStorm(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.root = Path(self.tmp.name)
        self.env = env_for(self.root)

    def tearDown(self):
        self.tmp.cleanup()

    def sdvctl(self, *args):
        return subprocess.Popen([sys.executable, "-c", "import sys; from sdv.cli import main; sys.exit(main())", *args],
                                env=self.env, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE)

    def run1(self, *args):
        p = self.sdvctl(*args)
        p.communicate(timeout=30)
        return p.returncode

    def mode(self):
        return json.loads((self.root / "state/sandevistan/state.json").read_text())["mode"]

    def storm(self, flips: int, final_ac: bool):
        procs = []
        for i in range(flips):
            on_ac = (i % 2 == 0) if (flips - 1 - i) else final_ac
            set_power(self.root, on_ac)
            procs.append(self.sdvctl("power-changed", "--no-anim"))
            time.sleep(0.01)
        errs = [p.communicate(timeout=60)[1].decode() for p in procs]
        codes = [p.returncode for p in procs]
        # 1 = "partially applied": expected here, the simulated machine has no
        # hyprctl to reload. 75 = still busy after waiting. Never a crash.
        self.assertTrue(all(c in (0, 1, 75) for c in codes), (codes, errs))
        self.assertFalse(any("Traceback" in e for e in errs), errs)

    def test_storm_ending_on_battery_lands_in_stealth(self):
        set_power(self.root, True)
        self.storm(20, final_ac=False)
        self.assertEqual(self.mode(), "stealth")

    def test_storm_ending_on_ac_lands_in_sandevistan(self):
        set_power(self.root, False)
        self.storm(20, final_ac=True)
        self.assertEqual(self.mode(), "sandevistan")

    def test_manual_override_is_cleared_by_the_next_power_change(self):
        set_power(self.root, True)
        self.assertIn(self.run1("set", "stealth", "--no-anim"), (0, 1))
        self.assertEqual(self.mode(), "stealth")       # override against AC
        set_power(self.root, False)
        set_power(self.root, True)
        self.assertIn(self.run1("power-changed", "--no-anim"), (0, 1))
        self.assertEqual(self.mode(), "sandevistan")


try:
    import gi  # noqa: F401
    gi.require_version("Gio", "2.0")
    from gi.repository import GLib
    HAVE_GI = True
except (ImportError, ValueError):
    HAVE_GI = False


@unittest.skipUnless(HAVE_GI, "python-gobject not installed")
class DaemonCoalescing(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.root = Path(self.tmp.name)
        for k, v in env_for(self.root).items():
            os.environ[k] = v
        sys.path.insert(0, str(LIB))
        import importlib
        import sdv.core
        import sdv.daemon
        importlib.reload(sdv.core)
        self.daemon = importlib.reload(sdv.daemon)
        self.log = self.root / "runs.log"
        fake = self.root / "fake-sdvctl"
        # Each run takes 300 ms, like a quick unanimated switch.
        fake.write_text(f"#!{sys.executable}\nimport time,sys\n"
                        f"open({str(self.log)!r},'a').write(f'start {{time.monotonic()}}\\n')\n"
                        "time.sleep(0.3)\n")
        fake.chmod(0o755)
        self.daemon.SDVCTL = str(fake)

    def tearDown(self):
        self.tmp.cleanup()

    def test_burst_coalesces_and_final_event_is_never_lost(self):
        d = self.daemon.Daemon()
        events = []

        def fire(n=[0]):
            events.append(time.monotonic())
            d.debounce("power", 80, ["power-changed"])
            n[0] += 1
            return n[0] < 30  # 30 events, 25 ms apart: one burst...

        def second_burst(n=[0]):
            events.append(time.monotonic())
            d.debounce("power", 80, ["power-changed"])
            n[0] += 1
            return n[0] < 10  # ...and another while the first run is still going

        GLib.timeout_add(25, fire)
        GLib.timeout_add(900, lambda: (GLib.timeout_add(25, second_burst), False)[1])
        GLib.timeout_add(3000, lambda: (d.loop.quit(), False)[1])
        d.loop.run()
        starts = [float(l.split()[1]) for l in self.log.read_text().splitlines()]
        self.assertGreaterEqual(len(starts), 1)
        self.assertLessEqual(len(starts), 3, f"{len(starts)} runs for {len(events)} events")
        self.assertGreater(starts[-1], events[-1], "last run started before the last event")


if __name__ == "__main__":
    unittest.main()
