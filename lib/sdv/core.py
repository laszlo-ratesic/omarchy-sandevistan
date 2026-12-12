"""SANDEVISTAN / STEALTH core: config, state, hardware, shell IPC, and the
transition choreography. Everything a mode switch touches goes through here,
so the CLI and the daemon behave identically.

Design rules:
  * Never kill or signal a user process. A busy dGPU is reported, not freed.
  * Every step is independent and best-effort: one failing step is recorded and
    the rest still run, and the overlay is always revealed.
  * Read hardware state, never assume it: the "after" telemetry is measured.
"""

from __future__ import annotations

import fcntl
import glob
import hashlib
import json
import os
import re
import shutil
import socket
import subprocess
import time
import tomllib
from dataclasses import dataclass, field
from pathlib import Path

MODES = ("sandevistan", "stealth")
def _version() -> str:
    # One source: the VERSION file next to lib/ (in the repo and in the install).
    try:
        return (Path(__file__).resolve().parents[2] / "VERSION").read_text().strip() or "0.0.0"
    except OSError:
        return "0.0.0"


VERSION = _version()
PLUGIN_ID = "sandevistan.core"

# Tests point this at a fake tree holding sys/, proc/ and dev/.
ROOT = os.environ.get("SDV_ROOT", "").rstrip("/")


def sysp(path: str) -> str:
    """A system path (/sys/..., /proc/..., /dev/...) under ROOT."""
    return ROOT + path

# Omarchy's commands live outside the default PATH a systemd user unit gets.
_omarchy_bin = os.path.join(os.environ.get("OMARCHY_PATH", "/usr/share/omarchy"), "bin")
if _omarchy_bin not in os.environ.get("PATH", "").split(":"):
    os.environ["PATH"] = _omarchy_bin + ":" + os.environ.get("PATH", "/usr/bin")

HOME = Path.home()
CONFIG_DIR = Path(os.environ.get("XDG_CONFIG_HOME", HOME / ".config")) / "sandevistan"
CONFIG_FILE = CONFIG_DIR / "config.toml"
STATE_DIR = Path(os.environ.get("XDG_STATE_HOME", HOME / ".local/state")) / "sandevistan"
STATE_FILE = STATE_DIR / "state.json"
MODE_FILE = STATE_DIR / "mode"
LOG_FILE = STATE_DIR / "sandevistan.log"
RUNTIME_DIR = Path(os.environ.get("XDG_RUNTIME_DIR", f"/run/user/{os.getuid()}"))
LOCK_FILE = RUNTIME_DIR / "sandevistan.lock"
LOOK_FILE = STATE_DIR / "look"
OMARCHY_STATE = Path(os.environ.get("XDG_STATE_HOME", HOME / ".local/state")) / "omarchy"
OMARCHY_THEMES = Path(os.environ.get("XDG_CONFIG_HOME", HOME / ".config")) / "omarchy/themes"

DEFAULT_CONFIG = {
    "general": {
        "auto": True,              # follow AC power: plugged in → sandevistan, battery → stealth
        "animate": True,           # play the transition on manual switches
        "animate_on_auto": True,   # ...and on automatic (power-source) switches
        "reduced_motion": False,   # calm fade instead of distortion, no flicker or scramble
        "speed": 1.0,              # transition speed: 0.5 (slow) – 2.0 (fast)
        "sound": True,
        "volume": 0.55,            # 0.0–1.5
        "notify_errors": True,
        "display": "internal",     # whose refresh rate changes: "internal", "all", or a monitor name
        "hud_font": "",            # "" = JetBrainsMono Nerd Font (Omarchy's default)
        "hud_host": False,         # show the machine's model name in the HUD
    },
    "sandevistan": {
        "name": "SANDEVISTAN",     # shown in the HUD and the bar
        "tagline": "神経加速  //  NEURAL ACCELERATION",
        "theme": "sandevistan",    # an Omarchy theme; "" leaves the theme alone
        "refresh": "max",          # "max", "min", a rate in Hz, or "" (leave alone)
        "profile": "performance",  # a power-profiles-daemon profile, or "" (leave alone)
        "gpu": "on",               # hybrid graphics dGPU: "on" (held awake), "auto" (may sleep), "" (leave alone)
        "brightness": "",          # backlight percent (e.g. 80), or "" (leave alone)
        "wallpaper_motion": True,  # let Omarchy's wallpaper engine (owe) play video wallpapers
        "look": True,              # this mode's Hyprland animations and borders
    },
    "stealth": {
        "name": "STEALTH",
        "tagline": "光学迷彩  //  SIGNATURE SUPPRESSION",
        "theme": "stealth",
        "refresh": 60,
        "profile": "power-saver",
        "gpu": "auto",
        "brightness": "",
        "wallpaper_motion": False,
        "look": True,
    },
}

PROFILES = ("power-saver", "balanced", "performance")


def _is_num(v) -> bool:
    return isinstance(v, (int, float)) and not isinstance(v, bool)


# Each key: (check, human description of what's allowed).
SCHEMA = {
    "general": {
        "auto": (lambda v: isinstance(v, bool), "true or false"),
        "animate": (lambda v: isinstance(v, bool), "true or false"),
        "animate_on_auto": (lambda v: isinstance(v, bool), "true or false"),
        "reduced_motion": (lambda v: isinstance(v, bool), "true or false"),
        "speed": (lambda v: _is_num(v) and 0.5 <= v <= 2.0, "a number from 0.5 to 2.0"),
        "sound": (lambda v: isinstance(v, bool), "true or false"),
        "volume": (lambda v: _is_num(v) and 0 <= v <= 1.5, "a number from 0.0 to 1.5"),
        "notify_errors": (lambda v: isinstance(v, bool), "true or false"),
        "display": (lambda v: isinstance(v, str) and re.fullmatch(r"[A-Za-z0-9._-]+", v or "-") is not None,
                    '"internal", "all" or a monitor name'),
        "hud_font": (lambda v: isinstance(v, str) and len(v) < 80, "a font family name"),
        "hud_host": (lambda v: isinstance(v, bool), "true or false"),
    },
    "mode": {
        "name": (lambda v: isinstance(v, str) and 0 < len(v) <= 24, "text, up to 24 characters"),
        "tagline": (lambda v: isinstance(v, str) and len(v) <= 60, "text, up to 60 characters"),
        "theme": (lambda v: isinstance(v, str) and re.fullmatch(r"[A-Za-z0-9 ._-]*", v) is not None,
                  'an Omarchy theme name or ""'),
        "refresh": (lambda v: v in ("max", "min", "") or (_is_num(v) and 1 <= v <= 1000),
                    '"max", "min", a rate in Hz or ""'),
        "profile": (lambda v: v in PROFILES or v == "", "power-saver, balanced, performance or \"\""),
        "gpu": (lambda v: v in ("on", "auto", ""), 'on, auto or ""'),
        "brightness": (lambda v: v == "" or (_is_num(v) and 1 <= v <= 100), 'a percent from 1 to 100, or ""'),
        "wallpaper_motion": (lambda v: isinstance(v, bool), "true or false"),
        "look": (lambda v: isinstance(v, bool), "true or false"),
    },
}


def schema_for(section: str) -> dict:
    return SCHEMA["general"] if section == "general" else SCHEMA["mode"]


def validate(cfg: dict) -> tuple[dict, list[str]]:
    """Replace every invalid or unknown value with its default; return the
    cleaned config and one warning per problem. Never raises."""
    clean, warnings = {}, []
    for section, defaults in DEFAULT_CONFIG.items():
        given = cfg.get(section, {})
        if not isinstance(given, dict):
            warnings.append(f"[{section}] is not a table; using defaults")
            given = {}
        clean[section] = {}
        for key, default in defaults.items():
            v = given.get(key, default)
            check, allowed = schema_for(section)[key]
            if not check(v):
                warnings.append(f"{section}.{key} = {v!r} is invalid (expected {allowed}); using {default!r}")
                v = default
            clean[section][key] = v
        for key in given:
            if key not in defaults:
                warnings.append(f"{section}.{key} is not a known setting; ignored")
    for section in cfg:
        if section not in DEFAULT_CONFIG:
            warnings.append(f"[{section}] is not a known section; ignored")
    return clean, warnings


# ---------------------------------------------------------------------------
# small utilities

def log(msg: str) -> None:
    try:
        STATE_DIR.mkdir(parents=True, exist_ok=True)
        with LOG_FILE.open("a") as f:
            f.write(time.strftime("%Y-%m-%d %H:%M:%S ") + msg + "\n")
        # Keep the log small.
        if LOG_FILE.stat().st_size > 256 * 1024:
            lines = LOG_FILE.read_text().splitlines()[-1000:]
            LOG_FILE.write_text("\n".join(lines) + "\n")
    except OSError:
        pass


