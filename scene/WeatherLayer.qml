import QtQuick
import QtQuick.Particles
import QtQuick.Effects

// Live weather over the picture: rain in three depths, soft snow, fog banks
// that drift along the valley, stars that twinkle now and then (and, very
// rarely, fall), and lightning that lights the sky from behind the clouds.
// Every effect is quiet on purpose -- this is a wallpaper, not a screensaver.
//
// Plain QtQuick, so it can be rendered offscreen and looked at. Rain and snow
// are particle systems: their motion is computed on the GPU, with no work per
// particle per frame on the shared GUI thread except where a few big flakes
// sway. Fog, stars and the shooting star follow `time`, a clock in seconds
// the owner advances from a low-rate timer, so a clear night redraws a few
// times a second, not at the display's rate. `paused` freezes everything.
//
// Weather changes ease in and out over tens of seconds rather than switch.
Item {
  id: root

  // From scene.json's layer block: amounts 0..1, wind -1..1 (+ leans right).
  property real rain: 0
  property real snow: 0
  property real fog: 0
  property bool lightning: false
  property real stars: 0
  property real wind: 0
  // The picture's sky mask (white = sky) and where its sky ends (0..1).
  property string skyMask: ""
  property real horizon: 0.4
  property real frameAspect: 16 / 9
  // 0 at night .. 1 in daylight; tints rain, snow and fog.
  property real daylight: 1
  // A small copy of the frame on screen (the hour's thumbnail): fog and
  // rain take on its light.
  property string picture: ""
  property bool paused: false
  property real time: 0
  // The picture's drift (SceneView.stageScale/X/Y); sky effects stay pinned
  // to the sky while it moves.
  property real stageScale: 1
  property real stageX: 0
  property real stageY: 0

  // Sizes are designed on a 1080-pixel-tall screen.
  readonly property real unit: Math.max(0.5, height / 1080)

  function clamp01(v) {
    var n = Number(v)
    return isFinite(n) ? Math.max(0, Math.min(1, n)) : 0
  }

  // ImageParticle keeps its colour and alpha in one value (setting both
  // races) and blends premultiplied: a plain alpha only stops a particle
  // darkening what is under it, which makes it additive. So the alpha goes
  // into the colour, premultiplied.
  function withAlpha(c, a) {
    return Qt.rgba(c.r * a, c.g * a, c.b * a, a)
  }

  function mix(a, b, t) {
    return Qt.rgba(a.r + (b.r - a.r) * t, a.g + (b.g - a.g) * t, a.b + (b.b - a.b) * t, 1)
  }

  // ---- Eased amounts

  property real rainLevel: clamp01(rain)
  property real snowLevel: clamp01(snow)
  property real fogLevel: clamp01(fog)
  property real starLevel: clamp01(stars)
  // Eased only where someone can see it: a covered screen takes the new
  // weather at once rather than redrawing for half a minute to get there,
  // and an ease under way when it is covered jumps to its end (settleLevels).
  Behavior on rainLevel { enabled: !root.paused; NumberAnimation { duration: 20000; easing.type: Easing.InOutSine } }
  Behavior on snowLevel { enabled: !root.paused; NumberAnimation { duration: 20000; easing.type: Easing.InOutSine } }
  Behavior on fogLevel { enabled: !root.paused; NumberAnimation { duration: 30000; easing.type: Easing.InOutSine } }
  Behavior on starLevel { enabled: !root.paused; NumberAnimation { duration: 30000; easing.type: Easing.InOutSine } }

  // Writing a level while its Behavior is off stops the ease and sets the
  // end value. Called once the Behaviors have seen the pause.
  function settleLevels() {
    if (!paused) return
    rainLevel = Qt.binding(function () { return root.clamp01(root.rain) })
    snowLevel = Qt.binding(function () { return root.clamp01(root.snow) })
    fogLevel = Qt.binding(function () { return root.clamp01(root.fog) })
    starLevel = Qt.binding(function () { return root.clamp01(root.stars) })
  }

  readonly property real light: clamp01(daylight)
  readonly property real windLevel: Math.max(-1, Math.min(1, Number(wind) || 0))

  readonly property color rainNight: "#a2afc3"
  readonly property color rainDay: "#e2e9f1"
  readonly property color snowNight: "#b8c3d5"
  readonly property color snowDay: "#ffffff"
  readonly property color fogNight: "#3b4553"
  readonly property color fogDay: "#e3e7ea"
  // The picture's own light around the horizon, made into fog: paler and
  // a little less saturated than the land it hangs over.
  SceneTone {
    id: tone
    source: root.fogLevel > 0.005 || root.rainLevel > 0.002 ? root.picture : ""
    horizon: root.horizon
  }

  function fogFrom(c) {
    var l = 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b
    var target = Math.min(0.9, Math.max(l * 1.45, l + 0.16))
    var k = target / Math.max(0.03, l)
    function f(v) { return Math.max(0, Math.min(1, (l + (v - l) * 0.7) * k)) }
    return Qt.rgba(f(c.r), f(c.g), f(c.b), 1)
  }

  readonly property color plainFog: mix(fogNight, fogDay, light)
  readonly property color fogColor: tone.ready ? mix(plainFog, fogFrom(tone.horizonColor), 0.8) : plainFog
  readonly property color rainColor: tone.ready ? mix(mix(rainNight, rainDay, light), fogFrom(tone.horizonColor), 0.3) : mix(rainNight, rainDay, light)
  readonly property color snowColor: mix(snowNight, snowDay, light)

  // ================================================================ sky
  // Everything that belongs to the picture's sky moves with the picture.
  Item {
    id: sky
    width: root.width
    height: root.height
    transform: [
      Scale {
        origin.x: sky.width / 2
        origin.y: sky.height / 2
        xScale: root.stageScale
        yScale: root.stageScale
      },
      Translate { x: root.stageX; y: root.stageY }
    ]

    // The sky as an alpha mask, read once per picture. Hidden: it is only
    // ever used as the lightning's mask and as the stars' map.
    Item {
      id: maskLayer
      anchors.fill: parent
      visible: false
      layer.enabled: root.lightning && mask.ready
      // The mask is soft; a quarter-size texture is plenty.
      layer.textureSize: Qt.size(Math.max(1, Math.round(width / 4)), Math.max(1, Math.round(height / 4)))
      layer.smooth: true

      SkyMask {
        id: mask
        anchors.fill: parent
        source: root.skyMask
        frameAspect: root.frameAspect
      }
    }

    // ---- Lightning in the sky: a broad soft glow somewhere up in the
    // clouds, cut to the sky by the mask, so the light seems to come from
    // inside them rather than from a lamp held over the picture.
    Item {
      id: glow
      anchors.fill: parent
      visible: false
      layer.enabled: root.lightning && mask.ready
      layer.textureSize: Qt.size(Math.max(1, Math.round(width / 4)), Math.max(1, Math.round(height / 4)))
      layer.smooth: true

      Canvas {
        id: glowShape
        width: 128
        height: 128
        smooth: true
        x: root.flashX - width / 2
        y: root.flashY - height / 2
        transform: Scale {
          origin.x: glowShape.width / 2
          origin.y: glowShape.height / 2
          xScale: root.width * root.flashSpread / glowShape.width
          yScale: root.height * root.flashSpread * 0.75 / glowShape.height
        }
        onPaint: {
          var ctx = getContext("2d")
          ctx.clearRect(0, 0, width, height)
          var g = ctx.createRadialGradient(64, 64, 0, 64, 64, 64)
          // Roughly gaussian: bright heart, long gentle falloff.
          g.addColorStop(0.0, "rgba(227,234,255,1)")
          g.addColorStop(0.25, "rgba(227,234,255,0.78)")
          g.addColorStop(0.5, "rgba(227,234,255,0.38)")
          g.addColorStop(0.75, "rgba(227,234,255,0.11)")
          g.addColorStop(1.0, "rgba(227,234,255,0)")
          ctx.fillStyle = g
          ctx.fillRect(0, 0, width, height)
        }
      }
    }

    MultiEffect {
      anchors.fill: parent
      source: glow
      maskEnabled: true
      maskSource: maskLayer
      // Keep the flash off the soft fringe where sky meets land.
      maskThresholdMin: 0.3
      maskSpreadAtMin: 0.6
      visible: root.lightning && mask.ready && root.flash > 0.002
      opacity: root.flash * 0.5
    }

    // ---- Stars: a handful of slots, each now and then lighting one star
    // somewhere deep in the sky, swelling and fading over a few seconds.
    readonly property int slotCount: 7
    property var slots: []
    readonly property bool starsOn: root.starLevel > 0.01 && mask.ready

    function seedSlots() {
      var list = []
      for (var i = 0; i < slotCount; i++) list.push({ start: root.time + Math.random() * 6, dur: 0, peak: 0, u: 0, v: 0 })
      slots = list
    }

    function plan(slot, now) {
      var pts = mask.points
      if (!pts.length) return
      for (var tries = 0; tries < 6; tries++) {
        var p = pts[Math.floor(Math.random() * pts.length)]
        // Jitter inside the grid cell so stars do not sit on a lattice.
        var u = p[0] + (Math.random() - 0.5) / mask.gridWidth
        var v = p[1] + (Math.random() - 0.5) / mask.gridHeight
        if (!mask.onScreen(u, v)) continue
        slot.u = u
        slot.v = v
        slot.dur = 2.2 + Math.random() * 2.6
        slot.peak = (0.35 + Math.random() * 0.55) * (0.55 + 0.45 * root.starLevel)
        slot.size = (3.2 + Math.random() * 4.2) * root.unit
        slot.tint = Math.floor(Math.random() * 3)
        return
      }
      slot.dur = 0
    }

    function tickStars() {
      if (!starsOn) return
      if (slots.length !== slotCount) seedSlots()
      var now = root.time
      // Fewer stars, longer gaps; a full clear sky shows one every second
      // or two, a thin one every several.
      var gapScale = 1 / (0.25 + 0.75 * root.starLevel)
      for (var i = 0; i < slots.length; i++) {
        var s = slots[i]
        var item = twinkles.itemAt(i)
        if (!item) continue
        if (s.dur > 0 && now >= s.start + s.dur) {
          s.dur = 0
          s.start = now + (2 + Math.random() * 9) * gapScale
        }
        if (s.dur === 0 && now >= s.start) {
          s.start = now
          plan(s, now)
        }
        if (s.dur > 0 && now >= s.start) {
          var p = (now - s.start) / s.dur
          // Quicker to brighten than to fade.
          var q = p < 0.35 ? p / 0.35 * 0.5 : 0.5 + (p - 0.35) / 0.65 * 0.5
          var o = Math.pow(Math.sin(Math.PI * q), 2) * s.peak
          var at = mask.toItem(s.u, s.v)
          item.width = s.size
          item.height = s.size
          item.x = at.x - s.size / 2
          item.y = at.y - s.size / 2
          item.tint = s.tint
          item.opacity = o
        } else if (item.opacity !== 0) {
          item.opacity = 0
        }
      }
    }

    Repeater {
      id: twinkles
      model: sky.starsOn ? sky.slotCount : 0
      // A soft glow with a small bright core, slightly blue, white or warm.
      Image {
        property int tint: 0
        source: "qrc:///particleresources/glowdot.png"
        smooth: true
        mipmap: true
        opacity: 0
        visible: opacity > 0.003
        Rectangle {
          anchors.centerIn: parent
          width: Math.max(1, parent.width * 0.22)
          height: width
          radius: width / 2
          color: parent.tint === 0 ? "#e3ebff" : (parent.tint === 1 ? "#ffffff" : "#fff2de")
        }
      }
    }

    // ---- A shooting star, rarely, on a clear night: a short faint streak
    // that starts and ends in the sky.
    property real meteorAt: -1
    property real meteorProgress: 0
    property real meteorU: 0
    property real meteorV: 0
    property real meteorAngle: 0
    property real meteorLength: 0
    readonly property bool meteorsOn: starsOn && root.starLevel > 0.45

    function tickMeteor() {
      if (!meteorsOn || meteorFlight.running) return
      if (meteorAt < 0) { meteorAt = root.time + 120 + Math.random() * 300; return }
      if (root.time < meteorAt) return
      meteorAt = root.time + (240 + Math.random() * 420) / root.starLevel
      var pts = mask.points
      if (!pts.length) return
      var p = pts[Math.floor(Math.random() * pts.length)]
      var dir = Math.random() < 0.5 ? -1 : 1
      var angle = (18 + Math.random() * 22) * Math.PI / 180
      var len = (0.07 + Math.random() * 0.06)       // of the frame's width
      var du = Math.cos(angle) * len * dir
      var dv = Math.sin(angle) * len * root.frameAspect
      // The whole path must be sky, well away from its edges.
      for (var k = 0; k <= 4; k++) {
        var u = p[0] + du * k / 4, v = p[1] + dv * k / 4
        if (mask.alphaAt(u, v) < 0.9 || !mask.onScreen(u, v)) return
      }
      meteorU = p[0]
      meteorV = p[1]
      var a = mask.toItem(p[0], p[1]), b = mask.toItem(p[0] + du, p[1] + dv)
      meteorAngle = Math.atan2(b.y - a.y, b.x - a.x) * 180 / Math.PI
      meteorLength = Math.sqrt((b.x - a.x) * (b.x - a.x) + (b.y - a.y) * (b.y - a.y))
      meteorFlight.start()
    }

    Item {
      id: meteor
      readonly property point origin: mask.toItem(sky.meteorU, sky.meteorV)
      x: origin.x
      y: origin.y
      rotation: sky.meteorAngle
      transformOrigin: Item.TopLeft
      visible: meteorFlight.running
      opacity: Math.sin(Math.PI * sky.meteorProgress) * 0.75

      // The head travels the path; the tail trails it and thins out.
      Rectangle {
        readonly property real head: sky.meteorProgress * sky.meteorLength
        readonly property real tail: Math.min(head, sky.meteorLength * 0.45)
        x: head - tail
        y: -height / 2
        width: Math.max(1, tail)
        height: Math.max(1, 1.4 * root.unit)
        radius: height / 2
        gradient: Gradient {
          orientation: Gradient.Horizontal
          GradientStop { position: 0.0; color: "#00ffffff" }
          GradientStop { position: 0.85; color: "#b3eef3ff" }
          GradientStop { position: 1.0; color: "#ffffffff" }
        }
      }
    }

    NumberAnimation {
      id: meteorFlight
      target: sky
      property: "meteorProgress"
      from: 0
      to: 1
      duration: 900
      easing.type: Easing.InOutQuad
      paused: running && root.paused
    }

    // ---- Fog: soft banks drifting along the horizon and below it, the far
    // ones thin and slow, the near ones larger and a little quicker.
    Repeater {
      id: banks
      model: root.fogLevel > 0.005 ? [
        { y: -0.03, h: 0.20, w: 1.15, speed: 3.0, alpha: 0.55, seed: 11, phase: 0.10 },
        { y: 0.02, h: 0.24, w: 1.30, speed: 4.5, alpha: 0.60, seed: 23, phase: 0.62 },
        { y: 0.09, h: 0.30, w: 1.45, speed: 6.5, alpha: 0.55, seed: 37, phase: 0.33 },
        { y: 0.17, h: 0.36, w: 1.60, speed: 9.0, alpha: 0.50, seed: 41, phase: 0.85 },
        { y: 0.28, h: 0.44, w: 1.80, speed: 12.0, alpha: 0.42, seed: 59, phase: 0.48 }
      ] : []

      FogBank {
        required property var modelData
        seed: modelData.seed
        tint: root.fogColor
        width: root.width * modelData.w
        height: root.height * modelData.h
        // Centred a little below the horizon line for this bank's depth.
        y: root.height * (root.horizon + modelData.y) - height / 2
        // Drift with the wind (or gently left to right when it is calm),
        // wrapping round off-screen.
        readonly property real travel: root.width + width
        readonly property real dir: root.windLevel < -0.05 ? -1 : 1
        readonly property real offset: (modelData.phase * travel + root.time * modelData.speed * root.unit * (0.6 + Math.abs(root.windLevel))) % travel
        x: dir > 0 ? offset - width : root.width - offset
        opacity: root.fogLevel * modelData.alpha
      }
    }
  }

  // A thin, still haze over the lower picture, under the moving banks.
  Rectangle {
    anchors.fill: parent
    visible: root.fogLevel > 0.005
    opacity: root.fogLevel
    gradient: Gradient {
      GradientStop { position: 0.0; color: "transparent" }
      GradientStop { position: Math.max(0.01, root.horizon - 0.22); color: "transparent" }
      GradientStop { position: Math.min(0.98, root.horizon + 0.05); color: Qt.rgba(root.fogColor.r, root.fogColor.g, root.fogColor.b, 0.20) }
      GradientStop { position: 1.0; color: Qt.rgba(root.fogColor.r, root.fogColor.g, root.fogColor.b, 0.10) }
    }
  }

  onTimeChanged: { sky.tickStars(); sky.tickMeteor() }

  // ================================================================ rain
  // Three depths of fine, faint streaks, the way rain shows on film: far
  // ones short and slow on screen, near ones long, soft and fast (one
  // shutter for all, so length follows speed). They lean with the wind.
  readonly property real lean: windLevel * 20
  readonly property real rainRate: Math.min(1, rainLevel * 8) * (0.25 + 0.75 * rainLevel)

  // When the rain stops, the streaks in the air finish their fall (under two
  // seconds) instead of vanishing mid-air. Under a window, whatever is still
  // in the air once it goes finishes its fall then (onPausedChanged); a
  // system that stops while frozen would leave its last streaks drawn, so
  // the painters show only while it runs.
  //
  // The system runs on rainAirborne, set when rain starts and cleared when
  // the linger runs out, never on the linger timer itself: a timer's
  // restart() turns it off and on again, and a particle system that stops,
  // even for an instant, clears everything in the air.
  readonly property bool raining: rainLevel > 0.002
  property bool rainAirborne: false
  onRainingChanged: {
    if (raining) { rainAirborne = true; rainLinger.stop() }
    else rainLinger.restart()
  }
  Timer { id: rainLinger; interval: 3000; onTriggered: if (!root.raining) root.rainAirborne = false }

  // Qt un-pauses a particle system whenever it starts running, behind the
  // binding's back: rain that begins under a window would fall (and redraw
  // the screen) unseen. Put the pause back.
  ParticleSystem {
    id: rainSystem
    anchors.fill: parent
    running: root.raining || root.rainAirborne
    paused: root.paused
    onPausedChanged: if (!paused && root.paused) pause()
    onRunningChanged: if (running && root.paused) pause()
  }

  ImageParticle {
    system: rainSystem
    visible: rainSystem.running
    groups: ["rainFar"]
    source: "../assets/rain.png"
    color: root.withAlpha(root.rainColor, 0.26)
    alphaVariation: 0.08
    rotation: -root.lean
    entryEffect: ImageParticle.None
  }
  ImageParticle {
    system: rainSystem
    visible: rainSystem.running
    groups: ["rainMid"]
    source: "../assets/rain.png"
    color: root.withAlpha(root.rainColor, 0.28)
    alphaVariation: 0.08
    rotation: -root.lean
    entryEffect: ImageParticle.None
  }
  ImageParticle {
    system: rainSystem
    visible: rainSystem.running
    groups: ["rainNear"]
    source: "../assets/rain.png"
    color: root.withAlpha(root.rainColor, 0.17)
    rotation: -root.lean
    entryEffect: ImageParticle.None
  }

  // Inline components do not see this file's ids, so the area and the lean
  // are handed in. Streaks start above the top edge, upwind far enough that
  // the lean still fills the far corner.
  component RainEmitter: Emitter {
    property real speed: 1000
    property real lean: 0
    property real areaWidth: 0
    property real areaHeight: 0
    readonly property real reach: Math.tan(Math.abs(lean) * Math.PI / 180) * areaHeight * 1.1
    x: lean > 0 ? -reach : 0
    y: -size
    width: areaWidth + reach
    height: 1
    sizeVariation: size * 0.12
    lifeSpan: Math.max(100, Math.round((areaHeight * 1.1 + size * 2) / (speed * 0.88) / Math.cos(lean * Math.PI / 180) * 1000))
    startTime: 4000
    velocity: AngleDirection {
      angle: 90 - lean
      angleVariation: 1
      magnitude: speed
      magnitudeVariation: speed * 0.1
    }
  }

  RainEmitter {
    system: rainSystem
    group: "rainFar"
    lean: root.lean
    areaWidth: root.width
    areaHeight: root.height
    size: 44 * root.unit
    speed: 760 * root.unit
    emitRate: 320 * root.rainRate
  }
  RainEmitter {
    system: rainSystem
    group: "rainMid"
    lean: root.lean
    areaWidth: root.width
    areaHeight: root.height
    size: 80 * root.unit
    speed: 1400 * root.unit
    emitRate: 230 * root.rainRate
  }
  RainEmitter {
    system: rainSystem
    group: "rainNear"
    lean: root.lean
    areaWidth: root.width
    areaHeight: root.height
    size: 150 * root.unit
    speed: 2600 * root.unit
    emitRate: 60 * root.rainRate
  }

  // ================================================================ snow
  // Small far flakes falling straight and slow, a middle layer that sways,
  // and a few big soft near flakes drifting past out of focus.
  readonly property real snowRate: Math.min(1, snowLevel * 8) * (0.3 + 0.7 * snowLevel)
  readonly property real drift: windLevel * 55 * unit

  // When the snow stops, the flakes in the air fall out of the picture (the
  // far ones take about half a minute) instead of vanishing all at once;
  // under a window, once it goes, as the rain does (and for the same reason
  // the system runs on snowAirborne, not on the timer).
  readonly property bool snowing: snowLevel > 0.002
  property bool snowAirborne: false
  onSnowingChanged: {
    if (snowing) { snowAirborne = true; snowLinger.stop() }
    else snowLinger.restart()
  }
  Timer { id: snowLinger; interval: 36000; onTriggered: if (!root.snowing) root.snowAirborne = false }

  ParticleSystem {
    id: snowSystem
    anchors.fill: parent
    running: root.snowing || root.snowAirborne
    paused: root.paused
    onPausedChanged: if (!paused && root.paused) pause()
    onRunningChanged: if (running && root.paused) pause()
  }

  ImageParticle {
    system: snowSystem
    visible: snowSystem.running
    groups: ["snowFar"]
    source: "../assets/flake.png"
    color: root.withAlpha(root.snowColor, 0.7)
    entryEffect: ImageParticle.Fade
  }
  ImageParticle {
    system: snowSystem
    visible: snowSystem.running
    groups: ["snowMid"]
    source: "../assets/flake.png"
    color: root.withAlpha(root.snowColor, 0.9)
    entryEffect: ImageParticle.Fade
  }
  ImageParticle {
    system: snowSystem
    visible: snowSystem.running
    groups: ["snowNear"]
    source: "../assets/flake.png"
    color: root.withAlpha(root.snowColor, 0.22)
    entryEffect: ImageParticle.Fade
  }

  component SnowEmitter: Emitter {
    property real fall: 50
    property real drift: 0
    property real areaWidth: 0
    property real areaHeight: 0
    // Upwind margin the drift carries flakes in from, plus a little for sway.
    readonly property real reach: Math.abs(drift) * lifeSpan / 1000 * 0.9 + fall * 0.5
    x: drift > 0 ? -reach : -fall * 0.5
    y: -size * 2
    width: areaWidth + reach + fall * 0.5
    height: 1
    lifeSpan: Math.max(100, Math.round((areaHeight * 1.05 + size * 3) / (fall * 0.8) * 1000))
    startTime: lifeSpan
    velocity: PointDirection {
      x: drift
      xVariation: fall * 0.25
      y: fall
      yVariation: fall * 0.2
    }
    acceleration: PointDirection { xVariation: fall * 0.06; yVariation: fall * 0.02 }
  }

  SnowEmitter {
    system: snowSystem
    group: "snowFar"
    areaWidth: root.width
    areaHeight: root.height
    drift: root.drift * 0.45
    size: 7 * root.unit
    sizeVariation: 2 * root.unit
    fall: 42 * root.unit
    // About 1400 live at full snow, the bulk of the ~1800 total: these are
    // not touched by an affector, so they cost the CPU nothing per frame.
    emitRate: 40 * root.snowRate
  }
  SnowEmitter {
    system: snowSystem
    group: "snowMid"
    areaWidth: root.width
    areaHeight: root.height
    drift: root.drift * 0.75
    size: 13 * root.unit
    sizeVariation: 4 * root.unit
    fall: 78 * root.unit
    emitRate: 22 * root.snowRate
  }
  SnowEmitter {
    system: snowSystem
    group: "snowNear"
    areaWidth: root.width
    areaHeight: root.height
    drift: root.drift * 1.4
    size: 42 * root.unit
    sizeVariation: 14 * root.unit
    fall: 150 * root.unit
    emitRate: 3.5 * root.snowRate
  }

  // Only the two nearer layers sway; there are few of them, and far flakes
  // would not show it.
  Wander {
    system: snowSystem
    groups: ["snowMid"]
    affectedParameter: Wander.Position
    xVariance: 26 * root.unit
    pace: 22 * root.unit
  }
  Wander {
    system: snowSystem
    groups: ["snowNear"]
    affectedParameter: Wander.Position
    xVariance: 48 * root.unit
    pace: 34 * root.unit
  }

  // ========================================================== lightning
  // A soft flash in the sky every so often, never a strobe: a quick swell,
  // sometimes a flicker, a long fall. The whole picture brightens faintly.
  property real flash: 0

  Rectangle {
    anchors.fill: parent
    color: "#e6ecff"
    opacity: root.flash * (mask.ready ? 0.05 : 0.08)
    visible: opacity > 0.001
  }

  Timer {
    id: thunder
    running: root.lightning && !root.paused && root.visible
    repeat: true
    interval: 12000
    onTriggered: {
      interval = Math.round(9000 + Math.random() * 22000)
      root.strike()
    }
  }

  SequentialAnimation {
    id: flashes
    property bool twice: false
    property real peak: 1
    NumberAnimation { target: root; property: "flash"; to: flashes.peak; duration: 110; easing.type: Easing.OutQuad }
    NumberAnimation { target: root; property: "flash"; to: flashes.twice ? flashes.peak * 0.35 : flashes.peak * 0.8; duration: flashes.twice ? 140 : 90; easing.type: Easing.InOutQuad }
    NumberAnimation { target: root; property: "flash"; to: flashes.twice ? flashes.peak * 0.85 : flashes.peak * 0.8; duration: flashes.twice ? 90 : 0 }
    NumberAnimation { target: root; property: "flash"; to: 0; duration: 1400; easing.type: Easing.OutCubic }
  }

  // Where the next flash lights the sky (screen coordinates) and how wide.
  property real flashX: width / 2
  property real flashY: height * 0.2
  property real flashSpread: 1.2

  // One flash now (the thunder timer's, and a test's).
  function strike() {
    if (flashes.running) return
    var pts = mask.points
    if (pts.length) {
      // Somewhere in the sky, drawn up toward its top.
      var p = pts[Math.floor(Math.random() * pts.length)]
      var at = mask.toItem(p[0], p[1] * 0.6)
      flashX = at.x
      flashY = at.y
    } else {
      flashX = width * (0.2 + 0.6 * Math.random())
      flashY = height * 0.15
    }
    flashSpread = 0.9 + Math.random() * 0.6
    flashes.twice = Math.random() < 0.45
    flashes.peak = 0.65 + Math.random() * 0.35
    flashes.start()
  }

  onPausedChanged: {
    if (paused) {
      if (flashes.running) { flashes.stop(); root.flash = 0 }
      Qt.callLater(settleLevels)
    } else {
      // What was still in the air when the weather stopped under a window
      // finishes its fall now, in view.
      if (!raining && rainAirborne) rainLinger.restart()
      if (!snowing && snowAirborne) snowLinger.restart()
    }
  }

  // Weather already falling when the layer is made has no change to report.
  Component.onCompleted: {
    rainAirborne = raining
    snowAirborne = snowing
  }
}
