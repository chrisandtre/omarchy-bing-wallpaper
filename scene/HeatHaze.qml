import QtQuick

// Heat haze over the picture on a scorching, dry, sunny hour: the ground and
// the horizon shimmer through rising hot air, in gusts that come and go, never
// all the time. `heat` (0..1) is scene.json's layer.heat, from a feels-like
// temperature of 35 C (95 F) up to 42 C (108 F); hotter air shimmers harder
// and more often.
//
// It redraws only while a gust is shimmering. Between gusts the shader's time
// stands still, so a calm screen asks for no frames. It needs the moving
// picture (`source`, the living layer's SceneView) to distort, so it follows
// the Motion switch: with Motion off there is no haze.
//
// Plain QtQuick, so it can be rendered offscreen and looked at.
Item {
  id: root

  property Item source: null
  property real heat: 0
  // Where the horizon is in the picture, 0 top .. 1 bottom.
  property real horizon: 0.4
  property real time: 0
  property bool paused: false
  // The stage's breath (SceneView's stageScale and stageY), so the haze stays
  // on the picture's horizon while the stage drifts.
  property real stageScale: 1
  property real stageY: 0
  // The largest shift, as a share of the screen height (3 px at 1080).
  property real amp: 3 / 1080

  // Gusts: three slow waves on unrelated periods, so the rhythm never
  // repeats. Some of the time their sum clears the threshold and the air
  // shimmers, swelling and fading over about ten seconds. At the threshold
  // for haze (heat near 0) that is about once a minute; in full heat the air
  // shimmers about 40% of the time, in longer and stronger gusts.
  function gustAt(t) {
    var w = 0.5 * Math.sin(t / 7.3) + 0.35 * Math.sin(t / 17.9 + 1.7) + 0.3 * Math.sin(t / 3.1 + 0.4)
    var threshold = 0.55 - 0.45 * Math.min(1, Math.max(0, heat))
    var g = (w - threshold) / 0.45
    g = Math.min(1, Math.max(0, g))
    return g * g * (3 - 2 * g)
  }
  // Only where the shader can draw: the haze hides the picture it distorts,
  // so on Qt Quick's software renderer, or with a shader that failed to load,
  // it must step aside rather than leave the screen empty.
  readonly property bool on: heat > 0 && !paused && source !== null && source.visible
                             && GraphicsInfo.api !== GraphicsInfo.Software && effect.status !== ShaderEffect.Error
  readonly property real strength: on ? (0.4 + 0.6 * Math.min(1, Math.max(0, heat))) * gustAt(time) : 0
  // Time for the shader only moves while there is something to move. It goes
  // to the GPU as a 32-bit float, which after days of a growing clock steps in
  // tenths of a second: an hour's worth is plenty (the jump at the turn can
  // show only mid-gust, once an hour).
  readonly property real shaderTime: strength > 0 ? time % 3600 : 0

  visible: on

  ShaderEffectSource {
    id: picture
    anchors.fill: parent
    sourceItem: root.on ? root.source : null
    hideSource: root.on
    live: true
    visible: false
  }

  ShaderEffect {
    id: effect
    anchors.fill: parent
    property variant source: picture
    property real time: root.shaderTime
    property real strength: root.strength
    property real horizon: (root.horizon - 0.5) * root.stageScale + 0.5 + root.stageY / Math.max(1, root.height)
    property real aspect: root.width / Math.max(1, root.height)
    property real amp: root.amp
    fragmentShader: Qt.resolvedUrl("shaders/heathaze.frag.qsb")
  }
}
