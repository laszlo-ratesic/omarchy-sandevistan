# Changelog

All notable changes are listed here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions follow
[Semantic Versioning](https://semver.org/). Before 1.0, a minor version may change
configuration or behaviour; the release notes say how to migrate.

## [Unreleased]

## [0.1.0] - unreleased (first public release candidate)

### Added
- Two modes, SANDEVISTAN and STEALTH, each managing the refresh rate, power profile,
  hybrid-graphics dGPU runtime PM, backlight, theme, wallpaper motion and Hyprland look.
- Cinematic, direction-specific transitions: GLSL shaders over a live screen capture,
  a HUD showing measured before/after telemetry, and procedural sound design.
- Reduced-motion mode, adjustable speed, renameable modes.
- Automatic switching on AC/battery with manual overrides; reconciliation at login,
  after resume and on monitor hotplug (`sdvd`, an event-driven user unit).
- `sdvctl`: status, set, toggle, auto, preview, telemetry, config (with validation
  and comment-preserving edits), doctor, recover, setup-gpu / remove-gpu, version.
- Omarchy shell plugin `sandevistan.core`: transition overlay and bar indicator.
- An original Stealth theme with generated wallpapers.
- A user-level installer that is idempotent and reversible: dry run, backups,
  keybinding-conflict detection, marker-safe edits. A byte-exact uninstaller.
- Tests: unit tests on simulated hardware, an installer sandbox, and CI.
