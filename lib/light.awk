# light.awk -- the light model behind the local relighting engine.
#
#   awk -v e=ELEVATION -v m=MORNING(1/0) [-v base=SHOT_ELEVATION] -f light.awk
#
# Prints key=value grade parameters for the sun at elevation e (degrees). With
# `base`, the parameters are relative to a photograph that was itself taken
# with the sun at that elevation: a sunset photo only gets darker toward night,
# never brighter toward noon, and a night photo is left alone. Without it the
# photograph is assumed to be in full daylight (25 degrees).
#
#   exp            exposure multiplier
#   tr tg tb       per-channel tint multipliers
#   sat            saturation multiplier
#   gamma          gamma (>1 lifts midtones, as night scenes need on a monitor)
#   skyTop skyHor  sky gradient colours (#rrggbb); the horizon colour differs
#                  between morning and evening twilight
#   skyAmt         how much of the sky becomes the gradient (0..1)
#   stars          star field strength (0..1)
#   glow           warm horizon glow of a low sun (0..1)
#   neutral        how strongly to neutralise the photo's own colour cast (0..1)
#
# Anchors are interpolated linearly between these elevations. POSIX awk.
function lerp(a, b, t) { return a + (b - a) * t }
function hexv(h) { return index("0123456789abcdef", h) - 1 }
function hx(c, k,   h) { h = tolower(substr(c, 2 + 2 * k, 2)); return hexv(substr(h, 1, 1)) * 16 + hexv(substr(h, 2, 1)) }
function hexlerp(a, b, t,   k, out) { out = "#"; for (k = 0; k < 3; k++) out = out sprintf("%02x", lerp(hx(a, k), hx(b, k), t)); return out }
function at(arr, x,    i) {
  if (x <= E[1]) return arr[1]
  for (i = 1; i < n; i++) if (x >= E[i] && x <= E[i + 1]) return lerp(arr[i], arr[i + 1], (E[i + 1] == E[i]) ? 0 : (x - E[i]) / (E[i + 1] - E[i]))
  return arr[n]
}
function atc(arr, x,    i) {
  if (x <= E[1]) return arr[1]
  for (i = 1; i < n; i++) if (x >= E[i] && x <= E[i + 1]) return hexlerp(arr[i], arr[i + 1], (E[i + 1] == E[i]) ? 0 : (x - E[i]) / (E[i + 1] - E[i]))
  return arr[n]
}
function clamp(v, lo, hi) { return v < lo ? lo : (v > hi ? hi : v) }
BEGIN {
  n = split("-90 -14 -9 -4 0 5 12 25 90", E, " ")
  split("0.30 0.30 0.36 0.50 0.74 0.92 0.98 1.0 1.0", X, " ")
  split("0.55 0.55 0.62 0.78 1.00 1.00 1.00 1.0 1.0", TR, " ")
  split("0.66 0.66 0.71 0.78 0.84 0.92 0.97 1.0 1.0", TG, " ")
  split("1.00 1.00 1.00 1.00 0.70 0.80 0.92 1.0 1.0", TB, " ")
  split("0.45 0.45 0.55 0.75 1.10 1.12 1.05 1.0 1.0", SA, " ")
  split("1.25 1.25 1.18 1.05 1.00 1.00 1.00 1.0 1.0", GA, " ")
  split("#02050d #02050d #07142e #17306a #3a5a9e #5b8ad0 #6c9ad8 #6c9ad8 #6c9ad8", ST, " ")
  split("#08142c #08142c #1c3463 #b8736a #ff9450 #ffc98f #e8eef5 #e8eef5 #e8eef5", SHE, " ")
  split("#08142c #08142c #22355f #b98aa0 #ffae7a #ffd3a6 #e8eef5 #e8eef5 #e8eef5", SHM, " ")
  split("0.92 0.92 0.88 0.82 0.62 0.36 0.10 0.0 0.0", SK, " ")
  split("1.00 1.00 0.55 0.06 0.00 0.00 0.00 0.0 0.0", STA, " ")
  split("0.00 0.00 0.00 0.15 0.55 0.40 0.10 0.0 0.0", GL, " ")
  e += 0; m += 0
  b = (base == "") ? 25 : base + 0
  if (e >= b) {
    # The photograph already shows this much light or less: leave it as shot.
    exv = 1; tr = 1; tg = 1; tb = 1; sat = 1; gam = 1; sk = 0; st = 0; gl = 0
  } else {
    exv = at(X, e) / at(X, b)
    tr = at(TR, e) / at(TR, b); tg = at(TG, e) / at(TG, b); tb = at(TB, e) / at(TB, b)
    sat = at(SA, e) / at(SA, b)
    gam = at(GA, e) / at(GA, b)
    sk = at(SK, e); skb = at(SK, b)
    sk = skb >= 1 ? 0 : clamp((sk - skb) / (1 - skb), 0, 1)
    # Stars only appear in a sky that was not already dark in the photograph.
    st = b > -9 ? at(STA, e) : 0
    gl = b > 20 ? at(GL, e) : 0
  }
  # Neutralise the photo's own cast in proportion to how far the light moves:
  # a warm sunset picture must not stay orange at midnight.
  ne = e <= -4 ? 0.85 : (e >= 12 ? 0.2 : 0.85 - 0.65 * (e + 4) / 16)
  ne *= clamp((at(X, b) - at(X, e)) / 0.2, 0, 1)
  if (e >= b) ne = 0
  # A golden-hour photograph shown at midday loses some of its orange: that is
  # a change of colour, not of light, so it is allowed.
  # Daylight is also less saturated and a touch brighter than golden hour.
  # Kept gentle: pushed harder, an amber photograph turns olive, not white.
  if (e >= b && b > -2 && b < 10 && e > 12) {
    k = clamp((e - 12) / 13, 0, 1)
    ne = 0.35 * k; sat = 1 - 0.08 * k; exv = 1 + 0.04 * k
  }
  printf "exp=%.4f\ntr=%.4f\ntg=%.4f\ntb=%.4f\nsat=%.4f\ngamma=%.4f\n", exv, tr, tg, tb, sat, gam
  printf "skyTop=%s\nskyHor=%s\nskyAmt=%.3f\nstars=%.3f\nglow=%.3f\nneutral=%.3f\n", atc(ST, e), (m ? atc(SHM, e) : atc(SHE, e)), sk, st, gl, ne
}
