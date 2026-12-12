<p align="center">
  <img src="docs/banner.svg" alt="SANDEVISTAN / STEALTH: your machine, two personalities" width="100%">
</p>

<h3 align="center">Your machine. Two personalities.</h3>

<p align="center">
  A cinematic operating-mode system for <a href="https://omarchy.org">Omarchy</a>.<br>
  One keystroke, or one pulled power cable, transforms the whole machine: display, power, GPU, theme and motion,<br>
  under a GPU-shader transition torn from a live capture of your own screen.
</p>

<p align="center">
  <a href="#the-two-modes">The two modes</a> ·
  <a href="#install">Install</a> ·
  <a href="#control-deck">CONTROL DECK</a> ·
  <a href="#compatibility">Compatibility</a> ·
  <a href="#make-it-yours">Make it yours</a> ·
  <a href="#security">Security</a> ·
  <a href="#uninstall">Uninstall</a>
</p>

<p align="center">
  <a href="https://github.com/laszlo-ratesic/omarchy-sandevistan/releases/tag/v0.1.0">
    <picture>
      <source media="(prefers-reduced-motion: reduce)" srcset="docs/demo-poster.jpg">
      <img src="docs/demo.webp" alt="SANDEVISTAN: one keystroke turns a quiet grey desktop into a neon one under a time-dilation shockwave; pulling the power cable sends it back to STEALTH." width="100%">
    </picture>
  </a><br>
  <sub>▶ <a href="https://github.com/laszlo-ratesic/omarchy-sandevistan/releases/tag/v0.1.0">Watch the 30-second launch film with sound</a> (attached to the v0.1.0 release) ·
  real-time capture, unedited transitions · contains rapid full-screen motion and a brief flash</sub>
</p>

---

## The two modes

**SANDEVISTAN** is the machine unleashed.

- **Display and power:** your panel's fastest refresh rate and the performance
  profile.
- **GPU:** the discrete GPU is held awake.
- **Motion:** snappy, overshooting.
- **Borders:** a slow energy border orbits the focused window.
- **Theme:** neon rain, red lanterns and Tokyo at night, with a HUD burned into the
  wallpaper and a glitching live loop behind your windows.

**STEALTH** is the machine gone dark.

- **Display and power:** 60 Hz and power-saver.
- **GPU:** the discrete GPU is free to power off.
- **Motion:** no blur, no glow, nothing redrawing while you think.
- **Theme:** graphite and steel, fog, empty alleys, concrete. A still, quiet desktop
  for working on battery.

<p align="center">
  <img src="docs/themes.jpg" alt="The two bundled themes: Sandevistan (neon, top) and Stealth (fog and concrete, bottom)" width="100%"><br>
  <sub>The bundled themes. Wallpapers made from openly licensed photographs; credits in <a href="ASSETS.md">ASSETS.md</a>.</sub>
</p>

**The switch is the show.**

- **Into SANDEVISTAN:** a time-dilation shockwave rips through a still of your actual
  screen. Chromatic aberration and afterimages build until the frame collapses into a
  single white-hot line, which tears open on the fully powered desktop.
- **Into STEALTH:** the colour drains from the edges inward, and the screen powers
  down as a grid of systems going dark one cell at a time, then fades back up through
  an ordered dither.
- **Underneath:** each direction has its own synthesised sound. A HUD reads out the
  machine before and after, using **measured** values only: refresh rate, profile, GPU
  power state, CPU temperature and battery draw.

Your windows, workspaces and running apps are never touched.

### Not a power-profile switcher

A power-profile switcher changes one setting. SANDEVISTAN changes the whole
personality of the machine at once, and makes the change something you feel:

| | a profile switcher | SANDEVISTAN |
|---|---|---|
| power profile | ✓ | ✓ |
| panel refresh rate, discrete-GPU power, backlight, wallpaper motion | | ✓ |
| theme, window motion and borders, the desktop's whole look | | ✓ |
| follows the power cable, with manual overrides | sometimes | ✓ |
| a transition you'd show someone | | ✓ |
| tells you what actually changed, measured | | ✓ |

## Install

Requires **Omarchy 4.x**, which provides Hyprland with Lua config, the Omarchy shell,
Python 3.11+ and python-gobject.

```bash
git clone https://github.com/laszlo-ratesic/omarchy-sandevistan.git
cd omarchy-sandevistan
./install.sh              # shows exactly what it will change, then asks
```

