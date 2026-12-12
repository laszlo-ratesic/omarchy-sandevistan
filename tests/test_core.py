"""Unit tests for sdv.core and the sdvctl decision logic.

Hardware is simulated with a fake /sys, /proc and /dev tree (SDV_ROOT), and
config/state live in a temporary XDG tree, so nothing on the machine running
the tests is read or changed. Run: python3 -m unittest discover -s tests
"""
import importlib
import json
import os
import sys
import tempfile
import types
import unittest
from pathlib import Path

LIB = Path(__file__).resolve().parent.parent / "lib"
sys.path.insert(0, str(LIB))


_ENV_BEFORE = dict(os.environ)


def tearDownModule():
    # fresh() points the environment and sdv.core at a fake system; put both
    # back so later test modules see the real environment (AGENTS.md).
    os.environ.clear()
    os.environ.update(_ENV_BEFORE)
    import sdv.core
    import sdv.cli
    importlib.reload(sdv.core)
    importlib.reload(sdv.cli)


def fresh(root: Path):
    """Import sdv.core/cli against a fake system tree and private XDG dirs."""
    os.environ["SDV_ROOT"] = str(root / "sys-root")
    os.environ["XDG_CONFIG_HOME"] = str(root / "config")
    os.environ["XDG_STATE_HOME"] = str(root / "state")
    os.environ["XDG_DATA_HOME"] = str(root / "data")
    os.environ["XDG_RUNTIME_DIR"] = str(root / "run")
    (root / "run").mkdir(exist_ok=True)
    os.environ["PATH"] = str(root / "nobin")  # no external tools: every call degrades
    # core.py puts $OMARCHY_PATH/bin on PATH: point it at nothing, so no real
    # Omarchy command can ever run from a test, and give it a throwaway $HOME.
    os.environ["OMARCHY_PATH"] = str(root / "no-omarchy")
    os.environ["HOME"] = str(root / "home")
    (root / "home").mkdir(exist_ok=True)
    import sdv.core
    import sdv.cli
    core = importlib.reload(sdv.core)
    cli = importlib.reload(sdv.cli)
    return core, cli


def put(root: Path, rel: str, text: str):
    p = root / "sys-root" / rel.lstrip("/")
    p.parent.mkdir(parents=True, exist_ok=True)
    p.write_text(text)


