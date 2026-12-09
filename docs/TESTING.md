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
| **Suspend/resume**, unplugged while asleep, then replugged | **pass**: woke on battery; `sdvd: resumed` → STEALTH without animation in 0.79 s (60 Hz, power-saver, wallpaper, theme ✓); replugged → SANDEVISTAN animated in 1.60 s (165 Hz, performance ✓); both `ok=True` | journal `PM: suspend entry (s2idle)` 2026-12-09 11:12:04, `suspend exit` 11:12:19; log 11:12:19–11:12:35 |
| Bundled themes, applied in real switches | **pass** (reported) | manual |
| Reduced motion, custom names, speed 2.0 (via `preview`) | **pass** | frame captures |
| Automatic switch completes Omarchy's privileged theme steps | **failed, fixed**: with `NoNewPrivileges` in the daemon unit, each automatic switch failed Omarchy's pkexec steps (browser colours, boot splash) and raised a notification. Fixed 2026-12-09; re-verified the same day with a real unplug: the automatic STEALTH switch completed with no failed theme steps and no notification | Omarchy `theme-set.log`: "pkexec must be setuid root"; footage of the notification |
| Live install/update on an existing setup, with the user's own `sandevistan` and `stealth` themes | **pass**: the user's themes and config untouched; bundled themes installed beside them as `-sdv` | installer output, `ls`, `sdvctl config get` |
| Tests leave the host alone | **pass**: config, state, session (theme, refresh, profile) and log fingerprinted identical before and after the full suite | sha256 of file list, sizes and mtimes |

### CONTROL DECK on hardware (2026-12-09)

**Owner acceptance:** the project owner used CONTROL DECK hands-on on the reference
machine and approved it, including a visual review of all nine screenshots
(every section in SANDEVISTAN and STEALTH, and a transition in progress). This is an
overall acceptance, not a per-row result: the rows below marked *by hand* have no
individually recorded result.

The rows with results were driven on the reference machine through `sdvctl panel` and
the shell's IPC, with screenshots of the real panel. Synthetic keyboard input was not used.

| test | result | evidence |
|---|---|---|
| Every section, both mode identities | **pass** | screenshots of all four sections in SANDEVISTAN and STEALTH |
| Open from `sdvctl panel`, the app launcher entry, the Omarchy menu entry | **pass** | `gtk-launch`; menu screenshot showing Setup → Sandevistan |
| Shortcut, <kbd>Esc</kbd>, click outside, keyboard navigation and focus rings | **by hand**: not yet done | the shortcut is registered (`hyprctl binds`) |
| 25 rapid open/close toggles | **pass**: one instance, no layer left behind, no QML warnings | `hyprctl layers`, shell log |
| Manual switch while open | **pass**: the transition plays over the panel; the panel shows TRANSITION and BUSY, then the new identity | captures mid-switch |
| Conflicting switch from the CLI during a transition | **pass**: refused with exit 75 ("busy") | command output |
| External CLI change while open (`config set stealth.name`) | **pass**: reflected in under 1.5 s | screenshot |
| Preview with the panel open | **pass**: overlay plays, nothing changes | capture |
| `hyprctl reload` while open | **pass**: panel stays, refresh rate unchanged | `hyprctl monitors` |
| Reduced motion | **pass, after a fix**: the output-gauge sweep stops (0 px changed across six frames, against 1,298 px normally); the entrance slide runs at 0 ms. The first opening after reduced motion was switched on from the CLI used to slide, because it read a cached config; the entrance now waits for the fresh config, and was re-verified. The compositor's short fade that every Omarchy panel gets follows Omarchy's own animation setting (`omarchy toggle animations`) | frame comparison; shell log of the entrance duration |
| Text contrast (WCAG 2.1) | **pass, after a fix**: computed against the panel's three background tones. STEALTH's secondary text was 3.82:1 and is now 4.64:1; every text colour in both modes now meets AA (4.5:1). Decorative marks and disabled controls are exempt | palette calculation |
| dGPU policy not switchable (no `setup-gpu`) | **pass**: the options stay available and explained; the tile says *see SYSTEM* | screenshot |
| Theme selection, sliders and toggles by mouse | **by hand**: not yet done; each runs the same `sdvctl config set` the CLI tests cover | |
| Automatic switch by unplugging while open | **by hand**: not yet done | |
| Overhead | closed: no change (0.53 → 0.57 % of a core, measurement noise); open: 3.4–4.2 % of one core including the `sdvctl` polls, +24 MB, released on close | `/proc/PID/stat` over 30 s windows |
| A sleeping dGPU is not woken | **untested**: this machine's dGPU is held on until `setup-gpu` | |
| Upgrade of the live install from the release candidate | **pass**: config kept; shortcut, launcher and menu entry added; one shell restart | installer output |
| Other scales, a second monitor | **untested** on hardware; the panel sizes from the screen it opens on | |

