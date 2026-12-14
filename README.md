<div align="center">

# Bing Wallpaper, Theme, Screensaver & Lock Screen for Omarchy

**The Bing image of the day across your whole desktop, new every morning.**

[![CI](https://github.com/chrisandtre/omarchy-bing-wallpaper/actions/workflows/ci.yml/badge.svg)](https://github.com/chrisandtre/omarchy-bing-wallpaper/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
[![Omarchy 4](https://img.shields.io/badge/Omarchy-4.x-4c1.svg)](https://omarchy.org)
[![Theme by Aether](https://img.shields.io/badge/theme%20by-Aether-8a5cf5.svg)](https://github.com/omacom/aether)

<img src="preview.jpg" alt="One Bing photograph of Budapest's Fisherman's Bastion, relit across a day from left to right: blue dawn, sunrise warming the spire, clear morning, sunset, violet dusk and night" width="860">

</div>

If you liked having Bing's daily photo on your Windows desktop, this brings it
to Omarchy and goes one better. Every morning one picture lands in four places:

| | | |
|---|---|---|
| **Wallpaper** | Today's picture, in the Bing region you choose, with a week of earlier ones to switch back to — relit every hour for the sun and the weather where you are (the [living scene](#living-scene)) | Always on; the living scene is on by default |
| **Theme** | A matching Omarchy theme named **Bing**, built from the picture's colors with [Aether](https://github.com/omacom/aether) | On by default |
| **Screensaver** | The picture drawn as colour ASCII art in place of the Omarchy logo, with a caption | On by default |
| **Lock screen** | The picture sharp behind the lock with a clock, its title and place, Windows style | Optional, needs [Lock Screen Explorer](https://github.com/SirJul1337/omarchy-lock-explorer) |

Each one beyond the wallpaper is a toggle in the panel. A bar widget shows the
title; click it for the story behind the image, the photographer's credit, and
the plugin's settings.

## Living scene

Bing gives you one photograph a day, taken at one moment. The living scene
shows it as it would look **right now**: every hour the wallpaper is
re-rendered for where the sun is and what the weather is doing. A harbour
photographed at noon turns gold as your sun goes down, blue at dusk, dark under
a sky of stars at night; when it rains outside your window, the sky in the
picture greys over and rain drifts across it. On a screen you leave on, it is a
window rather than a wallpaper — worth a spare monitor.

<p align="center">
<img src="docs/living-scene-day.webp" alt="Animation: the Budapest photograph through one day, crossfading hour by hour from night through dawn, sunrise, midday and sunset to night again" width="720">
<br><sub>One day of one picture, an hour a step (Budapest, its own sun and weather).</sub>
</p>

<p align="center">
<img src="docs/living-scene-weather.webp" alt="Animation: the same photograph under a night thunderstorm in Athens with rain and lightning, snow falling at dawn in Anchorage, and a clear starry night in Oslo, each with a small caption naming the place, its local time and the weather" width="720">
<br><sub>The living layer on top: a storm in Athens, snow at dawn in Anchorage, stars over Oslo.</sub>
</p>

<p align="center">
<img src="docs/living-scene-heat-haze.webp" alt="Animation, close up: heat haze shimmering over the Danube and the rooftops below the horizon while the sky above stays still" width="640">
<br><sub>Heat haze, close up, on a 42 °C (108 °F) afternoon: the city shimmers in gusts and the sky stays still.</sub>
</p>

- **Whose time and weather.** By default the clock is yours (`sceneClock=here`):
  the picture follows your day, your sunrise, your weather. Set
  `sceneClock=scene` to see the picture's own place instead — evening in Kyoto
  while it is morning where you are, with Kyoto's weather.
- **Where "here" is.** Out of the box (`sceneLocation=auto`), the place set
  for Omarchy's own weather (`omarchy-weather-location --set`, or the weather
  panel), read from Omarchy's settings with no network request. If Omarchy kept
  only that place's name, the name is looked up once with Open-Meteo's
  geocoder, as a name you set would be (never one that looks like
  coordinates). That place is followed as you set it, even on another clock
  than your computer's. With none set, or none it can use (a name the geocoder
  does not know or cannot be asked about, or text like coordinates that cannot
  be read),
  the place your network's address is in, from `geo.omarchy.org`, the lookup
  Omarchy's weather panel itself uses, asked at most every six hours. A VPN can
  move that: a place on another clock than your computer's is taken to be the
  VPN's and not used, and the panel always says where the place came from
  ("Englewood, found from your network"). Failing both, the principal city of
  your system time zone (`America/Denver` is Denver), read from the time zone
  database. `sceneLocation timezone` uses only that city and looks nothing up.
  `bing-wallpaper set sceneLocation "Lisbon"` uses a place
  instead (looked up once with Open-Meteo's geocoder and cached; add the region,
  `"Englewood, NJ"`, to tell same-named places apart), and
  `sceneLocation "39.74,-104.99"` uses coordinates (`39.74 -104.99`,
  `39.74°N 104.99°W`, `lat 39.74 lon -104.99`, Wikipedia's
  `39°44′21″N 104°59′05″W`, a map's `39°44'21.1"N 104°59'05.1"W` and
  decimal commas, `48,8566 2,3522`, work too; anything that looks like
  coordinates, a plus code included, is never sent to the geocoder, even when
  it cannot be read, and a postcode, `02134` or `N2N 1E5`, is looked up like
  a place).
- **The light** comes from the sun's real position, computed on your machine
  from the NOAA solar equations: morning and afternoon light, golden hour, the
  blue hours, night. **The weather** comes from [Open-Meteo](https://open-meteo.com/):
  clear, cloudy, overcast, fog, rain, snow and storms, refreshed about once an
  hour.
- **The living layer** sits over the wallpaper and keeps it moving between the
  hourly frames: a very slow drift, eight-second crossfades from one hour to the
  next, rain that leans with the wind, falling snow, fog banks along the
  horizon, lightning and twinkling stars kept to the sky, and a small caption
  with the place, the time and the weather. On a scorching dry afternoon (a
  feels-like of 35 °C / 95 °F and up) the horizon and the ground shimmer in
  passing gusts of heat haze, about once a minute at first and more often as it
  climbs towards 42 °C / 108 °F. Close-ups with no horizon are left still. It
  stops animating whenever a window covers it.
- **The panel** shows the frame on screen, a line like
  *Night · Mainly clear 7°C · Englewood, Colorado*, and today's frames so far as
  a filmstrip under **Through the day**.

Two engines paint the frames:

- **Local** (always there, no key, nothing leaves your machine): an
  ImageMagick grade driven by a light model for the sun's height — exposure,
  colour of the light, a new sky that keeps the photograph's own clouds,
  generated cloud cover, the glow of a low sun, stars, fog, rain and snow. It
  grades rather than invents: it can make a photograph darker, cooler, greyer
  and wetter, but it cannot switch on a city's lights or turn a night
  photograph into day.
- **AI** (optional, with your own API keys, within the number of **AI
  paintings a day** you allow): Claude studies each picture once
  and writes a *scene bible* — what must never move, which lights come on after
  dark, how this place looks in fog or snow, a caption for each time of day —
  then checks every painted frame against the original and sends a bad one back.
  Gemini or OpenAI repaints the picture for each part of the day and each sky the
  forecast brings, and every hour shows the nearest painting graded to the exact
  height of the sun. See [AI (optional)](#ai-optional).

Frames change on the hour (the service checks every minute, so a laptop waking
from suspend catches up straight away; in the few time zones whose offset is
not whole hours, such as India's, the turn comes at :30 or :45). `bing-wallpaper day` renders today hour
by hour into a contact sheet if you want to see the whole day at once (with
the scene on; off, it renders nothing and looks nothing up).
`bing-wallpaper set scene false` puts the original picture back, as does
switching off **Living scene** in the panel; the first time the scene changes
your wallpaper, a notification says so and names the switch (unless
notifications are off, `notify=false`). The scene
only ever replaces its own frames and today's picture: pick another wallpaper,
or go back to an earlier Bing picture with `omarchy theme bg next`, and it
leaves your choice alone until the next picture arrives. The theme
keeps the palette of the original picture; only the wallpaper changes through
the day. The living scene needs ImageMagick (`bing-wallpaper install-deps`);
without it the plugin carries on with the plain picture and says so in the
panel.

**About the layer.** The living layer is a click-through window on the
desktop's *Bottom* layer (wlr-layer-shell): above Omarchy's own wallpaper,
below every window. It only shows while the wallpaper on screen is the scene's
own frame (pick another wallpaper and it steps aside within seconds). Its
motion and weather pause on a screen whenever a window or a special workspace
is open on it (the hour's frame and the caption's clock still change, since
gaps between windows show them), and a fullscreen app stops it drawing
altogether. In its default motion mode it
is opaque — it draws the picture itself — so if something you use also lives on
the Bottom layer (a desktop widget, say), set `sceneMotion=false`: the layer
then becomes a transparent overlay of weather and caption only. `sceneLayer=false`
turns it off altogether and leaves the hourly wallpaper. While rain or snow is
falling on an uncovered screen, the layer redraws at the monitor's refresh
rate, which is a small but steady load on the GPU; on a laptop running on
battery, `sceneMotion=false` keeps that cheaper and `sceneLayer=false` removes
it.

## Showcase

Every picture gets its own palette. Same desktop, same btop and neovim, four
different mornings:

| | |
|---|---|
| ![Beach huts in Southwold, England](docs/showcase-southwold.jpg) | ![Registan Square, Samarkand](docs/showcase-samarkand.jpg) |
| *Painted along the shore* | *A master class in pattern* |
| ![Whale shark, West Papua](docs/showcase-whale-shark.jpg) | ![Flamingos at Lake Magadi, Kenya](docs/showcase-flamingos.jpg) |
| *The fish that outgrew its name* | *Water, wildlife, and wonder* |

## Features

- **New picture every morning** in the Bing region you choose (14 markets, US default)
- **Alive all day**: the [living scene](#living-scene) relights the picture every
  hour for the real sun and weather at your place (or the picture's), with slow
  motion, rain, snow, fog, stars and heat haze on top. Local and keyless by default;
  optional AI keyframes with your own Claude and Gemini or OpenAI keys
- **Matching theme** generated with [Aether](https://github.com/omacom/aether) and
  applied as an ordinary Omarchy theme named **Bing**
- **Dark, light, or auto** palettes; auto is light during the day and dark at night
- **A week of pictures from day one.** The first fetch brings down the last
  seven days, not just today's, so the archive is full before you have finished
  reading this. One new picture a day after that, the oldest pruned
- **Preview before you switch.** The panel shows the week as a grid; click any
  picture to see the palette Aether would build from it, then apply it with one
  more click. The theme follows the picture, exactly as it does each morning
- **Robust scheduling**: knows when Bing's next image is due, survives suspend and
  offline stretches, never hammers the API
- **Wallpaper-only mode** if you would rather keep your own theme
- **Matching screensaver**: today's picture drawn as ASCII art in place of the
  Omarchy logo, dissolved by the same `ttfx` effects, in the photograph's own
  colours, with a sense of depth, a slow parallax drift between effects and a
  caption naming the place. On by default; one toggle puts your old art back
- **Lock screen** (optional, with [Lock Screen Explorer](https://github.com/SirJul1337/omarchy-lock-explorer)):
  a "Bing" design that shows today's picture sharp behind the lock, Windows
  style, with a large clock and the picture's title and place in the corner
- **No sudo or pkexec is required** for anything the plugin does on its own.
  Everything happens in your home directory. (The one exception is installing
  ImageMagick for the screensaver and the living scene, which is an ordinary
  package install you run yourself.)

## What it touches

Network access is limited to `https://www.bing.com`, plus one request a day to
`https://api.github.com` for this repository's latest release number (see
[Updating](#updating); `updateCheck=false` turns it off). With the living scene
on (the default), weather comes from `api.open-meteo.com`; a place name you
set, one Omarchy's weather keeps without coordinates, or the place in a
picture's title when Bing gives none is looked up once at
`geocoding-api.open-meteo.com`; and with `sceneLocation=auto` and no usable
place set for Omarchy's weather (see [Privacy](#privacy)), `geo.omarchy.org`
is asked where your network is, at most every six hours. Only if you store an
API key does the plugin talk to `api.anthropic.com`, `generativelanguage.googleapis.com`
or `api.openai.com` (see [AI (optional)](#ai-optional) and [Privacy](#privacy)).
Responses are capped at the producer (256 KiB for Bing's metadata, release
info or a forecast, 64 KiB for a place lookup, 4 KiB for where the network is, 1 MiB for Bing's story data or
an answer from Claude, 25 MiB per picture, 48 MiB for a painted frame, 400 MiB
for the backgrounds folder) and discarded if they run over, before anything
parses them. The
story link Bing supplies is only opened if it is an https URL on bing.com. The
plugin writes to `~/.config/omarchy/themes/bing/`, `~/.local/state/bing-wallpaper/`,
`~/.config/omarchy/branding/screensaver.txt` (only with the screensaver on, and
your original is kept and restored), `~/.config/omarchy/lock-designs/Bing.qml`
(only with the lock screen setting on), `~/.config/bing-wallpaper/keys/` (only
if you store an API key) and its own entry in `~/.config/omarchy/shell.json`.
Nothing the plugin does on its own needs elevated rights; `install-deps` runs
`omarchy-pkg-add imagemagick` and is the only step that asks for a password.

## How is this different from the other Bing plugins?

Two fine Bing wallpaper plugins already exist for Omarchy
([odessa2](https://github.com/odessa2/bing-wallpaper-for-omarchy) and
[jestemkarol](https://github.com/jestemkarol/bing-wallpaper-omarchy)). Use one
of those if you only want the picture. This one exists for the other half of the
Windows experience: the **theme follows the picture**. Every morning Aether
extracts a palette from the new image and the whole desktop is re-themed to
match, with dark, light or time-of-day palettes, a choice of extraction styles,
and a settings panel to steer it all.

## Requirements

| Dependency | Why | Notes |
|------------|-----|-------|
| Omarchy 4.x | Quickshell-based `omarchy-shell` plugin host | The plugin is a standard shell plugin |
| `curl`, `jq`, `file` | Fetching and parsing Bing's API, checking downloads | Present on every stock Omarchy install |
| [Aether](https://github.com/omacom/aether) | Extracting a palette from each picture | Optional. Without it the plugin sets the wallpaper only and says so in the panel. `omarchy pkg aur add aether` |
| `magick` (ImageMagick) | Rendering the screensaver art and the living scene's hourly frames | Optional; without it the wallpaper stays the plain picture and the screensaver keeps your art. `bing-wallpaper install-deps` installs it |
| `socat` | Waking the parallax loop when the screensaver opens | Present on stock Omarchy; without it the loop polls instead |
| An Anthropic, Gemini or OpenAI API key | Painted keyframes and captions for the living scene | Optional, and paid by you; see [AI (optional)](#ai-optional) |

## Install

```bash
omarchy plugin add https://github.com/chrisandtre/omarchy-bing-wallpaper.git --enable
```

You will be asked which bar section to place the widget in (beside the clock,
`centerEnd`, by default).
Enabling the widget also starts the background service. About eight seconds
later the first picture is fetched, the **Bing** theme is created under
`~/.config/omarchy/themes/bing`, and your desktop switches to it.

This README, the panel's hints and the plugin's notices call its script
`bing-wallpaper`. It is not put on your `PATH`; to type it by that name, add
this alias to your shell's startup file (`~/.bashrc` for Omarchy's bash):

```bash
alias bing-wallpaper=~/.config/omarchy/plugins/io.github.chrisandtre.bing-wallpaper/bin/bing-wallpaper
```

Move the widget later with `omarchy bar move io.github.chrisandtre.bing-wallpaper --section right`, and
disable or remove it from `Omarchy Menu > Setup > Plugins`. Before you do,
hand back what it borrowed, as the plugin cannot once it is off: the original
picture instead of this hour's frame, your own screensaver art and your
previous lock design.

```bash
cd ~/.config/omarchy/plugins/io.github.chrisandtre.bing-wallpaper && bin/bing-wallpaper set scene false && bin/bing-wallpaper set screensaver false && bin/bing-wallpaper set lockScreen false
```

## Updating

Omarchy plugins never update on their own; an installed plugin is a git
checkout that moves only when you ask. The first command shows the diff,
asks, and fast-forwards; the second reloads the shell with the new code:

```bash
omarchy plugin update io.github.chrisandtre.bing-wallpaper
omarchy restart shell
```

So you do not have to remember to look, the plugin checks GitHub once a day for
a newer release and, when there is one, says so in the panel and with a single
notification (unless `notify` is off). It only reads the version number and never downloads or installs
anything; the update is still yours to review and run. Turn the check off with
**Tell me about updates** in the panel or `bing-wallpaper set updateCheck false`.

## Using it

| Action | How |
|--------|-----|
| Show the picture, credit and settings | Left-click the bar pill |
| Refresh now | Middle-click the pill, or **Refresh** in the panel |
| Read today's story on Bing | Right-click the pill, or **Open story** |
| See what another day's picture would do to the theme | Click it under **This week** in the panel; the palette chips update |
| Switch to that picture and theme | **Use this picture** (or press Return); Escape goes back to the current one |
| Open this week's images | **Wallpapers** in the panel |
| Cycle through the week's images | `omarchy theme bg next` |
| Switch pictures from the terminal | `bing-wallpaper apply 2026-09-01`, `apply 2` (days ago), or `fetch --day 2` |
| From a script or keybinding | `omarchy-shell io.github.chrisandtre.bing-wallpaper refresh`, or `... apply 2026-09-01` |
| See the living scene's whole day at once | `bing-wallpaper day` prints the path of a contact sheet, one frame per hour; `day --sky rain` shows a rainy day |
| Put this hour's frame on screen now (redrawn if the sun or the weather changed) | `bing-wallpaper scene`, or `omarchy-shell io.github.chrisandtre.bing-wallpaper scene` |
| Paint the day's AI keyframes now (with a key) | `omarchy-shell io.github.chrisandtre.bing-wallpaper ahead` |
| Keep the picture as Bing took it | Switch off **Living scene** in the panel, or `bing-wallpaper set scene false` |
| Limit or turn off AI | **AI paintings a day** in the panel, or `bing-wallpaper set aiDailyLimit 4` (`off` for none) |

A picture you pick by hand stays until Bing's next image lands, then the daily
rhythm resumes.

## Settings

The panel has the settings most people touch: region, palette mode, palette
style, the re-theme switch, the living scene's switch, and how many AI
paintings a day it may use. They are stored
inline on the widget's entry in `~/.config/omarchy/shell.json`, the same way
every Omarchy bar widget stores its options, so nothing else on your system is
modified. While `shell.json` cannot be read (a hand edit that broke it), the
plugin changes nothing on your desktop and sends nothing to an AI service; it
carries on once the file is fixed.

| Setting | Default | Meaning |
|---------|---------|---------|
| `market` | `en-US` | Bing region: `en-GB`, `en-CA`, `fr-CA`, `en-AU`, `en-NZ`, `en-IN`, `de-DE`, `fr-FR`, `es-ES`, `it-IT`, `pt-BR`, `ja-JP`, `zh-CN` |
| `mode` | `dark` | `dark`, `light`, or `auto` (light between `lightStart` and `lightEnd`) |
| `lightStart` | `7` | Hour (0-23) when `auto` switches to the light palette |
| `lightEnd` | `19` | Hour (0-24) when `auto` switches back to dark |
| `extractMode` | `normal` | Aether extraction mode: `normal`, `colorful`, `muted`, `pastel`, `bright`, `material`, `analogous`, `monochromatic`, `high-contrast` |
| `applyTheme` | `true` | `false` keeps your current theme and only sets the wallpaper |
| `retentionDays` | `7` | How many days of pictures to keep and show in the panel (Bing serves at most 8) |
| `notify` | `true` | Desktop notifications: a new picture, the living scene's one-time notice, and a new release (the panel still shows that) |
| `resolution` | `UHD` | Preferred download size; falls back to `1920x1200`, then `1920x1080` |
| `screensaver` | `true` | Draw today's picture as the Omarchy screensaver art |
| `screensaverSize` | `120x29` | Art size in terminal cells: `80x20`, `120x29`, `160x39`, `200x48` (the caption comes out of this budget) |
| `screensaverStyle` | `auto` | `depth` (colour with depth and parallax), `color`, `mono` (plain glyphs), or `auto`: `depth` where Omarchy keeps colour, `mono` where it does not |
| `screensaverCaption` | `true` | Write the picture's title and place under the art |
| `screensaverParallax` | `true` | Drift the scene by depth between effects (`depth` style only) |
| `updateCheck` | `true` | Check GitHub once a day for a newer release and say so in the panel (never updates by itself) |
| `lockScreen` | `false` | Add the "Bing" design to Lock Screen Explorer and switch to it (see [Lock screen](#lock-screen)) |
| `scene` | `true` | The [living scene](#living-scene): relight the wallpaper every hour for the sun and the weather. `false` puts the original picture back |
| `sceneClock` | `here` | Whose time and weather: `here` (yours) or `scene` (the picture's own place) |
| `sceneLocation` | `auto` | Where "here" is: `auto` (the place set for Omarchy's weather, followed even on another clock; else where your network is, from `geo.omarchy.org`, unless that keeps another clock, as a VPN's may; else your time zone's principal city), `timezone` (that city only, nothing looked up), `lat,lon` such as `39.74,-104.99` (or `39.74°N 104.99°W`, `lat 39.74 lon -104.99`, or degrees, minutes and seconds), or a place name or postcode such as `Lisbon`, `Englewood, NJ` or `10115` (looked up once with Open-Meteo; a name it does not know is tried again a day later). Up to 80 characters, with no `$`, backticks, backslashes or control characters; a double quote (a map's seconds mark) is kept as `''`. Set it from the terminal; the panel shows it |
| `sceneLayer` | `true` | The living layer over the wallpaper: motion, weather effects and caption |
| `sceneMotion` | `true` | The layer shows the picture itself with a slow drift and long crossfades (opaque). `false`: a transparent overlay of weather and caption only |
| `sceneCaption` | `true` | A small caption on the layer: the hour's line, place, local time, weather |
| `units` | `auto` | Temperatures in `metric` (°C) or `imperial` (°F). `auto` is °F for the `en-US` region and °C for the others, in the panel and the desktop caption alike |
| `aiProvider` | `auto` | Image model for painted keyframes: `gemini`, `openai`, `off` (shown as None: no painting; Claude still writes captions, within `aiDailyLimit`), or `auto` (whichever key is stored, Gemini first) |
| `aiModel` | `auto` | Image model id; `auto` means `gemini-nano-banana-3` (Gemini) or `gpt-image-2.6-sunburst` (OpenAI) |
| `aiClaudeModel` | `claude-opus-5-5` | Claude model for the scene bible and the critic (any `claude-*` id) |
| `aiCritic` | `true` | Claude checks each painted keyframe against the original; a rejected one is painted once more, then left to the local engine |
| `aiDailyLimit` | `8` | **AI paintings a day** in the panel: the most image generations the living scene may ask for in a day (0-48), the critic's retries included; Claude stays within the same number plus two (a check per painting, two tries at a scene bible). Every request takes its share before it is sent. `0` (or `off`) turns the AI off: nothing is sent to an AI service, even with keys stored. Counts start again at midnight on this computer |
| `showTitle` | `true` | Show the title next to the icon in the bar |
| `maxTitleChars` | `28` | Truncate long titles in the bar |

Example entry in `shell.json`:

```json
{ "id": "io.github.chrisandtre.bing-wallpaper", "market": "en-GB", "mode": "auto", "extractMode": "muted" }
```

## AI (optional)

The living scene needs no account and no key: the local engine relights every
hour on your machine. With API keys of your own it paints instead — as much as
you allow under **AI paintings a day** (8 a day by default; Off keeps
everything on this computer).

| Key | What it adds |
|-----|--------------|
| Anthropic (Claude) | A *scene bible* for each picture (once): what must never change, which lights come on after dark, how the place looks in fog or snow, and a caption for each time of day. Then the critic that compares every painted frame with the original |
| Google Gemini or OpenAI | Painted keyframes: the photograph repainted for each part of the day and each sky, with the windows lit at dusk, wet stone in the rain, snow on the roofs |

Either image key works on its own; with the Anthropic key as well the paintings
follow the bible and get checked. An Anthropic key alone gives the captions and
keeps the local engine.

Keys are read from standard input, never from the command line, so they stay
out of your shell history and out of `ps`. Run `ai-key` with a provider, paste
the key and press Enter (it is not echoed), or pipe it in from a password
manager; `ai-key status` shows which keys are stored, today's AI use and its
cost, and `--remove` deletes one:

```bash
bing-wallpaper ai-key gemini
bing-wallpaper ai-key anthropic
pass show api/openai | bing-wallpaper ai-key openai
bing-wallpaper ai-key status
bing-wallpaper ai-key gemini --remove
```

Storing a key says what it will be used for and today's allowance.

Each key is kept in its own file, `~/.config/bing-wallpaper/keys/<provider>`
(under `$XDG_CONFIG_HOME`), the directory mode 0700 and the file 0600, and never
in `shell.json`. A key file that is a symlink or belongs to someone else is
ignored. For each request `curl` reads the auth header from a private 0600 file
and the body from a file, so neither the key nor the picture is ever a process
argument.

**How it runs.** Painting never happens inside a refresh, so a slow image model
cannot hold up a new picture or the theme. After a refresh the service starts
`bing-wallpaper scene --ahead` as a job of its own (ten-minute deadline; the
script starts nothing new after about seven minutes and cuts any request off
at nine, so a paid image is never killed halfway through being saved): it
asks Claude for the scene bible if there is none yet, then paints the keyframes
the rest of the picture's day needs (for a new picture both wait, up to three
hours, for Bing's story of it: the keyframes are painted once and follow the
bible) — this hour's part of the day and sky first,
then one for each later part of the day, with the sky the forecast gives most
often then. Every hour shows the nearest keyframe graded to the exact height of
the sun; anything not painted yet is relit locally. A picture the image model
declines, or a frame the critic sends back twice, stays local for that part of
the day. A rejected key or a spent quota pauses that provider until tomorrow
(the panel says why); storing a new key lifts the pause. A request that never
reached the provider (you are offline, or the upload was cut off) or that it
failed itself (a server error) costs nothing and is tried again an hour later.
Changing a setting while a pass runs (the scene or the AI off, another
provider, a lower limit, or Off) takes effect before its next upload.

**What it costs.** You pay the providers directly. **AI paintings a day** in
the panel (`aiDailyLimit`) sets the most the scene may use: Off, 4, 8 (the
default), 12 or 24, or up to 48 from a terminal.

- Each painting is one image generation; a painting the critic sends back
  costs a second one. Claude checks each painting at most once and gets two
  tries a day at a scene bible, so its requests stay within the same number
  plus two.
- Every request takes its share of today's allowance before it is sent, and
  gets it back only when the request cost nothing: you were offline, the
  upload was cut off, or the provider was busy or failed itself (a rate limit
  or a server error, after retries). One sent in full but not answered in time
  keeps its share, since the provider may still finish and bill it.
- At the limit, painting stops for the day: the hours not painted yet are
  relit on this computer, and the paintings already made keep being used. A
  painting already on its way is finished and kept. The allowance starts again
  at midnight on this computer's clock.
- **Off** (`0`, or `off`) sends nothing to any AI service, even with keys
  stored. `aiProvider=off` stops the painting but keeps Claude's captions.

The panel shows today's use with an estimate of its cost, and
`bing-wallpaper ai-key status` prints the same. Estimates use
December 2026 list prices, which change: they are a guide, not a bill, and
your provider's bill is the real figure. At those prices a day comes to about the following,
with Gemini painting Bing's UHD pictures at 4K (about $0.11 each; $0.05 at 2K)
and `claude-opus-5-5` ($4 / $20 per million input / output tokens) checking
each painting (about $0.04) and writing one scene bible (about $0.12):

| AI paintings a day | About |
|---|---|
| 4 | $0.72 |
| 8 (default) | $1.32 |
| 12 | $1.92 |
| 24 | $3.72 |

Claude's answers are capped in length, so even a long check costs at most
about $0.18 and a scene bible about $0.35. A model the plugin has no price for
(another `aiModel` or `aiClaudeModel`, or OpenAI, which bills per image at its
own rates) gets no estimate; the limit still applies. For a hard ceiling in
money, also set a spend limit in your provider's console: when it is reached,
the plugin pauses that provider until the next day.

## Privacy

What the living scene sends, and to whom:

- **Open-Meteo forecast** (`api.open-meteo.com`): the coordinates of the place
  whose weather is shown — yours with `sceneClock=here`, the picture's with
  `scene` — rounded to two decimals (about a kilometre), about once an hour
  while the scene is on. No key, no account.
- **Open-Meteo geocoding** (`geocoding-api.open-meteo.com`): the place name you
  set in `sceneLocation`, once; the answer is cached (a name it does not know
  is asked about again a day later, not every hour). Coordinates are never
  sent here. With `sceneLocation=auto`, only the place set for Omarchy's
  weather is, and only when Omarchy kept its name without coordinates (a name
  that looks like coordinates is read on your computer, or not used, and never
  sent). A picture Bing gives
  no coordinates for may have the place in its title looked up the same way.
- **Omarchy's location lookup** (`geo.omarchy.org`): only with
  `sceneLocation=auto` and no usable place set for Omarchy's weather (none
  set, or only a name that the geocoder does not know or cannot be asked
  about, or that looks like coordinates but cannot be read), a request with
  nothing in it but your network address, which is how it answers with the
  city that address is in; at most every six hours (after a failure, not again
  for an hour). It is the lookup Omarchy's weather panel makes anyway. Set
  `omarchy-weather-location --set "Your town" lat,lon`, a `sceneLocation`, or
  `sceneLocation timezone` and it is never asked.
- **Bing** (`www.bing.com/hp/api/model`): once a day per region, for the
  picture's headline, story and coordinates (once an hour while today's
  entry is missing there; for a picture older than the week it keeps, once at
  most, and not at all when the last copy already starts after it).
- **The AI provider you chose**, and only with a key stored and **AI paintings
  a day** not Off: today's picture (scaled to at most 2048 pixels) and Bing's caption for it (title, headline,
  story, credit, place) go to Anthropic for the scene bible; the picture and a
  painted frame go to Anthropic for each critic check; the picture and a prompt
  built from Bing's caption and the scene bible go to Google or OpenAI for each
  keyframe. The prompt and each critic check name the part of the day and the
  sky being asked for, which come from the sun and the weather at the clock's
  place (with `sceneClock=here`, yours: say, dusk and light rain), and the
  season there (say, winter); a critic check also carries the scene bible.
  No coordinates and no place name of yours are sent. What you send under your
  key is covered by that provider's terms.
- **Nothing else.** Frames, keyframes, the bible and the caches stay in
  `~/.local/state/bing-wallpaper/scene/`; another picture's folder is deleted
  two days after it stops being today's, with the scene on or off.

## Lock screen

Omarchy's lock screen already draws your current wallpaper, so it always has
today's picture -- it just blurs it out of sight. **Show on lock screen** in the
panel (or `bing-wallpaper set lockScreen true`) shows it properly, the way
Windows does: the picture sharp and full screen, a large clock, and the title,
place and photographer in the bottom corner.

This is a design for [Lock Screen Explorer](https://github.com/SirJul1337/omarchy-lock-explorer),
not a lock screen of its own. Explorer does the locking, the password,
fingerprint, face and security key, multi-monitor and everything else that has
to be right; this plugin only drops `lock/Bing.qml` into
`~/.config/omarchy/lock-designs/` and asks Explorer, over its IPC, to switch to
it. It shows up in Explorer as **Bing** (id `my-bing`) and honours Explorer's
12-hour clock, language and wallpaper settings.

- The picture changes with the wallpaper every morning; there is nothing to
  regenerate. The caption is read from `state.json` and only shown while it
  describes the picture actually on screen, so a wallpaper of your own gets no
  stale caption. With the living scene on, the lock screen shows the hour's
  frame, caption included.
- Pick another design in Explorer afterwards and it stays picked: the plugin
  only switches designs when you turn the setting on.
- Turning it off switches Explorer back to the design you had before and
  removes `Bing.qml`. Edit that file and it is yours: upgrades and the toggle
  leave an edited copy alone.
- Without Explorer the setting does nothing beyond a note in the panel. Install
  Explorer later and it is picked up on the next refresh.

## Screensaver

Today's picture is drawn as ASCII art in place of the Omarchy logo, dissolved by
the same random `ttfx` effects as always — the vibe is unchanged, the picture is
not. This is **on by default**; **Use as screensaver** in the panel turns it off
and puts your old art back.

<img src="docs/screensaver.png" alt="Four screensavers in the depth style: a lighthouse on a marsh mid-way through the beams effect, beach huts on a shore, surfers seen from above, and a tiled ceiling in Samarkand, each drawn in the photograph's own colours with its title and place underneath" width="920">

<sub>Four pictures, four of the random effects `ttfx` picks from, in the `depth`
style with captions. Real screenshots of `ttfx` running the plugin's art in
Omarchy's screensaver terminal with the colour flag on, not mockups.</sub>

Omarchy's screensaver is a single plain-text file. `omarchy-screensaver` loops

```sh
ttfx -i ~/.config/omarchy/branding/screensaver.txt --random-effect ...
```

re-reading it every cycle, so writing that file is the whole integration. There
is nothing to restart, and a screensaver that is already running picks up the
new picture on its next effect.

**Styles.** `screensaverStyle` picks how the picture is drawn:

- `mono` — a plain luminance ramp, the way it worked before 0.5.
- `color` — every cell carries the photograph's own colour as a truecolor
  escape. Sky is blue, grass is green, a lighthouse is red and white; and since
  the theme is extracted from the same pixels, the art matches the theme by
  construction.
- `depth` — colour plus a cheap sense of space. The horizon is found, distant
  ground fades toward the sky's haze, near cells get heavier glyphs, and five
  frames shifted by distance are rendered so the parallax loop can drift the
  camera between effects (below). Close-ups with no plausible horizon come out
  flat, which is the right answer for them.
- `auto` (default) — `depth` where colour works, `mono` where it does not.

**Colour needs one line from Omarchy.** `ttfx` honours the colours in its input
only when told to, and stock Omarchy 4.0's `omarchy-screensaver` does not tell
it. Until it does, the escapes are stripped and coloured art degrades to plain
glyphs — which is why `auto` picks `mono` on a stock system, and the panel's
status line says so. The change is one flag on the `ttfx` line in
`/usr/bin/omarchy-screensaver`:

```sh
ttfx -i ~/.config/omarchy/branding/screensaver.txt \
    --existing-color-handling dynamic \
    --frame-rate 120 ...
```

`dynamic` lets every effect play in its own colours and settle into the
picture's; `always` keeps the picture's colours throughout. The plugin detects
the flag and switches `auto` to `depth` on the next fetch. The file is owned by
the `omarchy` package, so a hand edit lasts until the next update; a pull
request adding the flag upstream is the proper fix.

**Parallax.** With `depth`, the service keeps `bing-wallpaper parallax` running.
It sleeps on Hyprland's event socket until a screensaver window opens, then
each time `omarchy-screensaver` starts a new effect it swaps the next frame into
`screensaver.txt` — the effect that just began has already read the file, so it
is the *following* dissolve that shows the shifted picture. Near ground moves
up to three cells, the horizon barely moves, and the order is out to one side,
back through the middle and out to the other, so the camera seems to wander
slowly through the scene. `screensaverParallax` turns it off.

**Caption.** The title and place Bing gives the picture are centred under the
art, so a lighthouse four cells wide still gets named. `screensaverCaption`
turns it off. The caption comes out of the `screensaverSize` budget, so the
whole thing still fits the screen it was sized for.

**On sizing.** `ttfx` centres the art without scaling it, and Omarchy's own logo
is a fixed 79x28 on every display regardless of monitor, so this plugin uses a
fixed size too rather than trying to adapt per screen. Terminal cells are about
2.3x taller than they are wide, so the presets keep a 16:9 picture looking
square. The `120x29` default still fits the smallest canvas worth planning for
(a 1080p display at the screensaver's font size is roughly 133x32 cells); the
larger presets need a bigger screen and will be clipped on a small one.

**On your own art.** `branding/screensaver.txt` belongs to you — `omarchy
branding screensaver` writes it too. The first time the plugin touches it, your
existing art is copied to `~/.local/state/bing-wallpaper/screensaver.txt.orig`,
and turning the setting back off restores it exactly. If you have edited the
file yourself since, the plugin leaves it alone rather than overwriting your
work, and the parallax loop stops rotating it.

**Why not `omarchy transcode ascii`?** Omarchy ships an image-to-ASCII
transcoder, but it is a 1-bit hard threshold built for logos: a photograph
through it comes out a near-solid block. This plugin does its own luminance-ramp
pass instead, which keeps the tonal range a picture needs.

The bundled CLI edits the same entry:

```bash
~/.config/omarchy/plugins/io.github.chrisandtre.bing-wallpaper/bin/bing-wallpaper set market en-GB
~/.config/omarchy/plugins/io.github.chrisandtre.bing-wallpaper/bin/bing-wallpaper set mode auto
```

## How it works

```
Service.qml ── every 15 min, and when the hour turns ──▶ bin/bing-wallpaper fetch
                                      │
                                      ├─ Bing HPImageArchive API: the last 8 days (title, credit, story link)
                                      ├─ download today's JPEG ─▶ ~/.config/omarchy/themes/bing/backgrounds/
                                      ├─ aether --generate --no-apply ─▶ colors.toml (normalized for Omarchy)
                                      ├─ omarchy theme set bing ; omarchy theme bg set <today>   (scene off, or no ImageMagick)
                                      ├─ ~/.local/state/bing-wallpaper/state.json
                                      │
                                      ├─ the living scene, this hour:
                                      │  ├─ Bing's homepage model (once a day, hourly while an entry is missing): headline, story, coordinates
                                      │  ├─ the sun (lib/sun.awk) and the weather (Open-Meteo, about hourly)
                                      │  ├─ this hour's frame: a painted keyframe graded to the hour, else a local relight
                                      │  ├─ omarchy theme bg set <picture>-live-HH-NNNNN.jpg
                                      │  ├─ ~/.local/state/bing-wallpaper/scene.json
                                      │  └─ omarchy theme set bing, once a new picture's first frame is up
                                      │
                                      └─ then, for the week behind it:
                                         ├─ download anything missing
                                         ├─ aether --generate --no-apply per picture ─▶ its palette
                                         └─ ~/.local/state/bing-wallpaper/archive.json
                                                      ▲
BarWidget.qml + Panel.qml ── watch all three ─────────┤
LivingLayer.qml (one window per screen) ── scene.json ┘

Service.qml ── when scene.json asks ──▶ bin/bing-wallpaper scene --ahead   (only with an AI key)
                                      ├─ Claude: the scene bible, once per picture
                                      └─ Gemini or OpenAI: keyframes for the rest of the day, each checked by Claude
```

The fetch is idempotent. It records when Bing's next picture is due and does
nothing until then, unless a setting changed or you asked for a refresh. Theme
application, which restarts terminals and re-tints apps exactly like
`omarchy theme set`, only happens when the picture or palette actually changed.
The living scene's part is cheap when nothing changed: a frame is rendered once
per hour (again only if the weather moves it), and the wallpaper is only set
again when the frame on screen is not this hour's.

The archive is filled in after today's picture is on screen, so a first run
themes the desktop as soon as today's picture (with the living scene, its first
frame) is ready, and the rest of the week arrives behind it. Each archived picture's palette is extracted once per palette mode
and style (about 50 ms each) and cached in `archive.json`; changing **Palette
mode** or **Palette style** recomputes all of them so the previews always show
what you would actually get.

## What it touches

For people who like to know before they install:

- **Network:** `www.bing.com` for the daily metadata and the image, plus
  `www.bing.com/hp/api/model` once a day for the picture's story and
  coordinates (hourly while the picture's entry is missing), and
  `api.github.com/repos/chrisandtre/omarchy-bing-wallpaper/releases/latest` once a
  day for the update notice (only the tag name is used, and only if it is a plain
  `x.y.z`; off with `updateCheck=false`). With the living scene on:
  `api.open-meteo.com` for the forecast (coordinates rounded to two decimals,
  about once an hour), `geocoding-api.open-meteo.com` once for a place name
  you set (or Omarchy's weather keeps without coordinates, or a picture's
  title names), and `geo.omarchy.org` at most every six hours with
  `sceneLocation=auto` and no usable place set for Omarchy's weather. Only with an
  API key stored and AI paintings a day not Off:
  `api.anthropic.com`, `generativelanguage.googleapis.com`, `api.openai.com`.
  Every request is
  https-only and every response size-capped (see [Privacy](#privacy) for what
  is sent).
- **Writes:** `~/.config/omarchy/themes/bing/` (the generated theme and images,
  and one `<picture>-live-HH-NNNNN.jpg` at a time: this hour's frame, HH
  being the UTC hour and NNNNN a short revision that changes when the frame
  is redrawn, the previous one removed),
  `~/.local/state/bing-wallpaper/` (`state.json`, `archive.json`, `scene.json`,
  and `scene/` with each picture's frames, thumbnails, keyframes and the
  weather and place caches),
  `~/.config/bing-wallpaper/keys/` (only when you store an API key),
  `~/.config/omarchy/lock-designs/Bing.qml` (only with `lockScreen` on), and its own entry in
  `~/.config/omarchy/shell.json`. Omarchy's own theme machinery then updates the
  usual per-app theme files, as it does for any theme switch.
- **Runs:** `curl`, `jq`, `file`, `aether`, `magick` (ImageMagick, for the
  screensaver and the living scene), and Omarchy's `omarchy-theme-set`,
  `omarchy-theme-bg-set`, `omarchy-notification-send`, `omarchy-launch-browser`,
  and `omarchy-shell lock ...` (only with `lockScreen` on, to pick the design).
  While the living layer is showing, it runs `/usr/bin/readlink -e` on Omarchy's
  current-background link every few seconds to check that the wallpaper is
  still the scene's.
- **Privileges:** none. No sudo or pkexec is required.
- **Execution:** nothing is launched by bare name through an inherited `PATH`.
  The service starts `/usr/bin/bash` with an explicit environment (`PATH` fixed
  to `/usr/bin:/bin:/usr/share/omarchy/bin:/usr/local/bin`, plus only the
  session variables the theme, browser and notification helpers need), and the
  script pins `PATH` again on its own side and resolves `curl`, `jq`, `file`,
  `head`, `stat`, `mv` and `awk` to absolute paths under those directories. Jobs run
  under `timeout`, which owns their process group: a refresh has a five-minute
  deadline, the AI pass (a separate process, so it never queues behind or
  blocks a refresh) ten minutes, `TERM` escalates to `KILL`, and shutting the
  shell down takes the whole tree with it. Text that comes from Bing, the
  weather service or an AI model is only ever shown as plain text. The script caps its own stdout and stderr at 64 KiB so a
  chatty helper cannot grow the shell's buffers. Every action the bar widget
  and panel offer is a subcommand of `bin/bing-wallpaper`, so a link from Bing
  meets the same allowlist on the same path however it was triggered. See
  `Exec.qml`.

## CLI

As everywhere in this README, the commands call the script `bing-wallpaper`,
which works with the alias under [Install](#install); its full path is
`~/.config/omarchy/plugins/io.github.chrisandtre.bing-wallpaper/bin/bing-wallpaper`.

```
bing-wallpaper fetch [--force] [--day N] [--date YYYY-MM-DD] [--market MKT] [--mode dark|light|auto]
                             # --day N applies the picture from N days ago (0-7);
                             # it holds until tomorrow's image arrives
bing-wallpaper apply WHEN    # switch to an archived picture: a date, an id
                             # from `archive`, or N days ago
bing-wallpaper archive       # this week's pictures and their palettes (archive.json)
bing-wallpaper status        # contents of state.json
bing-wallpaper settings      # effective settings
bing-wallpaper set KEY VALUE # update a setting in shell.json
bing-wallpaper open [WHEN]   # open the story behind today's (or an archived) picture
bing-wallpaper backgrounds   # open the generated backgrounds folder
bing-wallpaper next          # when the next check is due
bing-wallpaper install-deps  # install ImageMagick for the living scene and the screensaver
bing-wallpaper lock-screen   # re-apply the lock screen setting (installs and selects the design)
bing-wallpaper check-update  # ask GitHub now whether a newer release is out
bing-wallpaper parallax      # drift the screensaver between effects (the service runs this)
bing-wallpaper scene [--ahead] [--at EPOCH]
                             # put this hour's living-scene frame on screen; --ahead also
                             # paints AI keyframes for the rest of the day (needs a key; the
                             # service runs it); --at shows another moment instead of now
bing-wallpaper day [--sky clear|cloudy|overcast|fog|rain|snow|storm] [FILE]
                             # render today hour by hour into a contact sheet and print its
                             # path (default ~/.local/state/bing-wallpaper/scene/today.jpg);
                             # needs the living scene on
bing-wallpaper ai-key anthropic|gemini|openai [--remove]
                             # store (or remove) an API key, read from stdin
bing-wallpaper ai-key status # which API keys are stored, today's AI use and its estimated cost
```

Every setting can be overridden per invocation with `BING_WALLPAPER_<KEY>`,
for example `BING_WALLPAPER_MARKET=ja-JP bing-wallpaper fetch --force`. These
apply to a hand-run command; the service starts the script with a fixed
environment of its own (see *Execution* above), so a scheduled refresh always
uses the settings in `shell.json`.

## Uninstall

First, while the plugin is still installed and enabled, hand back the
original picture, your screensaver art (its only backup is in the state folder
removed below) and your previous lock design:

```bash
cd ~/.config/omarchy/plugins/io.github.chrisandtre.bing-wallpaper && bin/bing-wallpaper set scene false && bin/bing-wallpaper set screensaver false && bin/bing-wallpaper set lockScreen false && echo handed back
```

If it says `shell.json` has no entry for the plugin, it is disabled: enable it
again (`omarchy plugin enable io.github.chrisandtre.bing-wallpaper`), wait until
the panel shows today's picture (its first refresh, under a minute), and run
the line once more. Once it prints `handed back`, remove the plugin (which
removes the widget and stops the service), switch to any other theme, and
delete what it made, your API keys included:

```bash
cd
omarchy plugin remove io.github.chrisandtre.bing-wallpaper
omarchy theme set tokyo-night
rm -rf ~/.config/omarchy/themes/bing ~/.local/state/bing-wallpaper ~/.config/bing-wallpaper
```

## Development

Clone this repository somewhere you like to work, then link it into the plugin
directory instead of installing a copy:

```bash
ln -s ~/Work/omarchy-bing-wallpaper ~/.config/omarchy/plugins/io.github.chrisandtre.bing-wallpaper
omarchy-shell shell rescanPlugins
omarchy plugin enable io.github.chrisandtre.bing-wallpaper
```

Edits made through the symlink do not hot-reload; run
`omarchy-shell shell rescanPlugins` after changing QML, and
`omarchy restart shell` after changing `Model.js` (the QML engine caches
JavaScript libraries). Validate before pushing with
`omarchy plugin validate ~/Work/omarchy-bing-wallpaper`. CI runs the same
manifest checks, `bash -n` and ShellCheck on the scripts, a parse of the awk
files in `lib/` under both `gawk` and `mawk`, a check that `manifest.json`'s
version has its heading in `CHANGELOG.md`, and `tests/run.sh` (which runs the
sun, the picture analysis and the location parser under every awk installed).

The heat haze is a fragment shader, `scene/shaders/heathaze.frag`; the shell
loads the compiled `heathaze.frag.qsb` beside it. After changing the `.frag`,
rebuild that with Qt's shader compiler, which the `qt6-shadertools` package
installs outside your PATH, and commit both:

```bash
cd scene/shaders && /usr/lib/qt6/bin/qsb --qt6 -o heathaze.frag.qsb heathaze.frag
```

`tests/omarchy-check.sh` fails when the two have drifted apart.

After every `omarchy update`, and before a release, run
`tests/omarchy-check.sh` on an Omarchy machine. It checks the plugin against
the shell actually installed: the manifest with Omarchy's validator; that every
`Commons.Color`, `Style` and `Util` member and every `qs.Ui` component the QML
uses still exists under that name, so a rename in an update is named rather
than found as a blank panel; that `omarchy agent look plugin` renders the
widget with no QML problems; that the running shell has logged no errors from
the plugin since it started; then ShellCheck (when installed) and the tests
(`--quick` leaves those out). CI cannot run it: it needs a real desktop.

The scripts have tests that need no network and no keys: all of them, some
of them by name, or all with only failures and the summary shown:

```bash
tests/run.sh
tests/run.sh sun scene-data
tests/run.sh -q
```

They cover the sun against reference ephemerides, weather codes, geocoding and
forecasts read from fixtures, the AI clients against a mock `curl`, the local
relighting engine (skipped without ImageMagick), settings validation, the
panel's logic in `Model.js` (with `node`; skipped without it), and this
README against the code. A check marked `# TODO` is a known cosmetic bug,
reported but not failing the run; anything this README promises, privacy above
all, fails it. They want `bash`, `jq`, ImageMagick as `magick` (a one-line
script that runs `convert` will do for ImageMagick 6), and run the sun, the
picture analysis and the location parser under every awk installed (`gawk`,
`mawk`; the sun also under BusyBox's awk when it is built with maths).

## Contributing

Issues and pull requests are welcome. Please keep the three places that define
settings in sync: `bin/bing-wallpaper` (defaults and validation), `Model.js`
(labels shown in the panel), and this README; `tests/test-docs.sh` checks the
README against the script.

## License

[MIT](LICENSE). Bing images remain the property of their respective
photographers and agencies; the credit shown in the panel comes straight from
Bing, and this project is not affiliated with Microsoft or Bing.

Weather data by Open-Meteo.com ([open-meteo.com](https://open-meteo.com/)),
used under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/); the
panel and the living layer's caption credit it wherever weather is shown. The
project is not affiliated with Open-Meteo, Anthropic, Google or OpenAI.
