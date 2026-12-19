import QtQuick

// Reads a photograph once into a 48 x 27 canvas to measure its overall
// brightness and warmth, so the weather shader adapts to night photos,
// twilight scenes and bright snowfields without crushing or over-warming them.
Item {
  id: root

  property string source: ""
  property real luminance: 0.45
  property real warmth: 0.0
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
    opacity: 0

    onImageLoaded: requestPaint()

    onPaint: {
      var ctx = getContext("2d")
      ctx.clearRect(0, 0, width, height)
      if (root.loadedUrl === "" || !isImageLoaded(root.loadedUrl)) return
      ctx.drawImage(root.loadedUrl, 0, 0, width, height)
      var d = ctx.getImageData(0, 0, width, height).data
      var n = width * height
      var r = 0, g = 0, b = 0
      for (var i = 0; i < n; i++) {
        var o = i * 4
        r += d[o]; g += d[o + 1]; b += d[o + 2]
      }
      if (n === 0) return
      var mr = r / n / 255, mg = g / n / 255, mb = b / n / 255
      root.luminance = 0.2126 * mr + 0.7152 * mg + 0.0722 * mb
      root.warmth = mr - mb
      root.ready = true
    }
  }
}
