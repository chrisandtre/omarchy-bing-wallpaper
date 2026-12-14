import QtQuick
import QtQuick.Effects
import "../Model.js" as Model

// The living layer's caption, bottom left and quiet: a line about the scene
// (the AI's line for this hour when there is one, otherwise one made from the
// time of day and the sky), then the place, the time there and the weather,
// then the weather data's credit. Every string comes from the network or a
// model, so all of it is plain text, stripped of control characters and
// capped in length.
//
// Plain QtQuick (plus the plugin's plain-JavaScript Model.js). The owner
// decides the units ("metric" | "imperial"), whether the screen is covered
// (`paused`, for a screen nobody can see, stops the minute clock), and the font.
Item {
  id: root

  // Parsed scene.json.
  property var scene: ({})
  property string units: "metric"
  property bool paused: false
  property string fontFamily: ""

  // Sizes are designed on a 1080-pixel-tall screen.
  property real unit: 1

  property date now: new Date()

  implicitWidth: column.implicitWidth
  implicitHeight: column.implicitHeight
  width: column.width
  height: column.height

  // C0/C1 controls and the Unicode line and paragraph separators.
  readonly property var controls: new RegExp("[\\u0000-\\u001f\\u007f-\\u009f\\u2028\\u2029]+", "g")

  function clean(value, max) {
    if (value === undefined || value === null) return ""
    var s = String(value).replace(root.controls, " ").replace(/\s+/g, " ").trim()
    return s.length > max ? s.slice(0, max - 1).trim() + "…" : s
  }

  readonly property var sun: scene && scene.sun ? scene.sun : ({})
  readonly property var weather: scene && scene.weather ? scene.weather : null
  readonly property string phase: clean(sun.phase, 16)
  readonly property string sky: weather ? clean(weather.sky, 16) : ""

  readonly property var atPhase: ({
    night: "at night", dawn: "at dawn", sunrise: "at sunrise", morning: "this morning",
    noon: "at midday", afternoon: "this afternoon", sunset: "at sunset", dusk: "at dusk"
  })

  // When the script has no line for this hour: the sky and the time of day.
  function fallback() {
    var when = atPhase[phase] || ""
    switch (sky) {
    case "rain": return when ? "Rain " + when : "Rain"
    case "storm": return when ? "A storm " + when : "A storm"
    case "snow": return when ? "Snow falling " + when : "Snow falling"
    case "fog": return when ? "Fog " + when : "Fog"
    case "overcast": return when ? "Grey skies " + when : "Grey skies"
    case "cloudy": return phase === "night" ? "Clouds drifting through the night" : (when ? "Clouds passing " + when : "Clouds passing")
    }
    switch (phase) {
    case "night": return "A clear night"
    case "dawn": return "First light"
    case "sunrise": return "Sunrise"
    case "morning": return "A clear morning"
    case "noon": return "Midday light"
    case "afternoon": return "Afternoon light"
    case "sunset": return "Sunset"
    case "dusk": return "Dusk"
    }
    return ""
  }

  readonly property string headline: {
    var c = clean(scene ? scene.caption : "", 160)
    return c !== "" ? c : fallback()
  }

  // The panel's own formatting ("7°C", "−3°C", "45°F"), so the two read
  // the same; Model.js is plain JavaScript.
  function temperature(value) {
    return Model.temperature(value, units, "")
  }

  // The clock at the scene's place: local time for "here"; for the
  // picture's own place only when scene.json says its UTC offset.
  readonly property var utcOffset: {
    if (!scene) return null
    var v = scene.utcOffset !== undefined ? scene.utcOffset : (weather && weather.utcOffset !== undefined ? weather.utcOffset : undefined)
    var n = Number(v)
    return v === undefined || v === null || v === "" || !isFinite(n) ? null : n
  }
  readonly property string clock: {
    var t = root.now
    if (scene && scene.clock === "scene") {
      if (utcOffset === null) return ""
      t = new Date(t.getTime() + (utcOffset + t.getTimezoneOffset() * 60) * 1000)
    }
    return t.toLocaleTimeString(Qt.locale(), Locale.ShortFormat)
  }

  readonly property string details: {
    var parts = []
    var place = clean(scene ? scene.place : "", 80)
    if (place !== "") parts.push(place)
    if (clock !== "") parts.push(clock)
    if (weather) {
      var w = [clean(weather.label, 40), temperature(weather.temperature)].filter(function(s) { return s !== "" }).join(" ")
      if (w !== "") parts.push(w)
    }
    return parts.join("  ·  ")
  }

  readonly property string credit: weather ? "Weather: Open-Meteo.com" : ""

  // ---- The minute clock, aligned to the minute and stopped while paused.
  Timer {
    id: minute
    running: !root.paused && root.visible
    repeat: false
    interval: 1000
    triggeredOnStart: true
    onTriggered: {
      root.now = new Date()
      interval = 60000 - (root.now.getSeconds() * 1000 + root.now.getMilliseconds()) + 200
      start()
    }
  }

  // ---- A new headline fades the old one out and itself in.
  property string shownHeadline: ""
  onHeadlineChanged: if (headline !== shownHeadline) swap.restart()
  Component.onCompleted: { shownHeadline = headline; reveal.start() }

  SequentialAnimation {
    id: swap
    NumberAnimation { target: column; property: "opacity"; to: 0; duration: 1200; easing.type: Easing.InOutSine }
    ScriptAction { script: root.shownHeadline = root.headline }
    NumberAnimation { target: column; property: "opacity"; to: 1; duration: 2200; easing.type: Easing.InOutSine }
  }

  NumberAnimation {
    id: reveal
    target: column
    property: "opacity"
    from: 0
    to: 1
    duration: 2500
    easing.type: Easing.InOutSine
  }

  // A wide, very soft pool of shade under the text, for bright stone and
  // snow where a text shadow alone is too thin; on a dark picture it is
  // invisible. Drawn once, it follows the text's fades.
  Rectangle {
    x: column.x - 36 * root.unit
    y: column.y - 26 * root.unit
    width: column.width + 72 * root.unit
    height: column.height + 52 * root.unit
    radius: 30 * root.unit
    color: "#000000"
    opacity: column.opacity * 0.2
    visible: opacity > 0 && column.height > 0
    layer.enabled: visible
    layer.effect: MultiEffect {
      blurEnabled: true
      blur: 1
      blurMax: 64
      autoPaddingEnabled: true
    }
  }

  Column {
    id: column
    opacity: 0
    spacing: 4 * root.unit
    width: Math.min(implicitWidth, 760 * root.unit)

    // A soft shadow under all three lines keeps them legible on snow and
    // sky alike; it renders the column once more, only while shown.
    layer.enabled: true
    layer.effect: MultiEffect {
      shadowEnabled: true
      shadowColor: "#000000"
      shadowOpacity: 0.62
      shadowBlur: 0.9
      blurMax: 40
      shadowVerticalOffset: 1
      shadowHorizontalOffset: 0
      autoPaddingEnabled: true
    }

    Text {
      text: root.shownHeadline
      visible: text !== ""
      textFormat: Text.PlainText
      width: Math.min(implicitWidth, 760 * root.unit)
      wrapMode: Text.WordWrap
      maximumLineCount: 2
      elide: Text.ElideRight
      color: "#f6f7f9"
      opacity: 0.95
      font.family: root.fontFamily
      font.pixelSize: Math.round(21 * root.unit)
      font.weight: Font.Normal
      font.letterSpacing: 0.2 * root.unit
    }

    Text {
      text: root.details
      visible: text !== ""
      textFormat: Text.PlainText
      width: Math.min(implicitWidth, 760 * root.unit)
      elide: Text.ElideRight
      color: "#eef1f4"
      opacity: 0.8
      font.family: root.fontFamily
      font.pixelSize: Math.round(14 * root.unit)
      font.letterSpacing: 0.3 * root.unit
    }

    Text {
      text: root.credit
      visible: text !== ""
      textFormat: Text.PlainText
      color: "#eef1f4"
      opacity: 0.62
      font.family: root.fontFamily
      font.pixelSize: Math.max(9, Math.round(10.5 * root.unit))
      font.letterSpacing: 0.3 * root.unit
      topPadding: 2 * root.unit
    }
  }
}
