"""Unit tests for the structured interfaces CONTROL DECK is built on:
config view and reset, capabilities, themes, thumbnails, doctor checks, the
sanitized report, the Omarchy menu entry, and the panel command.

Everything runs against a fake system tree and private XDG dirs (see
test_core.fresh), so nothing on the machine running the tests is touched.
"""
import contextlib
import io
import json
import os
import subprocess
import sys
import threading
import types
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from test_core import Base, put  # noqa: E402

LIB = Path(__file__).resolve().parent.parent / "lib"


def run_cli(cli, argv):
    out, err = io.StringIO(), io.StringIO()
    with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
        try:
            rc = cli.main(argv)
        except SystemExit as e:
            rc = e.code
    return rc, out.getvalue(), err.getvalue()


class ConfigView(Base):
    def write(self, text):
        self.core.CONFIG_FILE.parent.mkdir(parents=True, exist_ok=True)
        self.core.CONFIG_FILE.write_text(text)

    def test_view_without_a_config_file(self):
        v = self.core.config_view()
        self.assertFalse(v["exists"])
        self.assertEqual(v["values"], self.core.DEFAULT_CONFIG)
        self.assertEqual(v["warnings"], [])
        self.assertIn("allowed", v)

    def test_view_reports_invalid_values_and_falls_back(self):
        self.write('[stealth]\nrefresh = "fast"\nname = "GHOST"\n')
        v = self.core.config_view()
        self.assertEqual(v["values"]["stealth"]["refresh"], self.core.DEFAULT_CONFIG["stealth"]["refresh"])
        self.assertEqual(v["values"]["stealth"]["name"], "GHOST")
        self.assertEqual(len(v["warnings"]), 1)

    def test_show_json_is_valid_json(self):
        rc, out, _ = run_cli(self.cli, ["config", "show", "--json"])
        self.assertEqual(rc, 0)
        self.assertIn("values", json.loads(out))

    def test_reset_section_keeps_comments_unknown_keys_and_auto(self):
        self.write("# top\n[general]\n# mine\nauto = false\nspeed = 1.7\nmystery = 3\n\n[stealth]\nname = \"GHOST\"\n")
        changed = self.core.reset_section("general")
        self.assertEqual(changed, ["speed"])
        text = self.core.CONFIG_FILE.read_text()
        for kept in ("# top", "# mine", "auto = false", "mystery = 3", 'name = "GHOST"'):
            self.assertIn(kept, text)
        self.assertEqual(self.core.load_config()["general"]["speed"], 1.0)
        self.assertEqual(self.core.reset_section("general"), [])

    def test_reset_mode_section(self):
        self.write('[stealth]\nname = "GHOST"\ntagline = "boo"\n')
        self.assertEqual(sorted(self.core.reset_section("stealth")), ["name", "tagline"])
        self.assertEqual(self.core.load_config()["stealth"]["name"], self.core.DEFAULT_CONFIG["stealth"]["name"])

    def test_reset_unknown_section_refused(self):
        with self.assertRaises(ValueError):
            self.core.reset_section("bogus")
        rc, _, err = run_cli(self.cli, ["config", "reset", "bogus"])
        self.assertEqual(rc, 2)

    def test_signature_defaults_follow_the_installed_bundled_theme(self):
        themes = self.core.OMARCHY_THEMES
        (themes / "stealth-sdv").mkdir(parents=True)
        self.core.INSTALL_FILE.parent.mkdir(parents=True, exist_ok=True)
        self.core.INSTALL_FILE.write_text(json.dumps({"themes": {"stealth": "stealth-sdv", "sandevistan": "gone"}}))
        sig = self.core.signature_defaults()
        self.assertEqual(sig["stealth"]["theme"], "stealth-sdv")
        # A recorded theme that no longer exists is not offered as a default.
        self.assertEqual(sig["sandevistan"]["theme"], self.core.DEFAULT_CONFIG["sandevistan"]["theme"])

    def test_signature_defaults_survive_a_broken_install_record(self):
        self.core.INSTALL_FILE.parent.mkdir(parents=True, exist_ok=True)
        self.core.INSTALL_FILE.write_text("{not json")
        self.assertEqual(self.core.signature_defaults(), self.core.DEFAULT_CONFIG)

    def test_values_starting_with_a_dash_and_unicode(self):
        rc, _, _ = run_cli(self.cli, ["config", "set", "stealth.tagline", "--", "-quiet-"])
        self.assertEqual(rc, 0)
        rc, _, _ = run_cli(self.cli, ["config", "set", "sandevistan.tagline", "神経加速 // \"quoted\""])
        self.assertEqual(rc, 0)
        cfg, warnings = self.core.load_config_checked()
        self.assertEqual((cfg["stealth"]["tagline"], cfg["sandevistan"]["tagline"], warnings),
                         ("-quiet-", '神経加速 // "quoted"', []))
        self.assertIn("神経加速", self.core.CONFIG_FILE.read_text())

    def test_injection_shaped_values_are_data(self):
        evil = '"; rm -rf ~ #\n[general]\nauto = false'
        rc, _, _ = run_cli(self.cli, ["config", "set", "stealth.tagline", evil[:60]])
        cfg, warnings = self.core.load_config_checked()
        # Either refused, or stored literally: never a new key or section.
        self.assertTrue(cfg["general"]["auto"])
        if rc == 0:
            self.assertEqual(cfg["stealth"]["tagline"], evil[:60])
        self.assertEqual(warnings, [])

    def test_concurrent_writers_lose_nothing(self):
        self.write("[general]\n# keep\n")
        keys = [("sandevistan", "name", f"N{i}") for i in range(6)] + \
               [("stealth", "tagline", f"T{i}") for i in range(6)] + \
               [("general", "volume", 0.1 * i) for i in range(1, 7)]
        errors = []

        def worker(sec, key, val):
            try:
                self.core.set_config_value(sec, key, val)
            except Exception as e:  # pragma: no cover - reported below
                errors.append(e)
        threads = [threading.Thread(target=worker, args=k) for k in keys]
        for t in threads:
            t.start()
        for t in threads:
            t.join()
        self.assertEqual(errors, [])
        cfg, warnings = self.core.load_config_checked()
        self.assertEqual(warnings, [])
        self.assertIn("# keep", self.core.CONFIG_FILE.read_text())
        self.assertTrue(cfg["sandevistan"]["name"].startswith("N"))
        self.assertTrue(cfg["stealth"]["tagline"].startswith("T"))

    def test_concurrent_processes_keep_every_key(self):
        # Separate processes each set a different key: none may be lost.
        self.write("[general]\n")
        env = dict(os.environ, PYTHONPATH=str(LIB))
        code = "import sys; from sdv import core; core.set_config_value('sandevistan', sys.argv[1], sys.argv[2])"
        keys = ["name", "tagline", "theme"]
        procs = [subprocess.Popen([sys.executable, "-c", code, k, f"v{k}"], env=env) for k in keys]
        self.assertEqual([p.wait(timeout=20) for p in procs], [0, 0, 0])
        raw = self.core.CONFIG_FILE.read_text()
        for k in keys:
            self.assertIn(f'{k} = "v{k}"', raw)


