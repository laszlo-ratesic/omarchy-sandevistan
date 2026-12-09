<p align="center">
  <img src="docs/banner.svg" alt="SANDEVISTAN / STEALTH" width="100%">
</p>

<p align="center">
  <b>Two operating modes for Omarchy, and a cinematic transition between them.</b><br>
  One keystroke, or one pulled power cable, re-tunes the display, power profile, GPU, theme and motion of your desktop,<br>
  under a GPU-shader transition built from a live capture of your screen.
</p>

<p align="center">
  <a href="#install">Install</a> ·
  <a href="#controls">Controls</a> ·
  <a href="#configuration">Configuration</a> ·
  <a href="#compatibility">Compatibility</a> ·
  <a href="#how-it-works">How it works</a> ·
  <a href="#troubleshooting">Troubleshooting</a>
</p>

<!--
  DEMO: replace this comment with the recorded demo once it's been reviewed
  (see docs/recording-a-demo.md), e.g.
  https://github.com/<owner>/<repo>/assets/<id>  or  docs/demo.webp
-->

---

**SANDEVISTAN** is the machine unleashed: the display's fastest refresh rate, the
performance profile, the discrete GPU kept awake, snappy overshooting motion and a
slowly rotating energy border around the focused window.

**STEALTH** is the machine gone dark: 60 Hz, power-saver, the discrete GPU allowed
to power off, no blur, no glow, nothing redrawing while you think. It has its own
graphite-and-steel theme, made as Sandevistan's counterpart.

The switch between them is the point. Engaging **Sandevistan** sends a time-dilation
shockwave through a still of your actual screen. Chromatic aberration and afterimages
build until the frame collapses into a single white-hot line, then the line tears open
on the fully powered desktop. Engaging **Stealth** drains the colour from the edges in,
and the screen switches off as a grid of systems, one cell at a time. It comes back
through an ordered dither. Each mode has its own sound.

Your windows, workspaces, scaling and running apps are never touched.

## Highlights

- **Cinematic, not cosmetic.** GLSL shaders distort a live capture of your desktop. All
  the disruptive work runs under full cover: the modeset, theme reload and Hyprland
  reload. You never see a flicker of it.
- **Real telemetry.** The HUD shows each value before and after, measured and never
  invented. A target scrambles until the change lands, then shows the re-measured
  value, or ✕ if the change didn't take.
- **Hardware-aware.** Capabilities are detected at run time: refresh rates, power
  profiles, a hybrid-graphics dGPU, battery, backlight. Whatever a machine lacks is
  skipped, and the rest still works.
- **Automatic.** It follows AC power, with manual overrides that last until the next
  plug or unplug. It reconciles itself after resume, at login and on monitor hotplug.
- **Native to Omarchy.** It's a shell plugin with a bar indicator, uses Omarchy's own
  commands for monitors, themes and plugins, and installs at user level. Uninstalling
  restores your files byte for byte.
- **Cheap when idle.** The overlay exists only during a transition. The daemon is
  event-driven and never polls.
- **Yours to tune.** Rename the modes, pick themes, rates, profiles, brightness and
  speed, use reduced motion, and turn any feature off.

## Install

Requires **Omarchy 4.x** (Hyprland with Lua config, the Quickshell-based Omarchy
shell), Python 3.11+ and `python-gobject`. Both ship with Omarchy.

```bash
git clone https://github.com/OWNER/sandevistan.git   # placeholder until published
cd sandevistan
./install.sh            # shows exactly what it will change, then asks
```

The installer only works at user level and never needs root. It checks your
environment first, prints its plan, backs up every file it edits and refuses to guess
when something looks off. It won't overwrite a theme of yours that happens to be
called `stealth`. It won't take a keyboard shortcut that's already in use. If no theme
called `sandevistan` is installed, Sandevistan mode keeps your current theme.

```
--dry-run              show the plan, change nothing
--bind-toggle "SUPER + CTRL + ALT + S"   --bind-auto "SUPER + SHIFT + CTRL + S"
--no-bindings  --no-bar  --no-theme  --yes
```

