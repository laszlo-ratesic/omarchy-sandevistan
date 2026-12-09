# Assets: provenance and licensing

The code and every asset created for this project are MIT-licensed (see
[LICENSE](LICENSE)). The only third-party material is the photographs the
bundled wallpapers are made from. Each keeps its own license, and the
attribution below must travel with them. It also ships inside each installed
theme as `CREDITS.md`.

## Scope of the MIT license

This section was formerly appended to LICENSE, and its terms are unchanged.

```
This license covers the source code and the project's original assets
(shaders, sounds, palettes, HUD artwork, banner, documentation).

It does NOT cover the third-party photographs that the wallpapers in
themes/sandevistan/backgrounds/ and themes/stealth/backgrounds/ (and the
preview docs/themes.jpg) are made from. ASSETS.md lists each photograph with
its author, source and license. Each wallpaper file (still or loop) is
licensed as follows:

  * made from a CC BY-SA photograph (themes/stealth/backgrounds/2-dark-alley.jpg):
    the whole file is licensed CC BY-SA 4.0, as that license requires;
  * made from a CC0, public-domain or CC BY photograph: MIT, together with the
    photograph's own license and attribution, which must be kept with the file.

Each installed theme carries that attribution in its CREDITS.md.
```

## Original to this project (MIT)

| asset | how it was made |
|---|---|
| `shaders/*.frag`, `plugin/shaders/*.qsb` | written for this project |
| `plugin/sounds/*.wav` | synthesised by `tools/make-sounds.py`; no samples, no recordings |
| `themes/*/colors.toml` | palettes written for this project |
| HUD mark on the Sandevistan wallpapers | drawn by `tools/make-backgrounds.sh`; set in Noto Sans Mono CJK JP and JetBrains Mono, both SIL OFL 1.1, which permits rendering the fonts into images. No font files are distributed. |
| loop animation (`backgrounds/loops/*.mp4`) | rendered by `tools/make-backgrounds.sh` from the stills below |
| `docs/banner.svg` | written for this project |
| `share/sandevistan-control-deck.svg` | the launcher icon, written for this project |
| `docs/control-deck.jpg` | a screenshot of CONTROL DECK's OVERVIEW in both modes: the panel only, with no wallpaper, desktop or personal content. Text is set in JetBrains Mono and Noto Sans CJK (SIL OFL 1.1); icons are Nerd Fonts glyphs (Material Design Icons, Apache 2.0, via the OFL Nerd Fonts patch) |

## Third-party photographs

Every source is on Wikimedia Commons, with its license recorded there. The two
Flickr imports passed Commons' automated license review (FlickreviewR). Each
file is pinned by SHA-1 in `tools/backgrounds/*.json`, and
`tools/make-backgrounds.sh` rebuilds the wallpapers from exactly those files.
All the wallpapers are modified: cropped to 16:10 and colour-graded, and the
Sandevistan set also carries the HUD mark and is animated.

### SANDEVISTAN

| wallpaper | photograph | author | license |
|---|---|---|---|
| `1-golden-gai` | [2024-10-20 Shinjuku Golden Gai at night](https://commons.wikimedia.org/wiki/File:2024-10-20_Shinjuku_Golden_Gai_at_night.jpg) | Alexkom000 | [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/) |
| `2-neon-rain` | [Alone](https://commons.wikimedia.org/wiki/File:Alone_(16974639801).jpg) | Romain Guy | [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/) |
| `3-tokyo-tower` | [Tokyo Tower, Minato City](https://commons.wikimedia.org/wiki/File:Tokyo_Tower,_Minato_City.jpg) | David Kernan | [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/) |
| `4-akachochin` | [道頓堀 大阪 Osaka (2番目に)](https://commons.wikimedia.org/wiki/File:2%E7%95%AA%E7%9B%AE%E3%81%AB_(22035861012).jpg) | Toomore Chiang | [CC BY 2.0](https://creativecommons.org/licenses/by/2.0/) |

### STEALTH

| wallpaper | photograph | author | license |
|---|---|---|---|
| `1-fog-towers` | [Foggy London skyscrapers](https://commons.wikimedia.org/wiki/File:Foggy_London_skyscrapers_(Unsplash).jpg) | Rob Bye | [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/) (published on Unsplash under CC0 in 2017; archived on the Commons page) |
| `2-dark-alley` | [A quiet dimly lit alley at night with a lone parked car](https://commons.wikimedia.org/wiki/File:DSCF1209_A_quiet_dimly_lit_alley_at_night_with_a_lone_parked_car_near_the_glow_of_a_streetlamp_flanked_by_high_walls_and_buildings.jpg) | PattayaPatrol | [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/). **ShareAlike:** our modified wallpaper is distributed under CC BY-SA 4.0 too. |
| `3-underpass` | [West Side Highway underside looking N](https://commons.wikimedia.org/wiki/File:West_Side_Highway_underside_looking_N.jpg) | Steven Zane, Historic American Engineering Record (Library of Congress) | public domain (US federal government work) |
| `4-grey-grid` | [A foggy day](https://commons.wikimedia.org/wiki/File:A_foggy_day_(Unsplash).jpg) | jesse orrico | [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/) (Unsplash, CC0 era, 2017) |

### Preview image

`docs/themes.jpg` (the README gallery) is a collage of `2-neon-rain`,
`4-akachochin`, `1-fog-towers` and `3-underpass`. Its sources are CC0, CC BY 2.0,
CC0 and public domain. It deliberately contains no share-alike material, and is
credited by the photographs listed above.

### Demo media

`docs/demo.webp` (the README loop) and `docs/demo-poster.jpg` (its still fallback) are
taken from the launch film: a screen capture of SANDEVISTAN itself, on the `2-neon-rain`
and `1-fog-towers` wallpapers (both CC0), with titles set in JetBrains Mono and Noto Sans
JP (SIL OFL 1.1). They contain no attribution-bound or share-alike material.

### Obligations, in short

- **CC BY:** credit the author, link the license, and say that the work was changed.
  `CREDITS.md` does all three.
- **CC BY-SA** (`2-dark-alley` only): the same, and our adapted wallpaper is
  licensed as a whole under CC BY-SA 4.0. No other file contains share-alike
  material, so nothing else in the project is affected. There are no DRM or extra
  terms on it (none are allowed).
- **CC0 and public domain:** no obligations; credited anyway.

## Deliberately not included

- **The author's personal wallpapers.** Their photographs came from wallhaven.cc,
  where the source and license could not be established (wallhaven grants no
  redistribution rights). That set is replaced here by the openly licensed set
  above, which was chosen to match it scene for scene.
- **Commercial fonts** used in the author's earlier artwork, such as Monoska.
- **Anything from the Cyberpunk franchise:** no logos, game assets, audio, fonts,
  UI or characters. See the README's note on the name.
