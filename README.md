<div align="center">

# Bing Wallpaper, Theme, Screensaver & Lock Screen for Omarchy

**The Bing image of the day across your whole desktop — with today's real weather outside woven gently into the scene.**

[![CI](https://github.com/chrisandtre/omarchy-bing-wallpaper/actions/workflows/ci.yml/badge.svg)](https://github.com/chrisandtre/omarchy-bing-wallpaper/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
[![Omarchy 4](https://img.shields.io/badge/Omarchy-4.x-4c1.svg)](https://omarchy.org)
[![Theme by Aether](https://img.shields.io/badge/theme%20by-Aether-8a5cf5.svg)](https://github.com/omacom/aether)

<img src="preview.jpg" alt="Four real-time GPU weather scenes on Bing photographs: night rain over Porto Venere, a thunderstorm with sheet lightning, snowfall over the Tadami Line train, and evening fog" width="860">

</div>

Every morning one photograph from Bing lands in four places across your Omarchy desktop:

| | | |
|---|---|---|
| **Wallpaper & Weather** | Today's sharp Bing photograph, enhanced live on the GPU with the light and weather outside right now — rain, storms, snow, fog, golden hour, and starry nights | On by default |
| **Theme** | A matching Omarchy theme named **Bing**, built from the picture's colors with [Aether](https://github.com/omacom/aether) | On by default |
| **Screensaver** | The picture drawn as ASCII art in place of the Omarchy logo, with caption and optional colour depth | On by default |
| **Lock screen** | The picture sharp behind the lock with a clock, its title and place | Optional, needs [Lock Screen Explorer](https://github.com/SirJul1337/omarchy-lock-explorer) |

## Weather atmosphere

Most of us spend our days indoors staring at a screen. **Weather atmosphere** hands a little bit of the outside back: when it's raining outside your window, delicate wind-angled rain drifts through today's photograph, catching its warm lamps and reflections; when it's snowing, soft layered flakes fall across the scene; when fog rolls in or night falls, the mood deepens while keeping the photograph's own glowing lights intact.

- **Zero sky-mask halos, zero image mutilation.** The original sharp Bing photograph stays untouched as your wallpaper (and lock screen). All atmosphere and weather run live on the GPU in a single Qt6 fragment shader (`scene/shaders/weather.frag`) — zero 4K ImageMagick disk rewrites, zero leftover files in your backgrounds folder, and 0% animation overhead when the sky is calm.
- **Visible while you work.** Animation only pauses when a fullscreen window actually hides your monitor, so rain, snow, and mist keep drifting naturally behind tiled gaps and translucent terminals.
- **No desktop watermark.** Weather details live cleanly inside the bar panel, never stamped on top of your wallpaper.
- **Try any weather right now:**
  ```bash
  bing-wallpaper preview rain
  bing-wallpaper preview storm
  bing-wallpaper preview snow
  bing-wallpaper preview fog
  bing-wallpaper preview off
  ```
- **Where your weather comes from.** Out of the box (`sceneLocation=auto`), the plugin uses the location pinned for Omarchy's own weather (`omarchy-weather-location --set`), else `geo.omarchy.org` (checked against your system clock so a VPN in another time zone doesn't hijack your weather), else your system time zone's city. You can also set `sceneClock=scene` to follow the weather where the Bing photo itself was taken. Weather data by Open-Meteo.com (CC BY 4.0).

## Installation

```bash
omarchy plugin add https://github.com/chrisandtre/omarchy-bing-wallpaper.git --enable
```

Add an alias in `~/.bashrc` if you want to run the CLI by short name:

```bash
alias bing-wallpaper=~/.config/omarchy/plugins/io.github.chrisandtre.bing-wallpaper/bin/bing-wallpaper
```

### Updating

```bash
omarchy plugin update io.github.chrisandtre.bing-wallpaper
omarchy restart shell
```

### Removing

Before disabling or removing the plugin from `Omarchy Menu > Setup > Plugins` (or `omarchy plugin remove io.github.chrisandtre.bing-wallpaper`), restore your previous screensaver art and lock screen design:

```bash
~/.config/omarchy/plugins/io.github.chrisandtre.bing-wallpaper/bin/bing-wallpaper set scene false
~/.config/omarchy/plugins/io.github.chrisandtre.bing-wallpaper/bin/bing-wallpaper set screensaver false
~/.config/omarchy/plugins/io.github.chrisandtre.bing-wallpaper/bin/bing-wallpaper set lockScreen false
omarchy plugin remove io.github.chrisandtre.bing-wallpaper
```

### Dependencies

- **Required:** `curl`, `jq`, `file` (pre-installed on Omarchy 4.x)
- **Optional:** [Aether](https://github.com/omacom/aether) (daily theme generation), `imagemagick` (ASCII screensaver art and optional AI repainting — install via `bing-wallpaper install-deps`), [Lock Screen Explorer](https://github.com/SirJul1337/omarchy-lock-explorer) (sharp lock screen design)

## Using it

| Action | How |
|--------|-----|
| Open the panel (picture, palette, archive, weather, settings) | Left-click the bar pill |
| Refresh now | Middle-click the pill, or **Refresh** in the panel |
| Read today's story on Bing | Right-click the pill, or **Open story** |
| Preview an earlier day's palette from this week | Click a card under **This week**; click **Use this picture** (or press Return) to apply |
| Preview any weather on your live desktop | `bing-wallpaper preview rain` (`storm`, `snow`, `fog`, `overcast`, `clear`, `sunset`, `night`, `off`) |
| Turn off live weather atmosphere | Switch off **Weather atmosphere** in the panel, or `bing-wallpaper set scene false` |

## Settings

Stored inline on the widget's entry in `~/.config/omarchy/shell.json`. Change them from the panel or with `bing-wallpaper set <key> <value>`.

| Setting | Default | Meaning |
|---------|---------|---------|
| `market` | `en-US` | Bing region (`en-GB`, `en-CA`, `fr-CA`, `en-AU`, `en-NZ`, `en-IN`, `de-DE`, `fr-FR`, `es-ES`, `it-IT`, `pt-BR`, `ja-JP`, `zh-CN`) |
| `mode` | `dark` | Theme palette mode: `dark`, `light`, or `auto` (light between `lightStart` and `lightEnd`) |
| `lightStart` | `7` | Hour (0–23) when `auto` switches to light |
| `lightEnd` | `19` | Hour (0–24) when `auto` switches back to dark |
| `extractMode` | `normal` | Aether extraction mode (`normal`, `colorful`, `muted`, `pastel`, `bright`, `material`, `analogous`, `monochromatic`, `high-contrast`) |
| `applyTheme` | `true` | Rebuild and apply the **Bing** theme with Aether |
| `retentionDays` | `7` | Days of Bing pictures to keep (Bing serves up to 8) |
| `notify` | `true` | Desktop notifications for new daily pictures and updates |
| `resolution` | `UHD` | Preferred download resolution (`UHD`, `1920x1200`, `1920x1080`) |
| `screensaver` | `true` | Draw today's picture as Omarchy's ASCII screensaver art |
| `screensaverSize` | `120x29` | Screensaver art size in cells (`80x20`, `120x29`, `160x39`, `200x48`) |
| `screensaverStyle` | `auto` | `auto`, `depth`, `color`, or `mono` |
| `screensaverCaption` | `true` | Show the picture's title and place below the screensaver art |
| `screensaverParallax` | `true` | Subtle depth drift between screensaver effects (`depth` style) |
| `lockScreen` | `false` | Install and select the sharp **Bing** design in Lock Screen Explorer |
| `updateCheck` | `true` | Check GitHub once a day for a newer release (never auto-updates) |
| `scene` | `true` | Live GPU weather & atmosphere over the wallpaper |
| `sceneClock` | `here` | Whose sun and weather to follow: `here` (yours) or `scene` (the picture's place) |
| `sceneLocation` | `auto` | `auto` (Omarchy weather location → `geo.omarchy.org` → timezone), `timezone`, `"lat,lon"`, or city name |
| `units` | `auto` | `auto` (°F for `en-US`, °C elsewhere), `metric`, or `imperial` |
| `aiProvider` | `auto` | Optional AI image repaint provider (`auto`, `gemini`, `openai`, `off`) — unused until you store a key |
| `aiModel` | `auto` | Optional AI image model override (`auto` uses `gemini-nano-banana-3` or `gpt-image-2.6-sunburst`) |
| `aiDailyLimit` | `4` | Max optional AI repaints per day (`0` or `off` disables AI even with a key stored; max 24) |

## Optional AI repainting

The GPU weather shader works out of the box with no accounts or keys, and no AI controls appear in the panel unless you opt in. If you also want an image model (Google Gemini or OpenAI) to repaint today's photograph for the current weather and time of day (e.g., turning wet rooftops glossy or dusting roofs with snow) while the GPU shader layers live precipitation on top, store a key from stdin:

```bash
bing-wallpaper ai-key gemini
bing-wallpaper ai-key openai
bing-wallpaper ai-key status
bing-wallpaper ai-key gemini --remove
```

Keys are stored mode `0600` in `~/.config/bing-wallpaper/keys/<provider>`, never in `shell.json`, and never passed on curl's command line (`curl -H @file`).

## CLI

```bash
bing-wallpaper fetch [--force] [--day N] [--date YYYY-MM-DD]
bing-wallpaper apply <YYYY-MM-DD | id | days-ago>
bing-wallpaper archive
bing-wallpaper status
bing-wallpaper settings
bing-wallpaper set <key> <value>
bing-wallpaper open [when]
bing-wallpaper backgrounds
bing-wallpaper next
bing-wallpaper install-deps
bing-wallpaper lock-screen
bing-wallpaper check-update
bing-wallpaper parallax [--step | --reset]
bing-wallpaper scene [--ahead] [--at EPOCH]
bing-wallpaper preview <rain|storm|snow|fog|overcast|clear|sunset|night|off>
bing-wallpaper ai-key <gemini|openai|status> [--remove]
```

## Network & Privacy

Every network endpoint is fixed HTTPS with response-size ceilings:

- `www.bing.com` — daily image metadata, UHD photo, and homepage coordinates.
- `api.open-meteo.com` — hourly/current weather for coordinates rounded to two decimals (~1 km). Weather data by Open-Meteo.com.
- `geocoding-api.open-meteo.com` — only if you configure a custom city name in `sceneLocation`.
- `geo.omarchy.org` — only when `sceneLocation=auto` and no Omarchy weather location is pinned (skipped with `sceneLocation=timezone`).
- `api.github.com` — once-a-day release tag check when `updateCheck=true`.
- `generativelanguage.googleapis.com` / `api.openai.com` — only if you explicitly store an API key with `bing-wallpaper ai-key`.

## Development & Checks

After editing `scene/shaders/weather.frag`, recompile the Qt6 shader bundle:

```bash
/usr/lib/qt6/bin/qsb --qt6 -o scene/shaders/weather.frag.qsb scene/shaders/weather.frag
```

Run the test suite and on-device Omarchy verification:

```bash
./tests/run.sh
./tests/omarchy-check.sh
```
