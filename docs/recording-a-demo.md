# Recording the demo

> The README's current demo (`docs/demo.webp`, `docs/demo-poster.jpg`) comes from the
> v0.1.0 launch film. Use this procedure to record a replacement.

The demo shows exactly what a new user gets: a fresh install, the two bundled
signature themes and the default configuration. No personal theme, config,
wallpaper or file appears in it. Record it in the throwaway account from
[clean-environment.md](clean-environment.md), steps 1–4, which also keeps your own
desktop out of frame by construction.

## What we're making

1. **Hero video, 20–30 s, with sound.** Uploaded to GitHub, where it plays with
   audio, and linked from the README.
2. **Silent loop, 6–8 s.** One switch each way, as `docs/demo.webp` at the top of the
   README.

## 1. Stage (in the test account, after `./install.sh`)

- **Plugged in, in SANDEVISTAN** (`sdvctl status`). Leave the config at its defaults.
  The bundled themes, sound, `hud_host = false` and normal speed are what new users
  get.
- **Silence notifications:** `makoctl mode -a do-not-disturb`, or the
  notifications toggle in Omarchy's menu.
- **Windows:** one workspace with two harmless windows side by side.
  - **Left:** `btop`, which makes the CPU and power change visible.
  - **Right:** a terminal running `watch -n1 sdvctl telemetry`, so refresh rate,
    profile and power draw are on screen.
- **Bar:** the clock is fine; the test account has no personal Wi-Fi name, media or
  calendar.
- **Volume:** around 50%, with the speakers or a loopback as the recorded output.
- **Warm-up:** do one switch each way before recording. The first ever run warms
  caches.

## 2. Record

```bash
MON=$(hyprctl monitors -j | jq -r '.[] | select(.focused) | .name')
gpu-screen-recorder -w "$MON" -f 60 -a default_output -k h264 -q very_high -o ~/sdv-demo.mp4 &
REC=$!
sleep 3                     # 0–3 s   SANDEVISTAN at rest: neon theme, loop playing
sdvctl toggle; sleep 5      # 3–8 s   → STEALTH: drain, grid power-down, dither reveal, quiet desktop
sdvctl toggle; sleep 5      # 8–13 s  → SANDEVISTAN: shockwave, white-hot line, tear-open, loop resumes
kill -INT "$REC"
```

The real shortcut (<kbd>Super</kbd> <kbd>Ctrl</kbd> <kbd>Alt</kbd> <kbd>S</kbd>) gives
the same result. The script just makes the takes repeatable.

**Optional, the most convincing shot:** record a second take with the shortcuts
replaced by pulling the power cable, then plugging it back in (wait about 5 s after
each).

Don't use `sdvctl preview` for the hero video. It is marked
`PREVIEW // NOTHING CHANGES` and the theme doesn't change.

## 3. Encode

```bash
# hero video: trim to taste, keep the audio
ffmpeg -i ~/sdv-demo.mp4 -ss 0.5 -to 13.5 -c:v libx264 -crf 20 -preset slow -c:a aac -b:a 160k \
  -movflags +faststart -map_metadata -1 ~/sdv-hero.mp4

# README loop: silent, 1280 px wide, 30 fps, from the two switches
ffmpeg -i ~/sdv-demo.mp4 -ss 2.5 -to 13.5 -an -vf "fps=30,scale=1280:-1:flags=lanczos" \
  -loop 0 -quality 70 -compression_level 6 -map_metadata -1 docs/demo.webp
```

Keep `docs/demo.webp` under about 8 MB. Lower `-quality` or shorten it if needed.

## 4. Review every frame before it goes anywhere

Step through with `mpv --pause ~/sdv-hero.mp4`, using `.` and `,` to move one frame
at a time. Check for:

- window titles, file names, paths, the shell prompt (it shows the `sdvtest` user,
  which is fine);
- notifications, and the bar (clock, network name, tray);
- the HUD's telemetry rows (monitor name only; no model name);
- the wallpapers: only the bundled ones (they're credited in ASSETS.md).

## 5. Put it in the README

1. **Hero video:** drag `~/sdv-hero.mp4` into a GitHub issue or PR comment box in the
   repository (don't submit it). Copy the `https://github.com/user-attachments/…`
   URL it produces.
2. **README:** replace the `DEMO` comment near the top of `README.md` with:

   ```html
   <p align="center">
     <a href="https://github.com/user-attachments/…"><img src="docs/demo.webp" alt="SANDEVISTAN switching to STEALTH and back" width="100%"></a><br>
     <sub>▶ Click for the full video with sound.</sub>
   </p>
   ```

3. **Commit** `docs/demo.webp` with the README change.
