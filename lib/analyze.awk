# Input: plain PPM (P3) of a small proxy image. Output: a P2 PGM sky mask on
# the file given by -v maskout, and key=value stats on stdout.
function lum(r, g, b) { return (0.2126 * r + 0.7152 * g + 0.0722 * b) }
NR == 1 { next }
/^#/ { next }
{ for (i = 1; i <= NF; i++) tok[++n] = $i }
END {
  W = tok[1]; H = tok[2]; M = tok[3]; o = 4
  for (y = 0; y < H; y++) for (x = 0; x < W; x++) {
    i = o + (y * W + x) * 3
    R[y, x] = tok[i] / M; G[y, x] = tok[i + 1] / M; B[y, x] = tok[i + 2] / M
    L[y, x] = lum(R[y, x], G[y, x], B[y, x])
  }
  # Local texture: mean absolute luminance difference to the 8 neighbours.
  for (y = 0; y < H; y++) for (x = 0; x < W; x++) {
    s = 0; c = 0
    for (dy = -1; dy <= 1; dy++) for (dx = -1; dx <= 1; dx++) {
      yy = y + dy; xx = x + dx
      if ((dy || dx) && yy >= 0 && yy < H && xx >= 0 && xx < W) { d = L[yy, xx] - L[y, x]; s += (d < 0 ? -d : d); c++ }
    }
    T[y, x] = s / c
  }
  # Sky candidates: smooth, not dark, and sky-coloured (blue-dominant, or
  # near-neutral and bright like cloud or haze, or a smooth warm glow).
  for (y = 0; y < H; y++) for (x = 0; x < W; x++) {
    r = R[y, x]; g = G[y, x]; b = B[y, x]; l = L[y, x]
    mx = r; if (g > mx) mx = g; if (b > mx) mx = b
    mn = r; if (g < mn) mn = g; if (b < mn) mn = b
    s = mx > 0 ? (mx - mn) / mx : 0
    blue = (b >= r && b >= g * 0.92)
    neutral = (s < 0.18 && l > 0.45)
    glow = (r >= g && g >= b && l > 0.35 && T[y, x] < 0.012)
    # aurora: a smooth green band in a dark sky
    aurora = (g > r * 1.25 && g >= b * 0.85 && T[y, x] < 0.02)
    C[y, x] = (T[y, x] < 0.035 && l > 0.12 && (blue || neutral || glow || aurora))
  }
  # Flood fill from the top row through candidates.
  head = 0; tail = 0
  for (x = 0; x < W; x++) if (C[0, x]) { S[0, x] = 1; qy[tail] = 0; qx[tail] = x; tail++ }
  while (head < tail) {
    y = qy[head]; x = qx[head]; head++
    for (k = 0; k < 4; k++) {
      yy = y + (k == 0) - (k == 1); xx = x + (k == 2) - (k == 3)
      if (yy < 0 || yy >= H || xx < 0 || xx >= W) continue
      if (S[yy, xx] || !C[yy, xx]) continue
      # Do not leak across a strong luminance step.
      d = L[yy, xx] - L[y, x]; if (d < 0) d = -d
      if (d > 0.08) continue
      S[yy, xx] = 1; qy[tail] = yy; qx[tail] = xx; tail++
    }
  }
  # Fill holes column by column (clouds, aurora): below a sky pixel, a gap
  # shorter than gapmax rows that is followed by more sky becomes sky.
  gapmax = int(H * 0.30)
  for (x = 0; x < W; x++) {
    last = -1
    for (y = 0; y < H; y++) {
      F[y, x] = S[y, x]
      if (S[y, x]) {
        if (last >= 0 && y - last > 1 && y - last <= gapmax) for (yy = last + 1; yy < y; yy++) F[yy, x] = 1
        last = y
      }
    }
  }
  # Then row by row, above the sky's lowest well-covered row: branches and
  # wires leave narrow horizontal gaps that the column pass cannot close.
  # Kept narrow so columns, towers and masts between patches of sky stay
  # out of the mask.
  hz = 0
  for (y = 0; y < H; y++) { c = 0; for (x = 0; x < W; x++) c += F[y, x]; if (c / W >= 0.5) hz = y }
  for (y = 0; y <= hz; y++) {
    last = -1
    for (x = 0; x < W; x++) if (F[y, x]) {
      if (last >= 0 && x - last > 1 && x - last <= int(W * 0.06)) for (xx = last + 1; xx < x; xx++) F[y, xx] = 1
      last = x
    }
  }
  top = 0
  for (x = 0; x < W; x++) if (F[0, x]) top++
  printf "topRow=%.4f\n", top / W
  # Per-row sky fraction and the horizon: the lowest row where sky still
  # dominates, scanning down until it stops.
  total = 0; sr = sg = sb = 0
  horizon = 0
  for (y = 0; y < H; y++) {
    c = 0
    for (x = 0; x < W; x++) if (F[y, x]) { c++; if (S[y, x]) { cs++; sr += R[y, x]; sg += G[y, x]; sb += B[y, x] } }
    frac[y] = c / W; total += c
  }
  for (y = 0; y < H; y++) if (frac[y] >= 0.30) horizon = y + 1
  ml = 0; mr = mb = 0
  for (y = 0; y < H; y++) for (x = 0; x < W; x++) { ml += L[y, x]; mr += R[y, x]; mb += B[y, x] }
  ml /= W * H; mr /= W * H; mb /= W * H
  mg = 0
  for (y = 0; y < H; y++) for (x = 0; x < W; x++) mg += G[y, x]
  mg /= W * H
  printf "skyFraction=%.4f\nhorizon=%.4f\nmeanLum=%.4f\nwarmth=%.4f\nmeanR=%.4f\nmeanG=%.4f\nmeanB=%.4f\n", total / (W * H), horizon / H, ml, mr - mb, mr, mg, mb
  if (cs > 0) printf "skyR=%.4f\nskyG=%.4f\nskyB=%.4f\n", sr / cs, sg / cs, sb / cs
  # The colour of the sunlit ground: the brighter half of what is not sky.
  # Under an overcast sky that light is gone, so its cast is what to remove.
  gl = 0; gc = 0
  for (y = 0; y < H; y++) for (x = 0; x < W; x++) if (!F[y, x]) { gl += L[y, x]; gc++ }
  if (gc > 0) {
    gl /= gc; lr = lg = lb = 0; lc = 0
    for (y = 0; y < H; y++) for (x = 0; x < W; x++) if (!F[y, x] && L[y, x] > gl) { lr += R[y, x]; lg += G[y, x]; lb += B[y, x]; lc++ }
    if (lc > 0) printf "litR=%.4f\nlitG=%.4f\nlitB=%.4f\n", lr / lc, lg / lc, lb / lc
  }
  # Filled holes stay half sky: a spire, a column's capital or a distant tree
  # line can sit in one (and in blue-hour light, stone is as blue as sky). An
  # aurora's bright green band high in the sky is sky outright, or it shows
  # through the clouds of an overcast hour.
  for (y = 0; y < horizon * 0.85; y++) for (x = 0; x < W; x++) {
    if (!F[y, x] || S[y, x]) continue
    r = R[y, x]; g = G[y, x]; b = B[y, x]
    if (g > r * 1.4 && g > b * 1.05 && L[y, x] > 0.3 && T[y, x] < 0.06) S[y, x] = 1
  }
  print "P2" > maskout; print W, H > maskout; print 255 > maskout
  for (y = 0; y < H; y++) { line = ""; for (x = 0; x < W; x++) line = line (F[y, x] ? (S[y, x] ? 255 : 128) : 0) " "; print line > maskout }
  close(maskout)
}
