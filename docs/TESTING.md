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

## Issue #1: CONTROL DECK closes itself as it opens (fixed in 0.1.1)

Reported on a ThinkPad T14s (Omarchy 4.6.1, 1920×1080 at ×1.333, Intel graphics, no
dGPU). Reproduced, root-caused and fixed on 2026-12-11; not yet confirmed on the
reporter's machine.

**Cause.** Hyprland 0.57.2 ends any active focus grab when a layer surface that is
already mapped switches to exclusive keyboard focus (`LayerSurface.cpp`, the
`!WAS_KEYBOARD_EXCLUSIVE && KEYBOARD_EXCLUSIVE` branch calls `setGrab(nullptr)`); the
same switch made as part of a layer's first map keeps a grab that includes it. The deck
switched to exclusive focus when its entrance ran. Commit e46095f (2026-12-09 16:27)
moved the entrance to after the config read, when the deck is already mapped, so every
opening ended its own grab and closed.

**Why the 2026-12-09 acceptance and the 2026-12-11 failures are both right.** Times
are local (UTC−6) and come from commit dates and the project log.

| time on 2026-12-09 | event |
|---|---|
| 16:06, 16:12 | CONTROL DECK committed (5ec0be9, 1e2eec1) and installed on the reference laptop |
| 16:11–16:12 | the section screenshots are taken with that build |
| 16:23:56 | the maintainer approves CONTROL DECK after using it by hand, and asks for a contrast and reduced-motion check |
| 16:24:40 | the deck is still on screen 2 s after opening (gauge-motion check) |
| 16:27:38 | e46095f, made for that check, moves the entrance to after the config read |
| 16:26–16:28 | verified by its log line only; a frame capture kept in the project log shows the deck absent 1.5 s after opening, which was missed |
| 16:31 | v0.1.0 installed; persistence not re-checked |

The hands-on acceptance used the build before e46095f, and that build still works
today (15/15, below). Every opening of v0.1.0 fails (0/15). So both observations are
correct, and they were made on two different builds. Nothing in the evidence suggests
that v0.1.0 worked for anyone afterwards. It is not known whether the deck was opened
by hand between 16:31 and the release. A source review of Hyprland 0.57.2 makes the
failure deterministic: it depends on the order of "mapped" and "exclusive focus",
and e46095f fixed that order the wrong way round.

