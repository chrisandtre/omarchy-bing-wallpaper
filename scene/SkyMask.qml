import QtQuick

// The picture's sky, made usable by the weather layer: the mask PNG the
// script writes (white = sky, soft edges, grey levels, no alpha) is redrawn
// once into a small canvas as `color` with the mask as its alpha, so it can
// be shown as a lightning flash that lights only the sky, and it is sampled
// into a list of points well inside the sky where stars may twinkle.
//
// The mask is laid over the screen the way the frame is: scaled to cover and
// centred (PreserveAspectCrop), so sky effects line up with the sky.
//
// Plain QtQuick (Canvas); this runs once per picture, on a 240-pixel-wide
// grid -- the mask is blurred anyway, and the flash is soft.
Item {
  id: root

  // Absolute path (or file: URL) of the mask, or "" for none.
  property string source: ""
  property color color: "#ffffff"
  // Aspect of the frame the mask belongs to (Bing pictures are 16:9).
  property real frameAspect: 16 / 9

  // Mask-space points (u, v in 0..1) deep inside the sky, and the alpha grid
  // they came from; empty until the mask is read.
  property var points: []
  property var grid: null
  readonly property bool ready: points.length > 0
  readonly property int gridWidth: 240
  readonly property int gridHeight: Math.max(1, Math.round(gridWidth / frameAspect))

  // Where the frame (and so the mask) lies on this item.
  readonly property real frameWidth: width / height > frameAspect ? width : height * frameAspect
  readonly property real frameHeight: width / height > frameAspect ? width / frameAspect : height
  readonly property real frameX: (width - frameWidth) / 2
  readonly property real frameY: (height - frameHeight) / 2

  function toItem(u, v) {
    return Qt.point(frameX + u * frameWidth, frameY + v * frameHeight)
  }

  // Alpha (0..1) of the sky at a mask-space point; 0 outside or unknown.
  function alphaAt(u, v) {
    if (!grid || u < 0 || v < 0 || u >= 1 || v >= 1) return 0
    var i = Math.floor(v * gridHeight) * gridWidth + Math.floor(u * gridWidth)
    return grid[i] / 255
  }

  // True when the point lands on the screen (the frame may be cropped).
  function onScreen(u, v) {
    var p = toItem(u, v)
    return p.x >= 0 && p.y >= 0 && p.x < width && p.y < height
  }

  readonly property string url: {
    var p = String(source || "")
    if (p === "") return ""
    if (p.indexOf("file:") === 0) p = p.replace(/^file:\/\//, "")
    var parts = p.split("/")
    for (var i = 0; i < parts.length; i++) parts[i] = encodeURIComponent(parts[i])
    return "file://" + parts.join("/")
  }

  property string loadedUrl: ""

  onUrlChanged: reload()
  onColorChanged: canvas.requestPaint()
  Component.onCompleted: reload()

  function reload() {
    if (loadedUrl !== "") canvas.unloadImage(loadedUrl)
    loadedUrl = url
    points = []
    grid = null
    if (url !== "") canvas.loadImage(url)
    canvas.requestPaint()
  }

  Canvas {
    id: canvas
    x: root.frameX
    y: root.frameY
    width: root.gridWidth
    height: root.gridHeight
    smooth: true
    transform: Scale {
      xScale: root.frameWidth / canvas.width
      yScale: root.frameHeight / canvas.height
    }

    onImageLoaded: requestPaint()

    onPaint: {
      var ctx = getContext("2d")
      ctx.clearRect(0, 0, width, height)
      if (root.loadedUrl === "" || !isImageLoaded(root.loadedUrl)) return
      ctx.drawImage(root.loadedUrl, 0, 0, width, height)
      var image = ctx.getImageData(0, 0, width, height)
      var d = image.data
      var n = width * height
      var r = Math.round(root.color.r * 255), g = Math.round(root.color.g * 255), b = Math.round(root.color.b * 255)
      var alpha = new Uint8Array(n)
      var deep = []
      for (var i = 0; i < n; i++) {
        var o = i * 4
        // Grey masks carry the sky in their brightness; a mask that already
        // has alpha (white on transparent) carries it there. Both work.
        var a = Math.round(d[o] * d[o + 3] / 255)
        alpha[i] = a
        d[o] = r; d[o + 1] = g; d[o + 2] = b; d[o + 3] = a
        if (a >= 236) deep.push(i)
      }
      ctx.putImageData(image, 0, 0)
      var w = width
      var pts = []
      for (var j = 0; j < deep.length; j++) {
        var u = (deep[j] % w + 0.5) / w
        var v = (Math.floor(deep[j] / w) + 0.5) / height
        pts.push([u, v])
      }
      root.grid = alpha
      root.points = pts
    }
  }
}
