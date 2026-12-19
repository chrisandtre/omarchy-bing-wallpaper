# Changelog

All notable changes to this project are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and the project uses
[Semantic Versioning](https://semver.org/).

## [0.9.0] - 2026-12-18

A ground-up rebuild of the weather & atmosphere experience: crisp, real-time GPU
weather over untouched Bing photographs, a ruthlessly simplified panel, and over
5,500 lines of complexity removed.

### Changed

- **Unified GPU weather & atmosphere shader (`scene/shaders/weather.frag`).**
  Replaced the local ImageMagick sky-replacement engine (`lib/relight.sh`,
  `lib/analyze.awk`, `lib/light.awk`) and particle overlays with a single Qt6
  GLSL shader that samples the sharp original Bing photograph directly:
  - Highlight-preserving mood grading keeps glowing lights, windows, and water
    reflections warm and radiant at night and in rain — no flat grey sky walls,
    no blurry spire halos, and no muddy contrast flattening.
  - Multi-depth procedural rain streaks catch nearby light sources and wind
    slant, paired with distant rain curtains, soft FBM drifting fog, multi-depth
    bokeh snow, organic cloud sheet-lightning, clear-night stars in smooth dark
    sky, and heat haze gusts.
  - Zero animation overhead when the sky is calm; pauses only under fullscreen
    windows instead of freezing whenever any tiled or floating window is open.
- **Untouched wallpapers.** Stopped writing `*-live-HH-NNNNN.jpg` frames into
  `~/.config/omarchy/themes/bing/backgrounds/`; legacy live files are cleaned up
  automatically and `current/background` points straight at the sharp original
  Bing photograph.
- **No desktop watermark.** Removed `scene/Caption.qml` so weather text stays in
  the bar panel instead of stamping over your wallpaper.
- **Clean, focused panel (`Panel.qml`).** Cut the wall of 22 settings, the
  24-thumbnail filmstrip, and the AI cost calculator. Optional AI repainting
  stays completely invisible in the panel unless you store a Gemini or OpenAI
  API key.
- **Lean optional AI (`lib/ai.sh`).** Removed the Claude scene-bible, critic,
  and billing-estimator machinery; kept simple, secure optional Gemini/OpenAI
  keyframe repainting (`bing-wallpaper ai-key gemini|openai`) capped at 4/day by
  default.

### Added

- **`bing-wallpaper preview <mode|off>`** (and IPC `preview`) to test `rain`,
  `storm`, `snow`, `fog`, `overcast`, `clear`, `sunset`, or `night` live on your
  desktop wallpaper at any time.

## [0.8.0] - 2026-12-14

The living scene is on after the upgrade: today's picture follows your day and
weather from the next refresh, and one notification says so (unless
notifications are off). It asks Open-Meteo for the weather and, unless
Omarchy's weather has a place set that it can use, `geo.omarchy.org` where your
network is; `bing-wallpaper set sceneLocation timezone` (the script is
`bin/bing-wallpaper` in the plugin's folder) uses your time zone's city instead
of asking where you are (the weather still comes from Open-Meteo). Nothing is sent to an AI service unless you store a key. To
keep the picture as Bing took it, switch off **Living scene** in the panel or
run `bing-wallpaper set scene false`.
Upgrade with `omarchy plugin update io.github.chrisandtre.bing-wallpaper`, then
`omarchy restart shell` (the panel's new controls and the living layer need the
restart). The living scene needs ImageMagick: `bing-wallpaper install-deps`.

### Added

- **Living scene.** Today's picture now lives through the day. Every hour the
  wallpaper is re-rendered for where the sun is and what the weather is doing:
  at your place by default (`sceneClock=here`), or at the picture's own
  (`sceneClock=scene`). A harbour photographed at noon turns gold at your
  sunset, blue at dusk and dark under stars at night, and greys over when it
  rains outside. The sun is computed locally from the NOAA solar equations
  (`lib/sun.awk`); the weather comes from Open-Meteo, for coordinates rounded
  to two decimals, about once an hour. "Here" out of the box is the place set
  for Omarchy's own weather (followed as set, on any clock; one Omarchy kept
  only by name is looked up once with Open-Meteo's geocoder), else where your
  network is (`geo.omarchy.org`, the lookup Omarchy's weather panel uses, at
  most every six hours; a place on another clock than the computer's, as a
  VPN's may be, is named in the panel but not used), else your time zone's
  principal city; the panel always says which. `sceneLocation timezone` keeps
  to that city and looks nothing up. `sceneLocation` also takes
  a place name (looked up once with Open-Meteo's geocoder; a name it does
  not know is tried again a day later; a postcode works too, and `set` keeps
  it as text, so `02134` keeps its zero) or coordinates
  (`39.74,-104.99`, `39.74°N 104.99°W`, `lat 39.74 lon -104.99`, ISO 6709's
  `+39.74-104.99`, `39°44′21″N 104°59′05″W`, a map's `39°44'21.1"N ...` or
  decimal commas, `48,8566 2,3522`); text that looks like coordinates, a
  plus code included, is never sent to the geocoder, even when it cannot be
  read, and `set` says so. On by default; `scene=false` puts the original
  picture back and takes its frame out of the theme's backgrounds folder (the
  rendered frames and caches stay in `~/.local/state/bing-wallpaper/scene/`,
  each picture's folder going two days after it stops being today's), and
  `day` then renders nothing. The theme keeps the original picture's palette.
- **Local relighting engine** (`lib/relight.sh`): ImageMagick only, no key, no
  upload. A light model for the sun's height grades exposure, colour and
  saturation; where the picture has a sky it gets a new one that keeps the
  photograph's own clouds, generated cloud cover, a low sun's glow and stars,
  then fog, rain or snow. It grades rather than invents: it cannot switch on a
  city's lights or turn a night photograph into day.
- **Optional AI keyframes**, with your own keys. Claude studies each picture
  once and writes a scene bible (what must never change, which lights come on
  after dark, how the place looks in fog or snow, a caption for each time of
  day), then checks every painted keyframe against the original and sends a
  bad one back once. Gemini or OpenAI repaints the picture for each part of the
  day and each sky the forecast brings; every hour shows the nearest keyframe
  graded to the exact height of the sun. The AI pass runs as its own job
  (`bing-wallpaper scene --ahead`, ten-minute deadline), never inside a
  refresh, and within the AI paintings a day you allow. A rejected key or a spent quota pauses that
  provider for the day; a request that never reached it (offline, or an upload cut off)
  or that it failed itself (a server error) costs nothing and leaves it alone
  for an hour, and so does a scene bible Claude did not answer in time.
  Whatever is not painted is relit locally. Settings changed while a pass runs take effect before
  its next upload, and the scene bible, with the keyframes that follow it,
  waits (up to three hours) for Bing's story of the picture.
- **A daily AI allowance.** **AI paintings a day** in the panel
  (`aiDailyLimit`) sets how much AI the living scene may use: Off, 4, 8 (the
  default), 12 or 24 paintings, or up to 48 with
  `bing-wallpaper set aiDailyLimit N`. Every request takes its share before it
  is sent (a retry the critic asks for counts as a painting) and gets it back
  only when the request cost nothing (offline, an upload cut off, or a rate
  limit or server error after retries). Claude stays within the same number
  plus two: a check per painting and two tries a day at a scene bible. At the
  limit the rest of the day is relit locally, and the count starts again at
  midnight on your computer. Off (`0`, or `off`) sends nothing to any AI
  service, even with keys stored, and so does a value in `shell.json` it
  cannot read (`false`, `-1`, `"none"`) or a `shell.json` that is not valid
  JSON; only a missing or empty one is the default 8.
  The panel and `bing-wallpaper ai-key status`
  show today's use with an estimated cost at December 2026 list prices (none
  for a model the plugin has no price for; the limit still applies), and
  storing a key says what it will use.
- The first time the living scene changes the wallpaper, one notification
  says so and where to switch it off (none with `notify=false`).
- **Living layer.** A click-through window per screen on the Bottom layer,
  above Omarchy's wallpaper and below every window, shows the hour's frame with
  a slow drift and eight-second crossfades between hours, with rain that leans
  in the wind, snow, fog banks, lightning and twinkling stars kept to the sky,
  heat haze shimmering along the horizon in gusts on a scorching dry afternoon
  (from a feels-like of 35 °C / 95 °F, with Motion on; a GPU shader, no AI,
  left out where the shell draws without one),
  and a quiet caption with the place, the time and the weather (`sceneLayer`,
  `sceneMotion`, `sceneCaption`). Its motion pauses whenever a window or a
  special workspace is open, it stops drawing under a fullscreen app, and it
  steps aside when the wallpaper on screen is not the scene's.
  `sceneMotion=false` makes it a transparent weather-only overlay.
- **Through the day** in the panel: the frame on screen, the sun and weather
  in a line with the Open-Meteo credit, a filmstrip of today's hourly frames,
  and which engine painted them. New controls: the living scene's switch and,
  beside it, AI paintings a day with today's use; the AI provider and critic;
  its clock, units, motion, weather layer and caption. The location is shown
  with a hint for setting it.
- Commands: `bing-wallpaper scene [--ahead] [--at EPOCH]`, `bing-wallpaper day
  [--sky S] [FILE]` (today hour by hour as a contact sheet), and
  `bing-wallpaper ai-key <anthropic|gemini|openai> [--remove]` (the key is read
  from stdin) with `ai-key status`. IPC: `scene` and `ahead`.
- Settings: `scene`, `sceneClock`, `sceneLocation`, `sceneLayer`,
  `sceneMotion`, `sceneCaption`, `units`, `aiProvider`, `aiModel`,
  `aiClaudeModel`, `aiCritic`, `aiDailyLimit`.
- **A new preview and README animations** showing the living scene: one
  picture relit from dawn to night (`preview.jpg`, which replaces
  `preview.png` as the marketplace preview), a day hour by hour, a storm, snow
  and stars on the living layer, and heat haze close up.
- **`tests/omarchy-check.sh`**, run on an Omarchy machine after each
  `omarchy update`: Omarchy's manifest validator and widget preview, every
  `qs.Commons` member and `qs.Ui` component the QML uses checked by name
  against the installed shell, the running shell's log for this plugin's
  errors, ShellCheck and the tests.
- Tests: `tests/run.sh` checks the sun against reference ephemerides, the
  weather codes, geocoding and forecasts from fixtures, the AI clients against
  a mock `curl`, the relighting engine, settings validation, the panel's
  logic (with `node`), and the README against the code, without network or
  keys. CI runs them on a pinned Ubuntu 24.04 runner (the sun, the picture
  analysis and the location parser under both gawk and mawk), and ShellCheck
  now covers `lib/` and `tests/` too.

### Changed

- The service also checks every minute whether the hour has turned (a resume
  from suspend included) and refreshes the scene when it has.
- The lock screen's caption also shows over the hourly frame.
- New network hosts, all https-only with size-capped responses:
  `www.bing.com/hp/api/model` once a day for the picture's story and
  coordinates (hourly while the picture's entry is missing);
  `api.open-meteo.com` and `geocoding-api.open-meteo.com` while the scene is
  on; `geo.omarchy.org` at most every six hours with `sceneLocation=auto` and
  no usable place set for Omarchy's weather; and
  only with a key stored and AI paintings a day not Off, `api.anthropic.com`,
  `generativelanguage.googleapis.com` and `api.openai.com`. The README's
  Privacy section lists what goes where.
- The manifest description mentions the living scene.
- An untouched copy of the lock screen design is refreshed on the next tick
  after an upgrade, not with the next day's picture.
- `help` and `fetch --help` print the whole usage block again, however long it
  grows.

### Fixed

- The script read its settings only from a widget in the bar's left, center
  or right section. Omarchy 4 also has centerBegin, centerEnd and tray, and
  `omarchy plugin add` puts this widget in centerEnd, beside the clock, by
  default: there every setting changed in the panel was ignored by the
  refreshes, and `bing-wallpaper set` changed nothing. Settings are now found
  in every section (and in an entry written as the bare id).
- `bing-wallpaper set` with the plugin disabled (no entry in `shell.json`)
  changed nothing and still exited 0, and `set screensaver false` then drew
  the plugin's art from the defaults over yours. It now says there is no entry
  (or that `shell.json` cannot be read) and fails, and it waits for a refresh
  already running instead of racing it.
- Settings switched off in `shell.json` (`false`) were read back as their
  defaults, so `screensaver`, `applyTheme`, `notify`, `updateCheck` and the
  other switches that default to on could not be turned off: the panel showed
  them off while the script carried on. A `false` stored under 0.7.0 takes
  effect with this release: a screensaver switched off then, for one, now
  gets your own art back. `bing-wallpaper status` and the archive had the same
  problem with false values. Reported by theadlee (#4).
- A `shell.json` that could not be read (a hand edit that broke it, in any
  widget's entry) made every refresh run on the defaults: Bing's theme went
  over yours with `applyTheme` off, your lock screen design was handed back,
  and so on. Refreshes now change nothing until it is fixed, and `apply`,
  `next` and `lock-screen` say why.
- The oldest picture of the week, picked in the panel, could be deleted from
  the theme's backgrounds as soon as it went up, leaving the wallpaper pointing
  at nothing: pictures were kept by this computer's clock, and Bing's en-US day
  is behind it in Europe and Asia in the morning. Pictures now go by their
  dates with a day's grace, and the picture in use and the wallpaper are never
  removed.
- With Aether missing or a theme that failed, the panel said the theme was up
  to date after the next check that found no new picture.
- With a long `retentionDays`, the backgrounds folder could reach its 400 MiB
  cap, and then no new picture was downloaded again, even after a shorter
  retention was set. The oldest pictures now make room.
- A refresh cut off partway (a shell restart, say) left the panel saying
  "Fetching today's image…" until the next picture.
- `bing-wallpaper set` on a `shell.json` that is a link (a dotfiles checkout)
  replaced the link with a copy only you could read; it now writes where the
  link leads and keeps its permissions.
- Numbers with a leading zero: `set lightStart 08` (or `09`) failed with an
  arithmetic error, and `set retentionDays 0400` was range-checked as octal
  256 but stored as 400, which the next run then ignored. Numbers are now
  read as decimal wherever they come from.
- The panel reads theme colours as `Commons.Color`, as Omarchy's own panels
  do: a bare `Color` can resolve to something else in a panel's scope, and drew
  nothing in Omarchy's preview. Thanks to neuromante (#2).

### Security

- API keys live one per file in `~/.config/bing-wallpaper/keys/` (directory
  0700, files 0600, symlinks and other owners' files ignored), never in
  `shell.json` and never on a command line: `curl` reads the auth header from a
  0600 file and request bodies from files, so neither a key nor the picture
  appears in `ps`. Claude's answers are cut to a fixed schema and lengths
  before they reach a prompt or the screen, and everything from Bing, the
  weather service or a model is shown as plain text.
- `awk` joins the tools resolved to an absolute path, and the script runs with
  `LC_NUMERIC=C` so fractions keep their decimal point in every locale.

## [0.7.0] - 2026-10-16

### Added

- **Update notice.** Omarchy plugins only update when their owner runs
  `omarchy plugin update`, so installs quietly fall behind. Once a day the
  plugin now asks GitHub for this repository's latest release and, when it is
  newer than the version running, shows "Version x.y.z is available — run:
  omarchy plugin update …" in the panel and sends one notification per
  release. It never downloads or installs anything. Only the tag name is read,
  and only when it is a plain `x.y.z`; the response is size-capped like Bing's,
  and a failed request still counts as the day's check. On by default; turn it
  off with **Tell me about updates** in the panel or `updateCheck=false`.
- `bing-wallpaper check-update` asks right away.

### Fixed

- `bing-wallpaper help` was broken in 0.6.0 (a missing space in the usage
  printer).

## [0.6.0] - 2026-10-10

### Added

- **Lock screen.** A new `lockScreen` setting (off by default, **Show on lock
  screen** in the panel) adds a "Bing" design to
  [Lock Screen Explorer](https://github.com/SirJul1337/omarchy-lock-explorer)
  and switches to it: today's picture sharp and full screen, a large clock, and
  the title, place and photographer in the corner. The design ships as
  `lock/Bing.qml` and is copied to `~/.config/omarchy/lock-designs/`; Explorer
  keeps doing all the locking and authentication. The picture follows the
  wallpaper on its own, the caption is read live from `state.json` and hidden
  when the wallpaper is not Bing's, and turning the setting off restores the
  previous design. An edited copy of the design is never overwritten or removed.
- `bing-wallpaper lock-screen` re-applies the setting from the command line.

### Changed

- Renamed to **Bing Wallpaper, Theme, Screensaver & Lock Screen** (the plugin
  id, settings and install path are unchanged), with a manifest description
  and README opening that name all four places the picture goes.

## [0.5.4] - 2026-09-14

### Security

- **Execution boundary.** Nothing is launched by bare name through an inherited
  `PATH` any more. The service starts `/usr/bin/bash` with a cleared
  environment and an explicit allowlist (`PATH` pinned to trusted system
  directories, plus only the session variables the theme, browser and
  notification helpers need); the script pins `PATH` again on its own side,
  drops the command hash, and resolves `curl`, `jq`, `file`, `head`, `stat` and
  `mv` to absolute paths under those directories. A writable directory early on
  somebody's `PATH` can no longer decide what an unattended refresh runs.
- **Lifecycle ownership.** Jobs run under `timeout`, which puts them in their
  own process group: a refresh has a 300 second deadline, `TERM` escalates to
  `KILL` after 10 seconds, and both reach everything the script spawned instead
  of orphaning it. The parallax daemon gets the same group with the deadline
  disabled, the script terminates its own background children on a signal, and
  the service tears both down when it is destroyed, so a shell restart no
  longer leaves a process tree behind.
- **Output ceilings.** The service collected the script's stderr into a buffer
  with no limit of its own. The script now caps its own stdout and stderr at
  64 KiB for the subcommands the service drives, draining past the ceiling
  rather than closing so a chatty helper still runs to completion.
- **One path for remote strings.** The bar widget and panel no longer launch a
  browser or a file manager themselves. Every action is a subcommand of
  `bin/bing-wallpaper` (`open`, the new `backgrounds`), so a link from Bing
  meets `sanitize_link` on one path however it was triggered, and the handler
  is resolved under the trusted directories rather than through `PATH`.

### Added

- `bing-wallpaper backgrounds` opens the generated backgrounds folder, and is
  what the panel's Wallpapers button now calls.

### Fixed

- The detail panel could not be closed, and held the pointer and keyboard
  hostage until the shell was restarted. Omarchy hands third-party plugins
  `PluginBarApi` as their `bar`, where `centerHoverRevealSuppressed` is
  readonly, so assigning to it threw and aborted `close()` before the panel
  state was cleared — leaving the panel's full-screen layer surface mapped and
  swallowing every click. The suppression now goes through
  `setCenterHoverRevealSuppressed()`, which both the plugin and first-party bar
  APIs provide.

## [0.5.3] - 2026-09-10

### Security

- Every network response now has a hard byte ceiling enforced at the producer:
  256 KiB for the metadata call, 25 MiB per picture, and the backgrounds folder
  as a whole is capped at 400 MiB. An oversized or endless response is cut off
  and discarded before `jq`, `file`, ImageMagick, Aether or the panel see any
  of it. Downloads are https-only, and the image path from the metadata must
  have the shape Bing uses.
- The story link from Bing's metadata is accepted only as an https URL on
  bing.com with no credentials or explicit port. It is checked before it is
  stored, again before `bing-wallpaper open` launches a browser, and once more
  in the panel and bar widget. Anything else shows no story button.

## [0.5.2] - 2026-09-04

### Changed

- The panel may grow taller on screens with room for it, so the screensaver
  settings added in 0.5.0 are not pushed below the fold.
- New screenshots: the screensaver in colour with depth and captions, and the
  panel with the new controls.

## [0.5.1] - 2026-09-04

### Fixed

- With `screensaverStyle` on `auto`, adding the `--existing-color-handling`
  flag to `omarchy-screensaver` now switches the art to colour on the next
  fetch instead of waiting for the next picture.

## [0.5.0] - 2026-09-04

### Added

- **Colour screensaver.** The art can now carry the photograph's own colours:
  every cell is written as a truecolor escape, so a blue sky, a green marsh and
  a red-and-white lighthouse read as exactly that, and the art matches the
  theme by construction since both come from the same pixels. `ttfx` keeps the
  colours only when `omarchy-screensaver` passes `--existing-color-handling`,
  which stock Omarchy 4.0 does not yet; see *Colour* in the README for the
  one-line change and how the plugin falls back to plain glyphs until then.
- **Depth.** The `depth` style finds the horizon, fades distant ground toward
  the sky's haze and gives near cells heavier glyphs, so a landscape has a
  foreground, a middle and a far away instead of one flat texture. Close-ups
  with no horizon are rendered flat, deliberately.
- **Parallax drift.** With `depth`, five frames shifted by distance are
  rendered and `bing-wallpaper parallax` (kept running by the service) swaps
  the next one in every time the screensaver begins a new effect, so the camera
  seems to drift slowly through the scene between dissolves. Off with
  `screensaverParallax`.
- **Caption.** The picture's title and place are centred under the art, so a
  lighthouse four cells wide still gets named. Off with `screensaverCaption`.
- `screensaverStyle` (`auto`, `depth`, `color`, `mono`; default `auto`), panel
  controls for style, caption and parallax, and `bing-wallpaper parallax
  [--step | --reset]`.

### Changed

- The screensaver is re-rendered when any screensaver setting changes, not
  only the size, and takes the fresh title and place when a new picture lands.
- `state.json` gains `screensaverStyle`, `screensaverStyleSetting`,
  `screensaverColor`, `screensaverCaption`, `screensaverParallax`,
  `screensaverFrames` and `screensaverSums`; the panel's status line says which
  style is actually on screen and why.

## [0.4.0] - 2026-09-03

### Added

- **The whole week from the first run.** One fetch now asks Bing for the last
  eight days and downloads the seven the plugin keeps, so the archive is full
  out of the box instead of filling up over a week. Today's picture is applied
  first; the rest come down behind it.
- **Palette previews.** The panel shows the week as a grid of pictures, each
  with a strip of the palette Aether would build from it. Click one to preview
  its picture and palette in the hero, then **Use this picture** (or Return)
  to switch wallpaper and theme to it; Escape goes back. Palettes are extracted
  once per mode and style and cached in `~/.local/state/bing-wallpaper/archive.json`,
  and recomputed when **Palette mode** or **Palette style** changes.
- `bing-wallpaper apply <date | id | days-ago>` switches to an archived picture
  from the terminal; `bing-wallpaper archive` prints the archive; `open` takes
  an optional picture. `fetch --date YYYY-MM-DD` is the underlying primitive.
- `omarchy-shell io.github.chrisandtre.bing-wallpaper apply <when>` IPC call.

### Fixed

- **Open story** and **Wallpapers** in the panel, and right-click on the bar
  pill, did nothing: they called a `shellQuote` helper the bar does not have,
  so the click handlers threw. They now launch through the shell's argv runner.

## [0.3.0] - 2026-09-03

### Added

- **Screensaver support, on by default.** Today's picture is rendered as ASCII
  art into `~/.config/omarchy/branding/screensaver.txt`, so the Omarchy
  screensaver dissolves the day's photograph instead of the logo, using the
  same random `ttfx` effects as before. `screensaverSize` picks the art size,
  and the toggle takes effect immediately rather than waiting for the next
  scheduled fetch.
- Because this is on by default, the plugin replaces the screensaver art on its
  first run. Whatever was there is copied to
  `~/.local/state/bing-wallpaper/screensaver.txt.orig` first and restored
  exactly when the setting is turned off, and art you have edited yourself is
  never overwritten.
- `bing-wallpaper install-deps` installs ImageMagick, which the screensaver
  needs and a stock Omarchy box does not necessarily have.
- Screensaver screenshots in the README

## [0.2.0] - 2026-09-03

### Added

- `bing-wallpaper fetch --day N` applies the picture (and theme) from up to
  seven days ago. The choice holds until tomorrow's image arrives.
- Showcase screenshots in the README

### Changed

- Renamed to "Bing Wallpaper & Theme" and explained how this differs from the
  other Bing wallpaper plugins in the marketplace

## [0.1.0] - 2026-09-03

### Added

- Daily fetch of the Bing image of the day for a configurable market
- Generated **Bing** theme built from each image with Aether, in dark, light,
  or automatic (light by day) palettes
- Bar widget showing the image title, with a detail panel: preview, credit,
  story link, refresh, wallpapers folder, and settings
- Background service with idempotent scheduling that survives suspend and
  offline stretches
- Seven-day image retention with automatic pruning
- Wallpaper-only mode for people who want to keep their own theme
- `bin/bing-wallpaper` CLI: `fetch`, `status`, `settings`, `set`, `open`, `next`

[0.8.0]: https://github.com/chrisandtre/omarchy-bing-wallpaper/compare/v0.7.0...v0.8.0
[0.7.0]: https://github.com/chrisandtre/omarchy-bing-wallpaper/compare/v0.6.0...v0.7.0
[0.6.0]: https://github.com/chrisandtre/omarchy-bing-wallpaper/compare/v0.5.4...v0.6.0
[0.5.4]: https://github.com/chrisandtre/omarchy-bing-wallpaper/compare/v0.5.3...v0.5.4
[0.5.3]: https://github.com/chrisandtre/omarchy-bing-wallpaper/compare/v0.5.2...v0.5.3
[0.5.2]: https://github.com/chrisandtre/omarchy-bing-wallpaper/compare/v0.5.1...v0.5.2
[0.5.1]: https://github.com/chrisandtre/omarchy-bing-wallpaper/compare/v0.5.0...v0.5.1
[0.5.0]: https://github.com/chrisandtre/omarchy-bing-wallpaper/compare/v0.4.0...v0.5.0
[0.4.0]: https://github.com/chrisandtre/omarchy-bing-wallpaper/compare/v0.3.0...v0.4.0
[0.3.0]: https://github.com/chrisandtre/omarchy-bing-wallpaper/compare/v0.2.0...v0.3.0
[0.2.0]: https://github.com/chrisandtre/omarchy-bing-wallpaper/compare/v0.1.0...v0.2.0
[0.1.0]: https://github.com/chrisandtre/omarchy-bing-wallpaper/releases/tag/v0.1.0
