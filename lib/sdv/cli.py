"""sdvctl: switch, query and configure SANDEVISTAN / STEALTH."""

from __future__ import annotations

import argparse
import json
import os
import shlex
import shutil
import signal
import subprocess
import sys
import time
from pathlib import Path

from . import core
from .core import MODES

SHARE = Path(os.environ.get("XDG_DATA_HOME") or Path.home() / ".local/share") / "sandevistan"

C = sys.stdout.isatty() and not os.environ.get("NO_COLOR")
ORANGE = "\033[38;2;255;77;0m" if C else ""
CYAN = "\033[38;2;0;229;255m" if C else ""
STEEL = "\033[38;2;111;163;176m" if C else ""
DIM = "\033[2m" if C else ""
RED = "\033[38;2;255;92;92m" if C else ""
BOLD = "\033[1m" if C else ""
R = "\033[0m" if C else ""

# How long an automatic switch waits for a running one, instead of being lost.
AUTO_WAIT = 20.0


def tint(mode: str) -> str:
    return ORANGE if mode == "sandevistan" else STEEL


def name(cfg: dict, mode: str) -> str:
    return cfg[mode]["name"]


# ---------------------------------------------------------------------------

def cmd_status(a) -> int:
    st = core.load_state()
    cfg = core.load_config()
    t = core.telemetry(cfg["general"]["display"])
    auto = cfg["general"]["auto"]
    info = {
        "mode": st["mode"],
        "name": name(cfg, st["mode"]),
        "auto": auto,
        "override": bool(st.get("override")),
        "auto_target": core.auto_target(),
        "source": st.get("source"),
        "since": st.get("since"),
        "last": st.get("last"),
        "telemetry": t,
        "version": core.VERSION,
    }
    if a.json:
        print(json.dumps(info, indent=2))
        return 0
    if a.short:
        print(st["mode"])
        return 0
    m = st["mode"]
    policy = "manual"
    if auto:
        policy = "auto (overridden until the power source changes)" if st.get("override") else "auto (follows AC power)"
    print(f"{tint(m)}{BOLD}{name(cfg, m)}{R}  {DIM}{policy}{R}")
    p = t.get("panel")
    g = t.get("gpu")
    rows = [
        ("panel", f"{p['name']} {p['width']}×{p['height']} @ {p['hz']:g} Hz ×{p['scale']:g}" if p else "no managed display active"),
        ("profile", t["profile"]),
        ("dGPU", f"{g['name']} · {g['state']} {g['runtime']} · policy {g['control']} · RTD3 {g['rtd3']}" if g else "none (no hybrid graphics)"),
        ("theme", t.get("theme") or "?"),
        ("cpu", core.fmt_cpu(t) + (f" · fan {t['fan_rpm']} rpm" if t.get("fan_rpm") is not None else "")),
        ("power", core.fmt_draw(t)),
    ]
    for k, v in rows:
        print(f"  {DIM}{k:<8}{R} {v}")
    last = st.get("last")
    if last and not last.get("ok"):
        print(f"  {RED}last switch degraded:{R} " + "; ".join(last.get("failures", [])))
    holders = core.gpu_holders(core.find_gpu())
    if holders:
        print(f"  {DIM}dGPU in use by{R} " + ", ".join(f"{h['name']} ({h['pid']})" for h in holders))
    return 0


def _apply_locked(target: str, a, source: str, cfg: dict, st: dict) -> int:
    """Switch to target. The caller holds the lock and passes state read
    inside it, so nothing written concurrently is lost."""
    if st["mode"] == target and not getattr(a, "force", False):
        if not getattr(a, "quiet", False):
            print(f"already {name(cfg, target)}")
        # A manual pick of what auto would choose anyway clears the override.
        if source == "manual" and cfg["general"]["auto"] and target == core.auto_target() and st.get("override"):
            st["override"] = False
            core.save_state(st, cfg)
        return 0
    auto = cfg["general"]["auto"]
    if source == "manual" and getattr(a, "hold", False) and auto:
        core.set_config_value("general", "auto", False)
        cfg["general"]["auto"] = auto = False
    st["override"] = bool(source == "manual" and auto and target != core.auto_target())
    requested = False if getattr(a, "no_anim", False) else (True if getattr(a, "anim", False) else None)
    animate = core.should_animate(cfg, source, requested)
    res = core.apply(target, animate=animate, source=source, cfg=cfg, state=st)
    if not getattr(a, "quiet", False):
        _print_result(res, cfg)
    return 0 if res.ok else 1


