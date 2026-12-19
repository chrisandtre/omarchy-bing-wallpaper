import QtQuick

// WeatherStage -- draws a photograph through the live GPU atmosphere and
// weather shader (scene/shaders/weather.frag.qsb).
//
// Plain QtQuick, so it can be rendered and visually checked offline as well
// as hosted inside LivingLayer.qml. When the sky is calm (no rain, snow, fog,
// storm, heat haze or twinkling stars), no timer ticks and the GPU draws once.
Item {
  id: root

  // Absolute path (or file: URL) to the sharp wallpaper (or AI keyframe).
  property string source: ""
  // Changes when the same path was replaced (e.g. a refreshed AI keyframe).
  property string revision: ""
  property bool aiPainted: false

  // Live weather & sun inputs (from scene.json).
  property real rain: 0
  property real snow: 0
  property real fog: 0
  property real cloudCover: 0
  property real storm: 0
  property real wind: 0
  property real sunElevation: 30
  property bool morning: true
  property real heat: 0
  property real stars: 0

  // Pause animation when a fullscreen window hides the screen.
  property bool paused: false
  // Optional external clock override (for deterministic offscreen renders).
  property real manualTime: -1
  // Decode target in device pixels.
  property size sourceSize: Qt.size(width, height)

  readonly property bool ready: front.status === Image.Ready

  function clamp01(v) {
    var n = Number(v)
    return isFinite(n) ? Math.max(0, Math.min(1, n)) : 0
  }

  function urlFor(path, rev) {
    var p = String(path || "")
    if (p === "") return ""
    if (p.indexOf("file:") === 0) p = p.replace(/^file:\/\//, "")
    var parts = p.split("/")
    for (var i = 0; i < parts.length; i++) parts[i] = encodeURIComponent(parts[i])
    var url = "file://" + parts.join("/")
    var v = String(rev || "").replace(/[^A-Za-z0-9._-]+/g, "-")
    return v !== "" ? url + "?v=" + v : url
  }

  readonly property string target: urlFor(source, revision)

  // ---- Smoothly eased weather transitions (snaps when paused or offscreen)
  property real rainLevel: clamp01(rain)
  property real snowLevel: clamp01(snow)
  property real fogLevel: clamp01(fog)
  property real cloudLevel: clamp01(cloudCover)
  property real stormLevel: clamp01(storm)
  property real starLevel: clamp01(stars)
  property real heatLevel: clamp01(heat)
  property real elevLevel: isFinite(Number(sunElevation)) ? Number(sunElevation) : 30

  property bool initialized: false
  readonly property bool easeEnabled: initialized && !paused && manualTime < 0
  Timer {
    interval: 500
    running: root.manualTime < 0
    repeat: false
    onTriggered: root.initialized = true
  }
  Behavior on rainLevel  { enabled: root.easeEnabled; NumberAnimation { duration: 4000; easing.type: Easing.InOutSine } }
  Behavior on snowLevel  { enabled: root.easeEnabled; NumberAnimation { duration: 4000; easing.type: Easing.InOutSine } }
  Behavior on fogLevel   { enabled: root.easeEnabled; NumberAnimation { duration: 5000; easing.type: Easing.InOutSine } }
  Behavior on cloudLevel { enabled: root.easeEnabled; NumberAnimation { duration: 4000; easing.type: Easing.InOutSine } }
  Behavior on stormLevel { enabled: root.easeEnabled; NumberAnimation { duration: 4000; easing.type: Easing.InOutSine } }
  Behavior on starLevel  { enabled: root.easeEnabled; NumberAnimation { duration: 5000; easing.type: Easing.InOutSine } }
  Behavior on heatLevel  { enabled: root.easeEnabled; NumberAnimation { duration: 4000; easing.type: Easing.InOutSine } }
  Behavior on elevLevel  { enabled: root.easeEnabled; NumberAnimation { duration: 4000; easing.type: Easing.InOutSine } }

  // ---- Animation clock: only ticks when something actually moves
  property real clock: 0
  property real lastTick: 0
  readonly property bool animated: rainLevel > 0.005 || snowLevel > 0.005 || fogLevel > 0.005
                                   || stormLevel > 0.005 || heatLevel > 0.005 || starLevel > 0.01
  readonly property real activeTime: manualTime >= 0 ? manualTime : clock

  Timer {
    // 33 ms (~30 fps) for rain/snow; 100 ms (~10 fps) for slow fog/stars/heat.
    interval: (root.rainLevel > 0.005 || root.snowLevel > 0.005 || root.stormLevel > 0.005) ? 33 : 100
    repeat: true
    running: root.manualTime < 0 && !root.paused && root.visible && root.animated
    onRunningChanged: if (running) root.lastTick = Date.now()
    onTriggered: {
      var now = Date.now()
      root.clock += Math.min(0.15, Math.max(0, (now - root.lastTick) / 1000))
      root.lastTick = now
    }
  }

  // ---- Heat haze gust envelope
  function heatGustAt(t) {
    if (heatLevel <= 0.005) return 0
    var w = 0.5 * Math.sin(t / 7.3) + 0.35 * Math.sin(t / 17.9 + 1.7) + 0.3 * Math.sin(t / 3.1 + 0.4)
    var threshold = 0.50 - 0.40 * heatLevel
    var g = Math.min(1, Math.max(0, (w - threshold) / 0.45))
    return (0.45 + 0.55 * heatLevel) * g * g * (3 - 2 * g)
  }

  // ---- Distant storm sheet-lightning
  property real flash: 0
  property real flashX: 0.5

  Timer {
    id: thunder
    running: root.manualTime < 0 && root.stormLevel > 0.2 && !root.paused && root.visible
    repeat: true
    interval: 10000
    onTriggered: {
      interval = Math.round(9000 + Math.random() * 20000)
      root.strike()
    }
  }

  SequentialAnimation {
    id: flashes
    property bool twice: false
    property real peak: 1
    NumberAnimation { target: root; property: "flash"; to: flashes.peak; duration: 95; easing.type: Easing.OutQuad }
    NumberAnimation { target: root; property: "flash"; to: flashes.twice ? flashes.peak * 0.30 : flashes.peak * 0.78; duration: flashes.twice ? 130 : 80; easing.type: Easing.InOutQuad }
    NumberAnimation { target: root; property: "flash"; to: flashes.twice ? flashes.peak * 0.88 : flashes.peak * 0.78; duration: flashes.twice ? 85 : 0 }
    NumberAnimation { target: root; property: "flash"; to: 0; duration: 1200; easing.type: Easing.OutCubic }
  }

  function strike() {
    if (flashes.running) return
    flashX = 0.18 + 0.64 * Math.random()
    flashes.twice = Math.random() < 0.45
    flashes.peak = 0.65 + 0.35 * Math.random()
    flashes.start()
  }

  onPausedChanged: {
    if (paused && flashes.running) { flashes.stop(); flash = 0 }
  }

  // ---- Photo luminance & warmth analysis (runs once per picture)
  SceneTone {
    id: tone
    source: root.source
  }

  // ---- Two-buffer picture holder for smooth crossfades between images
  property Image front: imageA
  property Image back: imageB

  onTargetChanged: load()
  Component.onCompleted: load()

  function load() {
    if (fade.running) return
    if (target === "") {
      show(back, "")
      show(front, "")
      front.opacity = 0
      return
    }
    if (front.key === target && front.status !== Image.Error) {
      show(back, "")
      front.opacity = 1
      scheduleCapture()
      return
    }
    if (back.key === target && back.status === Image.Ready) {
      begin(back)
      return
    }
    back.opacity = 0
    show(back, target)
    if (back.status === Image.Ready) begin(back)
  }

  function show(img, url) {
    img.key = url
    img.source = url
  }

  function loaded(img) {
    if (img.key !== target) return
    if (img.status === Image.Ready) {
      if (img === back) begin(back)
      else scheduleCapture()
    } else if (img.status === Image.Error) {
      console.warn("bing-wallpaper: weather stage could not read " + root.source)
      if (img === back) show(back, "")
    }
  }

  function begin(img) {
    var first = front.status !== Image.Ready || front.opacity <= 0 || img === front
    img.z = 1
    if (img !== front) front.z = 0
    if (root.paused || root.manualTime >= 0 || first) {
      img.opacity = 1
      finish(img)
      return
    }
    fade.target = img
    fade.from = img.opacity
    fade.start()
  }

  function finish(img) {
    if (img !== front) {
      var old = front
      front = img
      back = old
    }
    show(back, "")
    back.opacity = 0
    back.z = 0
    front.z = 1
    scheduleCapture()
    Qt.callLater(root.load)
  }

  function scheduleCapture() {
    if (root.width > 0 && root.height > 0) capture.scheduleUpdate()
  }

  onWidthChanged: scheduleCapture()
  onHeightChanged: scheduleCapture()

  NumberAnimation {
    id: fade
    property: "opacity"
    to: 1
    duration: 1400
    easing.type: Easing.InOutSine
    onFinished: root.finish(fade.target)
  }

  Item {
    id: backdrop
    anchors.fill: parent

    Image {
      id: imageA
      property string key: ""
      anchors.fill: parent
      asynchronous: root.manualTime < 0
      cache: false
      smooth: true
      fillMode: Image.PreserveAspectCrop
      sourceSize: root.sourceSize
      opacity: 0
      visible: opacity > 0
      onStatusChanged: root.loaded(imageA)
    }

    Image {
      id: imageB
      property string key: ""
      anchors.fill: parent
      asynchronous: root.manualTime < 0
      cache: false
      smooth: true
      fillMode: Image.PreserveAspectCrop
      sourceSize: root.sourceSize
      opacity: 0
      visible: opacity > 0
      onStatusChanged: root.loaded(imageB)
    }
  }

  ShaderEffectSource {
    id: capture
    anchors.fill: parent
    sourceItem: backdrop
    hideSource: true
    // Only capture continuously while crossfading between two pictures;
    // otherwise capture once and keep zero texture-upload overhead.
    live: fade.running
    smooth: true
    visible: false
  }

  ShaderEffect {
    id: shader
    anchors.fill: parent
    visible: root.ready
    property variant source: capture
    property real time: root.activeTime
    property real aspect: root.width / Math.max(1, root.height)
    property real rain: root.rainLevel
    property real snow: root.snowLevel
    property real fog: root.fogLevel
    property real cloudCover: root.cloudLevel
    property real storm: root.stormLevel
    property real lightning: root.flash
    property real flashX: root.flashX
    property real wind: Math.max(-1, Math.min(1, Number(root.wind) || 0))
    property real sunElev: root.elevLevel
    property real sunSide: root.morning ? -1.0 : 1.0
    property real heat: root.manualTime >= 0 ? root.heatLevel : root.heatGustAt(root.activeTime)
    property real stars: root.starLevel
    property real photoLum: tone.ready ? tone.luminance : 0.45
    property real photoWarmth: tone.ready ? tone.warmth : 0.0
    property real aiPainted: root.aiPainted ? 1.0 : 0.0
    fragmentShader: Qt.resolvedUrl("shaders/weather.frag.qsb")
  }
}