class Capabilities(Base):
    def test_bare_machine(self):
        c = self.core.capabilities()
        json.dumps(c)  # serialisable
        self.assertIsNone(c["gpu"])
        self.assertFalse(c["backlight"])
        self.assertFalse(any(c["tools"].values()))
        self.assertEqual(c["displays"], [])

    def test_unwritable_hybrid_gpu_is_described_not_touched(self):
        for addr, vendor, cls, vga in (("0000:00:02.0", "0x8086", "0x030000", "1"), ("0000:01:00.0", "0x10de", "0x030200", "0")):
            d = f"/sys/bus/pci/devices/{addr}"
            put(self.root, f"{d}/vendor", vendor)
            put(self.root, f"{d}/class", cls)
            put(self.root, f"{d}/boot_vga", vga)
            put(self.root, f"{d}/power/control", "auto")
            put(self.root, f"{d}/power/runtime_status", "suspended")
        ctl = self.root / "sys-root/sys/bus/pci/devices/0000:01:00.0/power/control"
        ctl.chmod(0o444)
        try:
            c = self.core.capabilities()
        finally:
            ctl.chmod(0o644)
        self.assertEqual(c["gpu"]["runtime"], "suspended")
        self.assertEqual(c["gpu"]["control"], "auto")
        if os.getuid() != 0:
            self.assertFalse(c["gpu"]["writable"])
        self.assertEqual(ctl.read_text(), "auto")

    def test_cli_json(self):
        rc, out, _ = run_cli(self.cli, ["capabilities", "--json"])
        self.assertEqual(rc, 0)
        self.assertIn("displays", json.loads(out))