### How suspend/resume was tested

1. Plugged in, in SANDEVISTAN, with auto on: `systemctl suspend`.
2. Unplugged while asleep, then woke and unlocked; replugged after a few seconds.
3. Checked the log for `sdvd: resumed` and the switch results, and the journal for a
   real `PM: suspend entry`.

## Automated (`tests/run.sh`, CI)

| suite | count | covers |
|---|---|---|
| syntax and static checks | n/a | `bash -n`, `py_compile`, JSON, `luac -p`, ShellCheck (warning level), privacy scan of tracked files |
| `tests/test_core.py` | 39 | power-source detection (UPower, sysfs, desktops, USB-C, peripheral batteries); hybrid / single-GPU / AMD detection; monitor targeting; config validation and comment-preserving edits; auto/override policy; power profiles over D-Bus (both bus names, fallback); refresh re-assert after reload; custom, missing and disabled themes; the full switch pipeline with every tool missing; host isolation guard |
| `tests/test_themes.py` | 12 | bundled-theme ownership: fresh install, collision (`-sdv`), both names taken, symlinked dirs, user edits/deletions/additions across updates, release dropping files, early-version markers, purge, path-escape refusal |
| `tests/test_events.py` | 4 | 20-event power storms (racing processes) ending on AC and on battery; override cleared by the next power change; daemon coalescing of bursts with the final event never lost |
| `tests/test_deck.py` | 35 | CONTROL DECK interfaces: config view and section reset (comments, unknown keys and AUTO kept), signature defaults, dash-leading, Unicode and injection-shaped values, concurrent writers (threads and processes), capabilities on bare and unwritable-dGPU systems, themes (missing, video-only, preview-only, broken palette, shadowing, odd names, read-only), thumbnails without tools, doctor JSON, report privacy (user, host, home, machine id, MAC, IP, email, custom names and invalid values), panel argv and missing shell, busy and failed commands, the Omarchy menu entry |
| `tests/install-sandbox.sh` | 96 | the installer and uninstaller in a throwaway home with stub session tools: dry run; clean install; idempotent reinstall; updates respecting theme edits; byte-exact uninstall; theme restore; purge; collisions; shortcut conflicts; damaged markers; every option; missing Omarchy; CONTROL DECK launcher, menu entry (beside your own entries, symlinked file refused, removed byte-exact) and shortcut conflicts; upgrade from the release candidate with one shell restart; sandbox can't reach real tools |

## Untested

- **Real hardware, simulated only:** laptops without a discrete GPU, desktops, AMD
  CPUs, external-monitor refresh switching, USB-C-only charging.
- **No coverage at all:** AMD discrete GPUs; the dGPU root setup and its removal on
  hardware (`sdvctl setup-gpu` / `remove-gpu`).
- **Not tested in a clean environment:** a clean install on a fresh Omarchy user or
  machine. See `docs/clean-environment.md`.
- **Display edge cases:** mirrored and rotated displays.