def _switch(target: str, a, source: str = "manual", wait: float = 0) -> int:
    try:
        with core.Lock(wait=wait):
            cfg = core.load_config()
            return _apply_locked(target, a, source, cfg, core.load_state())
    except core.Busy as e:
        print(f"busy: {e}", file=sys.stderr)
        return 75


def _print_result(res, cfg) -> None:
    head = f"{tint(res.mode)}{BOLD}{name(cfg, res.mode)}{R} in {res.elapsed:.2f}s" + (" (animated)" if res.animated else "")
    print(head)
    for k, v in res.steps.items():
        mark = f"{CYAN}✓{R}" if v["ok"] else f"{RED}✕{R}"
        print(f"  {mark} {k:<10} {DIM}{v['msg']}{R}")


def cmd_set(a) -> int:
    return _switch(a.mode, a)


def cmd_toggle(a) -> int:
    # Decide inside the lock: a toggle pressed during a switch is dropped,
    # never inverted against stale state.
    try:
        with core.Lock():
            cfg = core.load_config()
            st = core.load_state()
            target = "stealth" if st["mode"] == "sandevistan" else "sandevistan"
            return _apply_locked(target, a, "manual", cfg, st)
    except core.Busy as e:
        print(f"busy: {e}", file=sys.stderr)
        return 75


def cmd_auto(a) -> int:
    if a.action == "status":
        cfg = core.load_config()
        st = core.load_state()
        cur = cfg["general"]["auto"]
        print(("on" if cur else "off") + (" (overridden)" if cur and st.get("override") else ""))
        return 0
    try:
        with core.Lock(wait=AUTO_WAIT):
            cfg = core.load_config()
            new = {"on": True, "off": False, "toggle": not cfg["general"]["auto"]}[a.action]
            core.set_config_value("general", "auto", new)
            cfg["general"]["auto"] = new
            st = core.load_state()
            st["override"] = False
            core.save_state(st, cfg)
            hot, cold = name(cfg, "sandevistan"), name(cfg, "stealth")
            core.notify("Automatic switching " + ("on" if new else "off"),
                        f"Plugged in → {hot}, battery → {cold}." if new else "The mode stays where you put it.")
            print("auto " + ("on" if new else "off"))
            if new:
                target = core.auto_target()
                if target != st["mode"]:
                    a.force = a.hold = False
                    return _apply_locked(target, a, "auto", cfg, st)
            return 0
    except core.Busy as e:
        print(f"busy: {e}", file=sys.stderr)
        return 75


def cmd_power_changed(a) -> int:
    """Called by sdvd when the power source changes or the machine resumes.
    Waits for a running switch instead of losing the event."""
    try:
        with core.Lock(wait=AUTO_WAIT):
            cfg = core.load_config()
            st = core.load_state()
            if cfg["general"]["auto"]:
                st["override"] = False
                target = core.auto_target()
                if target != st["mode"]:
                    a.force = a.hold = False
                    return _apply_locked(target, a, "auto", cfg, st)
                core.save_state(st, cfg)
            # Same mode, or manual: Omarchy re-applied its per-source power
            # profile, so put this mode's back.
            return _sync_locked(a, cfg, st)
    except core.Busy:
        core.log("power-changed: still busy after waiting; giving up")
        return 75


def _sync_locked(a, cfg: dict, st: dict, boot: bool = False) -> int:
    m = cfg[st["mode"]]
    g = cfg["general"]
    core.save_state(st, cfg)          # make sure the mode and look files exist
    steps = {}
    for key, fn, arg in (("profile", core.set_profile, (m["profile"],)),
                         ("gpu", core.set_gpu, (m["gpu"],)),
                         ("refresh", core.set_refresh, (m["refresh"], g["display"])),
                         ("wallpaper", core.set_wallpaper_motion, (bool(m["wallpaper_motion"]),))):
        try:
            steps[key] = fn(*arg)[:2]
        except Exception as e:  # noqa: BLE001
            steps[key] = (False, f"internal error: {e!r}")
    if boot and m.get("theme") and core.current_theme() != m["theme"]:
        steps["theme"] = core.set_theme(m["theme"])[:2]
    bad = {k: v for k, v in steps.items() if not v[0]}
    core.log(f"sync {st['mode']}: " + ", ".join(f"{k}={'ok' if v[0] else 'FAIL ' + v[1]}" for k, v in steps.items()))
    if not getattr(a, "quiet", False):
        for k, (ok, msg) in steps.items():
            print(f"  {'✓' if ok else '✕'} {k:<10} {msg}")
    return 1 if bad else 0