class Themes(Base):
    def theme(self, name, files=(), colors=None, user=True):
        base = self.core.OMARCHY_THEMES if user else self.root / "no-omarchy/themes"
        d = base / name
        d.mkdir(parents=True, exist_ok=True)
        for f in files:
            (d / f).parent.mkdir(parents=True, exist_ok=True)
            (d / f).write_bytes(b"x")
        if colors is not None:
            (d / "colors.toml").write_text(colors)
        return d

    def test_missing_theme_dirs(self):
        self.assertEqual(self.core.themes(), [])

    def test_media_palette_and_flags(self):
        self.theme("neon", ["backgrounds/b.png", "backgrounds/a.jpg"], 'accent = "#FF00AA"\nbackground = "nope"\nmode = "dark"\n')
        self.theme("loops", ["backgrounds/x.mp4"])
        self.theme("bare", ["preview.png"], "not = [toml")
        t = {x["name"]: x for x in self.core.themes()}
        self.assertTrue(t["neon"]["image"].endswith("backgrounds/a.jpg"))
        self.assertEqual(t["neon"]["palette"], {"accent": "#ff00aa", "mode": "dark"})
        self.assertTrue(t["loops"]["video_only"])
        self.assertEqual(t["loops"]["image"], "")
        self.assertTrue(t["bare"]["image"].endswith("preview.png"))
        self.assertEqual(t["bare"]["palette"], {})

    def test_user_theme_shadows_builtin_and_bundled_sort_first(self):
        self.theme("tokyo-night", user=False)
        self.theme("tokyo-night")
        d = self.theme("stealth-sdv")
        (d / ".sandevistan").write_text(json.dumps({"bundled": "stealth", "files": {}}))
        self.theme("aaa")
        t = self.core.themes()
        self.assertEqual(t[0]["name"], "stealth-sdv")
        self.assertEqual(t[0]["bundled"], "stealth")
        tn = [x for x in t if x["name"] == "tokyo-night"]
        self.assertEqual((len(tn), tn[0]["source"]), (1, "user"))

    def test_odd_names_are_skipped_and_nothing_is_written(self):
        self.theme("bad name; rm")
        self.theme(".hidden")
        before = sorted(p for p in self.core.OMARCHY_THEMES.rglob("*"))
        names = [x["name"] for x in self.core.themes()]
        self.assertNotIn(".hidden", names)
        self.assertNotIn("bad name; rm", names)
        self.assertEqual(before, sorted(p for p in self.core.OMARCHY_THEMES.rglob("*")))

    def test_thumbnail_without_any_thumbnailer(self):
        d = self.theme("neon", ["backgrounds/a.jpg"])
        self.assertEqual(self.core.make_thumb(str(d / "backgrounds/a.jpg")), "")
        self.assertEqual(self.core.make_thumb(str(d / "missing.jpg")), "")
        rc, out, _ = run_cli(self.cli, ["themes", "--json", "--thumbs"])
        self.assertEqual(rc, 0)
        self.assertEqual(json.loads(out)[0]["name"], "neon")

    def test_thumbnail_key_changes_with_the_image(self):
        d = self.theme("neon", ["backgrounds/a.jpg"])
        img = d / "backgrounds/a.jpg"
        k1 = self.core.thumb_path(str(img))
        img.write_bytes(b"different and longer")
        self.assertNotEqual(k1, self.core.thumb_path(str(img)))
        self.assertTrue(str(k1).startswith(str(self.core.THUMB_DIR)))


class Doctor(Base):
    def test_checks_are_structured_and_json(self):
        checks = self.core.doctor_checks()
        self.assertTrue(checks)
        for c in checks:
            self.assertEqual(set(c) >= {"group", "status", "label", "detail", "help"}, True)
            self.assertIn(c["status"], ("ok", "warn", "fail"))
            self.assertIn(c["group"], ("integration", "capabilities"))
        rc, out, _ = run_cli(self.cli, ["doctor", "--json"])
        self.assertEqual([c["label"] for c in json.loads(out)["checks"]], [c["label"] for c in checks])

    def test_invalid_config_is_flagged_with_help(self):
        # Invalid values fall back per key, so it's a note with help, not a failure.
        self.core.CONFIG_FILE.parent.mkdir(parents=True, exist_ok=True)
        self.core.CONFIG_FILE.write_text("[general\n")
        cfg, warnings = self.core.load_config_checked()
        bad = [c for c in self.core.doctor_checks(cfg, warnings) if c["label"].startswith("config")]
        self.assertEqual(bad[0]["status"], "warn")
        self.assertTrue(bad[0]["help"])

    def test_deck_is_checked_apart_from_the_transition_service(self):
        # Issue #1: the service answered, so every check was green, while the deck didn't open.
        answers = {("sandevistan", "phase"): "idle", ("sandevistan-deck", "status"): None}
        self.core.shell_call = lambda target, method, *a, **k: answers[(target, method)]
        deck = [c for c in self.core.doctor_checks() if c["label"] == "CONTROL DECK in the shell"]
        self.assertEqual(deck[0]["status"], "fail")
        self.assertTrue(deck[0]["help"])
        answers[("sandevistan-deck", "status")] = "closed"
        deck = [c for c in self.core.doctor_checks() if c["label"] == "CONTROL DECK in the shell"]
        self.assertEqual(deck[0]["status"], "ok")


