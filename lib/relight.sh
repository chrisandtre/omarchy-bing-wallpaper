# shellcheck shell=bash
# shellcheck disable=SC2034,SC2054  # nameref writes; commas are ImageMagick geometry
#
# relight.sh -- the local relighting engine: today's picture as it would look
# with the sun at another height and under another sky, made with ImageMagick
# alone. No network, no key. Sourced by bin/bing-wallpaper (uses $AWK, $MV,
# log and PLUGIN_ROOT from it).
#
# It works by grading rather than inventing: one colour matrix (exposure,
# tint, saturation and a neutralisation of the photo's own colour cast) and a
# gamma curve set by the light model in lib/light.awk, then, where the picture
# clearly has a sky, a new sky gradient that keeps the old one's clouds, stars,
# generated cloud cover and a low sun's glow, and finally fog, rain or snow.
# It can make a photograph darker, cooler, greyer, wetter; it cannot switch on
# a city's lights or turn a night photograph into day. With an AI key the image
# model does those (lib/ai.sh) and this engine only fine-grades its keyframes.
#
# Commands are written so ImageMagick 6 (`convert`) and 7 (`magick`) agree on
# them; the plugin calls them as `magick`.

RELIGHT_ANALYZE_AWK="$PLUGIN_ROOT/lib/analyze.awk"
RELIGHT_LIGHT_AWK="$PLUGIN_ROOT/lib/light.awk"
# Frames wider than this are not worth the time; Bing's UHD is 3840 wide.
RELIGHT_MAX_WIDTH=3840

relight_available() { command -v magick >/dev/null 2>&1; }

# Read key=value lines from a file into the associative array named $2.
relight_read_env() {
  local file="$1" line key
  local -n into="$2"
  [[ -r $file ]] || return 1
  while IFS= read -r line; do
    [[ $line =~ ^([A-Za-z][A-Za-z0-9_]*)=(.*)$ ]] || continue
    key=${BASH_REMATCH[1]}
    into[$key]=${BASH_REMATCH[2]}
  done <"$file"
}

# Elevation the photograph itself was taken at, by its shot phase.
relight_shot_elevation() {
  case "$1" in
    night) echo -16 ;;
    dusk) echo -4 ;;
    golden) echo 4 ;;
    *) echo 25 ;;
  esac
}

# Decide when the photograph was taken from how Bing describes it, then from
# how dark it is. Bing titles say "at dawn", "under the Northern Lights",
# "at sunset"; the description is only trusted for unmistakable night words
# because it often mentions dawn or dusk in passing.
#   relight_shot_phase TITLE HEADLINE DESCRIPTION MEANLUM -> night|dusk|golden|day
relight_shot_phase() {
  local head desc lum="${4:-0.5}"
  head=$(tr '[:upper:]' '[:lower:]' <<<"$1 $2")
  desc=$(tr '[:upper:]' '[:lower:]' <<<"$3")
  if [[ $head =~ (night|northern[[:space:]]lights|aurora|milky[[:space:]]way|starry|stars|moonlit|moonlight|after[[:space:]]dark|fireworks|nocturn) ]] ||
     [[ $desc =~ (northern[[:space:]]lights|aurora[[:space:]]borealis|aurora[[:space:]]australis|milky[[:space:]]way|night[[:space:]]sky|starry[[:space:]]sky) ]]; then
    echo night
  elif [[ $head =~ (dusk|twilight|blue[[:space:]]hour|evening|illuminated|lit[[:space:]]up) ]]; then
    echo dusk
  elif [[ $head =~ (sunset|sunrise|dawn|golden[[:space:]]hour|golden[[:space:]]light|first[[:space:]]light|daybreak) ]]; then
    echo golden
  elif "$AWK" -v l="$lum" 'BEGIN { exit !(l < 0.14) }'; then
    echo night
  else
    echo day
  fi
}