def cmd_sync(a) -> int:
    """Re-assert the current mode without a transition (login, hotplug)."""
    try:
        with core.Lock(wait=getattr(a, "wait", 0) or 0):
            cfg = core.load_config()
            st = core.load_state()
            if getattr(a, "boot", False):
                # An override lasts until the power source changes; a reboot
                # counts as one.
                st["override"] = False
                if cfg["general"]["auto"]:
                    target = core.auto_target()
                    if target != st["mode"]:
                        res = core.apply(target, animate=False, source="boot", cfg=cfg, state=st)
                        if not a.quiet:
                            _print_result(res, cfg)
                        return 0 if res.ok else 1
            return _sync_locked(a, cfg, st, boot=getattr(a, "boot", False))
    except core.Busy:
        return 0  # a switch is running; it will leave things right


def cmd_telemetry(a) -> int:
    t = core.telemetry(core.load_config()["general"]["display"])
    if a.json:
        print(json.dumps(t))
        return 0
    g = t.get("gpu") or {}
    p = t.get("panel") or {}
    print(f"panel {p.get('hz', '-')} Hz | profile {t['profile']} | cpu {core.fmt_cpu(t)} | "
          f"dGPU {g.get('state', '-')} {g.get('runtime', '-')} ({g.get('control', '-')}) | {core.fmt_draw(t)}")
    return 0


def _all_keys() -> str:
    return ", ".join(f"{s}.{k}" for s, d in core.DEFAULT_CONFIG.items() for k in d)


def cmd_config(a) -> int:
    if a.action == "path":
        print(core.CONFIG_FILE)
        return 0
    if a.action == "check":
        _, warnings = core.load_config_checked()
        for w in warnings:
            print(f"{ORANGE}!{R} {w}")
        print("config ok" if not warnings else f"{len(warnings)} problem(s); invalid values fall back to defaults")
        return 0 if not warnings else 1
    if a.action == "reset":
        section = a.key
        if section is not None and section not in core.DEFAULT_CONFIG:
            print(f"reset takes no argument, or one of: {', '.join(core.DEFAULT_CONFIG)}", file=sys.stderr)
            return 2
        if core.CONFIG_FILE.exists():
            bak = core.CONFIG_FILE.with_name(f"config.toml.{time.strftime('%Y%m%d-%H%M%S')}.bak")
            shutil.copy2(core.CONFIG_FILE, bak)
            print(f"previous config saved as {bak}")
        if section:
            # One section, key by key: the rest of the file stays as it is.
            changed = core.reset_section(section)
            print(f"[{section}] reset to defaults" + (f": {', '.join(changed)}" if changed else " (already)"))
            return 0
        core.save_config(core.signature_defaults())
        print("config reset to defaults")
        return 0
    if a.action == "show" and getattr(a, "json", False):
        print(json.dumps(core.config_view(), indent=2, ensure_ascii=False))
        return 0
    if a.action in (None, "show", "edit"):
        if not core.CONFIG_FILE.exists():
            core.save_config(core.load_config())
        if a.action == "edit":
            editor = shlex.split(os.environ.get("VISUAL") or os.environ.get("EDITOR") or "nano")
            rc = subprocess.call([*editor, str(core.CONFIG_FILE)])
            _, warnings = core.load_config_checked()
            for w in warnings:
                print(f"{ORANGE}!{R} {w}")
            return rc
        print(core.CONFIG_FILE.read_text().rstrip())
        return 0
    if not a.key or "." not in a.key:
        print("key must be section.name, e.g. stealth.refresh", file=sys.stderr)
        return 2
    sec, key = a.key.split(".", 1)
    if sec not in core.DEFAULT_CONFIG or key not in core.DEFAULT_CONFIG[sec]:
        print(f"unknown key {a.key}. Known: {_all_keys()}", file=sys.stderr)
        return 2
    if a.action == "get":
        print(core.load_config()[sec][key])
        return 0
    if a.value is None:
        print("missing value", file=sys.stderr)
        return 2
    val = core.parse_value(a.value)
    if isinstance(core.DEFAULT_CONFIG[sec][key], str) and not isinstance(val, str) and key not in ("refresh", "brightness"):
        val = a.value
    check, allowed = core.schema_for(sec)[key]
    if not check(val):
        print(f"{a.key} must be {allowed}", file=sys.stderr)
        return 2
    core.set_config_value(sec, key, val)
    print(f"{a.key} = {val!r}" if isinstance(val, str) else f"{a.key} = {val}")
    return 0