**Update:** `git pull && ./install.sh`. Your config and state are kept.

**Optional, for hybrid-graphics laptops:** `sdvctl setup-gpu` (asks for sudo, then
needs a reboot). See [GPU power management](#gpu-power-management).

## Quick start

```bash
sdvctl doctor                  # what your machine supports
sdvctl preview stealth         # watch a transition; nothing changes
sdvctl toggle                  # the real thing
```

## Controls

| | |
|---|---|
| <kbd>Super</kbd> <kbd>Ctrl</kbd> <kbd>Alt</kbd> <kbd>S</kbd> | switch modes |
| <kbd>Super</kbd> <kbd>Shift</kbd> <kbd>Ctrl</kbd> <kbd>S</kbd> | automatic switching on/off |
| bar indicator (bolt / incognito) | click: switch · middle-click: auto · right-click: live telemetry |

```
sdvctl status [--json|--short]        mode, policy and measured telemetry
sdvctl set sandevistan|stealth        [--no-anim] [--anim] [--hold] [--force]
sdvctl toggle                         switch to the other mode
sdvctl auto on|off|toggle|status      follow AC power
sdvctl preview sandevistan|stealth    play a transition, change nothing
sdvctl telemetry [--json]             one line of measured state
sdvctl config show|path|check|edit|reset|get KEY|set KEY VALUE
sdvctl doctor                         capabilities and integration
sdvctl recover [MODE]                 drop any overlay, re-apply a mode cleanly
sdvctl setup-gpu | remove-gpu         optional root setup for dGPU power management
sdvctl version
```

**Automatic switching:** on AC → Sandevistan, on battery → Stealth. A manual switch
against that is an *override*: it lasts until the power source next changes, or until
you reboot. `--hold` turns automatic switching off instead.

## Configuration

`~/.config/sandevistan/config.toml`. Edit it with `sdvctl config edit`, or set single
values with `sdvctl config set KEY VALUE`, which keeps your comments. An invalid value
falls back to its default with a warning (`sdvctl config check`), so nothing breaks
over a typo.

| key | default | |
|---|---|---|
| `general.auto` | `true` | follow AC power |
| `general.animate` / `animate_on_auto` | `true` / `true` | play the transition on manual / automatic switches |
| `general.reduced_motion` | `false` | a calm fade instead of distortion; no flicker, no glyph scramble |
| `general.speed` | `1.0` | transition speed, `0.5`–`2.0` |
| `general.sound` / `volume` | `true` / `0.55` | sound design, volume `0.0`–`1.5` |
| `general.display` | `"internal"` | whose refresh rate changes: `"internal"`, `"all"`, or a monitor name such as `"DP-1"` |
| `general.hud_host` | `false` | show your machine's model name in the HUD |
| `general.hud_font` | `""` | HUD font (default JetBrainsMono Nerd Font) |
| `<mode>.name` / `tagline` | `"SANDEVISTAN"`, … | what the HUD and bar call the mode |
| `<mode>.theme` | `"sandevistan"` / `"stealth"` | any Omarchy theme; `""` leaves the theme alone |
| `<mode>.refresh` | `"max"` / `60` | `"max"`, `"min"`, Hz (nearest advertised rate), or `""` |
| `<mode>.profile` | `"performance"` / `"power-saver"` | power-profiles-daemon profile, or `""` |
| `<mode>.gpu` | `"on"` / `"auto"` | hybrid-graphics dGPU: held awake / may power off / `""` |
| `<mode>.brightness` | `""` | backlight percent, or `""` to leave it alone |
| `<mode>.wallpaper_motion` | `true` / `false` | play or pause Omarchy's video wallpapers (owe) |
| `<mode>.look` | `true` | the mode's Hyprland motion and borders; `false` keeps yours |

The transition is skipped automatically when Omarchy's animations are off
(`omarchy toggle animations`), when the screen is locked, or when the displays are off.

<details>
<summary>Examples</summary>

```bash
# Just the visual transformation: no power management at all
for m in sandevistan stealth; do
  sdvctl config set $m.profile "" ; sdvctl config set $m.gpu "" ; sdvctl config set $m.refresh ""
done

# Desktop with a 144 Hz monitor: slow it to 60 in Stealth
sdvctl config set general.display DP-1

# Your own names
sdvctl config set stealth.name GHOST
sdvctl config set stealth.tagline "QUIET RUNNING"

# Calmer
sdvctl config set general.reduced_motion true
```
</details>

## Compatibility

What has actually been verified, and what hasn't:

| | status |
|---|---|
| Omarchy 4.6 · Hyprland 0.57 (Lua config) · Arch | **verified** |
| Intel Meteor Lake laptop + NVIDIA RTX 4060 (hybrid), 60/165 Hz eDP panel, ×1.6 scaling | **verified on hardware**: manual and automatic switching in both directions, transitions, telemetry |
| Laptops without a dGPU, desktops without a battery, AMD CPUs | **expected to work, not yet tested on hardware.** GPU steps are skipped when there's no hybrid dGPU; a machine with no battery counts as always on AC; CPU temperature supports k10temp. Covered by the automated tests with simulated hardware. |
| AMD discrete GPUs in hybrid laptops | **untested.** Detected, and their runtime-PM policy is switched; `setup-gpu` supports them without the NVIDIA-only driver option |
| External monitors | left alone by default; `general.display` opts in. The HUD appears on the internal panel, or else the focused monitor |
| Single-GPU systems (including NVIDIA-only desktops) | the GPU is **never** managed: it drives your screens |
| Omarchy 3.x (hyprlang config), other distros, other compositors | **not supported** |

Optional tools: `pw-play` or `paplay` (sound), `powerprofilesctl` (profiles),
`brightnessctl` (brightness), `owe` (wallpaper motion). Without one, that feature is
skipped. The HUD's Japanese taglines need a CJK font such as `noto-fonts-cjk`.

## How it works

```
 keyboard / bar / AC unplug ──► sdvctl ──► lock ──► begin ──► Omarchy shell plugin
                                  │                            ├ captures each screen
                                  │                            ├ charge → cover (shader)
                                  │  profile · dGPU            │
                                  │  ── waits for "covered" ──►│
                                  │  refresh · brightness · wallpaper · theme · Hyprland look
                                  └──► reveal(measured values) ──► reveal over the live desktop
 sdvd (user unit): UPower OnBattery · logind resume · Hyprland monitor hotplug ──► sdvctl
```

| | |
|---|---|
| `lib/sdv/core.py` | config + validation, state, capability detection, the switch |
| `lib/sdv/cli.py` | `sdvctl` |
| `lib/sdv/daemon.py` | `sdvd`: event-driven, runs `sdvctl` for each event and holds no hardware state itself |
| `plugin/` | the Omarchy shell plugin `sandevistan.core`: transition state machine with failsafes, per-screen overlay, HUD, bar indicator |
| `shaders/*.frag` | the two transitions (compiled to `plugin/shaders/*.qsb`) |
| `hypr/sandevistan-mode.lua` | each mode's Hyprland motion and borders, loaded by one marked line in `hyprland.lua` |
| `themes/stealth/` | the Stealth theme |
| `system/` | the only root parts, used by `sdvctl setup-gpu` |

**Source of truth:** `~/.local/state/sandevistan/state.json`. The refresh rate persists
through Omarchy's per-monitor settings and the theme through Omarchy's theme state,
so a reboot keeps everything. `sdvd` reconciles at login, after resume and on hotplug.

**Failsafes:** a screen that can't be captured is skipped after 450 ms. A cover held
longer than 16 s reveals itself. `sdvctl recover` aborts at once. Every step of a
switch is isolated, so one failing step never blocks the others. Switches are
serialised by a lock. A hotkey pressed mid-transition is dropped. A power event waits
its turn, so it's never lost.

**Processes using the dGPU** are found from `/proc`, because asking the driver would
wake it. They are named in the HUD and never touched.

### Performance

- **Idle:** the plugin's bar indicator watches one file, and the daemon blocks on D-Bus
  and the Hyprland event socket.
- **During a switch:** one fullscreen shader per screen, for about 2 s.
- **Typical times** on the verified machine: a switch takes 2.1–2.5 s with the
  transition and 1.3–2.0 s without it. Most of that is Omarchy's own theme reload.
- **Stealth's real saving** comes from the panel's refresh rate, the power profile and
  the dGPU, not from the theme. Check it on your machine with `sdvctl status` on
  battery.

## GPU power management

On hybrid-graphics laptops, Stealth lets the discrete GPU power off when idle, and
Sandevistan keeps it awake to avoid wake-up latency. Both require that your user can
write the dGPU's `power/control`. `sdvctl setup-gpu` sets that up once:

- **What it does:**
  - shows you the script, then runs exactly those bytes with `sudo`;
  - installs a udev rule for that one attribute of that one device;
  - for NVIDIA, adds `NVreg_DynamicPowerManagement=0x02` and rebuilds the initramfs.
- **What it won't do:** it installs no services, and it refuses to run on single-GPU
  machines.
- **Undo:** `sdvctl remove-gpu`.

Wayland compositors keep the dGPU's device node open on multi-GPU systems. Whether
your dGPU actually reaches D3cold with a handle open depends on the driver.
`sdvctl status` on battery shows what really happens.

## Troubleshooting

| symptom | |
|---|---|
| anything | `sdvctl doctor`; log in `~/.local/state/sandevistan/sandevistan.log`; daemon: `journalctl --user -u sandevistan` |
| screen stuck under the overlay | it uncovers itself within 16 s; or `sdvctl recover` |
| "partially applied" notification | `sdvctl status` names the step; `sdvctl recover` re-applies cleanly |
| no transition, switch still works | overlay not loaded: `omarchy plugin enable sandevistan.core` |
| refresh rate snaps back | `omarchy_monitor_panel_settings = false` in your monitors config disables Omarchy's per-panel persistence |
| config typo | `sdvctl config check` |

### Known limitations

- **Omarchy's power profile:** Omarchy re-applies its own per-power-source profile on
  plug and unplug. `sdvd` runs after it and re-checks the profile at the end of a
  switch, so the mode wins.
- **Theme intro:** a theme with an intro animation may play part of it after the reveal.
- **Mirrored displays:** a monitor that mirrors another has no capture of its own; its
  transition plays without the captured still.
- **Untested:** rotated panels, and multi-GPU setups where screencopy fails.

## Uninstall

```bash
sdvctl remove-gpu                                   # only if you ran setup-gpu
~/.local/share/sandevistan/uninstall.sh             # keeps your config, the Stealth theme, backups
~/.local/share/sandevistan/uninstall.sh --purge     # removes those too
```

The uninstaller first switches to your AC mode, which is your own theme by default. It
then removes exactly the blocks it added, so your Hyprland files come back byte for
byte. It disables the plugin through Omarchy, and refuses to run while root-owned GPU
files are still installed. Backups stay in `~/.local/share/sandevistan/backups/`.

## Contributing

Bug reports with `sdvctl doctor` output are the most useful thing you can send,
especially from hardware listed as untested above. See
[CONTRIBUTING.md](CONTRIBUTING.md). Security issues: [SECURITY.md](SECURITY.md).

```bash
tests/run.sh        # unit tests (simulated hardware) + installer sandbox; touches nothing real
```

## License and acknowledgments

License: **to be decided before the first release** (see the release notes in
CONTRIBUTING.md). The shaders, sound design (`tools/make-sounds.py`), Stealth
wallpapers (`tools/make-wallpapers.py`) and banner are original to this project, and
generated or written from its own source.

Built on [Omarchy](https://omarchy.org), [Hyprland](https://hyprland.org) and
[Quickshell](https://quickshell.outfoxxed.me).

*"Sandevistan" names a fictional cyberware implant from the Cyberpunk tabletop and
video game franchise. This is an independent fan-made project, and is not affiliated
with or endorsed by R. Talsorian Games or CD PROJEKT RED.*
