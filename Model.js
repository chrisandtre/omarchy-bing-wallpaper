.pragma library

// Shared, UI-free helpers for the Bing Wallpaper plugin. Settings names and
// defaults mirror bin/bing-wallpaper; keep the three in sync.

var PLUGIN_ID = "io.github.chrisandtre.bing-wallpaper"
var ICON = "󰋩"          // nf-md-image

var MARKETS = [
  { value: "en-US", label: "United States" },
  { value: "en-GB", label: "United Kingdom" },
  { value: "en-CA", label: "Canada" },
  { value: "fr-CA", label: "Canada (French)" },
  { value: "en-AU", label: "Australia" },
  { value: "en-NZ", label: "New Zealand" },
  { value: "en-IN", label: "India" },
  { value: "de-DE", label: "Germany" },
  { value: "fr-FR", label: "France" },
  { value: "es-ES", label: "Spain" },
  { value: "it-IT", label: "Italy" },
  { value: "pt-BR", label: "Brazil" },
  { value: "ja-JP", label: "Japan" },
  { value: "zh-CN", label: "China" }
]

var MODES = [
  { value: "dark", label: "Dark" },
  { value: "light", label: "Light" },
  { value: "auto", label: "Auto (light by day)" }
]

var EXTRACT_MODES = [
  { value: "normal", label: "Normal (faithful)" },
  { value: "colorful", label: "Colorful" },
  { value: "muted", label: "Muted" },
  { value: "pastel", label: "Pastel" },
  { value: "bright", label: "Bright" },
  { value: "material", label: "Material" },
  { value: "analogous", label: "Analogous" },
  { value: "monochromatic", label: "Monochromatic" },
  { value: "high-contrast", label: "High contrast" }
]

// Terminal cells are about 2.3x taller than they are wide, so a 16:9 picture
// needs roughly four times as many columns as rows to look square. These all
// hold that ratio. "Medium" is the default because it still fits the smallest
// canvas worth planning for -- a 1080p screen at the screensaver's font size
// is about 133x32 cells.
// "auto" is colour with depth wherever Omarchy's screensaver keeps colour, and
// plain glyphs where it does not (see README, "Colour").
var SCREENSAVER_STYLES = [
  { value: "auto", label: "Auto" },
  { value: "depth", label: "Colour with depth" },
  { value: "color", label: "Colour" },
  { value: "mono", label: "Plain glyphs" }
]

var SCREENSAVER_SIZES = [
  { value: "80x20", label: "Small" },
  { value: "120x29", label: "Medium" },
  { value: "160x39", label: "Large" },
  { value: "200x48", label: "Extra large" }
]

// The story link is validated by bin/bing-wallpaper before it reaches state,
// and again here before it reaches a browser: https, bing.com, nothing else.
function safeLink(link) {
  var s = String(link || "")
  return /^https:\/\/(www\.)?bing\.com(\/[\x21-\x7e]*)?$/.test(s) && s.split("/")[2].indexOf("@") < 0 ? s : ""
}

function parseState(text) {
  try {
    var parsed = JSON.parse(String(text || ""))
    return parsed && typeof parsed === "object" ? parsed : {}
  } catch (e) {
    return {}
  }
}

function optionLabel(options, value, fallback) {
  for (var i = 0; i < options.length; i++) {
    if (options[i].value === value) return options[i].label
  }
  return fallback !== undefined ? fallback : String(value || "")
}

function truncate(text, max) {
  var s = String(text || "")
  if (max <= 0 || s.length <= max) return s
  return s.slice(0, Math.max(1, max - 1)).replace(/\s+$/, "") + "…"
}

// Text shown in the bar pill.
function barLabel(state, showTitle, maxChars) {
  var title = state && state.title ? String(state.title) : ""
  if (!showTitle || title === "") return ICON
  return ICON + "  " + truncate(title, maxChars)
}

// "Wednesday, September 3" style date from the state's YYYY-MM-DD.
function prettyDate(iso) {
  if (!iso) return ""
  var parts = String(iso).split("-")
  if (parts.length !== 3) return String(iso)
  var d = new Date(Number(parts[0]), Number(parts[1]) - 1, Number(parts[2]))
  return Qt.formatDate(d, "dddd, MMMM d")
}

