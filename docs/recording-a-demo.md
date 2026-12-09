# Recording the demo

The README should open with a short clip of a switch in each direction. Here's how
to record one that looks great and leaks nothing.

## 1. Set the stage

- Use a **clean workspace**: an empty one, or one or two windows with harmless
  content. Good choices are `btop`, a terminal showing `sdvctl status`, or a plain
  editor showing `config.toml`.
- **Close or move away** anything showing mail, chat, browser tabs, file names, the
  shell history, or notifications.
- Keep the **bar free of personal information**: hide or check the clock, the
  network name and the media widget.
- Use the **bundled themes** (`sandevistan` and `stealth`). Their wallpapers are
  openly licensed and credited in ASSETS.md. A personal theme whose wallpaper rights
  are unclear must not appear in the published demo. If you already have
  your own `sandevistan` or `stealth` themes, the installer put the bundled ones
  beside them as `sandevistan-sdv` and `stealth-sdv`. Point the modes at those for
  the recording (`sdvctl config set sandevistan.theme sandevistan-sdv`, and the same
  for stealth), then set them back.
- The HUD hides your machine's model unless `general.hud_host = true`. Monitor names,
  such as eDP-1, are shown.
- Turn off notifications while recording: `makoctl mode -a do-not-disturb`, or the
  equivalent in Omarchy's notification centre.

## 2. Record

With `gpu-screen-recorder` (60 fps, so the shaders look right):

```bash
gpu-screen-recorder -w screen -f 60 -o /tmp/sdv-demo.mp4 &
sleep 2
sdvctl preview stealth;  sleep 1.5      # or a real switch: sdvctl toggle
sdvctl preview sandevistan; sleep 1.5
kill -INT %1
```

The `PREVIEW // NOTHING CHANGES` label shows during a preview. For the hero clip, do
real switches (`sdvctl set stealth`, then `sdvctl set sandevistan`), so the panel,
theme and telemetry really change.

Keep the 60 fps recording too, so viewers can see the high refresh rate on the
Sandevistan side.

## 3. Encode for GitHub

```bash
# ~6 s, 1280 px wide, small: animated WebP for the README
ffmpeg -i /tmp/sdv-demo.mp4 -vf "fps=30,scale=1280:-1:flags=lanczos" -loop 0 -q:v 70 docs/demo.webp
# or keep the MP4 and upload it by dragging into a GitHub issue/README edit
```

## 4. Review before publishing

Step through the file frame by frame (`mpv --pause`, then `.`) and check every frame
for:

- window titles, file names and paths;
- notifications, the bar (clock, network, media), the cursor position;
- the HUD's telemetry rows.

Only then add it to the README.