def cmd_preview(a) -> int:
    """Play a transition without changing anything."""
    if not core.overlay_available():
        print("the transition overlay isn't loaded in the Omarchy shell (sdvctl doctor)", file=sys.stderr)
        return 1
    try:
        with core.Lock():
            cfg = core.load_config()
            t = core.telemetry(cfg["general"]["display"])
            payload = core.overlay_payload(t, a.mode, cfg)
            payload["display"] = "PREVIEW  //  NOTHING CHANGES"
            payload["rows"] = core._rows(t, a.mode, cfg)
            for r in payload["rows"]:
                r["to"] = "preview"
            core.shell_call("sandevistan", "begin", a.mode, json.dumps(payload))
            core._wait_phase("covered", 4)
            time.sleep(0.6)
            after = core.telemetry(cfg["general"]["display"])
            core.shell_call("sandevistan", "reveal", json.dumps({"rows": {
                "hz": {"value": f"{(after.get('panel') or {}).get('hz', 0):g} Hz (unchanged)"},
                "profile": {"value": after["profile"] + " (unchanged)"},
                "cpu": {"value": core.fmt_cpu(after)}, "draw": {"value": core.fmt_draw(after)}}}))
    except core.Busy as e:
        print(f"busy: {e}", file=sys.stderr)
        return 75
    return 0


def cmd_recover(a) -> int:
    """Drop any overlay and put the machine back into a consistent state."""
    core.shell_call("sandevistan", "abort", timeout=1)
    try:
        with core.Lock(wait=5):
            st = core.load_state()
            mode = a.mode or st["mode"]
            cfg = core.load_config()
            print(f"recovering into {name(cfg, mode)}")
            res = core.apply(mode, animate=False, source="recover", cfg=cfg, state=st)
    except core.Busy:
        print("a switch is still running after 5s; if it's hung, stop it (pgrep -af sdvctl) and rerun", file=sys.stderr)
        return 75
    _print_result(res, cfg)
    return 0 if res.ok else 1


def cmd_doctor(a) -> int:
    """Hard failures (✕) break the experience; warnings (!) only disable a
    feature, and the rest keeps working."""
    cfg, warnings = core.load_config_checked()
    checks = core.doctor_checks(cfg, warnings)
    ok = not any(c["status"] == "fail" for c in checks)
    if getattr(a, "json", False):
        print(json.dumps({"version": core.VERSION, "ok": ok, "log": str(core.LOG_FILE), "checks": checks}, indent=2))
        return 0 if ok else 1
    print(f"{BOLD}SANDEVISTAN / STEALTH {core.VERSION} doctor{R}")
    heads = {"integration": "integration", "capabilities": "capabilities (a missing one only disables that feature)"}
    group = None
    for c in checks:
        if c["group"] != group:
            group = c["group"]
            print(f"{DIM}{heads.get(group, group)}{R}")
        mark = {"ok": f"{CYAN}✓{R}", "warn": f"{ORANGE}!{R}", "fail": f"{RED}✕{R}"}[c["status"]]
        print(f"  {mark} {c['label']}" + (f"  {DIM}{c['detail']}{R}" if c["detail"] else ""))
    print(f"  {DIM}log: {core.LOG_FILE}{R}")
    return 0 if ok else 1


def cmd_capabilities(a) -> int:
    caps = core.capabilities()
    if a.json:
        print(json.dumps(caps, indent=2))
        return 0
    for d in caps["displays"]:
        print(f"display  {d['name']}{' (internal)' if d['internal'] else ''} {d['width']}×{d['height']} @ {d['hz']:g} Hz, "
              f"rates {', '.join(f'{r:g}' for r in d['rates'])}{' · managed' if d['managed'] else ''}")
    print(f"profiles {' '.join(caps['profiles']) if caps['profiles'] else 'unavailable'}")
    g = caps["gpu"]
    print(f"dGPU     {g['name']} · {g['control']} · {g['runtime']} · RTD3 {g['rtd3']} · "
          f"{'switchable' if g['writable'] else 'needs sdvctl setup-gpu'}" if g else "dGPU     none")
    print(f"battery  {'yes' if caps['battery'] else 'no'} · backlight {'yes' if caps['backlight'] else 'no'}")
    print("tools    " + ", ".join(f"{k} {'✓' if v else '✕'}" for k, v in caps["tools"].items()))
    return 0


def cmd_themes(a) -> int:
    themes = core.themes()
    if a.thumbs:
        for t in themes:
            t["thumb"] = core.make_thumb(t["image"]) if t["image"] else ""
    if a.json:
        print(json.dumps(themes, ensure_ascii=False))
        return 0
    for t in themes:
        tag = f"  [{t['bundled']}]" if t["bundled"] else ""
        print(f"{'*' if t['current'] else ' '} {t['name']}{tag}  {DIM}{t['source']}{R}")
    return 0