class Report(Base):
    def test_identifiers_are_scrubbed(self):
        user = "zedkowalski"
        host = "zed-laptop-77"
        home = "/" + "home/" + user
        os.environ["USER"] = user
        os.environ["HOME"] = home
        self.core.HOME = Path(home)
        mid = "0123456789abcdef0123456789abcdef"
        put(self.root, "/etc/machine-id", mid + "\n")
        text = (f"{home}/.config/x {user} on {host} id {mid} mac 3c:22:fb:01:02:03 "
                f"ip 192.168.1.20 mail z.k@example.org other /" + "home/someone/x")
        orig = self.core.socket.gethostname
        self.core.socket.gethostname = lambda: host
        try:
            out = self.core.scrub(text)
        finally:
            self.core.socket.gethostname = orig
        for leaked in (user, host, mid, "3c:22:fb", "192.168", "example.org", "someone"):
            self.assertNotIn(leaked, out)
        self.assertIn("~/.config/x", out)

    def test_report_has_no_config_values_or_paths(self):
        self.core.CONFIG_FILE.parent.mkdir(parents=True, exist_ok=True)
        self.core.CONFIG_FILE.write_text('[stealth]\nname = "MYSECRETNAME"\ntagline = "private words"\n'
                                         'theme = "my-private-theme"\nrefresh = "bad"\n')
        self.core.LOG_FILE.parent.mkdir(parents=True, exist_ok=True)
        self.core.LOG_FILE.write_text(f"switch to MYSECRETNAME failed in {os.environ['HOME']}/x\n")
        r = self.core.report()
        for leaked in ("MYSECRETNAME", "private words", "my-private-theme", "'bad'", os.environ["HOME"], str(self.root)):
            self.assertNotIn(leaked, r)
        self.assertIn("stealth.name", r)  # which keys differ, not their values

    def test_public_words_are_not_redacted(self):
        # A mode pointed at a theme with a public name (here: the other mode's
        # bundled name) must not blank out section names or the version line.
        self.core.CONFIG_FILE.parent.mkdir(parents=True, exist_ok=True)
        self.core.CONFIG_FILE.write_text('[stealth]\ntheme = "sandevistan"\nname = "stealthy"\n')
        r = self.core.report()
        self.assertIn("- sandevistan: ", r)
        self.assertIn("stealth.theme", r)
        self.assertNotIn("stealthy", r)

    def test_report_cli_prints_without_clipboard_tool(self):
        rc, out, err = run_cli(self.cli, ["report", "--copy"])
        self.assertEqual(rc, 0)
        self.assertIn("SANDEVISTAN", out.upper())


class Panel(Base):
    def test_panel_without_the_shell(self):
        rc, _, err = run_cli(self.cli, ["panel", "open"])
        self.assertEqual(rc, 1)
        self.assertIn("didn't answer", err)

    def test_section_only_with_open(self):
        rc, _, err = run_cli(self.cli, ["panel", "close", "modes"])
        self.assertEqual(rc, 2)
        rc, _, _ = run_cli(self.cli, ["panel", "open", "nowhere"])
        self.assertEqual(rc, 2)

    def test_panel_passes_argv_to_the_shell(self):
        calls = []
        self.core.shell_call = lambda *a, **k: calls.append(a) or "opened"
        self.assertEqual(run_cli(self.cli, ["panel", "open", "effects"])[0], 0)
        self.assertEqual(run_cli(self.cli, ["panel"])[0], 0)
        self.assertEqual(calls, [("sandevistan-deck", "show", "effects"), ("sandevistan-deck", "toggle")])
        self.core.shell_call = lambda *a, **k: "error: unknown section x"
        self.assertEqual(run_cli(self.cli, ["panel", "status"])[0], 1)


