#!/usr/bin/env bash
# lib/relight.sh, the local engine: analyse a synthetic picture (sky gradient
# over dark ground), relight it for several hours and skies, and check sizes
# and that night really is darker than noon. Needs ImageMagick as `magick`
# (7, or 6 behind a shim that execs `convert`); skips cleanly without it.

# shellcheck source=tests/helpers.sh
source "$(dirname "$0")/helpers.sh"

t_tmpdir; T=$T_TMP

# --- the environment bin/bing-wallpaper gives the library
# shellcheck disable=SC2034  # read by lib/relight.sh
PLUGIN_ROOT=$ROOT
# shellcheck disable=SC2034
MV=$(command -v mv) AWK=awk
log() { printf 'LOG: %s\n' "$*" >>"$T/log"; }

# shellcheck source=lib/relight.sh
source "$ROOT/lib/relight.sh"

# ------------------------------------------------- what needs no ImageMagick

# title|headline|description|mean luminance|phase
SHOTS=(
  "Northern lights over Abisko|||0.5|night"
  "A starry sky over the dunes|||0.5|night"
  "Sunset at Uluru|||0.5|golden"
  "Morning|Lighthouse at dawn||0.5|golden"
  "Blue hour in Venice|||0.5|dusk"
  "A field|||0.10|night"
  "A field|||0.50|day"
  "A field||Under the Milky Way the herd sleeps|0.5|night"
  "A field||They set out at dawn and walked all day|0.5|day"
)
for row in "${SHOTS[@]}"; do
  IFS='|' read -r title head desc lum want <<<"$row"
  t_eq "relight_shot_phase: $title${head:+ / $head}${desc:+ / $desc} (lum $lum)" "$want" "$(relight_shot_phase "$title" "$head" "$desc" "$lum")"
done
for row in night:-16 dusk:-4 golden:4 day:25; do
  t_eq "relight_shot_elevation ${row%%:*}" "${row#*:}" "$(relight_shot_elevation "${row%%:*}")"
done
mkdir -p "$T/empty"
# shellcheck disable=SC2123  # an empty PATH is the point
(PATH="$T/empty"; relight_render "$T/none.jpg" "$T/none" 10 1 clear 0 0 day 1 "$T/none-out.jpg" 640); rc=$?
t_eq "relight_render without ImageMagick says so (2)" 2 "$rc"

if ! t_have magick; then
  t_skip "relight_analyze and relight_render" "ImageMagick (magick) is not installed"
  t_done
fi

mean() { magick "$1" -colorspace gray -format '%[fx:mean]' info:; }
size() { magick "$1" -format '%w %h %m' info:; }
less() { awk -v a="$1" -v b="$2" 'BEGIN { exit !(a < b) }'; }

# A blue sky gradient over textured dark ground, the horizon at 60%.
pic="$T/picture.jpg"
magick -size 640x216 gradient:'#2f6fc4'-'#bcd6f0' \
  \( -size 640x144 xc:'#33421f' -seed 3 -attenuate 0.8 +noise Gaussian \) -append -quality 92 "$pic"
t_eq "the test picture is 640x360" "640 360 JPEG" "$(size "$pic")"

# ------------------------------------------------------------------ analyse