def cmd_report(a) -> int:
    text = core.report()
    if a.copy:
        if not shutil.which("wl-copy"):
            print("wl-copy not installed; printing instead", file=sys.stderr)
        else:
            p = subprocess.run(["wl-copy", "--type", "text/plain"], input=text, text=True, timeout=5)
            if p.returncode == 0:
                print("sanitized report copied to the clipboard")
                return 0
            print("wl-copy failed; printing instead", file=sys.stderr)
    print(text, end="")
    return 0


def cmd_panel(a) -> int:
    """Open, close or toggle CONTROL DECK in the Omarchy shell."""
    if a.section and a.action != "open":
        print("a section goes with open: sdvctl panel open modes", file=sys.stderr)
        return 2
    r = core.shell_call("sandevistan-deck", *(["show", a.section] if a.section else [a.action]), timeout=2.0)
    if r is None:
        print("CONTROL DECK didn't answer: the SANDEVISTAN shell plugin isn't loaded or failed to load "
              f"(sdvctl doctor; omarchy plugin enable {core.PLUGIN_ID}; a just-updated plugin needs omarchy-restart-shell)",
              file=sys.stderr)
        return 1
    if r.startswith("error"):
        print(r, file=sys.stderr)
        return 1
    if not getattr(a, "quiet", False) and a.action == "status":
        print(r)
    return 0


def _privileged(script: str, what: str) -> int:
    """Run one of the root scripts, from a terminal only, after showing it.
    The script is copied to a root-owned temporary file and that copy runs,
    so what you read is what executes."""
    path = SHARE / "system" / script
    if not path.exists():
        print(f"missing {path}", file=sys.stderr)
        return 1
    if not sys.stdin.isatty():
        print(f"run this from a terminal: sdvctl {what}", file=sys.stderr)
        return 1
    body = path.read_text()
    print(f"{DIM}── {path} ──{R}\n{body}{DIM}──{R}")
    try:
        answer = input(f"Run this as root with sudo? [y/N] ")
    except EOFError:
        answer = ""
    if answer.strip().lower() not in ("y", "yes"):
        print("cancelled")
        return 1
    # Hand root the reviewed bytes on stdin: the file can't change underneath.
    return subprocess.run(["sudo", "bash", "-s"], input=body, text=True).returncode


def cmd_setup_gpu(a) -> int:
    gpu = core.find_gpu()
    if not gpu:
        print("No hybrid-graphics discrete GPU found: nothing to set up. "
              "(A GPU that drives the displays is never managed.)")
        return 0
    if not gpu.nvidia:
        print(f"{gpu.name}: this driver already does runtime power management by itself; the setup only\n"
              "adds permission to switch the policy. This path is untested on non-NVIDIA GPUs.")
    print("Installs a udev rule (dGPU runtime PM by default; the wheel group may switch its policy)\n"
          "and, for NVIDIA, NVreg_DynamicPowerManagement=0x02, then rebuilds boot images. No services.\n"
          "Undo with `sdvctl remove-gpu`.\n")
    return _privileged("setup-gpu.sh", "setup-gpu")


def cmd_remove_gpu(a) -> int:
    return _privileged("remove-gpu.sh", "remove-gpu")


def cmd_version(a) -> int:
    from . import update
    comp = update.components()
    if getattr(a, "json", False):
        print(json.dumps({"version": core.VERSION, "components": comp, "update": update.read_status() or None}, indent=2))
        return 0
    print(f"sandevistan {core.VERSION}")
    if not comp["consistent"] and any(comp[k] for k in ("program", "plugin", "record")):
        print("  installed pieces disagree: " + ", ".join(f"{k} {comp[k] or '-'}" for k in ("program", "cli", "plugin", "record")))
        print("  run install.sh again from the release you want, or: sdvctl update")
    st = update.read_status()
    if st.get("state") in ("interrupted", "failed", "rolled-back"):
        print(f"  last update: {st['state']}: {st.get('message', '')}")
    return 0


def _yes(question: str) -> bool:
    if not sys.stdin.isatty():
        return False
    try:
        return input(f"{question} [y/N] ").strip().lower() in ("y", "yes")
    except EOFError:
        return False


def _notify(summary: str, body: str, urgent: bool = False) -> None:
    if shutil.which("notify-send"):
        subprocess.run(["notify-send", "-a", "SANDEVISTAN", "-u", "critical" if urgent else "normal", summary, body],
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=5, check=False)


