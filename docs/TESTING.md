# Test record: v0.1.0

Three kinds of evidence, kept apart:

- **Manual, on hardware:** a person did it on a real machine; evidence is from the
  project log and the system journal.
- **Automated:** `tests/run.sh`, which CI runs on every push, against a simulated
  system.
- **Untested:** not covered by either.

## Reference machine

Omarchy 4.6.0, Hyprland 0.57.2 (Lua config), Arch Linux, kernel 7.3. Intel Meteor
Lake laptop with an NVIDIA RTX 4060 (hybrid graphics), a 3200×2000 panel at 60/165 Hz
with ×1.6 scaling, power-profiles-daemon 0.30. The dGPU root setup (`sdvctl setup-gpu`)
had **not** been applied, so runtime D3 was off.

## Manual tests on hardware (2026-12-08 and 2026-12-09)

| test | result | evidence |
|---|---|---|
| Manual switch, both directions, animated and not | **pass**: every step ✓; 1.3–2.9 s per switch | log; frame-by-frame captures of both transitions |
| Automatic switching on unplug / replug, both directions (repeated on both days) | **pass**: 10 cycles, all `ok=True` | log `power source → … / switch → … (source=auto)` |
| Rapid AC changes: four changes in about 13 s | **pass**: coalesced into a few runs, final mode matches the final power source, no errors | log, 2026-12-09 08:18:34–08:18:51 |
| Persist across reboot: STEALTH set and held, reboot, then `auto on` | **pass**: the boot sync kept STEALTH (refresh, profile, GPU, wallpaper ok); `auto on` switched to SANDEVISTAN | log 08:29:46–08:31:12; journal boot boundary 08:29:58 → 08:30:34 |
| Power change around a lock or display-off | **pass**: switched to STEALTH, correctly without animation over the lock screen | log 08:28:48 |
| **Suspend/resume** | **not exercised.** The system journal records no kernel suspend during the test, and sdvd never logged `resumed`. The correct outcome above came from the power-source event, not the resume handler. | journal: no `PM: suspend entry` in that boot. **Re-test pending** (below). |
| Bundled themes, applied in real switches | **pass** (reported) | manual |
| Reduced motion, custom names, speed 2.0 (via `preview`) | **pass** | frame captures |
| Automatic switch completes Omarchy's privileged theme steps | **failed, fixed**: with `NoNewPrivileges` in the daemon unit, each automatic switch failed Omarchy's pkexec steps (browser colours, boot splash) and raised a notification. Fixed 2026-12-09; re-verified the same day with a real unplug: the automatic STEALTH switch completed with no failed theme steps and no notification | Omarchy `theme-set.log`: "pkexec must be setuid root"; footage of the notification |
| Live install/update on an existing setup, with the user's own `sandevistan` and `stealth` themes | **pass**: the user's themes and config untouched; bundled themes installed beside them as `-sdv` | installer output, `ls`, `sdvctl config get` |
| Tests leave the host alone | **pass**: config, state, session (theme, refresh, profile) and log fingerprinted identical before and after the full suite | sha256 of file list, sizes and mtimes |

### Re-test: suspend/resume

1. Plugged in, in SANDEVISTAN, with auto on. Run `systemctl suspend` from a terminal
   (closing the lid on AC may not suspend, depending on logind's lid settings).
2. While it's asleep, unplug it. Wake it and unlock.
3. Expected within about 3 s:
   - STEALTH, at 60 Hz and power-saver;
   - `grep resumed ~/.local/state/sandevistan/sandevistan.log` shows `sdvd: resumed`;
   - `journalctl -b | grep "PM: suspend entry"` confirms the machine really slept.

## Automated (`tests/run.sh`, CI)

| suite | count | covers |
|---|---|---|
| syntax and static checks | n/a | `bash -n`, `py_compile`, JSON, `luac -p`, ShellCheck (warning level), privacy scan of tracked files |
| `tests/test_core.py` | 39 | power-source detection (UPower, sysfs, desktops, USB-C, peripheral batteries); hybrid / single-GPU / AMD detection; monitor targeting; config validation and comment-preserving edits; auto/override policy; power profiles over D-Bus (both bus names, fallback); refresh re-assert after reload; custom, missing and disabled themes; the full switch pipeline with every tool missing; host isolation guard |
| `tests/test_themes.py` | 12 | bundled-theme ownership: fresh install, collision (`-sdv`), both names taken, symlinked dirs, user edits/deletions/additions across updates, release dropping files, early-version markers, purge, path-escape refusal |
| `tests/test_events.py` | 4 | 20-event power storms (racing processes) ending on AC and on battery; override cleared by the next power change; daemon coalescing of bursts with the final event never lost |
| `tests/install-sandbox.sh` | 71 | the installer and uninstaller in a throwaway home with stub session tools: dry run; clean install; idempotent reinstall; updates respecting theme edits; byte-exact uninstall; theme restore; purge; collisions; shortcut conflicts; damaged markers; every option; missing Omarchy; sandbox can't reach real tools |

## Untested

- **Real hardware, simulated only:** laptops without a discrete GPU, desktops, AMD
  CPUs, external-monitor refresh switching, USB-C-only charging.
- **No coverage at all:** AMD discrete GPUs; the dGPU root setup and its removal on
  hardware (`sdvctl setup-gpu` / `remove-gpu`).
- **Not tested in a clean environment:** a clean install on a fresh Omarchy user or
  machine. See `docs/clean-environment.md`.
- **Display edge cases:** mirrored and rotated displays.
