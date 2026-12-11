import QtQuick

// One bank of fog: a few dozen soft round puffs painted once into a small
// canvas, denser along the middle and thinning to nothing at the ends, then
// stretched over a wide strip of the screen. The canvas is tiny and the
// stretch is smooth, which is exactly what fog should look like up close:
// no detail, just density. Each bank has its own seed, so no two match.
Item {
  id: root

  property int seed: 1
  property color tint: "#e3e7ea"

  Canvas {
    id: canvas
    width: 384
    height: 112
    smooth: true
    transform: Scale {
      xScale: root.width / canvas.width
      yScale: root.height / canvas.height
    }

    onPaint: {
      var ctx = getContext("2d")
      ctx.clearRect(0, 0, width, height)
      // A small LCG, so a seed always paints the same bank.
      var state = (root.seed * 2654435761) % 4294967296
      function random() {
        state = (state * 1664525 + 1013904223) % 4294967296
        return state / 4294967296
      }
      var r = Math.round(root.tint.r * 255), g = Math.round(root.tint.g * 255), b = Math.round(root.tint.b * 255)
      var colour = "rgba(" + r + "," + g + "," + b + ","
      // The canvas is stretched far more across than down; puffs are drawn
      // squeezed by the same amount so they come out round-ish on screen.
      var squeeze = root.width > 0 && root.height > 0 ? (root.height / height) / (root.width / width) : 0.3
      // Fog gathers in drifts with thinner gaps between them, and lies
      // thicker near the ground than at its top.
      var waves = 1.4 + random() * 1.8, shift = random()
      for (var i = 0; i < 90; i++) {
        var u = 0.03 + 0.94 * random()
        // Thick in the middle of the bank, thinning to nothing at its ends.
        var body = Math.pow(Math.sin(Math.PI * u), 0.7)
        var drift = 0.5 + 0.5 * Math.sin(2 * Math.PI * (u * waves + shift))
        var low = random()
        var cx = u * width
        var cy = height * (0.35 + 0.4 * low * (0.4 + 0.6 * body))
        var radius = height * (0.12 + 0.26 * random()) * (0.55 + 0.45 * body)
        var a = (0.05 + 0.11 * random()) * (0.3 + 0.7 * body) * (0.3 + 0.7 * drift) * (0.6 + 0.4 * low)
        // Puffs a little wider than tall, like fog lying along the ground.
        ctx.save()
        ctx.translate(cx, cy)
        ctx.scale(2.2 * squeeze, 1)
        var gradient = ctx.createRadialGradient(0, 0, 0, 0, 0, radius)
        gradient.addColorStop(0.0, colour + a + ")")
        gradient.addColorStop(0.4, colour + (a * 0.72) + ")")
        gradient.addColorStop(0.75, colour + (a * 0.24) + ")")
        gradient.addColorStop(1.0, colour + "0)")
        ctx.fillStyle = gradient
        ctx.beginPath()
        ctx.arc(0, 0, radius, 0, 2 * Math.PI)
        ctx.fill()
        ctx.restore()
      }
    }
  }

  onSeedChanged: canvas.requestPaint()
  // Repaint when the bank's proportions change (a new screen), not on every
  // pixel of a resize.
  readonly property real proportion: height > 0 ? Math.round(width / height * 4) / 4 : 0
  onProportionChanged: canvas.requestPaint()
  onTintChanged: canvas.requestPaint()
}
