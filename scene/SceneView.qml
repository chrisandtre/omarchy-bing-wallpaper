import QtQuick

// The picture of the hour, for the living layer's motion mode: two images
// that crossfade, slowly, when the hour's frame changes, on a stage that
// drifts and breathes so gently it reads as stillness with some life in it.
//
// Plain QtQuick (no Quickshell), so it can be rendered offscreen and looked
// at. Nothing in here asks for frames on its own except the crossfade: the
// owner advances `time` (seconds) from a low-rate timer and stops it while
// the screen is covered, and the stage only moves when the move is big
// enough to see, so a still sky does not redraw a 4K surface for nothing.
Item {
  id: root

  // Absolute path (or file: URL) of the frame. A new value crossfades.
  property string source: ""
  // Changes when the same path was rendered again (a better frame for the
  // hour); a new revision reloads and crossfades like a new path.
  property string revision: ""
  property bool motion: true
  property bool paused: false
  property real time: 0
  property int fadeDuration: 8000
  // The first frame fades in over the identical wallpaper underneath, so it
  // can be quick.
  property int firstFadeDuration: 1500
  // Decode size; the owner passes the screen's size in device pixels.
  property size sourceSize: Qt.size(width, height)

  // The breath: the stage zooms in by up to `zoom` and back over
  // `breathPeriod` seconds, and pans inside the margin that zoom makes, on
  // two slower, unrelated periods so the path never visibly repeats. At
  // time 0 the stage is exactly the screen, so the first frame lines up with
  // the wallpaper below it.
  property real zoom: 0.04
  property real breathPeriod: 420
  property real panPeriodX: 610
  property real panPeriodY: 780

  // Where the stage is now; the weather layer pins sky effects to it.
  property real stageScale: 1
  property real stageX: 0
  property real stageY: 0

  readonly property bool showing: front.status === Image.Ready && front.opacity > 0

  property Image front: imageA
  property Image back: imageB

  // file:// URL with every path segment escaped (a '#' or '?' in a home
  // directory must not turn into a fragment or a query), plus the revision.
  // Each image remembers the exact string it was given (`key`): what reads
  // back from Image.source is QUrl's normalised form, which need not match.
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

  onTargetChanged: load()
  Component.onCompleted: { load(); step() }

  function load() {
    // A crossfade in progress finishes first; its end calls load() again.
    if (fade.running) return
    if (target === "") {
      show(back, "")
      if (front.opacity > 0) fadeOut.start()
      return
    }
    if (front.key === target && front.status !== Image.Error) {
      show(back, "")
      // begin() also stops a fade-out, so a frame that comes straight back
      // fades in again instead of being cleared when the fade-out ends.
      if (front.opacity < 1 || fadeOut.running) begin(front)
      return
    }
    if (back.key === target) {
      if (back.status === Image.Ready) begin(back)
      return
    }
    back.opacity = 0
    show(back, target)
    if (back.status === Image.Ready) begin(back)
  }

  function show(image, url) {
    image.key = url
    image.source = url
  }

  function loaded(image) {
    if (image.key !== target) return
    if (image.status === Image.Ready) {
      if (image === back) begin(back)
    } else if (image.status === Image.Error) {
      console.warn("bing-wallpaper: the living layer could not read " + root.source)
      if (image === back) show(back, "")
    }
  }

  function begin(image) {
    fadeOut.stop()
    var first = front.status !== Image.Ready || front.opacity <= 0 || image === front
    image.z = 1
    if (image !== front) front.z = 0
    if (root.paused) {
      // Nobody is looking: no need to animate, and the old frame's memory
      // goes now rather than after the screen is uncovered.
      image.opacity = 1
      finish(image)
      return
    }
    fade.target = image
    fade.from = image.opacity
    fade.duration = first ? root.firstFadeDuration : root.fadeDuration
    fade.start()
  }

  function finish(image) {
    if (image !== front) {
      var old = front
      front = image
      back = old
    }
    show(back, "")
    back.opacity = 0
    back.z = 0
    front.z = 1
    // A newer frame may have arrived while this one faded in.
    Qt.callLater(root.load)
  }

  onPausedChanged: if (paused && fade.running) fade.complete()

  NumberAnimation {
    id: fade
    property: "opacity"
    to: 1
    easing.type: Easing.InOutSine
    onFinished: root.finish(fade.target)
  }

  NumberAnimation {
    id: fadeOut
    target: root.front
    property: "opacity"
    to: 0
    duration: 1500
    easing.type: Easing.InOutSine
    // Only clear the frame if nothing has asked for it back meanwhile.
    onFinished: if (root.front.key !== root.target) root.show(root.front, "")
  }

  // ---- The drift

  onTimeChanged: step()
  onMotionChanged: step()
  onWidthChanged: step()
  onHeightChanged: step()

  function step() {
    var s = 1, x = 0, y = 0
    if (root.motion && root.width > 0 && root.height > 0) {
      var t = root.time
      var breath = (1 - Math.cos(2 * Math.PI * t / root.breathPeriod)) / 2
      s = 1 + root.zoom * breath
      // Pan only inside the margin the zoom opens, never to an edge.
      x = (s - 1) * root.width / 2 * 0.8 * Math.sin(2 * Math.PI * t / root.panPeriodX)
      y = (s - 1) * root.height / 2 * 0.8 * Math.sin(2 * Math.PI * t / root.panPeriodY + 1.1)
    }
    // A move smaller than a twentieth of a pixel is not worth a frame.
    var moved = Math.max(Math.abs(s - root.stageScale) * Math.max(root.width, root.height) / 2,
                         Math.abs(x - root.stageX), Math.abs(y - root.stageY))
    if (moved < 0.05 && !(s === 1 && x === 0 && y === 0 && moved > 0)) return
    root.stageScale = s
    root.stageX = x
    root.stageY = y
  }

  Item {
    id: stage
    width: root.width
    height: root.height
    transform: [
      Scale {
        origin.x: stage.width / 2
        origin.y: stage.height / 2
        xScale: root.stageScale
        yScale: root.stageScale
      },
      Translate { x: root.stageX; y: root.stageY }
    ]

    Image {
      id: imageA
      property string key: ""
      anchors.fill: parent
      asynchronous: true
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
      asynchronous: true
      cache: false
      smooth: true
      fillMode: Image.PreserveAspectCrop
      sourceSize: root.sourceSize
      opacity: 0
      visible: opacity > 0
      onStatusChanged: root.loaded(imageB)
    }
  }
}