AWKS=()
for a in gawk mawk; do t_have "$a" && AWKS+=("$(command -v "$a")"); done
(( ${#AWKS[@]} )) || AWKS=(awk)
first=""
for AWK in "${AWKS[@]}"; do
  tag="[${AWK##*/}]"
  dir="$T/analysis-${AWK##*/}"
  t_ok "$tag relight_analyze" relight_analyze "$pic" "$dir"
  t_ok "$tag ... writes analysis.env" test -s "$dir/analysis.env"
  t_ok "$tag ... and the sky mask" test -s "$dir/sky.pgm"
  env=$(cat "$dir/analysis.env" 2>/dev/null)
  get() { awk -F= -v k="$1" '$1 == k { print $2 }' <<<"$env"; }
  t_eq "$tag ... records the size" "640 360" "$(get width) $(get height)"
  t_eq "$tag ... finds the sky" "1 1" "$(get skyOk) $(get skyBlue)"
  t_near "$tag ... and the horizon" 0.6 "$(get horizon)" 0.05
  t_near "$tag ... and the sky's share of the frame" 0.6 "$(get skyFraction)" 0.05
  t_ok "$tag ... and the colour of the lit ground (below the sky, green-brown)" \
    awk -v r="$(get litR)" -v g="$(get litG)" -v b="$(get litB)" 'BEGIN { exit !(r > 0.1 && g > r && g > b) }'
  if [[ -z $first ]]; then
    first=$env
  else
    t_eq "$tag the analysis is the same under every awk" "$first" "$env"
  fi
done
AWK=${AWKS[0]}
dir="$T/analysis-${AWK##*/}"
stamp=$(stat -c %Y "$dir/analysis.env")
touch -d '@1000000000' "$dir/analysis.env"
t_ok "relight_analyze again is a no-op" relight_analyze "$pic" "$dir"
t_eq "... that leaves the cached analysis alone" 1000000000 "$(stat -c %Y "$dir/analysis.env")"
touch -d "@$stamp" "$dir/analysis.env"
echo "not a picture" >"$T/bad.jpg"
t_not "relight_analyze refuses something that is not a picture" relight_analyze "$T/bad.jpg" "$T/bad"
t_ok "... and leaves no analysis behind" test ! -e "$T/bad/analysis.env"

# ------------------------------------------------------------------- render

# name elevation morning class cover intensity
FRAMES=(
  "noon 50 1 clear 0.05 0"
  "sunset 2 0 clear 0.05 0"
  "dusk -4 0 clear 0.05 0"
  "night -30 0 clear 0.05 0"
  "cloudy 40 1 cloudy 0.5 0"
  "overcast 30 1 overcast 0.95 0"
  "fog 5 1 fog 0.8 0.7"
  "rain 20 1 rain 1 0.6"
  "storm 15 0 storm 1 0.9"
  "snow 10 1 snow 1 0.6"
)
declare -A M=()
for row in "${FRAMES[@]}"; do
  read -r name e m wx cov inten <<<"$row"
  out="$T/frame-$name.jpg"
  t_ok "relight_render $name ($wx at ${e} degrees)" relight_render "$pic" "$dir" "$e" "$m" "$wx" "$cov" "$inten" day 11 "$out" 640
  t_eq "... $name is a 640x360 JPEG" "640 360 JPEG" "$(size "$out" 2>/dev/null)"
  M[$name]=$(mean "$out" 2>/dev/null)
done
t_ok "night (${M[night]}) is darker than dusk (${M[dusk]})" less "${M[night]}" "${M[dusk]}"
t_ok "dusk (${M[dusk]}) is darker than noon (${M[noon]})" less "${M[dusk]}" "${M[noon]}"
t_ok "a storm (${M[storm]}) is darker than a clear noon (${M[noon]})" less "${M[storm]}" "${M[noon]}"
t_ok "night is properly dark (${M[night]} < 0.15)" less "${M[night]}" 0.15

t_ok "relight_render clean (no baked rain streaks)" relight_render "$pic" "$dir" 20 1 rain 1 0.6 day 11 "$T/frame-rain-clean.jpg" 640 clean
t_ok "baked rain streaks brighten the frame a little" less "$(mean "$T/frame-rain-clean.jpg")" "${M[rain]}"
# Colour that the light made goes at night; colour that the subject is stays.
# A red flower dusted with white frost: the frost must not turn green.
rgb() { magick "$1" ${2:+-crop "$2"} -format '%[fx:mean.r] %[fx:mean.g] %[fx:mean.b]' info:; }
magick -size 640x360 xc:'#c81e5a' -fill white -draw 'rectangle 220 130 420 230' "$T/flower.jpg"
t_ok "relight_render a red flower at night" relight_render "$T/flower.jpg" "$T/flower" -30 0 clear 0.05 0 day 11 "$T/flower-night.jpg" 640
read -r r g b < <(rgb "$T/flower-night.jpg" 100x50+270+155)
t_ok "... its white frost turns night-blue, not green ($r $g $b)" awk -v r="$r" -v g="$g" -v b="$b" \
  'BEGIN { exit !(g < b && g - r < 0.05) }'
# An orange sunset photograph at midnight still loses its orange.
magick -size 640x360 gradient:'#f0a050'-'#c06020' "$T/sunset.jpg"
relight_render "$T/sunset.jpg" "$T/sunset" -30 0 clear 0.05 0 day 11 "$T/sunset-night.jpg" 640
read -r r g b < <(rgb "$T/sunset-night.jpg")
t_ok "an orange sunset at midnight is no longer orange ($r $g $b)" awk -v r="$r" -v b="$b" \
  'BEGIN { exit !(r > 0 && b / r > 0.75) }'
# Nor a deep red one: red to amber is the light's colour too, not the subject's.
for grad in '#c03018-#601008' '#d04020-#802010'; do
  magick -size 640x360 gradient:"$grad" "$T/red.jpg"
  relight_render "$T/red.jpg" "$T/red" -30 0 clear 0.05 0 day 11 "$T/red-night.jpg" 640
  read -r r g b < <(rgb "$T/red-night.jpg")
  t_ok "a deep red sunset ($grad) at midnight turns night blue ($r $g $b)" awk -v r="$r" -v b="$b" \
    'BEGIN { exit !(r > 0 && b > r) }'
  rm -rf "$T/red"
done
# A photograph taken at night cannot be turned into day: it is left alone.
t_ok "relight_render a night shot at noon" relight_render "$pic" "$dir" 50 1 clear 0.05 0 night 11 "$T/frame-nightshot.jpg" 640
t_near "... stays as dark as it was" "$(mean "$pic")" "$(mean "$T/frame-nightshot.jpg")" 0.05
t_ok "relight_render at the picture's own width" relight_render "$pic" "$dir" 50 1 clear 0.05 0 day 11 "$T/frame-default.jpg"
t_eq "... is 640x360" "640 360 JPEG" "$(size "$T/frame-default.jpg" 2>/dev/null)"
t_ok "relight_render at half width" relight_render "$pic" "$dir" 50 1 clear 0.05 0 day 11 "$T/frame-320.jpg" 320
t_eq "... is 320x180" "320 180 JPEG" "$(size "$T/frame-320.jpg" 2>/dev/null)"
t_eq "no half-written frames are left" "" "$(cd "$T" && ls -- *.part* 2>/dev/null)"

# ------------------------------------------------------- finegrade, thumbs

t_ok "relight_finegrade toward night" relight_finegrade "$T/frame-noon.jpg" -5 10 1 "$T/grade-dark.jpg"
t_ok "... darkens" less "$(mean "$T/grade-dark.jpg")" "${M[noon]}"
t_ok "relight_finegrade toward noon" relight_finegrade "$T/frame-noon.jpg" 30 10 1 "$T/grade-bright.jpg"
t_ok "... brightens" less "${M[noon]}" "$(mean "$T/grade-bright.jpg")"
t_ok "relight_finegrade to its own elevation" relight_finegrade "$T/frame-noon.jpg" 10 10 1 "$T/grade-same.jpg"
t_near "... changes nothing" "${M[noon]}" "$(mean "$T/grade-same.jpg")" 0.01
t_ok "relight_thumb" relight_thumb "$T/frame-noon.jpg" "$T/thumb.jpg"
t_eq "... is 480 wide" "480 270 JPEG" "$(size "$T/thumb.jpg" 2>/dev/null)"

t_done