def cmd_update(a) -> int:
    """Check for, verify and install a published release; or roll back."""
    from . import update as up
    say = (lambda *_: None) if a.json else (lambda m: print(f"  {m}"))
    if a.status:
        st = up.read_status()
        if a.json:
            print(json.dumps(st or {"state": "none"}, indent=2))
        else:
            print(f"{st.get('state', 'no update has run')}: {st.get('message', '')}".rstrip(": "))
        return 0
    if a.background:
        # From CONTROL DECK: the update may restart the shell the deck lives
        # in, so it runs as its own short-lived user unit and reports through
        # the status file and a notification. The click was the consent; the
        # version pins what was shown.
        if not (a.yes and a.version):
            print("--background needs --yes and --version (what the person agreed to)", file=sys.stderr)
            return 2
        if up.parse_version(a.version) is None:
            print("--version: expected MAJOR.MINOR.PATCH", file=sys.stderr)
            return 2
        me = str(Path.home() / ".local/bin/sdvctl")
        args = [me, "update", "--yes", "--version", a.version, "--notify", "--reopen"]
        unit = f"sandevistan-update-{int(time.time())}"
        if shutil.which("systemd-run") and subprocess.run(
                ["systemd-run", "--user", "--collect", "--quiet", f"--unit={unit}", "--", *args],
                stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=10).returncode == 0:
            print(json.dumps({"started": True, "unit": unit}) if a.json else f"started ({unit})")
            return 0
        subprocess.Popen(args, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                         start_new_session=True)
        print(json.dumps({"started": True}) if a.json else "started")
        return 0
    try:
        with up.Lock():
            if a.rollback:
                return _update_rollback(a, up)
            return _update_run(a, up, say)
    except up.UpdateError as e:
        if a.json:
            print(json.dumps({"error": {"code": e.code, "message": e.message}}))
        else:
            print(f"update: {e.message}", file=sys.stderr)
        if a.notify:
            _notify("SANDEVISTAN update failed", e.message, urgent=True)
        return 1


def _update_run(a, up, say) -> int:
    prev = up.read_status()
    if prev.get("state") == "interrupted" and not a.json and not a.check:
        print(f"  note: {prev['message']}")
    info = up.check()
    if a.check:
        info.pop("_release", None)
        if a.json:
            print(json.dumps(info, indent=2))
        elif info["available"]:
            print(f"{BOLD}update available{R}: {info['installed']} → {info['latest']}   {info['url']}")
            print("install it with: sdvctl update")
        else:
            print(f"up to date: {info['installed']}" + (f" (latest stable {info['latest']})" if info.get("latest") else ""))
        return 0
    if not info["available"]:
        msg = f"up to date: {info['installed']}" + (f" (latest stable {info['latest']})" if info.get("latest") else "")
        if info.get("latest") and not info.get("complete"):
            msg += f"; {info['latest']} has no installable archive yet"
        print(json.dumps(info | {"_release": None}) if a.json else msg)
        return 0
    rel, cur, to = info["_release"], info["installed"], info["latest"]
    if a.version and a.version != to:
        raise up.UpdateError("changed", f"you agreed to {a.version}, but the latest stable is now {to}; check again")
    if not info["signer"]:
        raise up.UpdateError("no-signer", "this install has no release key to verify updates with; "
                             "update once by hand (README, Updating), after which sdvctl update works")
    print(f"{BOLD}SANDEVISTAN {cur} → {to}{R}   {info['url']}")
    if info.get("notes") and not a.json:
        print()
        for line in info["notes"].splitlines()[:60]:
            print(f"    {line}")
        print()
    deck_up = core.deck_available()
    base = {"from": cur, "to": to, "url": info["url"]}
    phase_text = {"downloading": f"downloading {to} from GitHub", "verifying": "checking the signature and checksum"}
    phase = (lambda p: None) if a.dry_run else (lambda p: up.write_status(state=p, **base, message=phase_text[p]))
    phase("downloading")
    try:
        work, src, sha = up.prepare(rel, say, phase)
    except up.UpdateError as e:
        if not a.dry_run:
            up.write_status(state="failed", **{"from": cur}, to=to, url=info["url"], code=e.code,
                            message=f"{e.message}. Nothing was changed; {cur} is still installed.", finished=time.time())
        raise
    try:
        plan = up.installer_plan(src)
        if not a.json:
            print("  the installer will do this (from its --dry-run):")
            for line in plan.splitlines():
                if line.strip() and "dry run" not in line:
                    print(f"    {line}")
        if a.dry_run:
            print("dry run: verified, nothing installed")
            return 0
        if not a.yes and not _yes(f"Install {to}?"):
            up.write_status(state="cancelled", **{"from": cur}, to=to, message="not installed: you said no",
                            finished=time.time())
            print("not installed")
            return 1
        st = up.run_install(src, cur, to, say, deck_was_up=deck_up,
                            extra={"url": info["url"], "verified": {"signature": up.SIGNER, "sha256": sha}})
    finally:
        shutil.rmtree(work, ignore_errors=True)
    subprocess.run([str(Path.home() / ".local/bin/sdvctl"), "sync", "-q"], stdout=subprocess.DEVNULL,
                   stderr=subprocess.DEVNULL, timeout=30, check=False)
    ok = st["state"] == "done"
    if a.json:
        print(json.dumps(st, indent=2))
    else:
        print(("✓ " if ok else "✕ ") + st["message"])
        if not ok:
            print(f"  log: {up.LOG}")
    if a.notify:
        _notify("SANDEVISTAN " + ("updated" if ok else "update failed"), st["message"], urgent=not ok)
    if a.reopen and deck_up:
        # Started from CONTROL DECK: the shell restart closed it; bring it back
        # on SYSTEM, where the result is shown.
        for _ in range(20):
            if core.deck_available():
                core.shell_call("sandevistan-deck", "show", "system", timeout=2.0)
                break
            time.sleep(0.5)
    return 0 if ok else 1


