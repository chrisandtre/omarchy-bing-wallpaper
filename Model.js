.pragma library

// Shared, UI-free helpers for the Bing Wallpaper plugin.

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

var SCENE_CLOCKS = [
  { value: "here", label: "Where I am" },
  { value: "scene", label: "Where the picture is" }
]

var UNITS = [
  { value: "auto", label: "Auto" },
  { value: "metric", label: "Metric (°C)" },
  { value: "imperial", label: "Imperial (°F)" }
]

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

var SKIES = [
  { value: "clear", label: "Clear" },
  { value: "cloudy", label: "Cloudy" },
  { value: "overcast", label: "Overcast" },
  { value: "fog", label: "Fog" },
  { value: "rain", label: "Rain" },
  { value: "snow", label: "Snow" },
  { value: "storm", label: "Storm" }
]

var WEATHER_CREDIT = "Weather data by Open-Meteo.com"
var SWATCH_KEYS = ["background", "accent", "color1", "color2", "color3", "color4", "color5", "color6"]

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

function barLabel(state, showTitle, maxChars) {
  var title = state && state.title ? String(state.title) : ""
  if (!showTitle || title === "") return ICON
  return ICON + "  " + truncate(title, maxChars)
}

function prettyDate(iso) {
  if (!iso) return ""
  var parts = String(iso).split("-")
  if (parts.length !== 3) return String(iso)
  var d = new Date(Number(parts[0]), Number(parts[1]) - 1, Number(parts[2]))
  return Qt.formatDate(d, "dddd, MMMM d")
}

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
  if (state.applyTheme === false || state.applyTheme === "false") return "Wallpaper only (re-theming is off)"
  return "Theme and wallpaper up to date"
}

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
    return "Screensaver shows today's picture in plain glyphs"
  if (style === "depth")
    return "Screensaver shows today's picture in colour with depth" + (parallax ? ", drifting between effects" : "")
  if (style === "color") return "Screensaver shows today's picture in colour"
  return "Screensaver shows today's picture"
}

function updateLine(state) {
  if (!state || !(state.updateAvailable === true || state.updateAvailable === "true")) return ""
  var latest = String(state.updateLatest || "")
  if (!/^[0-9]{1,4}\.[0-9]{1,4}\.[0-9]{1,4}$/.test(latest)) return ""
  return "Version " + latest + " is available — run: omarchy plugin update " + PLUGIN_ID
}

function lockScreenLine(state) {
  if (!state) return ""
  var status = String(state.lockScreen || "")
  if (status === "applied") return "Lock screen shows today's picture (Lock Screen Explorer design \"Bing\")"
  if (status === "failed") return "Could not set up the Bing lock screen design"
  if (status === "no-explorer") return "Lock screen design needs Lock Screen Explorer"
  return ""
}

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

function currentEntry(state) {
  if (!state || !state.imageId) return null
  return {
    id: state.imageId, date: state.date || "", title: state.title || "",
    copyright: state.copyright || "", link: safeLink(state.link), image: state.image || "",
    market: state.market || "", colors: null
  }
}

function archiveLine(state) {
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

// ---- Weather & atmosphere helpers

function sceneObject(value) {
  return value && typeof value === "object" && !Array.isArray(value) ? value : {}
}

function sceneNumber(value) {
  if (typeof value === "number") return isFinite(value) ? value : null
  if (typeof value === "string" && /^\s*-?[0-9]+(\.[0-9]+)?\s*$/.test(value)) return Number(value)
  return null
}

function sceneLive(scene) {
  return !!scene && scene.enabled === true
}

function phaseLabel(phase) {
  return optionLabel(PHASES, String(phase || ""), "")
}

function skyLabel(sky) {
  return optionLabel(SKIES, String(sky || ""), "")
}

function resolveUnits(units, market) {
  var u = String(units || "auto")
  if (u === "metric" || u === "imperial") return u
  return String(market || "") === "en-US" ? "imperial" : "metric"
}

function temperature(celsius, units, market) {
  var c = sceneNumber(celsius)
  if (c === null) return ""
  var imperial = resolveUnits(units, market) === "imperial"
  var v = Math.round(imperial ? c * 9 / 5 + 32 : c)
  if (v === 0) v = 0
  return (v < 0 ? "−" + String(-v) : String(v)) + (imperial ? "°F" : "°C")
}

function sceneWeather(scene) {
  var w = scene && scene.weather
  return w && typeof w === "object" && !Array.isArray(w) ? w : null
}

function weatherText(scene, units, market) {
  var w = sceneWeather(scene)
  if (!w) return ""
  var label = typeof w.label === "string" && w.label !== "" ? truncate(w.label, 40) : skyLabel(w.sky)
  return [label, temperature(w.temperature, units, market)].filter(function(s) { return s !== "" }).join(" ")
}

function sceneBadge(scene, units, market) {
  if (!sceneLive(scene)) return ""
  var w = weatherText(scene, units, market)
  var sun = sceneObject(scene.sun)
  var parts = w !== "" ? [w] : [phaseLabel(sun.phase)]
  return parts.filter(function(s) { return s !== "" }).join("  ·  ").toUpperCase()
}

function sceneLine(scene, units, market) {
  if (!sceneLive(scene)) return ""
  var sun = sceneObject(scene.sun)
  var place = typeof scene.place === "string" ? truncate(scene.place, 60) : ""
  return [phaseLabel(sun.phase), weatherText(scene, units, market), place]
    .filter(function(s) { return s !== "" }).join("  ·  ")
}

function aiStatusLine(scene) {
  if (!sceneLive(scene)) return ""
  var ai = sceneObject(scene.ai)
  if (ai.hasKey !== true) return ""
  var painter = typeof ai.painter === "string" && ai.painter !== ""
    ? ai.painter.charAt(0).toUpperCase() + ai.painter.slice(1) : ""
  if (ai.enabled === false) return "Optional AI repainting is paused"
  var used = Math.max(0, Math.floor(sceneNumber(ai.imagesToday) || 0))
  var limit = Math.max(0, Math.floor(sceneNumber(ai.limit) || 0))
  var line = (scene.engine === "ai" ? "AI repainted" : "GPU atmosphere") +
    (painter !== "" ? "  ·  " + painter + " (" + used + "/" + limit + " today)" : "")
  var err = typeof ai.lastError === "string" ? ai.lastError.trim() : ""
  return err !== "" ? line + "  ·  " + truncate(err, 80) : line
}