class Base(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.root = Path(self.tmp.name)
        self.core, self.cli = fresh(self.root)

    def tearDown(self):
        self.tmp.cleanup()


class DaemonUnit(unittest.TestCase):
    def test_unit_does_not_block_omarchy_privileged_theme_steps(self):
        # Regression: NoNewPrivileges made every automatic switch fail Omarchy's
        # pkexec theme steps (browser colours, boot splash) and raise a notification.
        unit = (Path(__file__).resolve().parent.parent / "systemd" / "sandevistan.service").read_text()
        active = [l.strip() for l in unit.splitlines() if l.strip() and not l.strip().startswith("#")]
        for key in ("NoNewPrivileges", "RestrictSUIDSGID", "CapabilityBoundingSet", "SystemCallFilter"):
            self.assertFalse(any(l.startswith(key + "=") for l in active), f"{key} breaks Omarchy's pkexec steps")


class Isolation(Base):
    def test_no_real_system_tool_is_reachable(self):
        import shutil
        for tool in ("omarchy-theme-set", "hyprctl", "omarchy-shell", "powerprofilesctl", "busctl", "brightnessctl"):
            self.assertIsNone(shutil.which(tool), f"{tool} reachable from tests")
        import pwd
        # HOME must point into the test's temporary root, never at the real home
        # (from the password database, which no environment variable can fake).
        real_home = Path(pwd.getpwuid(os.getuid()).pw_dir).resolve()
        home = Path(os.environ["HOME"]).resolve()
        self.assertNotEqual(home, real_home)
        self.assertTrue(home.is_relative_to(self.root.resolve()), f"HOME={home} outside the test root")


class PowerSource(Base):
    def supply(self, name, typ, **attrs):
        put(self.root, f"/sys/class/power_supply/{name}/type", typ)
        for k, v in attrs.items():
            put(self.root, f"/sys/class/power_supply/{name}/{k}", v)

    def test_desktop_without_battery_is_ac(self):
        self.assertTrue(self.core.on_ac())
        self.assertEqual(self.core.auto_target(), "sandevistan")

    def test_laptop_unplugged(self):
        self.supply("BAT0", "Battery", status="Discharging", capacity="80")
        self.supply("ADP0", "Mains", online="0")
        self.assertFalse(self.core.on_ac())
        self.assertEqual(self.core.auto_target(), "stealth")

    def test_laptop_plugged(self):
        self.supply("BAT0", "Battery", status="Charging", capacity="80")
        self.supply("ADP0", "Mains", online="1")
        self.assertTrue(self.core.on_ac())

    def test_usb_c_only_charger(self):
        self.supply("BAT0", "Battery", status="Charging")
        self.supply("ucsi-source-psy-USBC000:001", "USB", online="1")
        self.assertTrue(self.core.on_ac())

    def test_peripheral_battery_is_not_the_system_battery(self):
        self.supply("hidpp_battery_0", "Battery", scope="Device", status="Discharging", capacity="40")
        self.assertFalse(self.core.has_battery())
        self.assertTrue(self.core.on_ac())
        self.assertEqual(self.core.battery(), {})

    def test_battery_only_firmware_uses_charge_state(self):
        self.supply("BAT1", "Battery", status="Discharging")
        self.assertFalse(self.core.on_ac())


class Gpu(Base):
    def pci(self, addr, vendor, cls, boot_vga=None):
        d = f"/sys/bus/pci/devices/{addr}"
        put(self.root, f"{d}/vendor", vendor)
        put(self.root, f"{d}/class", cls)
        put(self.root, f"{d}/power/control", "on")
        put(self.root, f"{d}/power/runtime_status", "active")
        put(self.root, f"{d}/power_state", "D0")
        if boot_vga is not None:
            put(self.root, f"{d}/boot_vga", boot_vga)

    def test_single_gpu_is_never_managed(self):
        self.pci("0000:01:00.0", "0x10de", "0x030000", "1")
        self.assertIsNone(self.core.find_gpu())
        self.assertEqual(self.core.set_gpu("auto"), (True, "no hybrid-graphics dGPU: skipped"))

    def test_hybrid_intel_nvidia(self):
        self.pci("0000:00:02.0", "0x8086", "0x030000", "1")
        self.pci("0000:01:00.0", "0x10de", "0x030200", "0")
        put(self.root, "/proc/driver/nvidia/gpus/0000:01:00.0/information", "Model: \t NVIDIA GeForce RTX 4060 Laptop GPU\n")
        put(self.root, "/proc/driver/nvidia/gpus/0000:01:00.0/power", "Runtime D3 status:          Enabled (fine-grained)\n")
        g = self.core.find_gpu()
        self.assertEqual((g.address, g.name, g.nvidia), ("0000:01:00.0", "RTX 4060", True))
        self.assertTrue(g.rtd3().startswith("Enabled"))

    def test_hybrid_amd_dgpu(self):
        self.pci("0000:00:02.0", "0x8086", "0x030000", "1")
        self.pci("0000:03:00.0", "0x1002", "0x038000", "0")
        g = self.core.find_gpu()
        self.assertEqual((g.address, g.name, g.rtd3()), ("0000:03:00.0", "AMD GPU", "driver default"))

    def test_policy_write_and_unmanaged(self):
        self.pci("0000:00:02.0", "0x8086", "0x030000", "1")
        self.pci("0000:01:00.0", "0x10de", "0x030200", "0")
        self.assertEqual(self.core.set_gpu("auto"), (True, "auto"))
        self.assertEqual(self.core.find_gpu().control(), "auto")
        self.assertEqual(self.core.set_gpu("auto"), (True, "already auto"))
        self.assertEqual(self.core.set_gpu(""), (True, "unmanaged"))


class Displays(Base):
    MONS = [
        {"name": "eDP-1", "width": 2880, "height": 1800, "refreshRate": 120.0, "scale": 1.5, "focused": False,
         "availableModes": ["2880x1800@120.00Hz", "2880x1800@60.00Hz", "1920x1200@60.00Hz"]},
        {"name": "DP-3", "width": 2560, "height": 1440, "refreshRate": 144.0, "scale": 1.0, "focused": True,
         "availableModes": ["2560x1440@144.00Hz", "2560x1440@59.95Hz"]},
    ]

    def test_pick_mode_stays_on_current_resolution(self):
        m = self.MONS[0]
        self.assertEqual(self.core.pick_mode(m, "max"), "2880x1800@120")
        self.assertEqual(self.core.pick_mode(m, "min"), "2880x1800@60")
        self.assertEqual(self.core.pick_mode(m, 75), "2880x1800@60")
        self.assertEqual(self.core.pick_mode(self.MONS[1], 60), "2560x1440@59.95")

    def test_targets(self):
        t = self.core.target_monitors
        self.assertEqual([m["name"] for m in t("internal", self.MONS)], ["eDP-1"])
        self.assertEqual([m["name"] for m in t("all", self.MONS)], ["eDP-1", "DP-3"])
        self.assertEqual([m["name"] for m in t("DP-3", self.MONS)], ["DP-3"])
        self.assertEqual(t("internal", self.MONS[1:]), [])  # desktop: nothing managed by default
        self.assertEqual(self.core.primary_monitor(self.MONS[1:])["name"], "DP-3")

    def test_unmanaged_and_missing_tools_degrade(self):
        self.assertEqual(self.core.set_refresh(""), (True, "unmanaged"))
        ok, msg = self.core.set_refresh("max")  # no hyprctl on PATH: no monitors
        self.assertTrue(ok)
        self.assertIn("skipped", msg)
        self.assertEqual(self.core.set_profile("performance"), (True, "power-profiles-daemon not running: skipped"))
        self.assertTrue(self.core.set_brightness(50)[0])
        self.assertTrue(self.core.set_wallpaper_motion(False)[0])


class PowerProfiles(Base):
    """power-profiles-daemon over D-Bus, with a fake busctl on PATH."""

    def fake_busctl(self, active="balanced", profiles=("power-saver", "balanced"), bus="org.freedesktop.UPower.PowerProfiles"):
        b = self.root / "nobin"
        b.mkdir(exist_ok=True)
        state = self.root / "ppd-active"
        state.write_text(active)
        prof = json.dumps({"type": "aa{sv}", "data": [{"Profile": {"type": "s", "data": p}} for p in profiles]})
        (b / "busctl").write_text(f"""#!/bin/sh
echo "$@" >> {self.root}/busctl.log
case "$*" in
  *"{bus}"*ActiveProfile) read -r v < {state}; printf '{{"type":"s","data":"%s"}}' "$v" ;;
  *"{bus}"*Profiles) printf '%s' '{prof}' ;;
  *set-property*"{bus}"*) echo "$8" > {state} ;;
  *) exit 1 ;;
esac
""")
        (b / "busctl").chmod(0o755)
        return state

    def test_reads_and_sets_over_dbus(self):
        state = self.fake_busctl()
        self.assertEqual(self.core.get_profile(), "balanced")
        self.assertEqual(self.core.available_profiles(), ["power-saver", "balanced"])
        self.assertTrue(self.core.set_profile("power-saver")[0])
        self.assertEqual(state.read_text().strip(), "power-saver")

    def test_missing_profile_falls_back_to_balanced(self):
        state = self.fake_busctl(active="power-saver")
        ok, _ = self.core.set_profile("performance")  # no platform profile driver
        self.assertTrue(ok)
        self.assertEqual(state.read_text().strip(), "balanced")

    def test_legacy_bus_name(self):
        state = self.fake_busctl(bus="net.hadess.PowerProfiles")
        self.assertTrue(self.core.set_profile("power-saver")[0])
        self.assertEqual(state.read_text().strip(), "power-saver")

    def test_already_set_is_a_no_op(self):
        self.fake_busctl(active="balanced")
        self.assertEqual(self.core.set_profile("balanced"), (True, "already balanced"))
        self.assertNotIn("set-property", (self.root / "busctl.log").read_text())


class Config(Base):
    def write(self, text):
        self.core.CONFIG_FILE.parent.mkdir(parents=True, exist_ok=True)
        self.core.CONFIG_FILE.write_text(text)

    def test_defaults_are_valid(self):
        cfg, warnings = self.core.validate(self.core.DEFAULT_CONFIG)
        self.assertEqual(warnings, [])
        self.assertEqual(cfg, self.core.DEFAULT_CONFIG)

    def test_invalid_values_fall_back_per_key(self):
        self.write('[general]\nvolume = "loud"\nspeed = 9\nbogus = 1\n[stealth]\nrefresh = "60Hz"\ngpu = "off"\nname = "GHOST"\n[extra]\nx = 1\n')
        cfg, warnings = self.core.load_config_checked()
        self.assertEqual(cfg["general"]["volume"], 0.55)
        self.assertEqual(cfg["general"]["speed"], 1.0)
        self.assertEqual(cfg["stealth"]["refresh"], 60)
        self.assertEqual(cfg["stealth"]["gpu"], "auto")
        self.assertEqual(cfg["stealth"]["name"], "GHOST")
        self.assertEqual(len(warnings), 6)

    def test_broken_toml_and_non_table_section(self):
        self.write("[general\nauto = ")
        cfg, warnings = self.core.load_config_checked()
        self.assertEqual(cfg, self.core.DEFAULT_CONFIG)
        self.assertTrue(warnings)
        self.write('sandevistan = "x"\n')
        cfg, warnings = self.core.load_config_checked()
        self.assertEqual(cfg["sandevistan"], self.core.DEFAULT_CONFIG["sandevistan"])

    def test_set_value_keeps_comments_and_order(self):
        self.write("# mine\n[general]\n# keep me\nauto = true   \n\n[stealth]\nrefresh = 48\n")
        self.core.set_config_value("general", "auto", False)
        self.core.set_config_value("stealth", "profile", "balanced")
        self.core.set_config_value("sandevistan", "brightness", 90)
        text = self.core.CONFIG_FILE.read_text()
        self.assertIn("# mine\n[general]\n# keep me\nauto = false\n", text)
        self.assertIn('[stealth]\nrefresh = 48\nprofile = "balanced"\n', text)
        self.assertIn("[sandevistan]\nbrightness = 90", text)
        cfg, warnings = self.core.load_config_checked()
        self.assertEqual((cfg["general"]["auto"], cfg["stealth"]["refresh"], warnings), (False, 48, []))

    def test_cli_rejects_invalid_set(self):
        a = types.SimpleNamespace(action="set", key="stealth.refresh", value="fast")
        self.assertEqual(self.cli.cmd_config(a), 2)
        a = types.SimpleNamespace(action="set", key="stealth.name", value="12345")
        self.assertEqual(self.cli.cmd_config(a), 0)
        self.assertEqual(self.core.load_config()["stealth"]["name"], "12345")


class Policy(Base):
    """Auto/override decisions with the switch itself replaced by a recorder."""

    def setUp(self):
        super().setUp()
        self.calls = []

        def fake_apply(mode, *, animate, source, cfg=None, state=None):
            self.calls.append((mode, source))
            state = dict(state or {})
            state["mode"] = mode
            self.core.save_state(state, cfg)
            return self.core.Result(mode)

        self.core.apply = fake_apply
        self.core.should_animate = lambda *a, **k: False
        self.core.notify = lambda *a, **k: None

    def args(self, **kw):
        base = dict(no_anim=True, anim=False, hold=False, force=False, quiet=True)
        base.update(kw)
        return types.SimpleNamespace(**base)

    def start(self, mode, ac, auto=True, override=False):
        self.core.set_config_value("general", "auto", auto)
        self.core.save_state({"mode": mode, "override": override})
        self.core.on_ac = lambda: ac
        self.calls.clear()

    def state(self):
        return self.core.load_state()

    def test_unplug_switches_to_stealth(self):
        self.start("sandevistan", ac=False)
        self.cli.cmd_power_changed(self.args())
        self.assertEqual((self.state()["mode"], self.calls), ("stealth", [("stealth", "auto")]))

    def test_plug_in_clears_override(self):
        self.start("stealth", ac=True, override=True)
        self.cli.cmd_power_changed(self.args())
        self.assertEqual(self.state()["mode"], "sandevistan")
        self.assertFalse(self.state()["override"])

    def test_manual_mode_ignores_power(self):
        self.start("sandevistan", ac=False, auto=False)
        self.cli.cmd_power_changed(self.args())
        self.assertEqual((self.state()["mode"], self.calls), ("sandevistan", []))

    def test_manual_switch_against_auto_is_override(self):
        self.start("sandevistan", ac=True)
        self.cli.cmd_set(self.args(mode="stealth"))
        self.assertTrue(self.state()["override"])
        self.cli.cmd_toggle(self.args())
        self.assertEqual(self.state()["mode"], "sandevistan")
        self.assertFalse(self.state()["override"])

    def test_hold_turns_auto_off(self):
        self.start("sandevistan", ac=True)
        self.cli.cmd_set(self.args(mode="stealth", hold=True))
        self.assertFalse(self.core.load_config()["general"]["auto"])
        self.assertFalse(self.state()["override"])

    def test_reboot_clears_override_and_follows_ac(self):
        self.start("stealth", ac=True, override=True)
        self.cli.cmd_sync(types.SimpleNamespace(boot=True, quiet=True, wait=0))
        self.assertEqual(self.state()["mode"], "sandevistan")
        self.assertEqual(self.calls, [("sandevistan", "boot")])

    def test_busy_lock_is_reported_not_lost(self):
        self.start("sandevistan", ac=False)
        self.cli.AUTO_WAIT = 0.3
        with self.core.Lock():
            rc = self.cli.cmd_power_changed(self.args())
        self.assertEqual(rc, 75)  # sdvd logs it; a real one waits AUTO_WAIT seconds
        self.cli.cmd_power_changed(self.args())
        self.assertEqual(self.state()["mode"], "stealth")

    def test_look_file_follows_config(self):
        self.start("sandevistan", ac=True)
        self.core.set_config_value("stealth", "look", False)
        self.cli.cmd_set(self.args(mode="stealth"))
        self.assertEqual(self.core.LOOK_FILE.read_text().strip(), "none")


class Apply(Base):
    """The real apply() with every external tool missing: it must finish,
    record each step, and never raise."""

    def test_apply_degrades_without_tools(self):
        cfg = self.core.load_config()
        res = self.core.apply("stealth", animate=False, source="test", cfg=cfg, state={"mode": "sandevistan"})
        self.assertEqual(res.mode, "stealth")
        self.assertEqual(self.core.load_state()["mode"], "stealth")
        for step in ("profile", "gpu", "refresh", "brightness", "wallpaper", "theme", "look"):
            self.assertIn(step, res.steps)
        self.assertTrue(res.steps["gpu"]["ok"])
        self.assertTrue(res.steps["theme"]["ok"])  # theme not installed: skipped, not failed

    def test_refresh_reverted_by_reload_is_reapplied(self):
        calls = []
        answers = iter([(True, "eDP-1 2560x1600@60"), (True, "eDP-1 2560x1600@60")])
        self.core.set_refresh = lambda r, d="internal": (calls.append(r), next(answers))[1]
        res = self.core.apply("stealth", animate=False, source="test", cfg=self.core.load_config(), state={})
        self.assertEqual(calls, [60, 60])
        self.assertIn("re-applied after reload", res.steps["refresh"]["msg"])

    def test_refresh_not_reapplied_when_it_held(self):
        calls = []
        answers = iter([(True, "eDP-1 2560x1600@60"), (True, "eDP-1 already 60 Hz")])
        self.core.set_refresh = lambda r, d="internal": (calls.append(r), next(answers))[1]
        res = self.core.apply("stealth", animate=False, source="test", cfg=self.core.load_config(), state={})
        self.assertEqual(len(calls), 2)
        self.assertNotIn("re-applied", res.steps["refresh"]["msg"])

    def test_panel_settings_opt_out_detected(self):
        mon = self.core.CONFIG_DIR.parent / "hypr" / "monitors.lua"
        mon.parent.mkdir(parents=True, exist_ok=True)
        mon.write_text("-- omarchy_monitor_panel_settings = false\n")
        self.assertFalse(self.core.panel_settings_disabled())  # commented out
        mon.write_text("omarchy_monitor_panel_settings = false\n")
        self.assertTrue(self.core.panel_settings_disabled())

    def fake_theme_set(self):
        b = self.root / "nobin"
        b.mkdir(exist_ok=True)
        (b / "omarchy-theme-set").write_text(f"#!/bin/sh\necho \"$1\" >> {self.root}/theme-set.log\n")
        (b / "omarchy-theme-set").chmod(0o755)
        return self.root / "theme-set.log"

    def test_custom_theme_is_applied(self):
        log = self.fake_theme_set()
        (self.core.OMARCHY_THEMES / "my-dark").mkdir(parents=True)
        ok, msg, reloaded = self.core.set_theme("my-dark")
        self.assertTrue(ok and reloaded)
        self.assertEqual(log.read_text().split(), ["my-dark"])

    def test_missing_theme_is_skipped_not_failed(self):
        log = self.fake_theme_set()
        self.assertEqual(self.core.set_theme("gone")[:2], (True, "theme gone not installed: skipped"))
        self.assertFalse(log.exists())

    def test_disabled_theme_switching_never_calls_omarchy(self):
        log = self.fake_theme_set()
        self.core.set_config_value("stealth", "theme", "")
        res = self.core.apply("stealth", animate=False, source="test", cfg=self.core.load_config(), state={})
        self.assertEqual(res.steps["theme"]["msg"], "theme unmanaged")
        self.assertFalse(log.exists())

    def test_payload_has_no_host_by_default(self):
        put(self.root, "/sys/class/dmi/id/product_name", "Secret Laptop 9000")
        p = self.core.overlay_payload(self.core.telemetry(), "sandevistan", self.core.load_config())
        self.assertEqual(p["host"], "")
        self.assertEqual(p["name"], "SANDEVISTAN")


if __name__ == "__main__":
    unittest.main()