def _update_rollback(a, up) -> int:
    snap = up.latest_snapshot()
    if not snap:
        print("nothing to roll back to: no update has been installed with sdvctl update", file=sys.stderr)
        return 1
    meta = json.loads((snap / "snapshot.json").read_text())
    cur, to = up.installed_version(), meta.get("version")
    print(f"roll back {cur} → {to} (saved {time.strftime('%Y-%m-%d %H:%M', time.localtime(meta.get('taken', 0)))})")
    print("  your config, themes and shortcuts stay as they are now")
    if not a.yes and not _yes(f"Go back to {to}?"):
        print("not rolled back")
        return 1
    # "reverting"/"reverted": a rollback the person asked for. "rolling-back"/
    # "rolled-back" mean an update failed and was undone, with from = the
    # version kept; here from = the version left and to = the one returned to.
    up.write_status(state="reverting", **{"from": cur}, to=to, message=f"going back to {to}")
    up.restore_snapshot(snap, user_files=False)
    if up.PLUGIN_DIR.exists():
        subprocess.run(["omarchy-restart-shell"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=20, check=False)
    ok = up.installed_version() == to
    up.write_status(state="reverted" if ok else "failed", **{"from": cur}, to=to,
                    message=f"back on {to}, as you asked; {cur} was removed. `sdvctl update` offers the latest again."
                    if ok else f"rollback to {to} didn't complete", finished=time.time())
    print(("✓ back on " if ok else "✕ rollback didn't complete: ") + str(to))
    return 0 if ok else 1


def main(argv=None) -> int:
    # Terminated mid-switch (daemon stop, logout): unwind through apply's
    # `finally`, so the overlay is revealed and the result is recorded.
    signal.signal(signal.SIGTERM, lambda *_: sys.exit(143))

    ap = argparse.ArgumentParser(prog="sdvctl", description="SANDEVISTAN / STEALTH mode control")
    ap.add_argument("--version", action="version", version=f"sandevistan {core.VERSION}")
    sub = ap.add_subparsers(dest="cmd")

    p = sub.add_parser("status", help="current mode, policy and live telemetry")
    p.add_argument("--json", action="store_true")
    p.add_argument("--short", action="store_true", help="print only the mode")
    p.set_defaults(fn=cmd_status)

    for nm, fn, hlp in (("set", cmd_set, "switch to a mode"), ("toggle", cmd_toggle, "switch to the other mode")):
        p = sub.add_parser(nm, help=hlp)
        if nm == "set":
            p.add_argument("mode", choices=MODES)
        p.add_argument("--no-anim", action="store_true", help="skip the transition")
        p.add_argument("--anim", action="store_true", help="play the transition even if disabled in config")
        p.add_argument("--hold", action="store_true", help="also turn automatic switching off")
        p.add_argument("--force", action="store_true", help="re-apply even if already in that mode")
        p.add_argument("--quiet", "-q", action="store_true")
        p.set_defaults(fn=fn)

    p = sub.add_parser("auto", help="automatic switching on AC power changes")
    p.add_argument("action", nargs="?", default="status", choices=("on", "off", "toggle", "status"))
    p.add_argument("--no-anim", action="store_true")
    p.add_argument("--quiet", "-q", action="store_true")
    p.set_defaults(fn=cmd_auto)

    p = sub.add_parser("sync", help="re-assert the current mode silently (login/hotplug)")
    p.add_argument("--boot", action="store_true", help="also follow AC, clear overrides and fix the theme")
    p.add_argument("--quiet", "-q", action="store_true")
    p.add_argument("--wait", type=float, default=0)
    p.set_defaults(fn=cmd_sync)

    p = sub.add_parser("power-changed", help=argparse.SUPPRESS)
    p.add_argument("--no-anim", action="store_true")
    p.add_argument("--quiet", "-q", action="store_true", default=True)
    p.set_defaults(fn=cmd_power_changed)

    p = sub.add_parser("telemetry", help="one line (or --json) of measured system state")
    p.add_argument("--json", action="store_true")
    p.set_defaults(fn=cmd_telemetry)

    p = sub.add_parser("config", help="show [--json] | path | check | edit | reset [SECTION] | get KEY | set KEY VALUE")
    p.add_argument("action", nargs="?", choices=("show", "path", "check", "edit", "reset", "get", "set"))
    p.add_argument("key", nargs="?")
    p.add_argument("value", nargs="?")
    p.add_argument("--json", action="store_true", help="with show: values, defaults, allowed values and problems")
    p.set_defaults(fn=cmd_config)

    p = sub.add_parser("preview", help="play a transition without changing anything")
    p.add_argument("mode", choices=MODES)
    p.set_defaults(fn=cmd_preview)

    p = sub.add_parser("recover", help="drop any overlay and re-apply a mode cleanly")
    p.add_argument("mode", nargs="?", choices=MODES)
    p.set_defaults(fn=cmd_recover)

    p = sub.add_parser("doctor", help="check capabilities and integration")
    p.add_argument("--json", action="store_true")
    p.set_defaults(fn=cmd_doctor)

    p = sub.add_parser("capabilities", help="what this machine supports (displays, profiles, dGPU, tools)")
    p.add_argument("--json", action="store_true")
    p.set_defaults(fn=cmd_capabilities)

    p = sub.add_parser("themes", help="installed Omarchy themes")
    p.add_argument("--json", action="store_true")
    p.add_argument("--thumbs", action="store_true", help="make small cached thumbnails (~/.cache/sandevistan)")
    p.set_defaults(fn=cmd_themes)

    p = sub.add_parser("report", help="a sanitized diagnostic report for a GitHub issue")
    p.add_argument("--copy", action="store_true", help="copy it to the clipboard instead of printing")
    p.set_defaults(fn=cmd_report)

    p = sub.add_parser("panel", help="CONTROL DECK: open [SECTION] | close | toggle | status")
    p.add_argument("action", nargs="?", default="toggle", choices=("open", "close", "toggle", "status"))
    p.add_argument("section", nargs="?", choices=("overview", "modes", "effects", "system"))
    p.add_argument("--quiet", "-q", action="store_true")
    p.set_defaults(fn=cmd_panel)

    p = sub.add_parser("setup-gpu", help="one-time privileged setup for hybrid-graphics dGPU power management")
    p.set_defaults(fn=cmd_setup_gpu)
    p = sub.add_parser("remove-gpu", help="undo setup-gpu")
    p.set_defaults(fn=cmd_remove_gpu)
    p = sub.add_parser("version", help="the installed version, and whether its pieces agree")
    p.add_argument("--json", action="store_true")
    p.set_defaults(fn=cmd_version)

    p = sub.add_parser("update", help="check for, verify and install a new release: --check | --dry-run | --rollback")
    g = p.add_mutually_exclusive_group()
    g.add_argument("--check", action="store_true", help="only say whether a newer stable release exists")
    g.add_argument("--dry-run", action="store_true", help="download and verify, show the plan, install nothing")
    g.add_argument("--rollback", action="store_true", help="go back to the version before the last update")
    g.add_argument("--status", action="store_true", help="what the last update did")
    p.add_argument("--yes", "-y", action="store_true", help="don't ask (you have read the plan)")
    p.add_argument("--version", metavar="X.Y.Z", help="install only this version (refuse if the latest differs)")
    p.add_argument("--json", action="store_true")
    p.add_argument("--background", action="store_true", help=argparse.SUPPRESS)
    p.add_argument("--notify", action="store_true", help=argparse.SUPPRESS)
    p.add_argument("--reopen", action="store_true", help=argparse.SUPPRESS)
    p.set_defaults(fn=cmd_update)

    a = ap.parse_args(argv)
    if not getattr(a, "fn", None):
        a = ap.parse_args(["status"])
    return a.fn(a)