def run(cmd: list[str], timeout: float = 10, env: dict | None = None) -> tuple[int, str]:
    try:
        p = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout,
                           stdin=subprocess.DEVNULL, env=env)
        return p.returncode, (p.stdout + p.stderr).strip()
    except FileNotFoundError:
        return 127, f"{cmd[0]}: not found"
    except subprocess.TimeoutExpired:
        return 124, f"{cmd[0]}: timed out after {timeout}s"


def read(path: str | Path, default: str = "") -> str:
    try:
        return Path(path).read_text().strip()
    except OSError:
        return default


def atomic_write(path: Path, text: str) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_name(f"{path.name}.{os.getpid()}.tmp")
    tmp.write_text(text)
    os.replace(tmp, path)


# ---------------------------------------------------------------------------
# config

def _merge(base: dict, over: dict) -> dict:
    out = {k: (dict(v) if isinstance(v, dict) else v) for k, v in base.items()}
    for k, v in over.items():
        if isinstance(v, dict) and isinstance(out.get(k), dict):
            out[k] = _merge(out[k], v)
        else:
            out[k] = v
    return out


def load_config_checked() -> tuple[dict, list[str]]:
    user = {}
    problems = []
    if CONFIG_FILE.exists():
        try:
            user = tomllib.loads(CONFIG_FILE.read_text())
        except (tomllib.TOMLDecodeError, OSError, UnicodeDecodeError) as e:
            problems.append(f"{CONFIG_FILE} is unreadable ({e}); using defaults")
    cfg, warnings = validate(_merge(DEFAULT_CONFIG, user))
    return cfg, problems + warnings


def load_config() -> dict:
    cfg, warnings = load_config_checked()
    for w in warnings:
        log("config: " + w)
    return cfg


def _toml_value(v) -> str:
    if isinstance(v, bool):
        return "true" if v else "false"
    if isinstance(v, (int, float)):
        return repr(v)
    return json.dumps(str(v), ensure_ascii=False)


COMMENTS = {
    "general": "# How and when modes switch. `sdvctl config check` validates this file.",
    "sandevistan": "# SANDEVISTAN: unleashed. Empty strings leave that setting alone.",
    "stealth": "# STEALTH: dark and efficient. Empty strings leave that setting alone.",
}


def save_config(cfg: dict) -> None:
    lines = ["# SANDEVISTAN / STEALTH configuration. `sdvctl config` reads and edits this.", ""]
    for section in ("general", "sandevistan", "stealth"):
        lines.append(COMMENTS[section])
        lines.append(f"[{section}]")
        for k, v in cfg.get(section, {}).items():
            lines.append(f"{k} = {_toml_value(v)}")
        lines.append("")
    atomic_write(CONFIG_FILE, "\n".join(lines))


