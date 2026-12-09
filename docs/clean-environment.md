# Validating in a clean Omarchy environment

The goal is to confirm what a brand-new user gets from a fresh clone: install,
first switch, bundled themes, then uninstall. All of it without touching an existing
setup.

## Recommended: a throwaway user account on the same machine

Omarchy gives every new account its complete default configuration from
`/etc/skel` (Hyprland Lua config, shell, themes). A second account is therefore a
genuinely fresh Omarchy desktop on real hardware. It has its own home, its own
Hyprland session, its own shell plugins and its own SANDEVISTAN install. Nothing in
your account is read or written.

What the two accounts **share** is system-wide state: the power profile, and the
panel while that session is on screen. The steps below handle that.

### 1. Create the account (once; needs sudo)

```bash
sudo useradd -m -G input -s /bin/bash sdvtest   # like a default Omarchy user, minus wheel: no sudo
sudo passwd sdvtest
```

### 2. Pause your own daemon while you test

Both daemons would otherwise react to the same power cable.

```bash
systemctl --user stop sandevistan     # in YOUR session; restart it in step 6
```

### 3. Log in as the test user

1. Switch to a free console: <kbd>Ctrl</kbd> <kbd>Alt</kbd> <kbd>F3</kbd>.
2. Log in as `sdvtest` and run:

   ```bash
   uwsm start hyprland.desktop
   ```

3. Let Omarchy's first-run setup finish. Your own session keeps running on its
   console, and <kbd>Ctrl</kbd> <kbd>Alt</kbd> <kbd>F1</kbd> (or <kbd>F2</kbd>)
   switches back.

### 4. Install exactly as a new user would

```bash
git clone https://github.com/laszlo-ratesic/omarchy-sandevistan.git
cd omarchy-sandevistan
./install.sh --dry-run    # expect: themes sandevistan + stealth "new", both shortcuts "free"
./install.sh
```

Check against this list:

| check | expected |
|---|---|
| `sdvctl doctor` | overlay ✓, daemon ✓; on this laptop, two dGPU warnings (setup-gpu not run) |
| `sdvctl config get sandevistan.theme` / `stealth.theme` | `sandevistan` / `stealth` |
| <kbd>Super</kbd> <kbd>Ctrl</kbd> <kbd>Alt</kbd> <kbd>S</kbd>, twice | both transitions with sound; STEALTH theme, then SANDEVISTAN theme with its loop |
| unplug, then replug | automatic switch each way |
| `ls ~/.config/omarchy/themes/*/CREDITS.md` | both themes carry their credits |
| bar | the bolt / incognito indicator next to the monitor widget |

This is also the right place to record the demo (see
[recording-a-demo.md](recording-a-demo.md)).

### 5. Uninstall, and check it's clean

```bash
cp ~/.config/hypr/hyprland.lua /tmp/h.before-uninstall   # only to inspect the diff
~/.local/share/sandevistan/uninstall.sh --purge
```

| check | expected |
|---|---|
| theme | back to the theme the account had before installing (Omarchy's default) |
| `ls ~/.config/omarchy/themes/` | no `sandevistan` or `stealth` |
| `grep -c sandevistan ~/.config/hypr/*.lua` | `0` in every file |
| `ls ~/.local/share/sandevistan ~/.config/sandevistan ~/.local/state/sandevistan` | all gone |
| `systemctl --user status sandevistan` | unit not found |
| `omarchy plugin list` | no `sandevistan.core` |

Then log out (<kbd>Super</kbd> <kbd>Escape</kbd>, then Log out) and switch back to
your session.

### 6. Restore and clean up

```bash
systemctl --user start sandevistan     # in YOUR session
sudo userdel -r sdvtest                 # removes the account and its home
```

Your own installation was never involved. The two things that changed while
testing, the power profile and the panel's refresh rate, are put back by your
daemon's sync when it starts.

## Strongest isolation: a virtual machine

For a check of install and uninstall correctness only, a VM with the Omarchy ISO
shares nothing with your machine. Its limits are real, though:

- no hybrid GPU and no high-refresh panel, so those steps report "skipped";
- the shaders run on software rendering, so the transition is slow;
- it isn't representative for the demo.

Use it as an additional check, not instead of the account above.

## Always available: the automated sandbox

`tests/install-sandbox.sh` runs the real installer and uninstaller in a throwaway
home, with every session tool replaced by a stub (71 checks). It proves the file
handling byte for byte, but not the live desktop.
