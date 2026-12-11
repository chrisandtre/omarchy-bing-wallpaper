import QtQuick

// The colour of the picture's light, so the weather can take it on: fog at a
// golden sunrise should glow gold, not hang there grey. Reads a small copy
// of the frame (the hour's thumbnail) once, into a 48 x 27 canvas, and
// averages the band around the horizon, where fog lies.
//
// Plain QtQuick (Canvas), run once per frame on a few hundred pixels.
Item {
  id: root

  // Absolute path (or file: URL) of the picture, ideally a thumbnail.
  property string source: ""
  property real horizon: 0.4

  // Mean colour of the band from just above the horizon to well below it.
  property color horizonColor: "#808080"
  property bool ready: false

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
  onHorizonChanged: canvas.requestPaint()
  Component.onCompleted: reload()

  function reload() {
    if (loadedUrl !== "") canvas.unloadImage(loadedUrl)
    loadedUrl = url
    ready = false
    if (url !== "") canvas.loadImage(url)
    canvas.requestPaint()
  }

  Canvas {
    id: canvas
    width: 48
    height: 27
    // Never shown; only read.
    opacity: 0

    onImageLoaded: requestPaint()

    onPaint: {
      var ctx = getContext("2d")
      ctx.clearRect(0, 0, width, height)
      if (root.loadedUrl === "" || !isImageLoaded(root.loadedUrl)) return
      ctx.drawImage(root.loadedUrl, 0, 0, width, height)
      var d = ctx.getImageData(0, 0, width, height).data
      var h = Math.max(0.05, Math.min(0.95, Number(root.horizon) || 0.4))
      var top = Math.max(0, Math.floor((h - 0.06) * height))
      var bottom = Math.min(height, Math.ceil((h + 0.3) * height))
      var r = 0, g = 0, b = 0, n = 0
      for (var y = top; y < bottom; y++) {
        for (var x = 0; x < width; x++) {
          var o = (y * width + x) * 4
          r += d[o]; g += d[o + 1]; b += d[o + 2]
          n++
        }
      }
      if (n === 0) return
      root.horizonColor = Qt.rgba(r / n / 255, g / n / 255, b / n / 255, 1)
      root.ready = true
    }
  }
}