class _ConfigLock:
    """Serialises config writes (CONTROL DECK, the CLI and the daemon may
    write at once), so one read-modify-write never drops another's change.
    Separate from the switch Lock: a write waits briefly, a switch is never
    blocked by it."""

    def __enter__(self):
        RUNTIME_DIR.mkdir(parents=True, exist_ok=True)
        self.fd = open(RUNTIME_DIR / "sandevistan-config.lock", "w")
        deadline = time.monotonic() + 5
        while True:
            try:
                fcntl.flock(self.fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
                return self
            except BlockingIOError:
                if time.monotonic() >= deadline:
                    self.fd.close()
                    raise Busy("the config is being written")
                time.sleep(0.02)

    def __exit__(self, *exc):
        fcntl.flock(self.fd, fcntl.LOCK_UN)
        self.fd.close()


def set_config_value(section: str, key: str, value) -> None:
    """Change one setting in place, keeping the rest of the file (comments,
    order, formatting) exactly as the user left it."""
    with _ConfigLock():
        _set_config_value(section, key, value)


def _set_config_value(section: str, key: str, value) -> None:
    line = f"{key} = {_toml_value(value)}"
    if not CONFIG_FILE.exists():
        save_config(load_config())
    lines = CONFIG_FILE.read_text().splitlines()
    sec_re = re.compile(r"^\s*\[([^\]]+)\]\s*(#.*)?$")
    key_re = re.compile(rf"^\s*{re.escape(key)}\s*=")
    cur, sec_end, done = None, None, False
    for i, l in enumerate(lines):
        m = sec_re.match(l)
        if m:
            if cur == section:
                sec_end = i
                break
            cur = m.group(1).strip()
            continue
        if cur == section and key_re.match(l):
            lines[i] = line
            done = True
            break
    if not done:
        if cur == section and sec_end is None:
            sec_end = len(lines)
        if sec_end is None:
            lines += ["", f"[{section}]", line]
        else:
            # After the section's last non-blank line.
            j = sec_end
            while j > 0 and not lines[j - 1].strip():
                j -= 1
            lines.insert(j, line)
    atomic_write(CONFIG_FILE, "\n".join(lines) + "\n")


def parse_value(raw: str):
    low = raw.lower()
    if low in ("true", "on", "yes"):
        return True
    if low in ("false", "off", "no"):
        return False
    try:
        return int(raw)
    except ValueError:
        pass
    try:
        return float(raw)
    except ValueError:
        return raw


# ---------------------------------------------------------------------------
# state

def load_state() -> dict:
    try:
        s = json.loads(STATE_FILE.read_text())
        if isinstance(s, dict) and s.get("mode") in MODES:
            return s
    except (OSError, ValueError):
        pass
    # No state yet: infer from the theme, so the first run doesn't surprise.
    theme = current_theme()
    return {"mode": "stealth" if theme == "stealth" else "sandevistan",
            "auto": True, "override": False, "since": 0, "source": "initial"}


def save_state(state: dict, cfg: dict | None = None) -> None:
    atomic_write(STATE_FILE, json.dumps(state, indent=2) + "\n")
    atomic_write(MODE_FILE, state["mode"] + "\n")
    # The Hyprland look module reads this: the mode's look, or none.
    cfg = cfg or load_config()
    atomic_write(LOOK_FILE, (state["mode"] if cfg[state["mode"]]["look"] else "none") + "\n")


class Busy(Exception):
    pass


class Lock:
    """Serialises switches. Non-blocking: a second press during a transition
    is dropped rather than queued, which is what a hotkey should do."""

    def __init__(self, wait: float = 0):
        self.wait = wait
        self.fd = None

    def __enter__(self):
        if os.environ.get("SDV_SWITCH_LOCK_HELD") == "1":
            # sdvctl update holds the lock for the installer it runs, so the
            # installer's own sdvctl calls must not wait for it.
            self.fd = None
            return self
        LOCK_FILE.parent.mkdir(parents=True, exist_ok=True)
        self.fd = open(LOCK_FILE, "w")
        deadline = time.monotonic() + self.wait
        while True:
            try:
                fcntl.flock(self.fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
                return self
            except BlockingIOError:
                if time.monotonic() >= deadline:
                    self.fd.close()
                    raise Busy("a transition is already running")
                time.sleep(0.1)

    def __exit__(self, *exc):
        if self.fd is None:
            return
        fcntl.flock(self.fd, fcntl.LOCK_UN)
        self.fd.close()


# ---------------------------------------------------------------------------
# power source

def has_battery() -> bool:
    return any(read(f"{ps}/type") == "Battery" and read(f"{ps}/scope", "System") == "System"
               for ps in glob.glob(sysp("/sys/class/power_supply/*")))


def upower_on_battery() -> bool | None:
    """UPower's verdict, the same source sdvd listens to and Omarchy uses."""
    if ROOT:
        return None
    rc, out = run(["busctl", "get-property", "org.freedesktop.UPower", "/org/freedesktop/UPower",
                   "org.freedesktop.UPower", "OnBattery"], timeout=2)
    if rc == 0 and out.startswith("b "):
        return out.strip() == "b true"
    return None


def on_ac() -> bool | None:
    """True on external power, False on battery, None if unknown. Machines
    without a system battery (desktops) count as AC."""
    ob = upower_on_battery()
    if ob is not None:
        return not ob
    if not has_battery():
        return True
    mains = [read(f"{ps}/online") == "1" for ps in glob.glob(sysp("/sys/class/power_supply/*"))
             if read(f"{ps}/type") in ("Mains", "USB", "USB_C", "USB_PD") and read(f"{ps}/scope", "System") == "System"
             and os.path.exists(f"{ps}/online")]
    if mains:
        return any(mains)
    # Some firmware exposes only the battery: trust its charge state.
    for ps in glob.glob(sysp("/sys/class/power_supply/*")):
        if read(f"{ps}/type") == "Battery" and read(f"{ps}/scope", "System") == "System":
            st = read(f"{ps}/status")
            if st == "Discharging":
                return False
            if st in ("Charging", "Full", "Not charging"):
                return True
    return None


def auto_target() -> str:
    return "stealth" if on_ac() is False else "sandevistan"


# ---------------------------------------------------------------------------
# hardware: internal panel

def hypr_monitors() -> list[dict]:
    rc, out = run(["hyprctl", "monitors", "-j"], timeout=3)
    if rc != 0:
        return []
    try:
        return json.loads(out)
    except ValueError:
        return []


INTERNAL_PREFIXES = ("eDP", "LVDS", "DSI")


def internal_monitor(monitors: list[dict] | None = None) -> dict | None:
    for m in monitors if monitors is not None else hypr_monitors():
        if m.get("name", "").startswith(INTERNAL_PREFIXES) and not m.get("disabled"):
            return m
    return None


def target_monitors(display: str, monitors: list[dict] | None = None) -> list[dict]:
    """The monitors whose refresh rate a mode manages."""
    mons = [m for m in (monitors if monitors is not None else hypr_monitors()) if not m.get("disabled")]
    if display == "all":
        return mons
    if display in ("internal", ""):
        m = internal_monitor(mons)
        return [m] if m else []
    return [m for m in mons if m.get("name") == display]


def primary_monitor(monitors: list[dict] | None = None) -> dict | None:
    """Where the HUD goes: the internal panel, else the focused monitor."""
    mons = monitors if monitors is not None else hypr_monitors()
    return internal_monitor(mons) or next((m for m in mons if m.get("focused")), mons[0] if mons else None)


def pick_mode(mon: dict, refresh) -> str | None:
    """The mode string (WxH@rate) for the requested refresh at the current
    resolution, chosen only from what the panel advertises."""
    size = f"{mon['width']}x{mon['height']}"
    rates = []
    for m in mon.get("availableModes", []):
        g = re.match(r"^(\d+x\d+)@([\d.]+)Hz$", m)
        if g and g.group(1) == size:
            rates.append(float(g.group(2)))
    if not rates:
        return None
    if refresh == "max":
        rate = max(rates)
    elif refresh == "min":
        rate = min(rates)
    else:
        want = float(refresh)
        rate = min(rates, key=lambda r: abs(r - want))
    return f"{size}@{round(rate, 2):g}"


def set_refresh(refresh, display: str = "internal") -> tuple[bool, str]:
    if refresh == "":
        return True, "unmanaged"
    mons = target_monitors(display)
    if not mons:
        what = "internal panel" if display in ("internal", "") else f"monitor {display}"
        return True, f"no active {what}: skipped"
    done, errors = [], []
    for mon in mons:
        mode = pick_mode(mon, refresh)
        if not mode:
            errors.append(f"{mon['name']}: no matching mode")
            continue
        want = float(mode.split("@")[1])
        if abs(float(mon["refreshRate"]) - want) < 0.5:
            done.append(f"{mon['name']} already {want:g} Hz")
            continue
        # Omarchy's own command: applies the mode, keeps the scale, and saves
        # it per physical monitor so reloads and reboots keep it.
        rc, out = run(["omarchy-hyprland-monitor-resolution", "--monitor", mon["name"], mode], timeout=8)
        if rc != 0:
            errors.append(f"{mon['name']}: {out or f'exit {rc}'}")
        else:
            done.append(f"{mon['name']} {mode}")
    if errors:
        return False, "; ".join(errors + done)
    return True, "; ".join(done)


def panel_settings_disabled() -> bool:
    """True if hypr/monitors.lua opts out of Omarchy's per-monitor panel
    settings, so a refresh rate set at runtime doesn't survive a reload."""
    try:
        text = (CONFIG_DIR.parent / "hypr" / "monitors.lua").read_text()
    except OSError:
        return False
    return any(re.match(r"^\s*omarchy_monitor_panel_settings\s*=\s*false\b", l) for l in text.splitlines())


# ---------------------------------------------------------------------------
# hardware: power profile

# power-profiles-daemon over D-Bus (busctl ships with systemd), the same
# interface powerprofilesctl uses; powerprofilesctl is the fallback. Both the
# new (org.freedesktop.UPower.PowerProfiles) and legacy (net.hadess) names.
PPD_BUSES = (("org.freedesktop.UPower.PowerProfiles", "/org/freedesktop/UPower/PowerProfiles"),
             ("net.hadess.PowerProfiles", "/net/hadess/PowerProfiles"))


def _ppd_get(prop: str):
    for name, path in PPD_BUSES:
        rc, out = run(["busctl", "--system", "--json=short", "get-property", name, path, name, prop], timeout=3)
        if rc == 0:
            try:
                return name, path, json.loads(out)["data"]
            except (ValueError, KeyError, TypeError):
                pass
    return None, None, None


def get_profile() -> str:
    _, _, active = _ppd_get("ActiveProfile")
    if isinstance(active, str) and active:
        return active
    rc, out = run(["powerprofilesctl", "get"], timeout=3)
    return out if rc == 0 else "unknown"


def available_profiles() -> list[str] | None:
    """Profiles the daemon offers, or None without power-profiles-daemon."""
    _, _, profiles = _ppd_get("Profiles")
    if isinstance(profiles, list):
        names = [p.get("Profile", {}).get("data") for p in profiles if isinstance(p, dict)]
        return [n for n in names if isinstance(n, str)]
    rc, out = run(["powerprofilesctl", "list"], timeout=3)
    if rc != 0:
        return None
    return [l.strip(" *:") for l in out.splitlines() if l.rstrip().endswith(":")]


def set_profile(profile: str) -> tuple[bool, str]:
    if not profile:
        return True, "unmanaged"
    offered = available_profiles()
    if offered is None:
        return True, "power-profiles-daemon not running: skipped"
    if profile not in offered:
        # e.g. no "performance" without a platform profile driver.
        fallback = "balanced" if "balanced" in offered else None
        if not fallback:
            return False, f"profile {profile} not offered"
        profile = fallback
    if get_profile() == profile:
        return True, f"already {profile}"
    name, path, _ = _ppd_get("ActiveProfile")
    if name:
        rc, out = run(["busctl", "--system", "set-property", name, path, name, "ActiveProfile", "s", profile], timeout=5)
    else:
        rc, out = run(["powerprofilesctl", "set", profile], timeout=5)
    # The shell's power panel follows daemon signals, but nudge it like
    # omarchy-powerprofiles-set does.
    run(["omarchy-shell", "-q", "battery", "refreshPowerProfile"], timeout=2)
    return rc == 0, out or profile


# ---------------------------------------------------------------------------
# hardware: discrete GPU in a hybrid-graphics machine

VENDORS = {"0x10de": "NVIDIA", "0x1002": "AMD", "0x8086": "Intel"}


@dataclass
class Gpu:
    path: str
    name: str = "dGPU"
    vendor: str = ""

    @property
    def control_path(self) -> str:
        return f"{self.path}/power/control"

    @property
    def address(self) -> str:
        return os.path.basename(self.path)

    @property
    def nvidia(self) -> bool:
        return self.vendor == "0x10de"

    def control(self) -> str:
        return read(self.control_path, "?")

    def runtime_status(self) -> str:
        return read(f"{self.path}/power/runtime_status", "?")

    def power_state(self) -> str:
        return read(f"{self.path}/power_state", "?")

    def rtd3(self) -> str:
        """NVIDIA's own view of runtime D3 (never wakes the GPU); other
        drivers do runtime PM without a switch, reported as 'driver default'."""
        if not self.nvidia:
            return "driver default"
        for p in glob.glob(sysp("/proc/driver/nvidia/gpus/*/power")):
            if self.address in p:
                for line in read(p).splitlines():
                    if line.startswith("Runtime D3 status:"):
                        return line.split(":", 1)[1].strip()
        return "unknown"

    def writable(self) -> bool:
        return os.access(self.control_path, os.W_OK)

    def describe(self) -> str:
        rs = self.runtime_status()
        st = self.power_state()
        return f"{st} suspended" if rs == "suspended" else f"{st} active"


def _display_devices() -> list[str]:
    return [d for d in sorted(glob.glob(sysp("/sys/bus/pci/devices/*")))
            if read(f"{d}/class").startswith("0x03")]


def find_gpu() -> Gpu | None:
    """The discrete GPU of a hybrid-graphics machine: with two or more display
    controllers, the one that did not light up the boot display. A machine with
    a single GPU has nothing to power down, so this returns None and every GPU
    step is skipped; the GPU driving the screens is never touched."""
    devs = _display_devices()
    if len(devs) < 2:
        return None
    secondary = [d for d in devs if read(f"{d}/boot_vga", "0") != "1"]
    if len(secondary) != 1 or len(secondary) == len(devs):
        return None
    dev = secondary[0]
    vendor = read(f"{dev}/vendor")
    name = f"{VENDORS.get(vendor, 'discrete')} GPU"
    if vendor == "0x10de":
        # Name from the driver's info file: no PCI config access, no wake.
        for info in glob.glob(sysp("/proc/driver/nvidia/gpus/*/information")):
            if os.path.basename(dev) not in info:
                continue
            for line in read(info).splitlines():
                if line.startswith("Model:"):
                    name = line.split(":", 1)[1].strip().replace("NVIDIA GeForce ", "").replace(" Laptop GPU", "")
    return Gpu(dev, name, vendor)


# Processes that hold the dGPU's nodes for the life of the session and don't
# use it for work: the compositor opens every GPU for multi-GPU output.
SESSION_HOLDERS = {"Hyprland", "Xwayland", ".Hyprland-wrapped"}


def gpu_holders(gpu: Gpu | None) -> list[dict]:
    """Processes with the dGPU open, found from /proc alone (asking the driver
    via nvidia-smi would itself wake a suspended GPU)."""
    if not gpu:
        return []
    nodes = set(glob.glob(sysp("/dev/nvidia[0-9]*"))) if gpu.nvidia else set()
    for link in glob.glob(sysp("/dev/dri/by-path/*")):
        if gpu.address in link:
            nodes.add(os.path.realpath(link))
    if not nodes:
        return []
    out = []
    for pid_dir in glob.glob(sysp("/proc/[0-9]*")):
        try:
            fds = os.listdir(f"{pid_dir}/fd")
        except OSError:
            continue
        hit = False
        for fd in fds:
            try:
                if os.readlink(f"{pid_dir}/fd/{fd}") in nodes:
                    hit = True
                    break
            except OSError:
                continue
        if hit:
            comm = read(f"{pid_dir}/comm")
            if comm not in SESSION_HOLDERS:
                out.append({"pid": int(os.path.basename(pid_dir)), "name": comm})
    return out


def set_gpu(policy: str) -> tuple[bool, str]:
    if not policy:
        return True, "unmanaged"
    gpu = find_gpu()
    if not gpu:
        return True, "no hybrid-graphics dGPU: skipped"
    want = "on" if policy == "on" else "auto"
    if gpu.control() == want:
        return True, f"already {want}"
    if not gpu.writable():
        # Not a failure of the switch: the one-time setup hasn't been run.
        return True, f"skipped (policy stays {gpu.control()}): run `sdvctl setup-gpu` once"
    try:
        Path(gpu.control_path).write_text(want)
    except OSError as e:
        return False, str(e)
    return True, want


# ---------------------------------------------------------------------------
# wallpaper engine (OWE) and theme

def set_wallpaper_motion(enabled: bool) -> tuple[bool, str]:
    rc, out = run(["owe", "resume" if enabled else "pause"], timeout=3)
    if rc == 127:
        return True, "owe not installed: skipped"
    return rc == 0, out or ("resumed" if enabled else "paused")


def set_brightness(percent) -> tuple[bool, str]:
    if percent == "" or percent is None:
        return True, "unmanaged"
    if not glob.glob(sysp("/sys/class/backlight/*")):
        return True, "no backlight: skipped"
    rc, out = run(["brightnessctl", "-q", "-c", "backlight", "set", f"{int(percent)}%"], timeout=3)
    if rc == 127:
        return True, "brightnessctl not installed: skipped"
    return rc == 0, out or f"{int(percent)}%"


def current_theme() -> str:
    return read(OMARCHY_STATE / "current/theme.name")


def theme_exists(name: str) -> bool:
    return (OMARCHY_THEMES / name).is_dir() or \
        Path(os.environ.get("OMARCHY_PATH", "/usr/share/omarchy"), "themes", name).is_dir()


def set_theme(name: str) -> tuple[bool, str, bool]:
    """Returns (ok, message, reloaded). Omarchy's theme switch reloads
    Hyprland itself, so a caller that also needs a reload can skip its own."""
    if not name:
        return True, "theme unmanaged", False
    if current_theme() == name:
        return True, f"already {name}", False
    if not theme_exists(name):
        # Not installed (anymore): leave the theme alone rather than fail
        # every switch. `sdvctl doctor` reports it.
        return True, f"theme {name} not installed: skipped", False
    # Not a terminal, so it returns once what's on screen changed and leaves
    # app retints (browser, editors) running behind it.
    rc, out = run(["omarchy-theme-set", name], timeout=12)
    return rc == 0, out.splitlines()[-1] if out else name, rc == 0


def reload_hyprland() -> tuple[bool, str]:
    rc, out = run(["hyprctl", "reload"], timeout=5)
    if rc != 0:
        return False, out
    rc, errs = run(["hyprctl", "configerrors"], timeout=3)
    errs = errs.strip()
    if errs and errs.lower() not in ("", "no errors"):
        return False, "config errors: " + errs[:200]
    return True, "reloaded"


# ---------------------------------------------------------------------------
# telemetry (all measured)

def cpu_temp() -> float | None:
    for z in glob.glob(sysp("/sys/class/thermal/thermal_zone*")):
        if read(f"{z}/type") == "x86_pkg_temp":
            t = read(f"{z}/temp")
            return int(t) / 1000 if t.lstrip("-").isdigit() else None
    for h in glob.glob(sysp("/sys/class/hwmon/hwmon*")):
        if read(f"{h}/name") in ("coretemp", "k10temp", "zenpower"):
            t = read(f"{h}/temp1_input")
            return int(t) / 1000 if t.isdigit() else None
    return None


def cpu_mhz() -> float | None:
    vals = []
    for f in glob.glob(sysp("/sys/devices/system/cpu/cpu[0-9]*/cpufreq/scaling_cur_freq")):
        v = read(f)
        if v.isdigit():
            vals.append(int(v))
    return sum(vals) / len(vals) / 1000 if vals else None


def battery() -> dict:
    for ps in glob.glob(sysp("/sys/class/power_supply/*")):
        if read(f"{ps}/type") == "Battery" and read(f"{ps}/scope", "System") == "System":
            pw = read(f"{ps}/power_now")
            if not pw.isdigit():
                cur, volt = read(f"{ps}/current_now"), read(f"{ps}/voltage_now")
                pw = str(int(cur) * int(volt) // 1_000_000) if cur.isdigit() and volt.isdigit() else ""
            return {
                "status": read(f"{ps}/status"),
                "percent": int(read(f"{ps}/capacity", "0") or 0),
                "watts": int(pw) / 1e6 if pw.isdigit() else None,
            }
    return {}


def fan_rpm() -> int | None:
    for h in glob.glob(sysp("/sys/class/hwmon/hwmon*")):
        if read(f"{h}/name") in ("acpi_fan", "thinkpad", "ideapad", "legion_hwmon"):
            v = read(f"{h}/fan1_input")
            if v.isdigit():
                return int(v)
    return None


def telemetry(display: str = "internal") -> dict:
    mons = target_monitors(display) if display not in ("internal", "") else []
    mon = mons[0] if mons else internal_monitor()
    gpu = find_gpu()
    bat = battery()
    ac = on_ac()
    t = {
        "ts": time.time(),
        "ac": ac,
        "battery": bat,
        "profile": get_profile(),
        "cpu_temp": cpu_temp(),
        "cpu_mhz": cpu_mhz(),
        "fan_rpm": fan_rpm(),
        "load": os.getloadavg()[0],
        "panel": None,
        "gpu": None,
        "theme": current_theme(),
    }
    if mon:
        t["panel"] = {"name": mon["name"], "hz": round(float(mon["refreshRate"]), 2),
                      "width": mon["width"], "height": mon["height"], "scale": mon["scale"]}
    if gpu:
        t["gpu"] = {"name": gpu.name, "control": gpu.control(), "runtime": gpu.runtime_status(),
                    "state": gpu.power_state(), "rtd3": gpu.rtd3(), "writable": gpu.writable()}
    return t


def fmt_draw(t: dict) -> str:
    bat = t.get("battery") or {}
    pct = bat.get("percent")
    w = bat.get("watts")
    if t.get("ac"):
        return f"AC · {pct}%" if pct is not None else "AC"
    if pct is None:
        return "—"
    if w:
        return f"BAT {pct}% · {w:.1f} W"
    return f"BAT {pct}%"


def fmt_cpu(t: dict) -> str:
    parts = []
    if t.get("cpu_temp") is not None:
        parts.append(f"{t['cpu_temp']:.0f} °C")
    if t.get("cpu_mhz") is not None:
        parts.append(f"{t['cpu_mhz'] / 1000:.2f} GHz")
    return " · ".join(parts) or "—"


def fmt_gpu(t: dict) -> str:
    g = t.get("gpu")
    if not g:
        return "none"
    return f"{g['name']} · {g['state']} {g['runtime']}"


# ---------------------------------------------------------------------------
# shell IPC: the Omarchy shell's own socket (≈5 ms), falling back to omarchy-shell

def _shell_socket() -> Path | None:
    omarchy = os.environ.get("OMARCHY_PATH", "/usr/share/omarchy")
    display = os.environ.get("WAYLAND_DISPLAY", "")
    if not display:
        socks = sorted(RUNTIME_DIR.glob("wayland-[0-9]*"), key=lambda p: p.stat().st_mtime, reverse=True)
        socks = [s for s in socks if not s.name.endswith(".lock")]
        if socks:
            display = socks[0].name
    sid = hashlib.md5(f"{omarchy}/shell\n{display}".encode()).hexdigest()[:16]
    p = RUNTIME_DIR / f"omarchy-shell-{sid}.sock"
    return p if p.exists() else None


def shell_call(target: str, method: str, *args: str, timeout: float = 2.0) -> str | None:
    fields = [target, method, *args]
    if not any("\x1e" in f or "\x1f" in f for f in fields):
        sock_path = _shell_socket()
        if sock_path:
            try:
                with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as s:
                    s.settimeout(timeout)
                    s.connect(str(sock_path))
                    s.sendall(("\x1f".join(fields) + "\x1e").encode())
                    buf = b""
                    while not buf.endswith(b"\x1e"):
                        chunk = s.recv(65536)
                        if not chunk:
                            break
                        buf += chunk
                reply = buf.decode(errors="replace")
                if reply.startswith("OK\x1f") and reply.endswith("\x1e"):
                    return reply[3:-1].rstrip("\n")
                if reply.startswith("SKIP"):
                    return None
            except OSError:
                pass
    rc, out = run(["omarchy-shell", target, method, *args], timeout=timeout + 1)
    return out if rc == 0 else None


def overlay_available() -> bool:
    return shell_call("sandevistan", "phase", timeout=1.0) is not None


def deck_available() -> bool:
    """CONTROL DECK is a separate entry point of the plugin (DeckHost.qml): the
    transition service answering doesn't mean the deck loaded (issue #1)."""
    return shell_call("sandevistan-deck", "status", timeout=1.0) in ("open", "closed")


def session_locked() -> bool:
    rc, _ = run(["pgrep", "-x", "-u", str(os.getuid()), "hyprlock"], timeout=2)
    if rc == 0:
        return True
    rc, out = run(["owe", "status"], timeout=2)
    if rc == 0:
        try:
            return bool(json.loads(out).get("locked"))
        except ValueError:
            pass
    return False


def displays_on() -> bool:
    mons = hypr_monitors()
    return bool(mons) and any(m.get("dpmsStatus", True) for m in mons)


# ---------------------------------------------------------------------------
# notifications

def notify(title: str, body: str = "", urgency: str = "normal") -> None:
    run(["omarchy-notification-send", "-u", urgency, title, body], timeout=3)


# ---------------------------------------------------------------------------
# the switch

@dataclass
class Result:
    mode: str
    steps: dict = field(default_factory=dict)
    animated: bool = False
    elapsed: float = 0.0

    def step(self, name: str, ok: bool, msg: str) -> None:
        self.steps[name] = {"ok": ok, "msg": msg}
        log(f"  {name}: {'ok' if ok else 'FAIL'} {msg}")

    @property
    def ok(self) -> bool:
        return all(s["ok"] for s in self.steps.values())

    @property
    def failures(self) -> list[str]:
        return [f"{k}: {v['msg']}" for k, v in self.steps.items() if not v["ok"]]


def _rows(before: dict, mode: str, cfg: dict) -> list[dict]:
    m = cfg[mode]
    panel = before.get("panel")
    rows = []
    if m["refresh"] != "":
        target_hz = "—"
        mons = target_monitors(cfg["general"]["display"])
        if mons:
            pm = pick_mode(mons[0], m["refresh"])
            if pm:
                target_hz = f"{float(pm.split('@')[1]):g} Hz"
        rows.append({"key": "hz", "label": "PANEL", "from": f"{panel['hz']:g} Hz" if panel else "off", "to": target_hz})
    if m["profile"] and before.get("profile") not in (None, "unknown"):
        rows.append({"key": "profile", "label": "PROFILE", "from": before.get("profile", "?"), "to": m["profile"]})
    gpu_to = {"on": "held in D0", "auto": "runtime PM · idle → D3"}.get(m["gpu"], m["gpu"])
    if before.get("gpu") and m["gpu"]:
        g = before["gpu"]
        rows.append({"key": "gpu", "label": "dGPU", "from": f"{g['name']} · {g['state']} {g['runtime']}",
                     "to": f"{g['name']} · {gpu_to}"})
    if m.get("theme"):
        rows.append({"key": "theme", "label": "THEME", "from": before.get("theme") or "?", "to": m["theme"]})
    rows.append({"key": "cpu", "label": "CPU", "from": fmt_cpu(before), "to": "measuring"})
    rows.append({"key": "draw", "label": "POWER", "from": fmt_draw(before), "to": "measuring"})
    return rows


def _after_rows(after: dict, mode: str, cfg: dict, res: Result) -> dict:
    m = cfg[mode]
    rows = {}
    panel = after.get("panel")
    rows["hz"] = {"value": f"{panel['hz']:g} Hz" if panel else "off", "ok": res.steps.get("refresh", {}).get("ok", True)}
    rows["profile"] = {"value": after.get("profile", "?"), "ok": res.steps.get("profile", {}).get("ok", True)}
    g = after.get("gpu")
    if g and m["gpu"]:
        want = "on" if m["gpu"] == "on" else "auto"
        label = "held in D0" if g["control"] == "on" else f"runtime PM · {g['runtime']}"
        rows["gpu"] = {"value": f"{g['name']} · {label}", "ok": g["control"] == want}
    if m.get("theme"):
        rows["theme"] = {"value": after.get("theme") or "?", "ok": after.get("theme") == m["theme"]}
    rows["cpu"] = {"value": fmt_cpu(after), "ok": True}
    rows["draw"] = {"value": fmt_draw(after), "ok": True}
    return rows


def _wait_phase(phase: str, timeout: float) -> bool:
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        p = shell_call("sandevistan", "phase", timeout=0.5)
        if p == phase:
            return True
        if p == "idle":
            return False
        # None: one slow IPC reply is not proof the overlay is gone.
        time.sleep(0.025)
    return False


def apply(mode: str, *, animate: bool, source: str, cfg: dict | None = None,
          state: dict | None = None) -> Result:
    """Switch the machine to `mode`. Caller holds the Lock."""
    assert mode in MODES
    cfg = cfg or load_config()
    state = state or load_state()
    m = cfg[mode]
    res = Result(mode)
    t0 = time.monotonic()
    log(f"switch → {mode} (source={source}, animate={animate})")

    g = cfg["general"]
    before = telemetry(g["display"])
    covered = False
    holders: list[dict] = []
    if animate:
        payload = overlay_payload(before, mode, cfg)
        payload["rows"] = _rows(before, mode, cfg)
        r = shell_call("sandevistan", "begin", mode, json.dumps(payload, separators=(",", ":")))
        res.animated = r == "ok"
        if not res.animated:
            log(f"overlay unavailable ({r!r}); switching without animation")

    def step(name, fn, *args):
        # Each step is isolated: one raising doesn't skip the rest.
        try:
            out = fn(*args)
        except Exception as e:  # noqa: BLE001
            out = (False, f"internal error: {e!r}")
        res.step(name, out[0], out[1])
        return out

    try:
        # Invisible work first, while the charge plays.
        step("profile", set_profile, m["profile"])
        step("gpu", set_gpu, m["gpu"])
        holders = gpu_holders(find_gpu()) if m["gpu"] == "auto" else []

        # The state is the source of truth for the Hyprland look module, so it
        # lands before anything reloads Hyprland.
        state.update({"mode": mode, "since": time.time(), "source": source})
        save_state(state, cfg)

        if res.animated:
            covered = _wait_phase("covered", 3.0)
            if not covered:
                log("overlay never reached cover; continuing")

        # Visible work under the cover: modeset, theme, look.
        step("refresh", set_refresh, m["refresh"], g["display"])
        step("brightness", set_brightness, m["brightness"])
        step("wallpaper", set_wallpaper_motion, bool(m["wallpaper_motion"]))
        out = step("theme", set_theme, m.get("theme", ""))
        reloaded = len(out) > 2 and bool(out[2])
        if reloaded:
            res.steps["look"] = {"ok": True, "msg": "reloaded by theme switch"}
        else:
            step("look", reload_hyprland)
        # A Hyprland reload re-applies static monitor rules. With Omarchy's
        # per-panel settings off (omarchy_monitor_panel_settings = false) that
        # undoes the mode set above; put it back. A no-op otherwise.
        if m["refresh"] != "" and res.steps.get("refresh", {}).get("ok"):
            ok, msg = set_refresh(m["refresh"], g["display"])
            if not all("already" in part or "skipped" in part for part in msg.split("; ")):
                log(f"refresh reverted by reload; re-applied: {msg}")
                res.step("refresh", ok, f"re-applied after reload: {msg}")
        # Omarchy re-applies its own per-power-source profile when the power
        # source changes; if that landed after ours, put ours back.
        if m["profile"] and res.steps.get("profile", {}).get("ok") and get_profile() not in (m["profile"], "unknown"):
            step("profile", set_profile, m["profile"])

        # Let the theme's own crossfade land under the cover.
        if res.animated and reloaded:
            time.sleep(0.25)
    except Exception as e:  # never strand the overlay
        res.step("internal", False, repr(e))
    finally:
        after = telemetry(g["display"])
        res.elapsed = time.monotonic() - t0
        if res.animated:
            note = ""
            if holders:
                names = ", ".join(f"{h['name']} ({h['pid']})" for h in holders[:3])
                note = f"dGPU in use by {names}: it will idle once released"
            elif res.failures:
                note = "DEGRADED: " + res.failures[0][:90]
            shell_call("sandevistan", "reveal", json.dumps(
                {"rows": _after_rows(after, mode, cfg, res), "note": note}, separators=(",", ":")))

    state.update({"last": {"ok": res.ok, "failures": res.failures, "elapsed": round(res.elapsed, 3),
                           "animated": res.animated, "at": time.time(),
                           "gpu_holders": holders}})
    save_state(state, cfg)
    log(f"done → {mode} in {res.elapsed:.2f}s ok={res.ok}")
    if not res.ok and cfg["general"].get("notify_errors", True):
        notify(f"{m['name']}: partially applied", "\n".join(res.failures)[:300] +
               "\nRun `sdvctl doctor` or `sdvctl recover`.", "critical" if len(res.failures) > 2 else "normal")
    return res


def overlay_payload(before: dict, mode: str, cfg: dict) -> dict:
    g, m = cfg["general"], cfg[mode]
    mon = primary_monitor()
    panel = before.get("panel")
    host = ""
    if g["hud_host"]:
        host = read(sysp("/sys/class/dmi/id/product_version")) or read(sysp("/sys/class/dmi/id/product_name"))
    return {
        "monitor": (mon or {}).get("name", ""),
        "name": m["name"],
        "tagline": m["tagline"],
        "host": host,
        "display": (f"{panel['name']}  {panel['width']}×{panel['height']}  ×{panel['scale']:g}" if panel else ""),
        "font": g["hud_font"] or "JetBrainsMono Nerd Font",
        "speed": float(g["speed"]),
        "reduced": bool(g["reduced_motion"]),
        "sound": {"enabled": bool(g["sound"]), "volume": float(g["volume"])},
    }


def should_animate(cfg: dict, source: str, requested: bool | None) -> bool:
    if requested is not None:
        want = requested
    elif source == "auto":
        want = cfg["general"]["animate"] and cfg["general"]["animate_on_auto"]
    else:
        want = cfg["general"]["animate"]
    if not want:
        return False
    # Respect Omarchy's global "animations off" and skip what nobody can see.
    rc, out = run(["hyprctl", "getoption", "animations:enabled", "-j"], timeout=2)
    if rc == 0:
        try:
            if json.loads(out).get("bool") is False:
                return False
        except ValueError:
            pass
    if not displays_on() or session_locked():
        return False
    return overlay_available()


# ---------------------------------------------------------------------------
# structured views for CONTROL DECK (and anyone scripting sdvctl). Read-only:
# they describe what the switch above would do, and never touch hardware.

DATA_DIR = Path(os.environ.get("XDG_DATA_HOME", HOME / ".local/share")) / "sandevistan"
INSTALL_FILE = DATA_DIR / "install.json"
CACHE_DIR = Path(os.environ.get("XDG_CACHE_HOME", HOME / ".cache")) / "sandevistan"
THUMB_DIR = CACHE_DIR / "thumbs"
IMAGE_EXT = (".jpg", ".jpeg", ".png", ".webp", ".bmp", ".gif")
VIDEO_EXT = (".mp4", ".m4v", ".mov", ".webm", ".mkv")
THEME_PALETTE_KEYS = ("background", "foreground", "accent", "red", "yellow", "green", "cyan", "blue", "magenta")


def signature_defaults() -> dict:
    """The shipped defaults, with each mode's theme pointing at the bundled
    theme as installed (it may live in <name>-sdv beside a theme of yours)."""
    cfg = json.loads(json.dumps(DEFAULT_CONFIG))
    try:
        rec = json.loads(INSTALL_FILE.read_text())
        themes = rec.get("themes") or {}
    except (OSError, ValueError, AttributeError):
        themes = {}
    for mode in MODES:
        installed = themes.get(mode) if isinstance(themes, dict) else None
        if isinstance(installed, str) and installed and SCHEMA["mode"]["theme"][0](installed) and theme_exists(installed):
            cfg[mode]["theme"] = installed
    return cfg


def reset_section(section: str) -> list[str]:
    """Put one section back to its signature defaults, key by key through
    set_config_value, so comments and anything else in the file stay. Returns
    the keys that changed."""
    if section not in DEFAULT_CONFIG:
        raise ValueError(section)
    sig = signature_defaults()[section]
    cur = load_config()[section]
    # AUTO is a policy, not a look: `sdvctl auto` owns it (it also switches
    # and clears overrides), so a reset never flips it.
    changed = [k for k, v in sig.items() if k != "auto" and (cur.get(k) != v or type(cur.get(k)) is not type(v))]
    for k in changed:
        set_config_value(section, k, sig[k])
    return changed


def config_view() -> dict:
    cfg, warnings = load_config_checked()
    return {
        "path": str(CONFIG_FILE),
        "exists": CONFIG_FILE.exists(),
        "values": cfg,
        "defaults": signature_defaults(),
        "allowed": {s: {k: SCHEMA["general" if s == "general" else "mode"][k][1] for k in DEFAULT_CONFIG[s]}
                    for s in DEFAULT_CONFIG},
        "warnings": warnings,
    }


def _rates(mon: dict) -> list[float]:
    size = f"{mon.get('width')}x{mon.get('height')}"
    out = set()
    for m in mon.get("availableModes", []):
        g = re.match(r"^(\d+x\d+)@([\d.]+)Hz$", m)
        if g and g.group(1) == size:
            out.add(round(float(g.group(2)), 2))
    return sorted(out)


def has_backlight() -> bool:
    return bool(glob.glob(sysp("/sys/class/backlight/*")))


def hypr_module_loaded() -> bool:
    hypr = CONFIG_DIR.parent / "hypr"
    try:
        return (hypr / "sandevistan-mode.lua").exists() and "sandevistan-mode.lua" in (hypr / "hyprland.lua").read_text()
    except OSError:
        return False


def daemon_state() -> str:
    rc, out = run(["systemctl", "--user", "is-active", "sandevistan.service"], timeout=3)
    return out.splitlines()[0] if out else ("active" if rc == 0 else "unknown")


def animations_enabled() -> bool | None:
    rc, out = run(["hyprctl", "getoption", "animations:enabled", "-j"], timeout=2)
    if rc == 0:
        try:
            v = json.loads(out)
            return bool(v.get("bool", v.get("int", 1)))
        except (ValueError, AttributeError):
            pass
    return None


def capabilities(cfg: dict | None = None) -> dict:
    """What this machine can do, measured. Reading it never wakes the dGPU:
    only sysfs and the driver's /proc files are read, as in telemetry()."""
    cfg = cfg or load_config()
    mons = [m for m in hypr_monitors() if not m.get("disabled")]
    managed = {m.get("name") for m in target_monitors(cfg["general"]["display"], mons)}
    gpu = find_gpu()
    battery_present = has_battery()
    tools = {t: shutil_which(t) for t in ("pw-play", "paplay", "brightnessctl", "owe", "wl-copy", "powerprofilesctl")}
    return {
        "version": VERSION,
        "battery": battery_present,
        "ac": on_ac(),
        "backlight": has_backlight(),
        "displays": [{
            "name": m.get("name", "?"),
            "internal": str(m.get("name", "")).startswith(INTERNAL_PREFIXES),
            "width": m.get("width"), "height": m.get("height"),
            "scale": m.get("scale"), "hz": round(float(m.get("refreshRate", 0)), 2),
            "rates": _rates(m), "focused": bool(m.get("focused")),
            "managed": m.get("name") in managed,
        } for m in mons],
        "profiles": available_profiles(),
        "gpu": None if not gpu else {
            "name": gpu.name, "vendor": VENDORS.get(gpu.vendor, "other"), "nvidia": gpu.nvidia,
            "control": gpu.control(), "runtime": gpu.runtime_status(), "state": gpu.power_state(),
            "rtd3": gpu.rtd3(), "writable": gpu.writable(),
        },
        "tools": tools,
        "overlay": overlay_available(),
        "daemon": daemon_state(),
        "hypr_module": hypr_module_loaded(),
        "panel_settings_disabled": panel_settings_disabled(),
        "animations": animations_enabled(),
    }


def shutil_which(cmd: str) -> bool:
    return shutil.which(cmd) is not None


# --- themes -----------------------------------------------------------------

def _theme_palette(d: Path) -> dict:
    try:
        raw = tomllib.loads((d / "colors.toml").read_text())
    except (OSError, tomllib.TOMLDecodeError, UnicodeDecodeError):
        return {}
    out = {}
    for k in THEME_PALETTE_KEYS:
        v = raw.get(k)
        if isinstance(v, str) and re.fullmatch(r"#[0-9a-fA-F]{6}", v.strip()):
            out[k] = v.strip().lower()
    mode = raw.get("mode")
    if mode in ("light", "dark"):
        out["mode"] = mode
    return out


def _theme_media(d: Path) -> tuple[str, bool]:
    """(an image that shows the theme, whether it only has video wallpaper).
    Wallpapers first, as that is what a mode will put on screen; then the
    theme's own preview."""
    bg = d / "backgrounds"
    images, videos = [], []
    try:
        for p in sorted(bg.iterdir()):
            if p.is_file():
                ext = p.suffix.lower()
                if ext in IMAGE_EXT:
                    images.append(p)
                elif ext in VIDEO_EXT:
                    videos.append(p)
    except OSError:
        pass
    if images:
        return str(images[0]), False
    for ext in IMAGE_EXT:
        p = d / f"preview{ext}"
        if p.is_file():
            return str(p), False
    return "", bool(videos)


def themes() -> list[dict]:
    """Installed Omarchy themes: a user theme shadows a built-in of the same
    name, as Omarchy itself resolves them. Nothing here writes to a theme."""
    seen = {}
    current = current_theme()
    for source, base in (("user", OMARCHY_THEMES),
                         ("omarchy", Path(os.environ.get("OMARCHY_PATH", "/usr/share/omarchy")) / "themes")):
        try:
            entries = sorted(base.iterdir())
        except OSError:
            continue
        for d in entries:
            name = d.name
            if name in seen or name.startswith(".") or not d.is_dir() or not SCHEMA["mode"]["theme"][0](name):
                continue
            image, video_only = _theme_media(d)
            bundled = _theme_bundled(d)
            seen[name] = {
                "name": name,
                "title": " ".join(w.capitalize() for w in re.split(r"[-_ ]+", name) if w),
                "source": source,
                "bundled": bundled,
                "image": image,
                "video_only": video_only,
                "palette": _theme_palette(d),
                "current": name == current,
            }
    return sorted(seen.values(), key=lambda t: (t["bundled"] == "", t["title"].lower()))


def _theme_bundled(d: Path) -> str:
    """The bundled theme a directory holds ("sandevistan", "stealth"), or ""
    for a theme that isn't ours. Ownership is the manifest, as in themes.py."""
    p = d / ".sandevistan"
    if not p.is_file() or p.is_symlink():
        return ""
    try:
        bid = json.loads(p.read_text()).get("bundled")
    except (OSError, ValueError, AttributeError):
        bid = None
    bid = str(bid or d.name.removesuffix("-sdv"))
    return bid if bid in MODES else d.name


THUMB_WIDTH = 384


def thumb_path(image: str) -> Path | None:
    try:
        st = os.stat(image)
    except OSError:
        return None
    key = hashlib.sha1(f"{image}\0{st.st_mtime_ns}\0{st.st_size}\0{THUMB_WIDTH}".encode()).hexdigest()[:20]
    return THUMB_DIR / f"{key}.jpg"


def make_thumb(image: str) -> str:
    """A small JPEG of a theme image in ~/.cache/sandevistan/thumbs, made once
    (at low CPU and I/O priority) and reused until the image changes. Returns
    "" when no thumbnailer is available; the panel then scales the original."""
    out = thumb_path(image)
    if out is None:
        return ""
    if out.exists():
        return str(out)
    out.parent.mkdir(parents=True, exist_ok=True)
    tmp = out.with_name(out.stem + f".{os.getpid()}.tmp.jpg")
    nice = ["nice", "-n", "15"] + (["ionice", "-c", "3"] if shutil_which("ionice") else [])
    for cmd in (["vipsthumbnail", image, "--size", f"{THUMB_WIDTH}x", "-o", f"{tmp}[Q=82,strip]"],
                ["magick", image + "[0]", "-thumbnail", f"{THUMB_WIDTH}x", "-strip", "-quality", "82", str(tmp)]):
        if not shutil_which(cmd[0]):
            continue
        rc, _ = run(nice + cmd, timeout=20)
        if rc == 0 and tmp.exists() and tmp.stat().st_size > 0:
            os.replace(tmp, out)
            return str(out)
        try:
            tmp.unlink()
        except OSError:
            pass
    return ""


# --- doctor -----------------------------------------------------------------

def doctor_checks(cfg: dict | None = None, warnings: list[str] | None = None) -> list[dict]:
    """Every doctor check as data. status: ok | warn | fail. A warning only
    disables one feature; the rest keeps working. `help` says it in plain words."""
    if cfg is None:
        cfg, warnings = load_config_checked()
    warnings = warnings or []
    checks = []

    def add(group, status, label, detail="", help_=""):
        checks.append({"group": group, "status": status, "label": label, "detail": detail, "help": help_})

    ov = overlay_available()
    add("integration", "ok" if ov else "fail", "transition overlay in the shell",
        "" if ov else f"plugin {PLUGIN_ID} not loaded: omarchy plugin enable {PLUGIN_ID}",
        "" if ov else "Mode switches still work, without the transition.")
    dk = deck_available() if ov else False
    add("integration", "ok" if dk else "fail", "CONTROL DECK in the shell",
        "" if dk else ("plugin not loaded" if not ov else "the deck's entry point didn't answer: omarchy-restart-shell, then sdvctl doctor"),
        "" if dk else "Everything else works; sdvctl and the bar's left/middle click still switch modes.")
    d = daemon_state()
    add("integration", "ok" if d == "active" else "fail", "sdvd daemon", d,
        "" if d == "active" else "Automatic switching on plug/unplug and resume needs it: "
        "systemctl --user enable --now sandevistan.service")
    add("integration", "ok" if hypr_module_loaded() else "fail", "Hyprland look module",
        "", "" if hypr_module_loaded() else "Per-mode borders and animations need it: run install.sh again.")
    rc, out = run(["hyprctl", "configerrors"])
    clean = not out.strip() or out.strip().lower() == "no errors"
    add("integration", "ok" if clean else "fail", "Hyprland config clean", out.strip()[:120])
    add("integration", "ok" if not warnings else "warn", "config valid",
        "; ".join(warnings)[:160] + (" (sdvctl config check)" if warnings else ""),
        "" if not warnings else "Invalid values fall back to their defaults; nothing else is affected.")

    cap = "capabilities"
    mons = target_monitors(cfg["general"]["display"])
    if mons:
        for mon in mons:
            rates = _rates(mon)
            add(cap, "ok" if len(rates) > 1 else "warn", f"display {mon['name']}",
                "rates: " + ", ".join(f"{r:g}" for r in rates) + " Hz"
                + ("" if len(rates) > 1 else " (single rate: refresh switching does nothing)"))
    else:
        add(cap, "warn", "managed display", f"none active for display = {cfg['general']['display']!r} (desktop or clamshell?)",
            "Refresh-rate switching is skipped until a managed display is on.")
    if panel_settings_disabled():
        add(cap, "warn", "monitor panel settings", "off in hypr/monitors.lua: a refresh change is re-applied after each "
            "switch and at login, but a manual `hyprctl reload` reverts it")
    offered = available_profiles()
    add(cap, "ok" if offered is not None else "warn", "power profiles",
        " ".join(offered) if offered else "power-profiles-daemon not running",
        "" if offered is not None else "Power profiles are left alone.")
    if has_battery():
        ac = on_ac()
        add(cap, "ok" if ac is not None else "fail", "power source", "AC" if ac else "battery")
    else:
        add(cap, "warn", "battery", "none: automatic switching keeps the machine in its AC mode",
            "Normal on a desktop.")
    gpu = find_gpu()
    if gpu:
        add(cap, "ok", f"hybrid graphics: {gpu.name}", f"{gpu.address} · {gpu.describe()} · control={gpu.control()}")
        if gpu.nvidia:
            rtd3 = gpu.rtd3()
            on = rtd3.lower().startswith("enabled")
            add(cap, "ok" if on else "warn", "runtime D3", rtd3 + ("" if on else "  → sdvctl setup-gpu, then reboot"),
                "" if on else "The dGPU can't fully power down between uses. Everything else works normally.")
        add(cap, "ok" if gpu.writable() else "warn", "dGPU power policy switchable", "" if gpu.writable() else "→ sdvctl setup-gpu",
            "" if gpu.writable() else "One-time setup from a terminal (asks for sudo). Until then the dGPU policy is left as it is.")
        holders = gpu_holders(gpu)
        add(cap, "ok" if not holders else "warn", "dGPU free of app workloads",
            ", ".join(f"{h['name']}({h['pid']})" for h in holders),
            "" if not holders else "The dGPU idles once these apps release it.")
    else:
        add(cap, "ok", "no hybrid-graphics dGPU", "GPU steps are skipped")
    for mode in MODES:
        th = cfg[mode]["theme"]
        if th:
            ok = theme_exists(th)
            add(cap, "ok" if ok else "warn", f"{cfg[mode]['name']} theme {th!r}", "" if ok else "not installed: the theme is left alone")
    for tool, what in (("pw-play", "sound"), ("brightnessctl", "brightness"), ("owe", "wallpaper motion")):
        have = shutil_which(tool)
        add(cap, "ok" if have else "warn", tool, f"for {what}" + ("" if have else ": not installed, skipped"))
    return checks


# --- sanitized diagnostics ---------------------------------------------------

def _identifiers() -> list[tuple[str, str]]:
    """(text, replacement) for everything that identifies the person or the
    machine, longest first so a home path goes before the bare username."""
    import getpass
    out = []
    home = str(HOME)
    if len(home) > 1:
        out.append((home, "~"))
    for v in (os.environ.get("USER"), os.environ.get("LOGNAME")):
        if v and len(v) > 1:
            out.append((v, "<user>"))
    try:
        u = getpass.getuser()
        if u and len(u) > 1:
            out.append((u, "<user>"))
    except Exception:  # noqa: BLE001
        pass
    host = socket.gethostname()
    if host and len(host) > 1 and host not in ("localhost", "archlinux"):
        out.append((host, "<host>"))
        out.append((host.split(".")[0], "<host>"))
    for p in ("/etc/machine-id", "/var/lib/dbus/machine-id"):
        mid = read(sysp(p))
        if mid:
            out.append((mid, "<machine-id>"))
    return sorted(set(out), key=lambda kv: -len(kv[0]))


_SCRUB_RE = [
    (re.compile(r"/home/[^/\s'\"]+"), "~"),
    (re.compile(r"\b(?:[0-9a-fA-F]{2}:){5}[0-9a-fA-F]{2}\b"), "<mac>"),
    (re.compile(r"\b(?:\d{1,3}\.){3}\d{1,3}\b"), "<ip>"),
    (re.compile(r"[\w.+-]+@[\w-]+\.[\w.-]+"), "<email>"),
    (re.compile(r"\b[0-9a-f]{32}\b"), "<id>"),
]


def scrub(text: str) -> str:
    for needle, repl in _identifiers():
        text = text.replace(needle, repl)
    for rx, repl in _SCRUB_RE:
        text = rx.sub(repl, text)
    return text


def report() -> str:
    """A diagnostic report for a GitHub issue: versions, capabilities and
    check results, the last switch, and the log tail. No config values (they
    can hold your own names and text): only which settings differ from the
    defaults. Identifiers are scrubbed last, from everything."""
    cfg, warnings = load_config_checked()
    st = load_state()

    def ver(cmd, pick=lambda s: s.splitlines()[0] if s else "?"):
        rc, out = run(cmd, timeout=3)
        return pick(out) if rc == 0 and out else "unavailable"

    hypr = ver(["hyprctl", "version", "-j"], lambda s: json.loads(s).get("tag", "?") if s.startswith("{") else s.splitlines()[0])
    lines = [
        "### SANDEVISTAN diagnostic report",
        "",
        f"- sandevistan: {VERSION}",
        f"- omarchy: {ver(['omarchy', 'version'])}",
        f"- hyprland: {hypr}",
        f"- quickshell: {ver(['quickshell', '--version'], lambda s: ' '.join(s.split()[:2]))}",
        f"- kernel: {os.uname().release}",
        f"- python: {'.'.join(map(str, __import__('sys').version_info[:3]))}",
        "",
        "#### Checks",
        "",
    ]
    for c in doctor_checks(cfg, warnings):
        mark = {"ok": "ok  ", "warn": "WARN", "fail": "FAIL"}[c["status"]]
        if c["label"] == "config valid" and warnings:
            # The keys, never the values you typed.
            keys = sorted({m.group(1) for w in warnings if (m := re.match(r"\s*([\w-]+(?:\.[\w-]+)?)", w))})
            c = dict(c, detail="invalid: " + ", ".join(keys))
        lines.append(f"- `{mark}` {c['label']}" + (f" — {c['detail']}" if c["detail"] else ""))
    try:
        caps = capabilities(cfg)
        lines += ["", "#### Hardware", ""]
        for d in caps["displays"]:
            lines.append(f"- display {d['name']}{' (internal)' if d['internal'] else ''}: {d['width']}×{d['height']} "
                         f"×{d['scale']} @ {d['hz']:g} Hz; rates {', '.join(f'{r:g}' for r in d['rates'])}")
        lines.append(f"- battery: {'yes' if caps['battery'] else 'no'}; backlight: {'yes' if caps['backlight'] else 'no'}")
        lines.append(f"- power profiles: {' '.join(caps['profiles']) if caps['profiles'] else 'unavailable'}")
        g = caps["gpu"]
        lines.append(f"- dGPU: {g['vendor']} {g['name']} · control {g['control']} · {g['runtime']} · RTD3 {g['rtd3']} · "
                     f"policy {'switchable' if g['writable'] else 'not switchable'}" if g else "- dGPU: none")
        lines.append("- tools: " + ", ".join(f"{k} {'yes' if v else 'no'}" for k, v in caps["tools"].items()))
    except Exception as e:  # noqa: BLE001
        lines.append(f"- capabilities unavailable: {e!r}")
    sig = signature_defaults()
    changed = [f"{s}.{k}" for s in DEFAULT_CONFIG for k in DEFAULT_CONFIG[s] if cfg[s][k] != sig[s][k]]
    lines += ["", "#### Config", "",
              f"- valid: {'yes' if not warnings else f'no ({len(warnings)} problem(s))'}",
              "- changed from defaults (values omitted): " + (", ".join(changed) or "none")]
    last = st.get("last") or {}
    lines += ["", "#### State", "",
              f"- mode: {st.get('mode')} · auto: {cfg['general']['auto']} · override: {bool(st.get('override'))} · source: {st.get('source')}"]
    if last:
        lines.append(f"- last switch: {'ok' if last.get('ok') else 'degraded'} in {last.get('elapsed')} s"
                     + (f" · animated" if last.get("animated") else ""))
        for f in last.get("failures") or []:
            lines.append(f"  - {f}")
    try:
        tail = LOG_FILE.read_text().splitlines()[-20:]
    except OSError:
        tail = []
    if tail:
        lines += ["", "#### Log (last 20 lines)", "", "```", *tail, "```"]
    # Your own words (mode names, taglines, theme and font names) can appear
    # in check labels, failures and the log: replace each one wherever it is.
    text = "\n".join(lines) + "\n"
    public = set(MODES) | set(DEFAULT_CONFIG) | {PLUGIN_ID} | {
        v for c in (DEFAULT_CONFIG, sig) for sec in c.values() for v in sec.values() if isinstance(v, str)}
    try:  # Omarchy's own themes are public names
        public |= {d.name for d in (Path(os.environ.get("OMARCHY_PATH", "/usr/share/omarchy")) / "themes").iterdir()}
    except OSError:
        pass
    own = {v for sec in cfg for k, v in cfg[sec].items()
           if isinstance(v, str) and len(v.strip()) > 1 and v != sig[sec][k] and v not in public}
    for v in sorted(own, key=len, reverse=True):
        text = re.sub(r"(?<![\w-])" + re.escape(v) + r"(?![\w-])", "<custom>", text)
    return scrub(text)