# Analyse a picture once: sky mask and statistics, from a 320x180 proxy.
#   relight_analyze IMAGE DIR -> DIR/analysis.env, DIR/sky.pgm
relight_analyze() {
  local image="$1" dir="$2" size stats
  [[ -s $dir/analysis.env && -s $dir/sky.pgm ]] && return 0
  relight_available || return 2
  mkdir -p "$dir" || return 1
  size=$(magick "$image" -auto-orient -format '%w %h' info: 2>/dev/null) || return 1
  [[ $size =~ ^([0-9]+)\ ([0-9]+)$ ]] || return 1
  stats=$(magick "$image" -auto-orient -resize '320x180!' -depth 8 -compress none ppm:- 2>/dev/null |
    "$AWK" -v maskout="$dir/sky.pgm.part" -f "$RELIGHT_ANALYZE_AWK") || { rm -f "$dir/sky.pgm.part"; return 1; }
  [[ -s $dir/sky.pgm.part ]] || return 1
  {
    printf '%s\n' "$stats"
    printf 'width=%s\nheight=%s\n' "${BASH_REMATCH[1]}" "${BASH_REMATCH[2]}"
    # Sky effects only where there clearly is a sky: most of the top edge, a
    # tenth of the frame. Stars only in a sky that reads as sky-blue.
    "$AWK" -F= '{ v[$1] = $2 } END {
      ok = (v["topRow"] >= 0.6 && v["skyFraction"] >= 0.10)
      printf "skyOk=%d\nskyBlue=%d\n", ok, (ok && v["skyB"] > v["skyR"] + 0.05) }' <<<"$stats"
  } >"$dir/analysis.env.part"
  "$MV" "$dir/sky.pgm.part" "$dir/sky.pgm" && "$MV" "$dir/analysis.env.part" "$dir/analysis.env"
}

# Full-size soft masks, cached per width: the filled sky for gradients and
# clouds, and an eroded clear-sky mask for stars.
relight_masks() {
  local dir="$1" w="$2" h="$3"
  if [[ ! -s $dir/sky-$w.png ]]; then
    magick "$dir/sky.pgm" -resize "${w}x${h}!" -blur "0x$(( w / 240 + 1 ))" "$dir/sky-$w.png.part.png" &&
      "$MV" "$dir/sky-$w.png.part.png" "$dir/sky-$w.png" || return 1
  fi
  if [[ ! -s $dir/clear-$w.png ]]; then
    magick "$dir/sky.pgm" -threshold 60% -morphology Erode Disk:2 -resize "${w}x${h}!" -blur 0x2 "$dir/clear-$w.png.part.png" &&
      "$MV" "$dir/clear-$w.png.part.png" "$dir/clear-$w.png" || return 1
  fi
}

# hex colour helpers in awk (POSIX awk cannot read "0x.." numbers)
RELIGHT_AWK_HEX='function hv(h) { return index("0123456789abcdef", h) - 1 }
function hx(c, k,   h) { h = tolower(substr(c, 2 + 2 * k, 2)); return hv(substr(h, 1, 1)) * 16 + hv(substr(h, 2, 1)) }
function clamp(v) { return v < 0 ? 0 : (v > 255 ? 255 : v) }'