It installs:

- the `sdvctl` command;
- a small event daemon (a user service);
- an Omarchy shell plugin for the transition, the bar indicator and CONTROL DECK;
- the **SANDEVISTAN** and **STEALTH** themes;
- three shortcuts, an app launcher entry and an Omarchy menu entry.

**What it won't do:**

- It never needs root.
- It never overwrites a file it didn't create. Your own themes, shortcuts and
  config are respected (see [What the installer guarantees](#what-the-installer-guarantees)).

```
./install.sh --dry-run         show the plan, change nothing
  --no-themes                  keep your own themes (Sandevistan uses your current one)
  --no-bindings  --no-bar      skip the shortcuts / the bar indicator
  --no-launcher                no CONTROL DECK entry in the app launcher or Omarchy menu
  --bind-toggle "SUPER + CTRL + ALT + S"   --bind-auto "SUPER + SHIFT + CTRL + S"
  --bind-deck "SUPER + SHIFT + CTRL + D"
```

**Already installed?** See [Updating](#updating): no need to uninstall first.

### First steps

```bash
sdvctl preview stealth      # watch the transition; nothing changes
sdvctl toggle               # the real thing. Or: Super + Ctrl + Alt + S
sdvctl doctor               # what your machine supports
```

## Updating

```bash
sdvctl version                # what you have, and whether every piece agrees
sdvctl update --check         # is there a newer stable release? (asks GitHub, once)
sdvctl update                 # shows the notes and the plan, asks, then installs
```

Or open CONTROL DECK → **SYSTEM** → **00 SOFTWARE** → *Check for updates*.

<p align="center">
  <img src="docs/images/deck-update-confirm.png" alt="CONTROL DECK's SOFTWARE section in STEALTH: version 0.2.0 installed, 0.2.1 available, the release notes, and a confirm box listing the five steps an install takes." width="46%">
  <img src="docs/images/deck-update-done.png" alt="The same section after the update: UPDATED TO 0.2.1, signed by the release key, every piece reports 0.2.1, config and shortcuts kept." width="46%">
</p>

**What an update does:**
1. It downloads the release archive from GitHub. Only the program: no films or extras.
2. It checks that the archive is signed with SANDEVISTAN's release key and matches its
   checksum. If not, it stops and nothing changes.
3. It saves your current version so it can be put back.
4. It runs that release's installer, which keeps your config, theme changes,
   shortcuts and choices.
5. It checks that every piece reports the new version. If anything fails, your
   previous version is put back automatically.

The shell restarts once, for about a second. If you started the update from CONTROL
DECK, the deck comes back with the result.

**Nothing happens on its own:**
- updates are never checked for or installed automatically;
- nothing runs in the background;
- nothing about you or your machine is sent anywhere;
- only stable releases are offered, and never an older version.

```
sdvctl update --dry-run      download and verify, show the installer's plan, install nothing
sdvctl update --rollback     go back to the version before the last update
sdvctl update --status       what the last update did (also: sdvctl version)
```

### From 0.1.x: once, by hand

Versions before 0.2.0 don't have `sdvctl update`. Install 0.2.0 over your current
version once, the same way you installed it. You don't need to uninstall.

```bash
cd omarchy-sandevistan && git fetch --tags && git checkout v0.2.0 && ./install.sh
```

Deleted the folder? Get just that release instead:

```bash
git clone --branch v0.2.0 --depth 1 https://github.com/laszlo-ratesic/omarchy-sandevistan.git
cd omarchy-sandevistan && ./install.sh
```

From then on, `sdvctl update` does it for you. Always install a release tag such as
`v0.2.0`, never `main`.

### What an update keeps

- your config, comments included: names, taglines, themes, refresh, power, motion,
  sound, accessibility and automatic switching;
- any change you made to a bundled theme;
- your shortcuts, including keys you chose and ones you turned off or removed;
- whether you have the bar indicator, the launcher entry and the bundled themes.

### If something goes wrong

- **A check or download fails** (offline, GitHub down, a bad file): nothing changes.
  Try again later.
- **The install fails:** your previous version is put back automatically, and
  CONTROL DECK and `sdvctl update --status` say so. The log is in
  `~/.local/state/sandevistan/update.log`.
- **To go back later:** `sdvctl update --rollback` returns to the version before the
  last update. Your config and shortcuts stay as they are.
- **An update was interrupted** (power loss, logout): `sdvctl version` says so. Run
  `sdvctl update` again, or `sdvctl update --rollback`.
- **`sdvctl` itself won't run:** reinstall a release by hand with the steps in
  [From 0.1.x](#from-01x-once-by-hand), using the version you want. Every file the
  installer edits is backed up in `~/.local/share/sandevistan/backups/`.
- Still stuck? [Open an issue](https://github.com/laszlo-ratesic/omarchy-sandevistan/issues)
  with the output of `sdvctl report`.

**Trust:** a release installs only if it is signed with the key whose fingerprint is
`SHA256:KUBdheBbeR88PElRaURJvmYsgyXTQaNzb1l2g3FlGVQ`. What that protects against,
what it doesn't, and what happens if the key ever changes:
[docs/UPDATING.md](docs/UPDATING.md).

## CONTROL DECK

<p align="center">
  <img src="docs/control-deck.jpg" alt="CONTROL DECK in both modes: on the left, SANDEVISTAN in orange and cyan with a lit output gauge at 165 Hz; on the right, STEALTH in muted steel blue at 60 Hz, holding the mode until the power source changes." width="100%">
</p>

A native control panel that slides in from the right edge of the screen you're on.
It takes on the identity of the running mode: hot, chromatic and instrumented in
SANDEVISTAN; quiet and low-contrast in STEALTH.

**Open it** any of these ways:
- <kbd>Super</kbd> <kbd>Shift</kbd> <kbd>Ctrl</kbd> <kbd>D</kbd>;
- right-click the bar indicator → **CONTROL DECK**;
- the app launcher → *Sandevistan Control Deck*;
- Omarchy menu → Setup → Sandevistan;
- `sdvctl panel` (or `sdvctl panel open modes` to land on a section).

<kbd>Esc</kbd>, a click outside or the same shortcut closes it.

| section | what's there |
|---|---|
| **01 OVERVIEW** | the running mode, engage either mode, AUTO / MANUAL with what each will do, resume auto when a mode is held, live telemetry (refresh, profile, CPU, battery, dGPU, daemon) and the last switch |
| **02 MODES** | per mode: name, tagline, desktop theme (thumbnails and palettes of every installed theme, or *leave unchanged*), refresh rate from the rates your panel actually offers, power profile from those available, dGPU policy, brightness, look and wallpaper motion; restore the signature defaults; which display is managed |
| **03 EFFECTS** | safe previews of both transitions, transition on/off, speed, reduced motion, sound and volume, HUD options |
| **04 SYSTEM** | **software**: installed and latest version, *Check for updates*, release notes, a confirm step, install progress, the verified result or rollback ([Updating](#updating)); every `sdvctl doctor` check with plain-language help, hardware, the dGPU setup procedure (explained, never run from the panel), the log, and a **sanitized report** for bug reports (usernames, hostnames, home paths, machine ids, network addresses and your config values removed) |

**How it saves:** every change is written to `config.toml` as you make it, through
`sdvctl config set`. Comments and keys you added stay. A change to the running mode takes effect at its next switch,
or straight away with *Apply now*. Nothing switches while you drag a slider.
Resets always ask first.

It is a thin layer over `sdvctl`. Every action runs the same command you could type,
so everything it does is also possible from a terminal and the panel can't disagree with
it. Changes made from the terminal or by the daemon show up in an open panel within a
second or two. It costs nothing while closed. Open, it polls status every 2 s (5 s off
the overview), about 3–4 % of one CPU core on the reference machine. It reads the dGPU's state only from sysfs and the driver's status
files, never through the GPU itself, so it doesn't wake a sleeping one. It also honours reduced motion and Omarchy's animations-off setting,
and every control works from the keyboard
(<kbd>Tab</kbd>, <kbd>Space</kbd>, <kbd>1</kbd>–<kbd>4</kbd>, <kbd>Ctrl</kbd>+<kbd>R</kbd> to refresh).

## Compatibility

What has actually been tested, and how (full record: [docs/TESTING.md](docs/TESTING.md)):

| | status |
|---|---|
| Omarchy 4.6, Hyprland 0.57 (Lua config), Arch | **verified on hardware** |
| Hybrid-graphics laptop (Intel + NVIDIA), 60/165 Hz panel, fractional scaling | **verified on hardware**: manual and automatic switching both ways, rapid plugging and unplugging, suspend/resume, persistence across reboot, transitions, telemetry, the bar |
| Laptops without a discrete GPU; desktops; AMD CPUs; external monitors; USB-C charging; no power-profiles-daemon | **tested in simulation** (automated tests with a simulated system), **not yet on real hardware**. Reports welcome: there's an issue template for it. |
| AMD discrete GPUs in hybrid laptops | **untested** |
| Omarchy 3.x (hyprlang config), other distros, other compositors | **not supported** |

**It adapts to what the machine has.** Every capability is detected at run time, and
whatever is missing is skipped while the rest still works:

- **No discrete GPU:** the GPU step is skipped.
- **No battery:** the machine counts as always on AC.
- **One refresh rate:** nothing to switch, so that step is skipped.
- **No power-profiles-daemon:** profiles are left alone.
- **Optional tools:** without `pw-play` or `paplay` there's no sound; without
  `brightnessctl` there's no brightness control.
- **Japanese taglines:** need a CJK font, such as `noto-fonts-cjk`.
- **Your GPU:** a GPU that drives your screens is never powered down.

## Controls

| | |
|---|---|
| <kbd>Super</kbd> <kbd>Ctrl</kbd> <kbd>Alt</kbd> <kbd>S</kbd> | switch modes |
| <kbd>Super</kbd> <kbd>Shift</kbd> <kbd>Ctrl</kbd> <kbd>S</kbd> | automatic switching on / off |
| <kbd>Super</kbd> <kbd>Shift</kbd> <kbd>Ctrl</kbd> <kbd>D</kbd> | CONTROL DECK |
| bar indicator | click: switch · middle-click: auto · right-click: live telemetry and CONTROL DECK |

**Automatic switching** is on by default. When you plug in you go to SANDEVISTAN; on
battery you go to STEALTH.

- **Overrides:** switching by hand overrides that until the power source next
  changes.
- **Hold a mode:** `sdvctl set <mode> --hold` turns automatic switching off.

```
sdvctl status [--json]                mode, policy, measured telemetry
sdvctl set sandevistan|stealth        [--no-anim] [--hold] [--force]
sdvctl toggle | preview MODE          switch / watch a transition without changing anything
sdvctl auto on|off|toggle|status
sdvctl config show [--json]|edit|check|get KEY|set KEY VALUE|reset [SECTION]
sdvctl panel [open [SECTION]|close|toggle|status]      CONTROL DECK
sdvctl doctor [--json] | capabilities --json | themes --json
sdvctl report [--copy]                sanitized diagnostics for a bug report
sdvctl recover [MODE]
sdvctl version [--json]               the installed version, and whether every piece agrees
sdvctl update [--check|--dry-run|--rollback|--status] [--yes] [--json]   see Updating
sdvctl setup-gpu | remove-gpu         optional, see Security
```

## Make it yours

The defaults are opinionated, and everything is configurable.
`sdvctl config edit` opens `~/.config/sandevistan/config.toml`. `sdvctl config set`
changes one value and keeps your comments. An invalid value falls back to its default
with a warning, so a typo never breaks a switch.

<details open>
<summary><b>Per mode</b>: <code>[sandevistan]</code> and <code>[stealth]</code></summary>

| key | default (sandevistan / stealth) | |
|---|---|---|
| `name`, `tagline` | `SANDEVISTAN` / `STEALTH`, Japanese taglines | what the HUD and bar call the mode |
| `theme` | `sandevistan` / `stealth` | any Omarchy theme; `""` leaves the theme alone |
| `refresh` | `max` / `60` | `max`, `min`, a rate in Hz, or `""` |
| `profile` | `performance` / `power-saver` | or `""` |
| `gpu` | `on` / `auto` | discrete GPU held awake / free to power off / `""` |
| `brightness` | `""` | backlight percent, or `""` to leave it |
| `wallpaper_motion` | `true` / `false` | play or pause animated wallpapers |
| `look` | `true` | the mode's window motion and borders; `false` keeps yours |
</details>

<details>
<summary><b>General</b>: <code>[general]</code></summary>

| key | default | |
|---|---|---|
| `auto` | `true` | follow the power cable |
| `animate`, `animate_on_auto` | `true`, `true` | the transition, for manual / automatic switches |
| `speed` | `1.0` | transition speed, `0.5` to `2.0` |
| `sound`, `volume` | `true`, `0.55` | sound design |
| `reduced_motion` | `false` | see [Accessibility](#accessibility) |
| `display` | `"internal"` | whose refresh rate to change: `internal`, `all`, or a monitor name |
| `hud_host` | `false` | show the machine's model name in the HUD |
| `hud_font` | `""` | HUD font (default JetBrainsMono Nerd Font) |
</details>

```bash
sdvctl config set stealth.theme tokyo-night      # your own theme for a mode
sdvctl config set stealth.name GHOST             # your own names
for m in sandevistan stealth; do                  # just the look, no power management
  sdvctl config set $m.profile ""; sdvctl config set $m.gpu ""; sdvctl config set $m.refresh ""
done
```

**The bundled themes are yours to edit.** Change the colours or swap the wallpapers in
`~/.config/omarchy/themes/sandevistan`. Updates keep every file you changed, added or
deleted.

## Accessibility

- **`reduced_motion = true`** swaps both transitions for a short, calm fade. There's no
  distortion, no flashing, no flicker and no glyph scramble. The HUD still reports
  what changed.
- **Animations off in Omarchy** (`omarchy toggle animations`) skips the transition
  entirely, and so does `animate = false`.
- **CONTROL DECK** follows `reduced_motion` too: no slide, sweep, colour fades or
  chromatic split. All its text meets WCAG AA contrast in both modes. State is
  always given in words, not only colour, and everything works from the keyboard.
- **The transition is never shown over a locked screen**, or when the displays are off.
- **`sound = false`**, or adjust `volume`. Nothing depends on hearing the sound.
- **`speed`** slows the transition down (to `0.5`) or speeds it up.

## How it works

```
 keystroke · bar · power cable ──► sdvctl ──► lock ──► shell plugin: capture screen → charge → cover
                                    │  profile, discrete GPU         │
                                    │  ── waits until covered ──►    │
                                    │  refresh rate, brightness, wallpaper, theme, window look
                                    └──► measured result ──────────► reveal
 sdvd (user service): power source · resume from sleep · monitor hotplug · login ──► sdvctl
```

- **All the disruptive work happens under full cover.** That covers the modeset, the
  theme reload and the Hyprland reload. You never see a flicker of it.
- **Each step is isolated**, so one failing step can't block the others. A failed
  step shows ✕ in the HUD and is named in a notification.
- **Switches are serialised.** A shortcut pressed mid-transition is dropped; a power
  event waits its turn and is never lost.
- **Failsafes:** a screen that can't be captured is skipped after 450 ms, and a cover
  held longer than 16 s reveals itself. `sdvctl recover` aborts at once.
- **Idle cost:** the daemon is event-driven and never polls, and the overlay exists
  only during a transition.
- **Persistence:** the mode survives reboots. At login, after resume and on monitor
  hotplug, the daemon puts back anything that drifted.
- **Omarchy-native:** it uses Omarchy's own commands for monitors, themes and plugins,
  and loads one marked line into `hyprland.lua`. No Omarchy file is modified.

| | |
|---|---|
| `lib/sdv/` | `core.py`: config, detection, the switch. `cli.py`: `sdvctl`. `daemon.py`: `sdvd`. `themes.py`: bundled-theme ownership. |
| `plugin/` | the shell plugin `sandevistan.core`: transition state machine, overlay, HUD, bar indicator |
| `shaders/` | the two transitions (GLSL) |
| `themes/` | the bundled themes; `tools/make-backgrounds.sh` rebuilds their wallpapers from source |

## What the installer guarantees

- **Shows its plan first** (`--dry-run` to see only that), and asks before changing
  anything.
- **Backs up every file it edits**, and edits only marked blocks.
- **Checks shortcuts first:** a shortcut you already use is skipped and explained.
- **Theme names:** if you already have a theme called `sandevistan` or `stealth`, the
  bundled one goes beside it as `sandevistan-sdv` or `stealth-sdv`. Yours is never
  touched.
- **Bundled-theme files are tracked by checksum:**
  - updates replace only files you haven't changed;
  - your edits, additions and deletions stay as you left them;
  - the installer tells you what it kept.
- **Reloads Hyprland and checks for errors.** If any appear, it restores your files
  from the backup on its own.

## Security

- **Everything runs as your user.** That covers the installer, `sdvctl`, the daemon (a
  user service) and the shell plugin.
- **Network access only when you ask.** `sdvctl update` (or *Check for updates* in
  CONTROL DECK) contacts GitHub's release API and download hosts over HTTPS. Nothing
  else uses the network, and nothing is sent about you or your machine. Updates are
  signed: see [docs/UPDATING.md](docs/UPDATING.md).
- **The only privileged step is optional:** `sdvctl setup-gpu`, on hybrid-graphics
  laptops, so STEALTH can power the discrete GPU off.
  - **What it does:** prints the script, asks, and then runs exactly those bytes
    through `sudo`. It installs one udev rule that makes that GPU's
    `power/control` attribute writable by the `wheel` group. On NVIDIA it also adds
    the driver's runtime-power-management option.
  - **What it won't do:** it installs no services, and it refuses on single-GPU
    machines.
  - **Undo:** `sdvctl remove-gpu`.
- **Process names in the HUD:** processes keeping the discrete GPU awake are named in
  the HUD, as plain text. They are never signalled.

To report a vulnerability, see [SECURITY.md](SECURITY.md).

## Troubleshooting

| | |
|---|---|
| anything | `sdvctl doctor`; log: `~/.local/state/sandevistan/sandevistan.log`; daemon: `journalctl --user -u sandevistan` |
| screen stuck under the overlay | it reveals itself within 16 s; or `sdvctl recover` |
| "partially applied" | `sdvctl status` names the step; `sdvctl recover` re-applies cleanly |
| no transition, but switching works | `omarchy plugin enable sandevistan.core` |
| config typo | `sdvctl config check` |

### Known limitations

- **Theme intros:** a theme with an intro animation (some of Omarchy's stock themes
  have one) plays it after the reveal. The bundled themes have none. Omarchy's
  background-intros setting turns intros off.
- **Monitor panel settings off:** with `omarchy_monitor_panel_settings = false` in
  `monitors.lua`, the refresh rate is re-applied after each switch and at login, but a
  manual `hyprctl reload` reverts it until the next switch.
- **Power profiles on plug/unplug:** Omarchy sets its own per-power-source profile when
  you plug in or unplug. SANDEVISTAN runs after it and puts the mode's profile back.
- **Mirrored monitors:** they play the transition without a captured still.
- **Discrete GPU power:** whether your discrete GPU reaches full power-off while the
  compositor holds it open depends on the driver. `sdvctl status` on battery shows
  what really happens.

## Uninstall

```bash
sdvctl remove-gpu                                   # only if you ran setup-gpu
~/.local/share/sandevistan/uninstall.sh             # keeps config, bundled themes, backups
~/.local/share/sandevistan/uninstall.sh --purge     # removes those too
```

- **Puts your theme back:** it restores the theme you had before installing.
- **Hyprland files:** it removes exactly the blocks it added, so they return byte for
  byte.
- **Plugin:** it disables the plugin through Omarchy.
- **`--purge`:** removes the bundled themes' files except any you changed or added.

## Contributing

The most useful contribution right now is a hardware report from a machine unlike the
verified one (there's an issue template for it). See [CONTRIBUTING.md](CONTRIBUTING.md).
`tests/run.sh` runs everything CI runs, against a simulated system, and touches
nothing real.

## License, assets and the name

- **Code and original assets:** [MIT](LICENSE); its scope is set out in [ASSETS.md](ASSETS.md#scope-of-the-mit-license). That covers the shaders, the
  synthesised sound design, the palettes, the HUD artwork and the banner.
- **The bundled wallpapers:** made from openly licensed photographs (CC0, CC BY,
  CC BY-SA, public domain), which keep their own licenses. Attribution is in
  [ASSETS.md](ASSETS.md) and travels with each installed theme as `CREDITS.md`.
  The one share-alike adaptation, Stealth's `2-dark-alley.jpg`, is CC BY-SA 4.0.

**SANDEVISTAN is an unofficial, free, non-commercial fan work. It is not approved or
endorsed by CD PROJEKT RED or R. Talsorian Games.**

- "Sandevistan" is a term from the Cyberpunk universe created by R. Talsorian Games.
- Cyberpunk, Cyberpunk 2077 and Cyberpunk: Edgerunners are trademarks of
  CD PROJEKT S.A.
- This project contains no game assets, logos, audio, fonts or characters, and is not
  affiliated with either company.

Built on [Omarchy](https://omarchy.org), [Hyprland](https://hyprland.org) and
[Quickshell](https://quickshell.outfoxxed.me).