| reference machine, live shell, `sdvctl panel open`, status after 1.2 s | stayed open |
|---|---|
| build before e46095f (the accepted one) | 15/15 |
| v0.1.0 as released | **0/15** |
| first candidate fix (focus follows "wanted") | 15/15, but reopening within ~100 ms of a close failed 12/12 |
| final fix (keyboard focus fixed for the window's life) | 15/15; see the matrix below |

**Final fix, reference machine** (2026-12-11, many windows open on the workspace):
cold (first open the moment a restarted shell answers) 5/5; CLI 15/15; the shortcut's
command 10/10; launcher entry (`gtk-launch`) 10/10; the shell's own toggle 10/10; open
to a section 8/8; reopen 20, 80 and 150 ms after a close 24/24; 25 rapid toggles end
with one deck, none after close; STEALTH, SANDEVISTAN and reduced motion in each:
open 24/24, reopen mid-exit 18/18. Opens made while the shell restarts reach the
outgoing shell and close with it; that is the restart, not the deck.

**Runtime regression test** (`tests/deck-focus-grab.sh`, nested Hyprland, 1920×1080
×1.333, the reporter's status JSON): v0.1.0 fails 10/10 (phase *open*), the first
candidate fails 10/10 (phase *reopen during exit*), the final fix passes 20/20. The
harness opens the deck in a fresh Quickshell process, which maps sooner than the real
shell, so it also fails the pre-e46095f build that works in practice: it is stricter
than the shell, never looser.

**Keyboard with the fix:**
- In the nested compositor, 2/3/4/1 select sections, Ctrl+PgDn and Ctrl+PgUp step
  through them, and Esc closes the deck.
- On the reference laptop's live shell, Esc (sent with `wtype`) closed it 6/6.
- Tab traversal, the physical shortcut, the bar item and click-outside need a person:
  see the checklist below. No pointer-injection tool is installed, and the real
  screen is not captured, for privacy.

**Manual acceptance for 0.1.1** (maintainer, on the reference laptop, after
installing the release candidate with `./install.sh`). Record the commit it was run
on: the installed files must match it (AGENTS.md, Releases and trust).
1. Super + Shift + Ctrl + D opens the deck, and it stays open. Press it again and the
   deck closes.
2. Right-click the bar's mode icon, then choose CONTROL DECK: it opens and stays.
3. Open it from the app launcher (Sandevistan Control Deck) and from Omarchy menu →
   Setup → Sandevistan.
4. Click outside the deck (on the desktop or a window): it slides away.
5. Esc closes it. 1–4 switch sections. Tab moves between controls with a visible
   focus ring, and Space activates the focused one.
6. Open it, then close and reopen it quickly three times: it ends open, and only once.
7. Run `omarchy-restart-shell`, then open the deck: it stays open.
8. Switch to SANDEVISTAN, repeat 1, then switch back.
9. `sdvctl version` says 0.1.1, and `sdvctl doctor` lists "CONTROL DECK in the shell"
   as OK.

## Updates (0.2.0)

What each kind of evidence proves, kept apart on purpose:

| evidence | proves | doesn't prove |
|---|---|---|
| `tests/test_update.py` (59 unit tests, fixtures) | each check refuses what it should: versions, drafts and prereleases, metadata, redirects, sizes, signatures (real `ssh-keygen`, throwaway keys), the signers-file format, replay of an older release, archive traversal, links, devices, limits, status and rollback-point tampering, locking, interruption, rollback | anything about GitHub or a real session |
| `tests/install-sandbox.sh` 7c (21 checks) | the real updater and the real installer, end to end, in a throwaway HOME with stubbed session tools, from a local feed signed by a throwaway key: install, kept config and choices, rollback, corrupt and foreign-signed archives, traversal, failing installer with automatic rollback, concurrency, interruption, offline | GitHub, the production key, a live shell |
| staging, negative (2026-12-11) | a well-formed release signed by another key, fed through the staging path with the production `release-signers`: refused ("signature doesn't match a trusted release key"), install untouched | |
| real network (2026-12-11) | `sdvctl update --check` against GitHub's API reports 0.1.0 with no installable archive; a v0.1.0 asset downloads through GitHub's real redirect host | the download of a signed archive |
| `tools/stage-release.sh vX.Y.Z` | the real signed draft (production key) installs with the real updater | not yet run: needs a tagged, signed draft |
| `tools/stage-release.sh vX.Y.Z --live` | the published release over HTTPS, as users get it | not yet run: after publishing |
| `tests/deck-update-handoff.sh` (22 checks, nested Hyprland, throwaway key) | the **real** deck installed in a sandbox. It checks, then Install; the update runs as a transient unit pinned to the version shown; the installer restarts the shell (a stub that restarts only the harness's shell, by pid); the deck comes back by itself on SYSTEM showing the verified result, with every version agreeing; then a rollback from the terminal, shown as *rolled back*; and a release whose installer fails, put back automatically and shown in the deck. Before it runs, it checks that the restart, `systemd-run` and `hyprctl` resolve to stubs and that the runtime dir is private | the real Omarchy shell and the real `systemd-run`: the stubs stand in for both |
| `tools/deck-screenshots.sh` | the eight SOFTWARE states render (fixtures, nested Hyprland) | |

Not yet verified: an update started from CONTROL DECK in the **live** Omarchy shell,
with the real `systemd-run`. That needs a newer signed release than the installed
one. The handoff test above covers the same path in isolation, and
`tools/stage-release.sh` runs it against the real signed draft. In the live shell,
it is the first manual check when 0.2.1 exists.

**Unexplained, seen once.** One run of the handoff test (2026-12-11) failed at
*Install starts the update*, before the test printed the deck's reply. Its cause is
**not known**.
- **Afterwards:** 29 consecutive instrumented runs passed. 24 of them ran in a row,
  12 warm and 12 cold, with every IPC call traced. Before and after each run, the
  real shell, install, config and runtime folder were checked, and none changed.
- **What the code rules out:** the reply can only differ from "installing" before
  the deck's install function runs. The causes would be a harness IPC failure, no
  deck built, or a lost check result. Once the function runs, it always answers
  "installing".
- **What the traces showed:**
  - Quickshell config reloads happened only during installs. A reload forced
    between Check and Install did not reproduce the failure.
  - The only IPC errors were `state` polls during the harness's own restarts,
    which are retried.

The diagnostics are on the `test/handoff-diagnostics` branch.

### Manual acceptance for 0.2.0

On the reference laptop, from a clone at the release candidate. Record the commit
it ran on (AGENTS.md, Releases and trust).

1. `git rev-parse HEAD && ./install.sh` over 0.1.1, the way people will get 0.2.0.
   Then `tools/check-install.sh HEAD` says "0 differ".
2. `sdvctl version` says 0.2.0, and that every piece agrees.
3. `sdvctl update --check` says you're up to date: 0.1.1 is older, and has nothing
   signed. Nothing else touches the network.
4. CONTROL DECK → SYSTEM → 00 SOFTWARE shows installed 0.2.0 and *Not checked*.
   *Check for updates* gives *Up to date*, and the TRUST line shows
   `SHA256:KUBdheBbeR88PEl…`. Do it with Tab and Space too.
5. With Wi-Fi off, *Check for updates* gives *Check failed: … nothing was changed*,
   said once. Turn Wi-Fi back on.
6. `sdvctl update --rollback` says there is nothing to roll back, because this
   version was installed by hand.
7. CONTROL DECK still opens with the shortcut and stays open. A click outside and
   Esc close it. Do this in both modes.

The deck's Install, its shell restart and rollback are covered by
`tests/deck-update-handoff.sh`, run against the real signed draft by
`tools/stage-release.sh`. Live, they first happen with 0.2.1.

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