# Render one frame.
#   relight_render IMAGE DIR ELEV MORNING CLASS COVER INTENSITY SHOT SEED OUT [WIDTH] [clean]
# CLASS: clear cloudy overcast fog rain snow storm; COVER, INTENSITY 0..1;
# SHOT: night|dusk|golden|day (see relight_shot_phase). "clean" leaves out the
# rain streaks and snowflakes, for the living layer that animates its own.
relight_render() {
  local image="$1" dir="$2" e="$3" m="$4" wx="$5" cov="$6" inten="$7" shot="$8" seed="$9" out="${10}"
  local width="${11:-}" clean="${12:-}"
  local -A S=() P=()
  relight_available || return 2
  relight_analyze "$image" "$dir" || return 1
  relight_read_env "$dir/analysis.env" S || return 1
  relight_read_env <("$AWK" -v e="$e" -v m="$m" -v base="$(relight_shot_elevation "$shot")" -f "$RELIGHT_LIGHT_AWK") P || return 1

  local W H
  W=${S[width]:-3840}
  [[ -n $width ]] && W=$width
  (( W > RELIGHT_MAX_WIDTH )) && W=$RELIGHT_MAX_WIDTH
  H=$(( W * ${S[height]:-2160} / ${S[width]:-3840} ))
  relight_masks "$dir" "$W" "$H" || return 1

  # Weather bends the light model: cloud cover dims, flattens and greys it,
  # rain and storms darken it, and cloud replaces the sky.
  local exp sat tr tg tb gam skyamt stars glow ceff
  read -r exp sat tr tg tb gam skyamt stars glow ceff < <("$AWK" \
    -v ex="${P[exp]}" -v sat="${P[sat]}" -v tr="${P[tr]}" -v tg="${P[tg]}" -v tb="${P[tb]}" -v g="${P[gamma]}" \
    -v sk="${P[skyAmt]}" -v st="${P[stars]}" -v gl="${P[glow]}" -v wx="$wx" -v cov="$cov" -v base="$(relight_shot_elevation "$shot")" '
    BEGIN {
      ex += 0; c = cov + 0
      if (wx == "overcast" || wx == "rain" || wx == "storm" || wx == "snow") c = (c < 0.85 ? 0.95 : c)
      if (wx == "fog") c = (c < 0.6 ? 0.6 : c)
      if (wx == "clear" && c > 0.3) c = 0.3
      ex *= 1 - 0.22 * c
      if (wx == "rain") ex *= (ex < 0.45 ? 1.0 : 0.88)
      if (wx == "storm") ex *= (ex < 0.45 ? 0.9 : 0.72)
      sat = 1 + (sat - 1) * (1 - 0.7 * c); sat *= 1 - 0.35 * c
      tr = 1 + (tr - 1) * (1 - 0.6 * c); tg = 1 + (tg - 1) * (1 - 0.6 * c); tb = 1 + (tb - 1) * (1 - 0.6 * c)
      st *= (1 - c) ^ 2; gl *= (1 - c)
      # Cloud replaces the sky whatever the hour: past half cover it hides
      # even a night photograph'"'"'s aurora and stars.
      if ((base > -9 || c > 0.5) && sk < 0.92 * c) sk = 0.92 * c
      printf "%.4f %.4f %.4f %.4f %.4f %.4f %.4f %.4f %.4f %.4f\n", ex, sat, tr, tg, tb, g, sk, st, gl, c }')

  # One matrix: exposure x tint x gray-world neutralisation x saturation.
  local cm
  # Under heavy cloud the sun's own colour leaves the lit ground too: half of
  # that cast goes, and the light turns a little cool. Not for night shots,
  # whose light is lamps and moon, and kept within a quarter either way:
  # pushed further, an amber photograph turns olive, not grey.
  cm=$("$AWK" -v e="$exp" -v s="$sat" -v tr="$tr" -v tg="$tg" -v tb="$tb" -v k="${P[neutral]}" \
    -v mr="${S[meanR]:-0.5}" -v mg="${S[meanG]:-0.5}" -v mb="${S[meanB]:-0.5}" \
    -v lr="${S[litR]:-0}" -v lg="${S[litG]:-0}" -v lb="${S[litB]:-0}" \
    -v c="$ceff" -v base="$(relight_shot_elevation "$shot")" 'BEGIN {
      w[1] = 0.2126; w[2] = 0.7152; w[3] = 0.0722
      l = 0.2126 * mr + 0.7152 * mg + 0.0722 * mb
      split(mr " " mg " " mb, mm, " ")
      # Only a cast the light could have made is neutralised. Light runs from
      # amber to blue, with green between red and blue (a deep red sunset
      # included); a mean whose green lies outside them (the magenta of a red
      # flower below, the green of a forest above) is the subject colour, and
      # taking it out would turn white frost green.
      mx = mr > mg ? (mr > mb ? mr : mb) : (mg > mb ? mg : mb)
      lo = mr < mb ? mr : mb; hi = mr < mb ? mb : mr
      off = mg < lo ? lo - mg : (mg > hi ? mg - hi : 0)
      off = mx > 0.01 ? off / mx : 0
      k *= off <= 0.05 ? 1 : (off >= 0.15 ? 0 : (0.15 - off) / 0.1)
      ko =(base > -9 && c > 0.45) ? 0.5 * (c > 0.95 ? 1 : (c - 0.45) / 0.5) : 0
      ll = 0.2126 * lr + 0.7152 * lg + 0.0722 * lb
      # A deeply amber subject (dry grass, a backlit haze) is that colour in
      # any light; only a picture whose lit ground is pale and warm is balanced.
      amb = lr > 0.05 ? lb / lr : 1
      ko *= amb >= 0.45 ? 1 : (amb <= 0.3 ? 0 : (amb - 0.3) / 0.15)
      split(lr " " lg " " lb, lm, " ")
      split((1 - 0.04 * ko) " 1 " (1 + 0.06 * ko), cool, " ")
      for (i = 1; i <= 3; i++) {
        gn = mm[i] > 0.01 ? l / mm[i] : 1; if (gn < 0.6) gn = 0.6; if (gn > 1.6) gn = 1.6
        n[i] = 1 + k * (gn - 1)
        go = (ll > 0.05 && lm[i] > 0.01) ? ll / lm[i] : 1; if (go < 0.75) go = 0.75; if (go > 1.25) go = 1.25
        n[i] *= (1 + ko * (go - 1)) * cool[i]
      }
      t[1] = tr * n[1]; t[2] = tg * n[2]; t[3] = tb * n[3]
      for (i = 1; i <= 3; i++) for (j = 1; j <= 3; j++) printf "%.5f ", e * t[i] * (s * (i == j) + (1 - s) * w[j]) }')

  local hh horizon="${S[horizon]:-0.5}" skyok="${S[skyOk]:-0}" skyblue="${S[skyBlue]:-0}"
  hh=$("$AWK" -v h="$horizon" -v H="$H" 'BEGIN { v = int(h * H); if (v < 2) v = 2; if (v > H - 2) v = H - 2; print v }')

  local -a args=( "$image" -auto-orient -resize "${W}x${H}!" -write mpr:orig
                  -color-matrix "$cm" -gamma "$gam" )

  # Heavy cloud flattens the light: no hard shadows under an overcast sky.
  local flat
  flat=$("$AWK" -v c="$ceff" 'BEGIN { if (c > 0.45) printf "%.2f", 1 + 3.5 * (c - 0.45) / 0.55 }')
  [[ -n $flat ]] && args+=( +sigmoidal-contrast "${flat}x50%" )

  if (( skyok )) && "$AWK" -v a="$skyamt" -v c="$ceff" 'BEGIN { exit !(a > 0.01 || c > 0.12) }'; then
    local sky_top="${P[skyTop]}" sky_hor="${P[skyHor]}" cloud_grey
    # Cloud brightness: daylight's, scaled by exposure; over a photograph
    # taken at night, a little above that photograph's own sky.
    cloud_grey=$("$AWK" -v e="$exp" -v base="$(relight_shot_elevation "$shot")" \
      -v r="${S[skyR]:-0.3}" -v g="${S[skyG]:-0.3}" -v b="${S[skyB]:-0.3}" 'BEGIN {
        if (base <= -9) { v = 255 * (0.2126 * r + 0.7152 * g + 0.0722 * b) * 1.1 * e; if (v > 150) v = 150 }
        else v = 235 * e ^ 0.9
        printf "%d", (v < 12 ? 12 : v) }')
    if "$AWK" -v c="$ceff" 'BEGIN { exit !(c > 0.5) }'; then
      # An overcast sky is grey, lit from the horizon.
      sky_top=$("$AWK" -v a="$sky_top" -v c="$ceff" -v g="$(( cloud_grey * 72 / 100 ))" "$RELIGHT_AWK_HEX"'
        BEGIN { printf "#"; for (k = 0; k < 3; k++) printf "%02x", clamp(hx(a, k) * (1 - c) + (g + 2 * k) * c) }')
      sky_hor=$("$AWK" -v a="$sky_hor" -v c="$ceff" -v g="$(( cloud_grey * 85 / 100 ))" "$RELIGHT_AWK_HEX"'
        BEGIN { printf "#"; for (k = 0; k < 3; k++) printf "%02x", clamp(hx(a, k) * (1 - c) + (g + 2 * k) * c) }')
    fi
    # The new sky: a vertical gradient carrying the old sky's structure.
    args+=( \( -size "${W}x${hh}" "gradient:${sky_top}-${sky_hor}" -size "${W}x$(( H - hh ))" "xc:${sky_hor}" -append
               \( mpr:orig -colorspace gray -level 15%,95% \) -compose softlight -composite \)
            \( "$dir/sky-$W.png" -evaluate multiply "$skyamt" \) -compose over -composite )
    # Clouds: two octaves of noise stretched sideways, thresholded to cover the
    # reported fraction of the sky.
    if "$AWK" -v c="$ceff" 'BEGIN { exit !(c > 0.12) }'; then
      local cloudc thr
      cloudc=$("$AWK" -v g="$cloud_grey" -v c="$ceff" 'BEGIN { if (c > 0.8) g = int(g * 0.82)
        printf "#%02x%02x%02x", g, (g + 2 > 255 ? 255 : g + 2), (g + 5 > 255 ? 255 : g + 5) }')
      thr=$("$AWK" -v c="$ceff" 'BEGIN { printf "%d", (1 - c) * 100 }')
      args+=( \( -size "${W}x${H}" "xc:$cloudc" \)
              \( -size 160x216 xc: -seed "$(( seed + 5 ))" +noise Random -channel G -separate +channel -blur 0x7 -auto-level
                 \( -size 160x216 xc: -seed "$(( seed + 6 ))" +noise Random -channel G -separate +channel -blur 0x2 -auto-level \) -compose softlight -composite
                 -sigmoidal-contrast "9x${thr}%" -resize "${W}x${H}!" "$dir/sky-$W.png" -compose multiply -composite -evaluate multiply 0.9 \)
              -compose over -composite )
    fi
    # Stars, fading toward the horizon, only in clear blue sky.
    if (( skyblue )) && "$AWK" -v s="$stars" 'BEGIN { exit !(s > 0.02) }'; then
      args+=( \( -size "${W}x${H}" xc: -seed "$seed" +noise Random -channel G -separate +channel -threshold 99.86%
                 \( -size "${W}x${H}" xc: -seed "$(( seed + 1 ))" +noise Random -channel R -separate +channel \) -compose multiply -composite
                 -blur 0x0.6 -level 0,45%
                 \( -size "${W}x${H}" gradient:white-black -level "0%,$("$AWK" -v h="$horizon" 'BEGIN { printf "%d", h * 100 + 2 }')%" \) -compose multiply -composite
                 "$dir/clear-$W.png" -compose multiply -composite -evaluate multiply "$stars" \)
              -compose screen -composite )
    fi
  fi

  # A low sun warms the horizon on its side of the frame.
  if "$AWK" -v g="$glow" 'BEGIN { exit !(g > 0.02) }'; then
    local gx gy
    gx=120; (( m )) || gx=360
    gy=$(( hh * 270 / H ))
    args+=( \( -size 480x270 xc:black -fill "${P[skyHor]}" -draw "circle $gx,$gy $(( gx + 150 )),$gy" -blur 0x60
               -resize "${W}x${H}!" -evaluate multiply "$glow" \) -compose screen -composite )
  fi

  # Fog: haze strongest at the horizon, thinning toward the camera.
  if [[ $wx == fog ]]; then
    local fogc fogk
    # The fog takes the hour's light; with no sky in the frame its densest
    # band sits a little above the middle.
    local fh=$hh
    (( skyok )) || fh=$(( H * 45 / 100 ))
    fogc=$("$AWK" -v e="$exp" -v tr="$tr" -v tg="$tg" -v tb="$tb" 'function c(v) { v = int(v); return (v > 255 ? 255 : v) }
      BEGIN { g = 40 + 170 * e; printf "#%02x%02x%02x", c(g * (0.5 + 0.5 * tr)), c((g + 3) * (0.5 + 0.5 * tg)), c((g + 8) * (0.5 + 0.5 * tb)) }')
    fogk=$("$AWK" -v i="$inten" 'BEGIN { v = 0.38 + 0.3 * i; printf "%.2f", (v > 0.68 ? 0.68 : v) }')
    args+=( \( -size "${W}x${H}" "xc:$fogc" \)
            \( -size "1x${fh}" gradient:gray70-white -size "1x$(( H - fh ))" gradient:white-gray20 -append -resize "${W}x${H}!" -evaluate multiply "$fogk" \)
            -compose over -composite )
  fi

  # Night and twilight: a gentle vignette.
  if "$AWK" -v e="$exp" 'BEGIN { exit !(e < 0.6) }'; then
    args+=( \( -size 320x180 radial-gradient:white-gray55 -resize "${W}x${H}!" \) -compose multiply -composite )
  fi

  # Precipitation, unless the living layer is going to animate it.
  if [[ $clean != clean ]]; then
    local amount
    if [[ $wx == rain || $wx == storm ]]; then
      amount=$("$AWK" -v i="$inten" 'BEGIN { printf "%.2f", 0.3 + 0.4 * i }')
      args+=( \( -size "$(( W / 2 ))x$(( H / 2 ))" xc: -seed "$(( seed + 2 ))" +noise Random -channel G -separate +channel
                 -threshold "$("$AWK" -v i="$inten" 'BEGIN { printf "%.2f", 99.7 - 0.35 * i }')%" -virtual-pixel black -motion-blur 0x12+100 -level 0,35%
                 -resize "${W}x${H}!" -evaluate multiply "$amount" \) -compose screen -composite )
    elif [[ $wx == snow ]]; then
      args+=( \( -size "${W}x${H}" xc: -seed "$(( seed + 3 ))" +noise Random -channel G -separate +channel -threshold 99.93% -blur 0x2.2 -level 0,22%
                 \( -size "$(( W / 3 ))x$(( H / 3 ))" xc: -seed "$(( seed + 4 ))" +noise Random -channel G -separate +channel -threshold 99.75% -blur 0x0.7 -level 0,45% -resize "${W}x${H}!" \) -compose lighten -composite
                 \( -size "${W}x${H}" xc: -seed "$(( seed + 7 ))" +noise Random -channel G -separate +channel -threshold 99.985% -blur 0x4 -level 0,12% \) -compose lighten -composite \)
              -compose screen -composite )
    fi
  fi

  local tmp="$out.part.jpg"
  if magick "${args[@]}" -strip -quality 90 "$tmp" 2>/dev/null && [[ -s $tmp ]]; then
    "$MV" "$tmp" "$out"
  else
    rm -f "$tmp"
    return 1
  fi
}

# Grade an AI keyframe from the elevation it was made for to the elevation of
# the hour it is shown at, so consecutive hours sharing a keyframe still
# differ. Colour matrix and gamma only; never more than a gentle step.
#   relight_finegrade IN ELEV_ACTUAL ELEV_ANCHOR MORNING OUT
relight_finegrade() {
  local in="$1" act="$2" anchor="$3" m="$4" out="$5" cm gam
  local -A P=()
  relight_available || return 2
  if "$AWK" -v a="$act" -v b="$anchor" 'BEGIN { exit !(a < b) }'; then
    relight_read_env <("$AWK" -v e="$act" -v m="$m" -v base="$anchor" -f "$RELIGHT_LIGHT_AWK") P || return 1
    cm=$("$AWK" -v e="${P[exp]}" -v tr="${P[tr]}" -v tg="${P[tg]}" -v tb="${P[tb]}" 'BEGIN {
      printf "%.5f 0 0 0 %.5f 0 0 0 %.5f", e * tr, e * tg, e * tb }')
    gam=${P[gamma]}
  else
    # Brighter than the keyframe: undo a little of what the keyframe's own
    # darkness would have cost, capped.
    relight_read_env <("$AWK" -v e="$anchor" -v m="$m" -v base="$act" -f "$RELIGHT_LIGHT_AWK") P || return 1
    cm=$("$AWK" -v e="${P[exp]}" -v tr="${P[tr]}" -v tg="${P[tg]}" -v tb="${P[tb]}" '
      function cap(v) { return v > 1.2 ? 1.2 : v }
      BEGIN { printf "%.5f 0 0 0 %.5f 0 0 0 %.5f", cap(1 / (e * tr)), cap(1 / (e * tg)), cap(1 / (e * tb)) }')
    gam=$("$AWK" -v g="${P[gamma]}" 'BEGIN { printf "%.4f", (g > 0 ? 1 / g : 1) }')
  fi
  local tmp="$out.part.jpg"
  if magick "$in" -color-matrix "$cm" -gamma "$gam" -strip -quality 90 "$tmp" 2>/dev/null && [[ -s $tmp ]]; then
    "$MV" "$tmp" "$out"
  else
    rm -f "$tmp"
    return 1
  fi
}

# A small copy for the panel's filmstrip.
relight_thumb() {
  local in="$1" out="$2" tmp="$2.part.jpg"
  magick "$in" -resize 480x -strip -quality 82 "$tmp" 2>/dev/null && [[ -s $tmp ]] && "$MV" "$tmp" "$out" || { rm -f "$tmp"; return 1; }
}
