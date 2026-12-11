#!/usr/bin/env bash
# lib/sun.awk against reference values computed independently (NREL SPA and
# PyEphem), under every awk this machine has: the plugin promises POSIX awk.
#
# sun.awk's `elevation` is the apparent one (refraction-corrected), so it is
# compared with the apparent reference; the Denver dusk case differs from the
# geometric elevation by half a degree and would catch a regression to it.

# shellcheck source=tests/helpers.sh
source "$(dirname "$0")/helpers.sh"

SUN_AWK="$ROOT/lib/sun.awk"

utc() { date -u -d "$1" +%s; }

# name|lat|lon|UTC time|apparent elevation|azimuth  (geometric in the comment)
POSITIONS=(
  "Denver morning|39.74|-104.99|2026-12-11T15:00:00Z|7.108|127.910"     # geometric 6.985
  "Denver at sunset|39.74|-104.99|2026-12-11T23:30:00Z|0.552|239.300"   # geometric 0.083
  "Chopta morning|30.489|79.205|2026-12-11T02:30:00Z|10.437|124.627"     # geometric 10.350
  "Sydney winter noon|-33.87|151.21|2026-06-21T03:00:00Z|30.785|343.125" # geometric 30.757
)

# name|lat|lon|tzoffset|an instant in the local day|sunrise UTC|sunset UTC
DAYS=(
  "Denver 2026-12-11|39.74|-104.99|-25200|2026-12-11T19:00:00Z|2026-12-11T14:10:59Z|2026-12-11T23:35:32Z"
  "Denver 2026-12-11 (just after local midnight)|39.74|-104.99|-25200|2026-12-11T07:30:00Z|2026-12-11T14:10:59Z|2026-12-11T23:35:32Z"
  "Denver 2026-12-11 (just before local midnight)|39.74|-104.99|-25200|2026-12-12T06:30:00Z|2026-12-11T14:10:59Z|2026-12-11T23:35:32Z"
  "Sydney 2026-06-21|-33.87|151.21|36000|2026-06-21T02:00:00Z|2026-06-20T21:00:10Z|2026-06-21T06:53:49Z"
  "Sydney 2026-06-21 (just after local midnight)|-33.87|151.21|36000|2026-06-20T14:30:00Z|2026-06-20T21:00:10Z|2026-06-21T06:53:49Z"
)

# key=value output of sun.awk -> one value
kv() { awk -F= -v k="$1" '$1 == k { print $2; found = 1 } END { exit !found }'; }

AWKS=()
for a in gawk mawk; do t_have "$a" && AWKS+=("$a"); done
# BusyBox's awk too, but only a build with its maths: Ubuntu's busybox-static
# (a standard package) has none, and every sin() there is an error.
if t_have busybox && busybox awk 'BEGIN { exit 0 }' >/dev/null 2>&1; then
  if busybox awk 'BEGIN { exit !(sin(0) == 0 && cos(0) == 1 && sqrt(4) == 2 && atan2(0, -1) > 3.14) }' >/dev/null 2>&1; then
    AWKS+=("busybox awk")
  else
    t_skip "[busybox awk] sun.awk" "this busybox is built without awk maths"
  fi
fi
(( ${#AWKS[@]} )) || AWKS=(awk)

for awk_cmd in "${AWKS[@]}"; do
  read -r -a A <<<"$awk_cmd"
  tag="[$awk_cmd]"

  for row in "${POSITIONS[@]}"; do
    IFS='|' read -r name lat lon when elev az <<<"$row"
    out=$("${A[@]}" -v mode=pos -v lat="$lat" -v lon="$lon" -v epoch="$(utc "$when")" -f "$SUN_AWK")
    t_near "$tag $name: apparent elevation" "$elev" "$(kv elevation <<<"$out")" 0.05
    t_near "$tag $name: azimuth" "$az" "$(kv azimuth <<<"$out")" 0.05
  done

  for row in "${DAYS[@]}"; do
    IFS='|' read -r name lat lon tz when rise set <<<"$row"
    out=$("${A[@]}" -v mode=day -v lat="$lat" -v lon="$lon" -v epoch="$(utc "$when")" -v tzoffset="$tz" -f "$SUN_AWK")
    t_near "$tag $name: sunrise" "$(utc "$rise")" "$(kv sunrise <<<"$out")" 60
    t_near "$tag $name: sunset" "$(utc "$set")" "$(kv sunset <<<"$out")" 60
    order=$(awk -F= '{ v[$1] = $2 } END {
      print (v["dawn"] < v["sunrise"] && v["sunrise"] < v["noon"] && v["noon"] < v["sunset"] && v["sunset"] < v["dusk"]) ? "ordered" : "out of order" }' <<<"$out")
    t_eq "$tag $name: dawn < sunrise < noon < sunset < dusk" ordered "$order"
    t_not "$tag $name: no polar flag" kv polar <<<"$out"
  done

  # Tromso: polar night in December, midnight sun in June. Events that do not
  # happen print empty, then polar=.
  out=$("${A[@]}" -v mode=day -v lat=69.65 -v lon=18.96 -v epoch="$(utc 2026-12-21T11:00:00Z)" -v tzoffset=3600 -f "$SUN_AWK")
  t_eq "$tag Tromso in December: polar night" night "$(kv polar <<<"$out")"
  t_eq "$tag Tromso in December: no sunrise" "" "$(kv sunrise <<<"$out")"
  t_match "$tag Tromso in December: the sun stays below the horizon" '^-' "$(kv maxElevation <<<"$out")"
  out=$("${A[@]}" -v mode=day -v lat=69.65 -v lon=18.96 -v epoch="$(utc 2026-06-21T11:00:00Z)" -v tzoffset=7200 -f "$SUN_AWK")
  t_eq "$tag Tromso in June: midnight sun" day "$(kv polar <<<"$out")"
  t_eq "$tag Tromso in June: no sunset" "" "$(kv sunset <<<"$out")"

  # series: one line per instant, the same numbers as pos.
  start=$(utc 2026-12-11T15:00:00Z)
  series=$("${A[@]}" -v mode=series -v lat=39.74 -v lon=-104.99 -v start="$start" -v step=3600 -v count=3 -f "$SUN_AWK")
  t_eq "$tag series: three lines" 3 "$(wc -l <<<"$series" | tr -d ' ')"
  pos=$("${A[@]}" -v mode=pos -v lat=39.74 -v lon=-104.99 -v epoch="$start" -f "$SUN_AWK")
  t_eq "$tag series: first line matches pos" "$start $(kv elevation <<<"$pos") $(kv azimuth <<<"$pos")" "$(head -1 <<<"$series")"
  t_match "$tag series: epochs step by an hour" "^$(( start + 7200 )) " "$(sed -n 3p <<<"$series")"

  # pos is the default mode; an unknown mode is an error.
  t_eq "$tag pos is the default mode" "$pos" "$("${A[@]}" -v lat=39.74 -v lon=-104.99 -v epoch="$start" -f "$SUN_AWK")"
  "${A[@]}" -v mode=nope -f "$SUN_AWK" 2>/dev/null; rc=$?
  t_eq "$tag unknown mode exits 2" 2 "$rc"
done

t_done