class Busy(Base):
    def test_switch_while_another_runs_reports_busy(self):
        with self.core.Lock():
            rc, _, err = run_cli(self.cli, ["set", "stealth"])
        self.assertEqual(rc, 75)

    def test_failed_command_is_an_error_not_success(self):
        rc, _, err = run_cli(self.cli, ["config", "set", "stealth.refresh", "fast"])
        self.assertEqual(rc, 2)
        self.assertTrue(err)


class Menu(unittest.TestCase):
    def setUp(self):
        import tempfile
        self.tmp = tempfile.TemporaryDirectory()
        self.dir = Path(self.tmp.name)
        sys.path.insert(0, str(LIB))
        import sdv.menu as menu
        self.menu = menu

    def tearDown(self):
        self.tmp.cleanup()

    def call(self, *argv):
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            self.menu.main(list(argv))
        return out.getvalue().strip()

    def test_round_trip_keeps_the_users_file(self):
        f = self.dir / "m.jsonc"
        original = '{\n  // mine\n  "a": {"label": "A"},\n}\n'
        f.write_text(original)
        self.assertEqual(self.call("add", str(f), "'/x/sdvctl' panel open"), "added")
        self.assertEqual(self.call("add", str(f), "'/x/sdvctl' panel open"), "added")
        self.assertEqual(f.read_text().count("setup.sandevistan"), 1)
        self.assertEqual(self.call("status", str(f)), "present")
        self.assertEqual(self.call("remove", str(f)), "removed")
        self.assertEqual(f.read_text(), original)

    def test_creates_and_then_removes_its_own_file(self):
        f = self.dir / "new.jsonc"
        self.call("add", str(f), "x")
        self.assertTrue(f.exists())
        self.call("remove", str(f))
        self.assertFalse(f.exists())

    def test_refuses_symlinks_and_unparseable_layouts(self):
        target = self.dir / "t.jsonc"
        target.write_text("{}\n")
        link = self.dir / "l.jsonc"
        link.symlink_to(target)
        with self.assertRaises(SystemExit):
            self.call("add", str(link), "x")
        self.assertEqual(target.read_text(), "{}\n")
        odd = self.dir / "odd.jsonc"
        odd.write_text('{"a": 1}\n')
        with self.assertRaises(SystemExit):
            self.call("add", str(odd), "x")
        self.assertEqual(odd.read_text(), '{"a": 1}\n')

    def test_action_with_quotes_stays_valid_json(self):
        f = self.dir / "m.jsonc"
        self.call("add", str(f), "'/path with \"q\"/sdvctl' panel open")
        import re
        s = re.sub(r"(?m)^\s*//[^\n]*(\n|$)", "", f.read_text())
        s = re.sub(r",(\s*[}\]])", r"\1", s)
        self.assertIn("panel open", json.loads(s)["setup.sandevistan"]["action"])


class DeckFocusGrab(unittest.TestCase):
    """Issue #1: the deck closed itself as it opened. Its layer switched to
    Exclusive keyboard focus in the same update that started its focus grab,
    and Hyprland cleared the grab at once, which closes the deck. The keyboard
    must never change while the window is mapped. This guards the binding in CI;
    tests/deck-focus-grab.sh proves the behaviour in a real compositor."""

    DECK = Path(__file__).resolve().parent.parent / "plugin" / "Deck.qml"

    def binding(self, prop):
        lines = [l.strip() for l in self.DECK.read_text().splitlines() if l.strip().startswith(prop + ":")]
        self.assertEqual(len(lines), 1, f"expected one {prop} binding")
        return lines[0].split(":", 1)[1]

    def test_keyboard_focus_never_changes_while_the_window_lives(self):
        # Hyprland clears every focus grab when a mapped layer turns Exclusive,
        # so the binding must be constant: no shown, no wanted, no condition.
        focus = self.binding("WlrLayershell.keyboardFocus").strip()
        self.assertEqual(focus, "WlrKeyboardFocus.Exclusive")

    def test_the_grab_still_follows_the_entrance(self):
        text = self.DECK.read_text()
        grab = text[text.index("HyprlandFocusGrab {"):]
        self.assertRegex(grab[:grab.index("}")], r"active:\s*deckRoot\.shown")


if __name__ == "__main__":
    unittest.main()
