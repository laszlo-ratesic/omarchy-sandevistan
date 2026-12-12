# Changelog

All notable changes are listed here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions follow
[Semantic Versioning](https://semver.org/). Before 1.0, a minor version may change
configuration or behaviour; the release notes say how to migrate.

## [Unreleased]

## [0.2.0] - 2026-12-11

### Added
- **`sdvctl update`: signed, consented, reversible updates.**
  - Commands: `--check`, `--dry-run`, `--rollback` and `--status`.
  - Only stable releases newer than yours are offered, and only one signed with the
    SANDEVISTAN release key installs (`ssh-keygen -Y verify`). A checksum from the
    same release is never trusted on its own.
  - It shows the release notes and the installer's own plan, then asks.
  - It saves your current version first, and puts it back automatically if the
    install or the version check afterwards fails.
  - Nothing runs on its own: no background checks, no service, no telemetry.
  - Trust model and key rotation: [docs/UPDATING.md](docs/UPDATING.md).
- **CONTROL DECK → SYSTEM → 00 SOFTWARE**, the same thing in the deck:
  - installed and latest version, *Check for updates*, release notes, and the trusted
    key;
  - a confirm step that lists exactly what will happen;
  - progress, then the verified result or rollback, shown again after the shell
    restart.

  The install runs outside the shell, so it survives the restart, and the deck
  reopens on SYSTEM. A rollback you chose is shown as *rolled back*, not as a
  failure.
- `sdvctl version [--json]` reports the program, CLI, plugin and install record
  versions, and says when they disagree or an update was interrupted.
- Release tooling and process ([RELEASING.md](RELEASING.md)):
  - a reproducible archive;
  - a workflow that only drafts, with a build-provenance attestation;
  - `tools/verify-draft.sh`, which checks repository, commit, workflow and provenance
    before signing;
  - `tools/sign-release.sh`, for the maintainer only;
  - `tools/stage-release.sh`, which installs a signed draft in a sandbox, and the
    published release with `--live`, from the command line and through a real
    CONTROL DECK in a nested compositor (`tests/deck-update-handoff.sh`);
  - `tools/check-install.sh`, which checks that what you tested is the exact
    candidate, and `tools/release-preflight.sh`, which checks before the tag that
    `main` is that candidate, green, versioned and noted.

### Changed
- `sdvctl` reads its version from `VERSION`, so every piece reports the same one.
- README: Updating is now `sdvctl update`, with the one-time manual step from 0.1.x.

### Security
- SANDEVISTAN now uses the network, but only when you ask it to check or update,
  and only GitHub's release API and download hosts over HTTPS.

## [0.1.1] - 2026-12-11

### Fixed
- CONTROL DECK closed itself as it opened, so `sdvctl panel`, the shortcut, the launcher
  and the bar's CONTROL DECK item seemed to do nothing ([#1]). Hyprland ends a focus
  grab whenever a layer that is already on screen switches to exclusive keyboard focus,
  and the deck made that switch at the moment its grab started. The deck now keeps the
  same keyboard focus for as long as its window exists, so nothing can end its grab
  that way: opening, reopening while it slides away, and rapid toggling all hold.
  Introduced late in the 0.1.0 cycle, after the hands-on acceptance test.
- Updating by running a newer release's `install.sh` reapplied the defaults:
  shortcuts you had turned off, removed or moved to other keys came back, and so did
  the bar indicator, the launcher entry or the bundled themes if you had declined them.
  The installer now keeps whatever the install it updates has. An option given on the
  command line still wins, and the choices are recorded in `install.json`.

### Changed
- README: an **Updating** section, for people who kept their clone and for those who
  didn't, with what is kept and how to recover.

### Added
- `sdvctl doctor` checks CONTROL DECK on its own (`CONTROL DECK in the shell`); before,
  only the transition service was checked, so a deck that failed to load still gave
  a clean report.
- The deck writes a line to the shell log when its focus grab is cleared within
  300 ms of opening, without a click, so a deck that closes itself is never silent.
- `tests/deck-focus-grab.sh`: a runtime regression test that opens the deck in an
  isolated nested Hyprland (1920×1080 at ×1.333, no dGPU) and fails if it closes
  itself. It needs a Wayland session, so it runs by hand before a release, not in CI;
  a static check in the unit tests guards the binding in CI.

## [0.1.0] - 2026-12-09

### Added
- **CONTROL DECK**, a native control panel in the Omarchy shell plugin:
  - Sections: overview and live telemetry, per-mode settings with a theme browser,
    effects and previews, and system diagnostics.
  - Opened from a shortcut, the bar indicator's card, the app launcher, the Omarchy
    menu or `sdvctl panel`.
  - A thin layer over `sdvctl`: no settings logic of its own.
- Structured JSON for tools and the panel: `sdvctl config show --json`,
  `doctor --json` (now with help text), `capabilities --json`, `themes --json [--thumbs]`.
- `sdvctl config reset SECTION` restores one section's signature defaults, keeping
  comments, unknown keys and the AUTO setting.
- `sdvctl report [--copy]`: a sanitized diagnostic report for bug reports.
- Config writes are serialized by a lock, so concurrent writers never lose a change.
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
- Two bundled themes, SANDEVISTAN (neon, with a HUD mark and animated loops) and
  STEALTH (fog and concrete), made from openly licensed photographs. They are
  rebuilt reproducibly by `tools/make-backgrounds.sh`, with attribution in
  ASSETS.md and in each theme's CREDITS.md.
- Bundled-theme ownership by checksum manifest:
  - never overwrites a theme of the user's (a name collision installs as `-sdv`);
  - updates keep files the user changed, added or deleted;
  - uninstall restores the theme from before installing.
- Accessibility: reduced motion, transition speed, sound and volume.
- A user-level installer that is idempotent and reversible: dry run, backups,
  keybinding-conflict detection, marker-safe edits. A byte-exact uninstaller.
- Power profiles over D-Bus (power-profiles-daemon), falling back to powerprofilesctl.
- The refresh rate is re-applied when a Hyprland reload reverts it (Omarchy's
  per-panel settings turned off).
- Automatic switches (power cable, resume, login) no longer break Omarchy's
  privileged theme steps: the daemon unit dropped `NoNewPrivileges`, which made the
  browser-colour and boot-splash steps fail (pkexec) and raised a "Theme not applied
  everywhere" notification on every automatic switch. Found while filming the demo.
- Tests: unit tests on simulated hardware, power-event storms, daemon event
  coalescing, bundled-theme ownership, an installer sandbox, and CI with
  ShellCheck.
[#1]: https://github.com/laszlo-ratesic/omarchy-sandevistan/issues/1
[0.1.1]: https://github.com/laszlo-ratesic/omarchy-sandevistan/releases/tag/v0.1.1
[0.2.0]: https://github.com/laszlo-ratesic/omarchy-sandevistan/releases/tag/v0.2.0