// "Today", "Yesterday", then the weekday, for the archive cards.
function dayLabel(iso) {
  if (!iso) return ""
  var parts = String(iso).split("-")
  if (parts.length !== 3) return String(iso)
  var d = new Date(Number(parts[0]), Number(parts[1]) - 1, Number(parts[2]))
  var now = new Date()
  var today = new Date(now.getFullYear(), now.getMonth(), now.getDate())
  var diff = Math.round((today.getTime() - d.getTime()) / 86400000)
  if (diff === 0) return "Today"
  if (diff === 1) return "Yesterday"
  return Qt.formatDate(d, "ddd")
}

// Copyright strings look like "Place, Country (© Photographer/Agency)".
function splitCopyright(copyright) {
  var s = String(copyright || "")
  var m = s.match(/^(.*?)\s*\((©[^)]*)\)\s*$/)
  if (!m) return { place: s, credit: "" }
  return { place: m[1], credit: m[2] }
}

function statusLine(state) {
  if (!state || !state.status) return "Waiting for first fetch…"
  if (state.status === "fetching") return "Fetching today's image…"
  if (state.status === "error") return state.error || "Something went wrong"
  var theme = String(state.theme || "")
  if (theme === "aether-missing") return "Aether is not installed; wallpaper only"
  if (theme === "failed" || theme === "apply-failed") return "Theme generation failed; wallpaper only"
  if (theme === "pending") return "Theme not applied yet; it goes on at the next refresh"
  if (state.applyTheme === false || state.applyTheme === "false") return "Wallpaper only (re-theming is off)"
  return "Theme and wallpaper up to date"
}

// Second status line, only when the screensaver has something to say.
function screensaverLine(state) {
  if (!state) return ""
  var status = String(state.screensaver || "")
  if (status === "magick-missing")
    return "Screensaver needs ImageMagick — run: bing-wallpaper install-deps"
  if (status === "failed") return "Screensaver art could not be rendered"
  if (status !== "applied") return ""
  var style = String(state.screensaverStyle || "mono")
  var wanted = String(state.screensaverStyleSetting || "auto")
  var color = state.screensaverColor === true || state.screensaverColor === "true"
  var parallax = state.screensaverParallax === true || state.screensaverParallax === "true"
  if (style === "mono" && wanted === "auto" && !color)
    return "Screensaver shows today's picture in plain glyphs; colour needs Omarchy's ttfx colour flag (see README)"
  if (style !== "mono" && !color)
    return "Screensaver art is in colour, but this Omarchy strips colour (see README)"
  if (style === "depth")
    return "Screensaver shows today's picture in colour with depth" + (parallax ? ", drifting between effects" : "")
  if (style === "color") return "Screensaver shows today's picture in colour"
  return "Screensaver shows today's picture"
}

// Shown only when GitHub has a newer release than the one running. The
// version was checked to be a plain x.y.z before it reached state.json.
function updateLine(state) {
  if (!state || !(state.updateAvailable === true || state.updateAvailable === "true")) return ""
  var latest = String(state.updateLatest || "")
  if (!/^[0-9]{1,4}\.[0-9]{1,4}\.[0-9]{1,4}$/.test(latest)) return ""
  return "Version " + latest + " is available — run: omarchy plugin update " + PLUGIN_ID
}

// Lock screen status, only when the setting is on.
function lockScreenLine(state) {
  if (!state) return ""
  var status = String(state.lockScreen || "")
  if (status === "applied") return "Lock screen shows today's picture (Lock Screen Explorer design \"Bing\")"
  if (status === "failed") return "Could not set up the Bing lock screen design"
  if (status === "no-explorer") return "Lock screen design needs Lock Screen Explorer"
  return ""
}

// The chips drawn under a picture to preview its theme: the background with
// "Aa" in the foreground colour, then the accent and the six ANSI hues.
var SWATCH_KEYS = ["background", "accent", "color1", "color2", "color3", "color4", "color5", "color6"]

