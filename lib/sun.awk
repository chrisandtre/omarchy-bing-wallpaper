# sun.awk -- where the sun is, from the NOAA solar calculator equations
# (Meeus, low precision: better than a minute for event times and a few
# hundredths of a degree in position for this century). POSIX awk only, so it
# runs the same under gawk, mawk and busybox awk.
#
#   awk -v mode=pos    -v lat=L -v lon=L -v epoch=T                       -f sun.awk
#       elevation=<deg, refraction-corrected>  azimuth=<deg clockwise from north>
#   awk -v mode=day    -v lat=L -v lon=L -v epoch=T [-v tzoffset=S]       -f sun.awk
#       the local day containing T (tzoffset = seconds east of UTC):
#       noon= maxElevation= sunrise= sunset= dawn= dusk= (epochs; civil
#       twilight for dawn/dusk). An event that does not happen that day (polar
#       day or night) is printed empty, followed by polar=day|night.
#   awk -v mode=series -v lat=L -v lon=L -v start=T -v step=S -v count=N  -f sun.awk
#       one line per instant: epoch elevation azimuth

function rad(d) { return d * PI / 180 }
function deg(r) { return r * 180 / PI }
function tan_(x) { return sin(x) / cos(x) }
function asin_(x) { if (x > 1) x = 1; if (x < -1) x = -1; return atan2(x, sqrt(1 - x * x)) }
function acos_(x) { if (x > 1) x = 1; if (x < -1) x = -1; return atan2(sqrt(1 - x * x), x) }
function fmod(a, b) { return a - b * int(a / b) }
function pmod(a, b) { a = fmod(a, b); return a < 0 ? a + b : a }
function floor_(x) { return x == int(x) ? x : (x < 0 ? int(x) - 1 : int(x)) }

# Sets DECL (radians) and EQT (minutes) for an epoch.
function solar(t,    jc, l0, m, e, c, tl, al, om, ob, y) {
  jc = ((t / 86400 + 2440587.5) - 2451545) / 36525
  l0 = pmod(280.46646 + jc * (36000.76983 + jc * 0.0003032), 360)
  m = 357.52911 + jc * (35999.05029 - 0.0001537 * jc)
  e = 0.016708634 - jc * (0.000042037 + 0.0000001267 * jc)
  c = sin(rad(m)) * (1.914602 - jc * (0.004817 + 0.000014 * jc)) + sin(rad(2 * m)) * (0.019993 - 0.000101 * jc) + sin(rad(3 * m)) * 0.000289
  tl = l0 + c
  om = 125.04 - 1934.136 * jc
  al = tl - 0.00569 - 0.00478 * sin(rad(om))
  ob = 23 + (26 + (21.448 - jc * (46.815 + jc * (0.00059 - jc * 0.001813))) / 60) / 60 + 0.00256 * cos(rad(om))
  DECL = asin_(sin(rad(ob)) * sin(rad(al)))
  y = tan_(rad(ob / 2)); y = y * y
  EQT = 4 * deg(y * sin(2 * rad(l0)) - 2 * e * sin(rad(m)) + 4 * e * y * sin(rad(m)) * cos(2 * rad(l0)) - 0.5 * y * y * sin(4 * rad(l0)) - 1.25 * e * e * sin(2 * rad(m)))
}

# Sets ELEV and AZ (degrees) for an epoch.
function position(t,    mins, tst, ha, la, zen, el, te, r, az) {
  solar(t)
  mins = pmod(t, 86400) / 60
  tst = pmod(mins + EQT + 4 * lon, 1440)
  ha = tst / 4 < 0 ? tst / 4 + 180 : tst / 4 - 180
  la = rad(lat)
  zen = acos_(sin(la) * sin(DECL) + cos(la) * cos(DECL) * cos(rad(ha)))
  el = 90 - deg(zen)
  # Atmospheric refraction lifts the sun near the horizon.
  if (el > 85) r = 0
  else if (el > 5) { te = tan_(rad(el)); r = 58.1 / te - 0.07 / (te * te * te) + 0.000086 / (te * te * te * te * te) }
  else if (el > -0.575) r = 1735 + el * (-518.2 + el * (103.4 + el * (-12.79 + el * 0.711)))
  else r = -20.772 / tan_(rad(el))
  ELEV = el + r / 3600
  if (sin(zen) < 1e-9) AZ = 180
  else {
    az = deg(acos_((sin(la) * cos(zen) - sin(DECL)) / (cos(la) * sin(zen))))
    AZ = ha > 0 ? pmod(az + 180, 360) : pmod(540 - az, 360)
  }
}

# Solar noon (epoch) nearest to t.
function noon_near(t,    day0, n, i) {
  for (i = 0; i < 2; i++) {
    solar(t)
    day0 = floor_(t / 86400) * 86400
    n = day0 + (720 - 4 * lon - EQT) * 60
    while (n - t > 43200) n -= 86400
    while (t - n > 43200) n += 86400
    t = n
  }
  return n
}

# Epoch when the sun crosses `zenith` degrees on the given side of `noon`
# (-1 before, +1 after), or "" when it never does that day. Sets POLAR.
function crossing(noon, zenith, side,    t, i, la, x, ha) {
  la = rad(lat)
  t = noon
  for (i = 0; i < 3; i++) {
    solar(t)
    x = cos(rad(zenith)) / (cos(la) * cos(DECL)) - tan_(la) * tan_(DECL)
    if (x > 1) { POLAR = "night"; return "" }
    if (x < -1) { POLAR = "day"; return "" }
    ha = deg(acos_(x))
    t = noon + side * ha * 240
  }
  return sprintf("%d", t)
}

BEGIN {
  PI = atan2(0, -1)
  lat += 0; lon += 0; epoch += 0; tzoffset += 0
  if (mode == "" || mode == "pos") {
    position(epoch)
    printf "elevation=%.2f\nazimuth=%.2f\n", ELEV, AZ
    exit 0
  }
  if (mode == "series") {
    start += 0; step += 0; count += 0
    for (k = 0; k < count; k++) {
      t = start + k * step
      position(t)
      printf "%d %.2f %.2f\n", t, ELEV, AZ
    }
    exit 0
  }
  if (mode == "day") {
    # Local midday of the local calendar day that contains epoch.
    midday = floor_((epoch + tzoffset) / 86400) * 86400 - tzoffset + 43200
    noon = noon_near(midday)
    position(noon)
    POLAR = ""
    rise = crossing(noon, 90.833, -1); set = crossing(noon, 90.833, 1)
    polar_sun = POLAR; POLAR = ""
    dawn = crossing(noon, 96, -1); dusk = crossing(noon, 96, 1)
    printf "noon=%d\nmaxElevation=%.2f\nsunrise=%s\nsunset=%s\ndawn=%s\ndusk=%s\n", noon, ELEV, rise, set, dawn, dusk
    if (polar_sun != "") printf "polar=%s\n", polar_sun
    exit 0
  }
  print "sun.awk: unknown mode " mode > "/dev/stderr"
  exit 2
}