function swatches(colors) {
  if (!colors || typeof colors !== "object") return []
  var out = []
  for (var i = 0; i < SWATCH_KEYS.length; i++) {
    var value = colors[SWATCH_KEYS[i]]
    if (typeof value === "string" && /^#[0-9a-fA-F]{6}$/.test(value))
      out.push({ key: SWATCH_KEYS[i], color: value })
  }
  return out
}

function archiveEntries(archive) {
  return archive && Array.isArray(archive.entries) ? archive.entries : []
}

function findEntry(archive, id) {
  var entries = archiveEntries(archive)
  for (var i = 0; i < entries.length; i++) {
    if (entries[i] && entries[i].id === id) return entries[i]
  }
  return null
}

// The entry describing what is on screen now, built from state.json so the
// hero still works before the archive has been written.
function currentEntry(state) {
  if (!state || !state.imageId) return null
  return {
    id: state.imageId, date: state.date || "", title: state.title || "",
    copyright: state.copyright || "", link: safeLink(state.link), image: state.image || "",
    market: state.market || "", colors: null
  }
}

// Third status line: the archive while it is still coming down.
function archiveLine(state, archive) {
  if (!state) return ""
  var status = String(state.archive || "")
  if (status === "downloading") {
    var progress = state.archiveProgress ? " (" + state.archiveProgress + ")" : ""
    return "Downloading this week's pictures" + progress + "…"
  }
  if (status === "partial") return "Some of this week's pictures could not be downloaded"
  return ""
}

function nextCheckText(state) {
  if (!state || !state.nextCheck) return ""
  var when = new Date(Number(state.nextCheck) * 1000)
  if (isNaN(when.getTime())) return ""
  return "Next check " + Qt.formatTime(when, "HH:mm")
}

// ---- The living scene (scene.json, written by lib/scene.sh)
//
// Everything below reads strings that came from the network or an AI model
// (place names, weather labels, error messages). They are only ever returned
// as text for a Text item with textFormat: Text.PlainText; nothing here builds
// markup, a URL, or a command from them.

var SCENE_CLOCKS = [
  { value: "here", label: "Where I am" },
  { value: "scene", label: "Where the picture is" }
]

var AI_PROVIDERS = [
  { value: "auto", label: "Auto" },
  { value: "gemini", label: "Gemini" },
  { value: "openai", label: "OpenAI" },
  { value: "off", label: "None (captions only)" }
]

// AI paintings a day (the aiDailyLimit setting): 0 is Off.
var AI_LIMIT_DEFAULT = 8
var AI_LIMIT_MAX = 48
var AI_LIMIT_PRESETS = [0, 4, 8, 12, 24]

var UNITS = [
  { value: "auto", label: "Auto" },
  { value: "metric", label: "Metric (°C)" },
  { value: "imperial", label: "Imperial (°F)" }
]

// The sun's place in the day, as lib/scene.sh names it.
var PHASES = [
  { value: "night", label: "Night" },
  { value: "dawn", label: "Dawn" },
  { value: "sunrise", label: "Sunrise" },
  { value: "morning", label: "Morning" },
  { value: "noon", label: "Midday" },
  { value: "afternoon", label: "Afternoon" },
  { value: "sunset", label: "Sunset" },
  { value: "dusk", label: "Dusk" }
]

// The sky classes the engines paint, from Open-Meteo's weather codes.
var SKIES = [
  { value: "clear", label: "Clear" },
  { value: "cloudy", label: "Cloudy" },
  { value: "overcast", label: "Overcast" },
  { value: "fog", label: "Fog" },
  { value: "rain", label: "Rain" },
  { value: "snow", label: "Snow" },
  { value: "storm", label: "Storm" }
]

// Open-Meteo's data is CC BY 4.0: wherever weather text is shown, this goes
// next to it.
var WEATHER_CREDIT = "Weather data by Open-Meteo.com"

var LOCATION_HINT = "Set it in a terminal: bing-wallpaper set sceneLocation \"Lisbon\" (a place, \"lat,lon\", or auto)"

function sceneObject(value) {
  return value && typeof value === "object" && !Array.isArray(value) ? value : {}
}

// A finite number from a JSON number or a plain numeric string, else null.
function sceneNumber(value) {
  if (typeof value === "number") return isFinite(value) ? value : null
  if (typeof value === "string" && /^\s*-?[0-9]+(\.[0-9]+)?\s*$/.test(value)) return Number(value)
  return null
}

// A file the scene points at: an absolute path, nothing else. A relative or
// odd value would otherwise resolve against the plugin's own directory.
function scenePath(path) {
  var s = typeof path === "string" ? path : ""
  return s.charAt(0) === "/" && !/[\x00-\x1f]/.test(s) ? s : ""
}

function sceneLive(scene) {
  return !!scene && scene.enabled === true
}

// file:// URL for a scene file, every path segment escaped (a '#' or '?' in a
// home directory must not turn into a fragment or a query), plus a revision.
// Qt ignores the query when it reads a local file, but its image cache keys
// on the whole URL: a new revision reads the file again.
function sceneUrl(path, revision) {
  var p = scenePath(path)
  if (p === "") return ""
  var parts = p.split("/")
  for (var i = 0; i < parts.length; i++) parts[i] = encodeURIComponent(parts[i])
  var v = String(revision || "").replace(/[^A-Za-z0-9._-]+/g, "-").replace(/^-+|-+$/g, "")
  return "file://" + parts.join("/") + (v !== "" ? "?v=" + v : "")
}

// When lib/scene.sh draws the same hour's frame again (an AI keyframe
// arrived, the weather changed, the weather layer was switched on or off) it
// keeps the file name, so the panel keys its images on what the frame was
// drawn from: the inputs the script signs a frame with (engine, sun, sky,
// cloud cover, intensity, whether the layer animates the rain or snow). They
// hold still while nothing changes, so an unchanged frame is not reloaded
// every time scene.json is rewritten.
function sceneRevision(scene) {
  if (!sceneLive(scene)) return ""
  // The script's own frame signature, when it writes one.
  if (typeof scene.revision === "string" && scene.revision !== "") return scene.revision
  var sun = sceneObject(scene.sun)
  var w = sceneWeather(scene) || {}
  var layer = sceneObject(scene.layer)
  function num(v) { var n = sceneNumber(v); return n === null ? "" : String(n) }
  return [String(scene.engine || ""), String(sun.phase || ""), num(sun.elevation),
          String(w.sky || ""), num(w.cover), num(w.intensity), layer.enabled === true ? "layer" : "still"].join(" ")
}

// A filmstrip frame's revision: the hour's own engine, phase and sky, plus
// the scene's revision for the hour on screen (the only one the script draws
// again).
function hourRevision(hour, scene) {
  var h = sceneObject(hour)
  if (typeof h.revision === "string" && h.revision !== "") return h.revision
  var own = [String(h.engine || ""), String(h.phase || ""), String(h.sky || "")].join(" ")
  var now = sceneHourKey(scene)
  return now !== "" && String(h.hour || "") === now ? own + " " + sceneRevision(scene) : own
}

function phaseLabel(phase) {
  return optionLabel(PHASES, String(phase || ""), "")
}

function skyLabel(sky) {
  return optionLabel(SKIES, String(sky || ""), "")
}

// "auto" means Fahrenheit for the United States market, Celsius elsewhere.
function resolveUnits(units, market) {
  var u = String(units || "auto")
  if (u === "metric" || u === "imperial") return u
  return String(market || "") === "en-US" ? "imperial" : "metric"
}

// "7°C", "45°F", "−3°C"; "" when there is no reading.
function temperature(celsius, units, market) {
  var c = sceneNumber(celsius)
  if (c === null) return ""
  var imperial = resolveUnits(units, market) === "imperial"
  var v = Math.round(imperial ? c * 9 / 5 + 32 : c)
  if (v === 0) v = 0   // no "-0"
  return (v < 0 ? "−" + String(-v) : String(v)) + (imperial ? "°F" : "°C")
}

// The weather object, or null when the scene has none (offline).
function sceneWeather(scene) {
  var w = scene && scene.weather
  return w && typeof w === "object" && !Array.isArray(w) ? w : null
}

// "Mainly clear 7°C": Open-Meteo's label (or the sky class) and temperature.
function weatherText(scene, units, market) {
  var w = sceneWeather(scene)
  if (!w) return ""
  var label = typeof w.label === "string" && w.label !== "" ? truncate(w.label, 40) : skyLabel(w.sky)
  return [label, temperature(w.temperature, units, market)].filter(function(s) { return s !== "" }).join(" ")
}

// "Night  ·  Mainly clear 7°C  ·  Englewood, Colorado"
function sceneLine(scene, units, market) {
  if (!sceneLive(scene)) return ""
  var sun = sceneObject(scene.sun)
  var place = typeof scene.place === "string" ? truncate(scene.place, 60) : ""
  return [phaseLabel(sun.phase), weatherText(scene, units, market), place]
    .filter(function(s) { return s !== "" }).join("  ·  ")
}

// Why there is no living scene right now. `on` is the panel's own reading of
// the setting, so switching it off reads as off at once, before the script
// has caught up. `current` is false while scene.json still describes another
// picture than the one applied (the new one's first frame is not made yet, or
// could not be).
function sceneReasonLine(scene, on, current) {
  if (on && sceneLive(scene) && current !== false) return ""
  if (!on) return "Off: the picture stays as Bing took it, all day"
  if (sceneLive(scene)) return "Today's picture starts following the clock and the weather with the next fetch"
  var reason = scene ? String(scene.reason || "") : ""
  if (reason === "imagemagick-missing") return "The living scene needs ImageMagick — run: bing-wallpaper install-deps"
  if (reason === "no-location") return "Could not tell where you are — run: bing-wallpaper set sceneLocation \"Your city\""
  if (reason === "analysis-failed") return "This picture could not be prepared for relighting, so it stays as it is"
  return "Today's picture starts following the clock and the weather with the next fetch"
}

// This hour's key (YYYYMMDDHH, UTC) from the frame's file name, to mark it in
// the filmstrip.
function sceneHourKey(scene) {
  var m = scenePath(scene && scene.frame).match(/\/frame-([0-9]{10})\.jpg$/)
  return m ? m[1] : ""
}

// The filmstrip: this picture's hourly frames, oldest first, at most 24.
function sceneDay(scene) {
  if (!sceneLive(scene) || !Array.isArray(scene.day)) return []
  var out = []
  for (var i = 0; i < scene.day.length; i++) {
    var d = scene.day[i]
    if (!d || typeof d !== "object" || scenePath(d.thumb) === "") continue
    out.push(d)
  }
  return out.slice(-24)
}

// Local wall-clock time of an epoch, "14:00".
function hourLabel(epoch) {
  var n = sceneNumber(epoch)
  if (n === null || n <= 0) return ""
  var d = new Date(n * 1000)
  if (isNaN(d.getTime())) return ""
  var hh = d.getHours(), mm = d.getMinutes()
  return (hh < 10 ? "0" : "") + hh + ":" + (mm < 10 ? "0" : "") + mm
}

// Tooltip for one filmstrip frame: "14:00  ·  Afternoon  ·  Rain  ·  painted by AI".
function hourTip(hour) {
  var h = sceneObject(hour)
  return [
    hourLabel(h.at), phaseLabel(h.phase), skyLabel(h.sky),
    h.engine === "ai" ? "painted by AI" : (h.engine === "local" ? "relit on this computer" : "")
  ].filter(function(s) { return s !== "" }).join("  ·  ")
}

function sceneHasAiFrames(scene) {
  var day = sceneDay(scene)
  for (var i = 0; i < day.length; i++) if (day[i].engine === "ai") return true
  return false
}

function aiProviderLabel(provider) {
  return optionLabel(AI_PROVIDERS, String(provider || ""), "")
}

function sceneCount(value) {
  var n = sceneNumber(value)
  return n === null || n < 0 ? 0 : Math.floor(n)
}

// The aiDailyLimit setting as bin/bing-wallpaper reads it: 0-48 (leading
// zeros allowed, "08" is 8), "off" for 0, missing or empty the default, and
// anything else 0: a value that cannot be read turns the AI off, not on.
function aiLimit(value) {
  if (value === undefined || value === null || value === "") return AI_LIMIT_DEFAULT
  if (typeof value === "number")
    return isFinite(value) && Math.floor(value) === value && value >= 0 && value <= AI_LIMIT_MAX ? value : 0
  var s = typeof value === "string" ? value : ""
  if (/^[0-9]{1,2}$/.test(s) && Number(s) <= AI_LIMIT_MAX) return Number(s)
  return 0
}

// Cents as dollars: 132 -> "$1.32".
function aiDollars(cents) {
  return "$" + (cents / 100).toFixed(2)
}

// The estimates, as lib/scene.sh works them out (SCENE_AI_CENTS_JQ), from
// scene.json's ai: a price is a number of cents or null (no price), and a
// figure that needs a missing price is null as a whole, never a partial sum.
function aiPrice(value) {
  var n = sceneNumber(value)
  return n === null || n < 0 ? null : n
}

function aiTimes(count, price) {
  if (count === 0) return 0
  return price === null ? null : count * price
}

function aiTotal(parts) {
  var sum = 0
  for (var i = 0; i < parts.length; i++) {
    if (parts[i] === null) return null
    sum += parts[i]
  }
  return sum
}

// A whole day at n paintings: each painted, checked (critic on), and the bible
// tries (one, or as many as were made today, so never below what is spent).
function aiDayCents(ai, n) {
  var a = sceneObject(ai)
  var e = sceneObject(a.estimate)
  var keys = sceneObject(a.keys)
  var count = sceneCount(n)
  if (count === 0) return 0
  var painter = typeof a.painter === "string" && a.painter !== ""
  return aiTotal([
    painter ? aiTimes(count, aiPrice(e.paintingCents)) : 0,
    painter && a.critic === true ? aiTimes(count, aiPrice(e.checkCents)) : 0,
    keys.anthropic === true ? aiTimes(Math.max(sceneCount(a.bibleToday), 1), aiPrice(e.bibleCents)) : 0
  ])
}

// Today's use so far.
function aiSpentCents(ai) {
  var a = sceneObject(ai)
  var e = sceneObject(a.estimate)
  var bible = sceneCount(a.bibleToday)
  return aiTotal([
    aiTimes(sceneCount(a.imagesToday), aiPrice(e.paintingCents)),
    aiTimes(Math.max(sceneCount(a.claudeToday) - bible, 0), aiPrice(e.checkCents)),
    aiTimes(bible, aiPrice(e.bibleCents))
  ])
}

// The AI paintings a day dropdown: the presets, plus a value set in a
// terminal, each with what a whole day of it would cost (when known).
function aiLimitOptions(ai, current) {
  var values = AI_LIMIT_PRESETS.slice()
  var now = aiLimit(current)
  if (values.indexOf(now) < 0) values.push(now)
  values.sort(function(a, b) { return a - b })
  return values.map(function(n) {
    if (n === 0) return { value: "0", label: "Off (no AI)" }
    var label = n + " a day" + (AI_LIMIT_PRESETS.indexOf(n) < 0 ? " (custom)" : "")
    var cents = aiDayCents(ai, n)
    if (cents !== null && cents > 0) label += "  ·  about " + aiDollars(cents)
    return { value: String(n), label: label }
  })
}

// The line under the dropdown: today's use against the allowance, and what it
// has cost so far. `limit` is the setting as the panel has it now.
function aiBudgetLine(ai, limit) {
  var a = sceneObject(ai)
  var n = aiLimit(limit)
  if (n === 0) return "Off: every hour is relit on this computer and nothing is sent to an AI service"
  if (!a.keys || typeof a.keys !== "object") return ""
  var keys = sceneObject(a.keys)
  if (a.unreadable === true) return "AI use today could not be read, so AI waits until tomorrow"
  var image = keys.gemini === true || keys.openai === true
  if (!image && keys.anthropic !== true)
    return "Uses your own API keys, none stored yet: bing-wallpaper ai-key gemini (the README says what it costs)"
  if (!image) return "Claude writes the captions; for paintings, store an image key: bing-wallpaper ai-key gemini"
  if (a.setting === "off")
    return keys.anthropic === true ? "AI provider is None: Claude writes the captions, nothing is painted"
                                   : "AI provider is None: nothing is painted"
  var used = sceneCount(a.imagesToday)
  var unpriced = typeof a.estimate === "object" && a.estimate && typeof a.estimate.unpriced === "string"
    ? truncate(a.estimate.unpriced, 60) : ""
  var spent = unpriced === "" ? aiSpentCents(a) : null
  var money = spent !== null ? "about " + aiDollars(spent) + (used >= n ? "" : " so far") + " (estimate)"
    : "no cost estimate" + (unpriced !== "" ? " for " + unpriced : "")
  if (used > n) return used + " used today, more than " + n + "; the rest of today is relit on this computer"
  if (used === n) return "All " + n + " used today; the rest of today is relit on this computer, more after midnight  ·  " + money
  return "Today: " + used + " of " + n + " used  ·  " + money
}

// How this hour's frame was made and what the AI side is doing:
//   "Relit on this computer — add an AI key for painted frames: bing-wallpaper ai-key gemini"
//   "Painted by AI  ·  Gemini + Claude  ·  3 of 8 today"
function aiLine(scene) {
  if (!sceneLive(scene)) return ""
  var ai = sceneObject(scene.ai)
  var keys = sceneObject(ai.keys)
  var painted = scene.engine === "ai"
  var hour = painted ? "Painted by AI" : "Relit on this computer"
  var provider = aiProviderLabel(ai.provider)
  var used = sceneCount(ai.imagesToday)
  var limit = sceneCount(ai.limit)
  if (ai.on === false) return hour + "  ·  AI is off"
  if (ai.setting === "off") return hour + "  ·  AI painting is off (AI provider: None)"
  if (provider !== "") {
    return (painted ? hour : "Relit on this computer for now") + "  ·  " +
      provider + (keys.anthropic === true ? " + Claude" : "") + "  ·  " + used + " of " + limit + " today"
  }
  if (keys.gemini !== true && keys.openai !== true)
    return hour + " — add an AI key for painted frames: bing-wallpaper ai-key gemini"
  var paused = typeof ai.paused === "string" ? truncate(ai.paused, 80) : ""
  if (paused !== "") return hour + "  ·  AI paused for today: " + paused
  if (ai.unreadable === true) return hour + "  ·  AI use today could not be read; AI waits until tomorrow"
  if (used >= limit) return hour + "  ·  today's " + limit + " AI paintings are used; more after midnight"
  return hour
}

// The last thing that went wrong on the AI side, shown quietly.
function aiNote(scene) {
  if (!sceneLive(scene)) return ""
  var ai = sceneObject(scene.ai)
  if (ai.on === false || ai.setting === "off") return ""
  var error = typeof ai.lastError === "string" ? ai.lastError.replace(/\s+/g, " ").trim() : ""
  return error !== "" ? "Last AI problem: " + truncate(error, 140) : ""
}

// The sceneLocation setting as the panel shows it (read-only; it is free
// text, so it is set from the CLI), with what lib/scene-data.sh made of it and
// where that came from, so a wrong place (a VPN, a stale pin) is plain to see.
// `clock` is the sceneClock setting. auto is the place pinned for Omarchy's
// weather, else the one the network's address gives, else the time zone's
// city; `timezone` is that city alone. A name the geocoder cannot find
// (offline, misspelt) becomes the time zone's city, and a time zone with no
// city (UTC) the picture's own place.
function locationLine(value, scene, clock) {
  var v = String(value === undefined || value === null ? "auto" : value).trim()
  var auto = v === "" || v === "auto"
  var zoneOnly = v === "timezone"
  var typed = auto || zoneOnly ? "" : truncate(v, 80)
  var setting = auto ? "Automatic" : zoneOnly ? "From the system time zone" : typed
  if (!sceneLive(scene)) return setting
  var place = typeof scene.place === "string" ? truncate(scene.place, 60) : ""
  var source = String(scene.placeSource || "")
  var elsewhere = typeof scene.placeElsewhere === "string" ? truncate(scene.placeElsewhere, 60) : ""
  var used = String(scene.clock || "")
  if (String(clock || "here") !== "here") {
    // The picture's place is unknown, so the clock went by the system's.
    return used === "here" && source === "fallback" && place !== ""
      ? "The picture's place is unknown, so following the system time zone: " + place : setting
  }
  if (used === "scene")
    return (auto || zoneOnly ? "No city for this time zone" : "Could not find “" + typed + "”") +
      ", so following the picture's place" + (place !== "" ? ": " + place : "")
  if (used !== "here" || place === "") return setting
  if (auto || zoneOnly) {
    if (source === "omarchy") return place + ", the location set for Omarchy's weather"
    if (source === "network")
      return place + ", found from your network (a VPN can move it; pin yours with omarchy-weather-location --set)"
    if (elsewhere !== "")
      return place + ", from the system time zone: your network says " + elsewhere +
        ", which keeps another clock (a VPN?)"
    return place + ", from the system time zone"
  }
  if (source === "timezone" || source === "fallback") return "Could not find “" + typed + "”, so using " + place
  // A name the geocoder resolved is worth showing next to what was typed.
  return place !== typed && source === "geocode" ? typed + " (" + place + ")" : typed
}
