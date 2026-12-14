#!/usr/bin/env bash
# lib/scene-data.sh: weather codes, sun anchors, seasons, time zones, the
# Open-Meteo geocoder and forecast readers. No network: fetch_bounded is a stub
# that serves the files in tests/fixtures/. The awk parts run under every awk
# this machine has.

# shellcheck source=tests/helpers.sh
source "$(dirname "$0")/helpers.sh"

t_tmpdir; T=$T_TMP
FIX="$ROOT/tests/fixtures"

# --- the environment bin/bing-wallpaper gives the library
# shellcheck disable=SC2034  # read by lib/scene-data.sh
PLUGIN_ROOT=$ROOT
STATE_DIR="$T/state"
# shellcheck disable=SC2034
JQ=$(command -v jq) STAT=$(command -v stat) MV=$(command -v mv) HEAD=$(command -v head) AWK=awk
[[ -n $JQ ]] || t_skip_all "jq is not installed"
declare -A SETTINGS=([sceneClock]=here [sceneLocation]=auto)
declare -A STATE=()
log() { printf '%s\n' "$*" >>"$T/log"; }
state_get() { printf '%s' "${STATE[$1]:-}"; }

GEOCODE_FIXTURE="$FIX/geocode-englewood.json"
FORECAST_FIXTURE="$FIX/forecast-englewood.json"
GEO_FIXTURE=""
FETCH_FAILS=0
# fetch_bounded URL OUT MAX TIMEOUT -- records the request, serves a fixture.
fetch_bounded() {
  local src=""
  printf '%s %s\n' "$1" "$3" >>"$T/fetches"
  (( FETCH_FAILS )) && return 1
  case "$1" in
    "https://geocoding-api.open-meteo.com/v1/search?"*) src=$GEOCODE_FIXTURE ;;
    "https://api.open-meteo.com/v1/forecast?"*) src=$FORECAST_FIXTURE ;;
    "https://geo.omarchy.org/") src=$GEO_FIXTURE ;;
  esac
  [[ -n $src && -r $src ]] && cp "$src" "$2"
}
fetches() { if [[ -f $T/fetches ]]; then wc -l <"$T/fetches" | tr -d ' '; else echo 0; fi; }
reset_cache() { rm -rf "$STATE_DIR" "$T/fetches"; mkdir -p "$STATE_DIR"; }

# shellcheck source=lib/scene-data.sh
source "$ROOT/lib/scene-data.sh"
# Never the real Omarchy settings of whoever runs the tests.
OMARCHY_WEATHER_FILE="$T/omarchy-weather.json"

# ------------------------------------------------------------ pure helpers

t_ok "scene_is_number: integer" scene_is_number 12
t_ok "scene_is_number: negative decimal" scene_is_number -104.98776
t_not "scene_is_number: exponent" scene_is_number 1e5
t_not "scene_is_number: trailing dot" scene_is_number 12.
t_not "scene_is_number: command" scene_is_number '$(id)'
t_eq "scene_tz_city: underscores become spaces" "New York" "$(scene_tz_city America/New_York)"
t_eq "scene_tz_city: last component" "Buenos Aires" "$(scene_tz_city America/Argentina/Buenos_Aires)"

REGIONS=("CO|Colorado" "nj|New Jersey" "NSW|New South Wales" "QC|Quebec" "UK|United Kingdom" "US|United States"
         "Colorado|Colorado" "Bavaria|Bavaria" "|")
for row in "${REGIONS[@]}"; do
  t_eq "scene_region_name '${row%%|*}'" "${row#*|}" "$(scene_region_name "${row%%|*}")"
done

t_eq "scene_tz_name: from TZ" America/Denver "$(TZ=America/Denver scene_tz_name)"
t_eq "scene_tz_name: from TZ with a leading colon" Europe/London "$(TZ=:Europe/London scene_tz_name)"
t_not "scene_tz_name: never passes on a TZ with shell characters" grep -q ';' <<<"$(TZ='Europe/Lon;don' scene_tz_name)"

# ------------------------------------------------------- the awk-based parts

AWKS=()
for a in gawk mawk; do t_have "$a" && AWKS+=("$(command -v "$a")"); done
(( ${#AWKS[@]} )) || AWKS=(awk)

# code cover precip snowfall visibility | class intensity cover label
WMO=(
  "0 -1 0 0 -1|clear 0.00 0.05 Clear"
  "1 -1 0 0 -1|clear 0.00 0.20 Mainly clear"
  "2 -1 0 0 -1|cloudy 0.00 0.50 Partly cloudy"
  "3 -1 0 0 -1|overcast 0.00 0.95 Overcast"
  "45 -1 0 0 -1|fog 0.70 0.80 Fog"
  "48 -1 0 0 -1|fog 0.85 0.80 Freezing fog"
  "51 -1 0 0 -1|rain 0.20 0.95 Drizzle"
  "53 -1 0 0 -1|rain 0.25 0.95 Drizzle"
  "55 -1 0 0 -1|rain 0.30 0.95 Heavy drizzle"
  "56 -1 0 0 -1|rain 0.20 0.95 Freezing drizzle"
  "57 -1 0 0 -1|rain 0.30 0.95 Freezing drizzle"
  "61 -1 0 0 -1|rain 0.40 1.00 Light rain"
  "63 -1 0 0 -1|rain 0.60 1.00 Rain"
  "65 -1 0 0 -1|rain 0.85 1.00 Heavy rain"
  "66 -1 0 0 -1|rain 0.50 1.00 Freezing rain"
  "67 -1 0 0 -1|rain 0.80 1.00 Freezing rain"
  "71 -1 0 0 -1|snow 0.35 1.00 Light snow"
  "73 -1 0 0 -1|snow 0.60 1.00 Snow"
  "75 -1 0 0 -1|snow 0.90 1.00 Heavy snow"
  "77 -1 0 0 -1|snow 0.30 1.00 Snow grains"
  "80 -1 0 0 -1|rain 0.45 0.85 Showers"
  "81 -1 0 0 -1|rain 0.70 0.90 Heavy showers"
  "82 -1 0 0 -1|rain 0.95 1.00 Violent showers"
  "85 -1 0 0 -1|snow 0.50 0.90 Snow showers"
  "86 -1 0 0 -1|snow 0.85 1.00 Heavy snow showers"
  "95 -1 0 0 -1|storm 0.80 1.00 Thunderstorm"
  "96 -1 0 0 -1|storm 0.90 1.00 Thunderstorm with hail"
  "99 -1 0 0 -1|storm 1.00 1.00 Thunderstorm with hail"
  "4 -1 0 0 -1|clear 0.00 0.00 Clear"
  # The measured cloud cover beats the code's default.
  "0 50 0 0 -1|cloudy 0.00 0.50 Partly cloudy"
  "0 90 0 0 -1|overcast 0.00 0.90 Overcast"
  "1 10 0 0 -1|clear 0.00 0.10 Mainly clear"
  "2 90 0 0 -1|overcast 0.00 0.90 Overcast"
  "2 10 0 0 -1|clear 0.00 0.10 Mainly clear"
  "63 70 0 0 -1|rain 0.60 0.70 Rain"
  # Under a kilometre of visibility without precipitation is fog.
  "0 -1 0 0 500|fog 0.60 0.80 Fog"
  "3 -1 0 0 200|fog 0.85 0.95 Fog"
  "1 10 0 0 200|fog 0.85 0.80 Fog"
  "0 -1 0 0 5000|clear 0.00 0.05 Clear"
  "61 -1 0 0 500|rain 0.40 1.00 Light rain"
  # Measured precipitation sharpens the intensity, never dulls it.
  "61 -1 4 0 -1|rain 0.45 1.00 Light rain"
  "61 -1 16 0 -1|rain 0.70 1.00 Light rain"
  "61 -1 1 0 -1|rain 0.40 1.00 Light rain"
  "73 -1 0 2.4 -1|snow 0.70 1.00 Snow"
  "73 -1 10 0 -1|snow 0.60 1.00 Snow"
)

# elevation morning maxElevation | anchor
ANCHORS=(
  "-20 1 30|night" "-10.5 0 30|night" "-10 1 30|dawn" "-5 1 30|dawn" "-5 0 30|dusk"
  "-1.5 1 30|sunrise" "3 1 30|sunrise" "3 0 30|sunset" "6.9 0 30|sunset"
  "7 1 30|morning" "15 1 30|morning" "15 0 30|afternoon" "22.5 1 30|noon" "25 0 30|noon"
  "10 1 12|morning" "12 0 12|afternoon"
)

# anchor maxElevation | nominal elevation
ANCHOR_ELEVATIONS=(
  "night 30|-15.0" "dawn 30|-5.0" "dusk 30|-5.0" "sunrise 30|3.0" "sunset 30|3.0"
  "noon 27.3|27.3" "morning 30|18.0" "afternoon 50|25.0" "morning 10|8.0"
)

# latitude month | season
SEASONS=(
  "40 12|winter" "40 1|winter" "40 2|winter" "40 3|spring" "40 5|spring" "40 6|summer" "40 8|summer"
  "40 9|autumn" "40 11|autumn"
  "-33.87 12|summer" "-33.87 1|summer" "-33.87 3|autumn" "-33.87 6|winter" "-33.87 9|spring"
  "10 6|tropical" "-10 1|tropical" "23.4 1|tropical" "23.5 1|winter" "-23.5 1|summer"
)

for AWK in "${AWKS[@]}"; do
  tag="[${AWK##*/}]"

  for row in "${WMO[@]}"; do
    read -r -a args <<<"${row%%|*}"
    t_eq "$tag scene_wmo ${row%%|*}" "${row#*|}" "$(scene_wmo "${args[@]}")"
  done
  # Missing arguments mean "unknown", not zero visibility.
  t_eq "$tag scene_wmo with only a code" "clear 0.00 0.05 Clear" "$(scene_wmo 0)"
  # WMO 55 is "dense drizzle": it should not be lighter than 53 ("moderate").
  heavy=$(scene_wmo 55 -1 0 0 -1)
  t_eq "$tag scene_wmo 55 is labelled heavy drizzle" "Heavy drizzle" "$(cut -d' ' -f4- <<<"$heavy")"
  t_ok "$tag scene_wmo: heavy drizzle (55) is at least as intense as drizzle (53)" \
    awk -v a="$(cut -d' ' -f2 <<<"$heavy")" -v b="$(scene_wmo 53 -1 0 0 -1 | cut -d' ' -f2)" 'BEGIN { exit !(a >= b) }'

  for row in "${ANCHORS[@]}"; do
    read -r -a args <<<"${row%%|*}"
    t_eq "$tag scene_anchor ${row%%|*}" "${row#*|}" "$(scene_anchor "${args[@]}")"
  done
  for row in "${ANCHOR_ELEVATIONS[@]}"; do
    read -r -a args <<<"${row%%|*}"
    t_eq "$tag scene_anchor_elevation ${row%%|*}" "${row#*|}" "$(scene_anchor_elevation "${args[@]}")"
  done
  for row in "${SEASONS[@]}"; do
    read -r -a args <<<"${row%%|*}"
    t_eq "$tag scene_season ${row%%|*}" "${row#*|}" "$(scene_season "${args[@]}")"
  done

  t_eq "$tag scene_round2" "-104.99" "$(scene_round2 -104.98776)"
  t_eq "$tag scene_round2 pads" "39.70" "$(scene_round2 39.7)"
  t_ok "$tag scene_valid_coords: Denver" scene_valid_coords 39.74 -104.99
  t_ok "$tag scene_valid_coords: the poles and the date line" scene_valid_coords -90 180
  t_not "$tag scene_valid_coords: latitude 91" scene_valid_coords 91 0
  t_not "$tag scene_valid_coords: longitude -181" scene_valid_coords 0 -181
  t_not "$tag scene_valid_coords: not a number" scene_valid_coords 39.7 abc

  # sun_pos / sun_day wrap lib/sun.awk.
  t_eq "$tag sun_pos" "7.11 127.91" "$(sun_pos 39.74 -104.99 "$(date -u -d 2026-12-11T15:00:00Z +%s)")"
  sun_day 39.74 -104.99 "$(date -u -d 2026-12-11T19:00:00Z +%s)" -25200
  t_near "$tag sun_day sets SUN_RISE" "$(date -u -d 2026-12-11T14:10:59Z +%s)" "$SUN_RISE" 60
  t_near "$tag sun_day sets SUN_SET" "$(date -u -d 2026-12-11T23:35:32Z +%s)" "$SUN_SET" 60
  t_eq "$tag sun_day: no polar flag in Denver" "" "$SUN_POLAR"
  sun_day 69.65 18.96 "$(date -u -d 2026-12-21T11:00:00Z +%s)" 3600
  t_eq "$tag sun_day: polar night in Tromso" "night" "$SUN_POLAR"

  # ------------------------------------------------------------ time zones
  if [[ -r /usr/share/zoneinfo/zone1970.tab ]]; then
    read -r la lo < <(scene_tz_coords America/Denver)
    t_near "$tag scene_tz_coords America/Denver: latitude" 39.7392 "${la:-}" 0.001
    t_near "$tag scene_tz_coords America/Denver: longitude" -104.9842 "${lo:-}" 0.001
    read -r la lo < <(scene_tz_coords Australia/Sydney)
    t_near "$tag scene_tz_coords Australia/Sydney: latitude" -33.8667 "${la:-}" 0.001
    t_near "$tag scene_tz_coords Australia/Sydney: longitude" 151.2167 "${lo:-}" 0.001
    read -r la lo < <(scene_tz_coords Europe/London)
    t_near "$tag scene_tz_coords Europe/London: longitude west of Greenwich" -0.1253 "${lo:-}" 0.001
    t_not "$tag scene_tz_coords: unknown zone" scene_tz_coords Mars/Olympus_Mons
    t_not "$tag scene_tz_coords: no zone" scene_tz_coords ""
    if [[ -r /usr/share/zoneinfo/tzdata.zi ]] && grep -q '^L America/Denver US/Mountain$' /usr/share/zoneinfo/tzdata.zi; then
      read -r la lo < <(scene_tz_coords US/Mountain)
      t_near "$tag scene_tz_coords follows a backward link (US/Mountain)" 39.7392 "${la:-}" 0.001
    else
      t_skip "$tag scene_tz_coords follows a backward link" "no tzdata.zi with US/Mountain"
    fi
  else
    t_skip "$tag scene_tz_coords" "/usr/share/zoneinfo/zone1970.tab is missing"
  fi

  # ------------------------------------------------------------- geocoding
  reset_cache
  t_eq "$tag scene_geocode: a bare name takes the first result" "39.64777 -104.98776 Englewood, Colorado" "$(scene_geocode Englewood)"
  t_match "$tag scene_geocode: asks Open-Meteo for the name only, capped at 64 KiB" \
    '^https://geocoding-api\.open-meteo\.com/v1/search\?count=10&language=en&format=json&name=Englewood 65536$' "$(head -1 "$T/fetches")"
  # The region after the comma picks among same-named places, as the README
  # promises ("Englewood, NJ"). Watch the jq filter: in `($r | startswith(.))`
  # the `.` is $r itself, so every result would match and the first would win.
  nj=$(scene_geocode 'Englewood, NJ')
  t_eq "$tag scene_geocode: 'Englewood, NJ' picks New Jersey" "40.89288 -73.97264 Englewood, New Jersey" "$nj"
  t_eq "$tag scene_geocode: 'Englewood, New Jersey' too" "40.89288 -73.97264 Englewood, New Jersey" "$(scene_geocode 'Englewood, New Jersey')"
  t_eq "$tag scene_geocode: 'Englewood, ohio' ignores case" "39.87756 -84.30217 Englewood, Ohio" "$(scene_geocode 'Englewood, ohio')"
  t_eq "$tag scene_geocode: 'Englewood, CO'" "39.64777 -104.98776 Englewood, Colorado" "$(scene_geocode 'Englewood, CO')"
  t_eq "$tag scene_geocode: an unknown region falls back to the first result" "39.64777 -104.98776 Englewood, Colorado" "$(scene_geocode 'Englewood, Narnia')"
  n=$(fetches)
  t_eq "$tag scene_geocode: a second ask is answered from the cache" "$nj" "$(scene_geocode 'Englewood, NJ')"
  t_eq "$tag scene_geocode: ... without a request" "$n" "$(fetches)"
  t_ok "$tag scene_geocode: cache file is JSON keyed by query" "$JQ" -e '.["Englewood, NJ"] | (.lat | type) == "number" and (.name | type) == "string"' "$SCENE_CACHE/geocode.json"
  scene_geocode 'New York' >/dev/null
  t_match "$tag scene_geocode: the name is URI-encoded" 'name=New%20York ' "$(tail -1 "$T/fetches")"
  t_not "$tag scene_geocode: an empty name is not looked up" scene_geocode ' , CO'

  GEOCODE_FIXTURE="$FIX/geocode-none.json"
  t_not "$tag scene_geocode: no results is a failure" scene_geocode 'Nowhere at all'
  t_ok "$tag scene_geocode: ... remembered as a miss" "$JQ" -e '.["Nowhere at all"] | (.miss | type) == "number" and (has("lat") | not)' "$SCENE_CACHE/geocode.json"
  n=$(fetches)
  t_not "$tag scene_geocode: ... so asking again fails" scene_geocode 'Nowhere at all'
  t_eq "$tag scene_geocode: ... without a request" "$n" "$(fetches)"
  "$JQ" -c '.["Nowhere at all"].miss = 1000' "$SCENE_CACHE/geocode.json" >"$T/gc.json" && mv "$T/gc.json" "$SCENE_CACHE/geocode.json"
  scene_geocode 'Nowhere at all' >/dev/null
  t_eq "$tag scene_geocode: a day-old miss is asked about again" "$(( n + 1 ))" "$(fetches)"
  "$JQ" -c '.results[0].latitude = 123' "$FIX/geocode-englewood.json" >"$T/geocode-bad.json"
  GEOCODE_FIXTURE="$T/geocode-bad.json"
  t_not "$tag scene_geocode: impossible coordinates are refused" scene_geocode 'Badplace'
  "$JQ" -c --arg n "$(printf 'x%.0s' {1..200})" '.results[0].name = $n' "$FIX/geocode-englewood.json" >"$T/geocode-long.json"
  GEOCODE_FIXTURE="$T/geocode-long.json"
  place=$(scene_geocode 'Longplace' | cut -d' ' -f3-)
  t_ok "$tag scene_geocode: place names are cut to 80 characters" test "${#place}" -le 80
  FETCH_FAILS=1
  t_not "$tag scene_geocode: a failed request is a failure" scene_geocode 'Offline'
  t_not "$tag scene_geocode: ... and is not remembered" "$JQ" -e 'has("Offline")' "$SCENE_CACHE/geocode.json"
  FETCH_FAILS=0
  GEOCODE_FIXTURE="$FIX/geocode-englewood.json"

  # ------------------------------------------------------------- location
  reset_cache
  SETTINGS[sceneClock]=here SETTINGS[sceneLocation]="39.64, -104.98"
  scene_resolve_location
  t_eq "$tag scene_resolve_location: coordinates from the setting are used as given" "setting here" "$LOC_SOURCE $LOC_CLOCK"
  # The README documents `sceneLocation "39.74,-104.99"`. Watch BASH_REMATCH:
  # scene_valid_coords runs scene_is_number, whose [[ =~ ]] overwrites it, so
  # LOC_LAT/LOC_LON must be read from it before that call.
  t_eq "$tag scene_resolve_location: coordinates from the setting" "39.64 -104.98 39.64, -104.98" "$LOC_LAT $LOC_LON $LOC_NAME"
  SETTINGS[sceneLocation]="39.74,-104.99"
  scene_resolve_location
  t_eq "$tag scene_resolve_location: the README's form, 39.74,-104.99" "39.74 -104.99 setting" "$LOC_LAT $LOC_LON $LOC_SOURCE"
  for form in "39.74 -104.99" "+39.74; -104.99" "39.74°N, 104.99°W" "39.74 N 104.99 W" "39.74n,104.99w" \
              "39.74º N 104.99º W" "N 39.74 W 104.99" "lat 39.74 lon -104.99" "104.99W 39.74N" \
              "(39.74, -104.99)" "39.74 / -104.99" "39.74 North, 104.99 West" "Lat: 39.74, Lon: -104.99" \
              "lat=39.74 lon=-104.99" "Latitude: 39.74 Longitude: -104.99" "lon -104.99 lat 39.74" \
              "lng -104.99, lat 39.74" "+39.74-104.99" "+39.74-104.99/" "39.74-104.99" "39.74, −104.99"; do
    t_eq "$tag scene_parse_coords: $form" "39.74 -104.99" "$(scene_parse_coords "$form")"
  done
  t_eq "$tag scene_parse_coords: the southern and eastern hemispheres" "-33.87 151.21" "$(scene_parse_coords "33.87°S 151.21°E")"
  # Degrees, minutes and seconds, as Wikipedia shows them and as typed.
  dms='40°26′46″N 79°58′56″W'   # single quotes: ″ is not a quote to the shell
  t_eq "$tag scene_parse_coords: $dms" "40.44611 -79.98222" "$(scene_parse_coords "$dms")"
  t_eq "$tag scene_parse_coords: 39°44'21''N 104°59'05''W" "39.73917 -104.98472" "$(scene_parse_coords "39°44'21''N 104°59'05''W")"
  t_eq "$tag scene_parse_coords: 39°44'N 104°59'W" "39.73333 -104.98333" "$(scene_parse_coords "39°44'N 104°59'W")"
  # Curly quotes (a phone's keyboard: ’ and ”, spelled in bytes here),
  # doubled primes, and a map's own form.
  rsq=$'\xe2\x80\x99' rdq=$'\xe2\x80\x9d'
  for dms in "39°44${rsq}21${rdq}N 104°59${rsq}05${rdq}W" '39°44′21′′N 104°59′05′′W' "39°44'21\"N 104°59'05\"W"; do
    t_eq "$tag scene_parse_coords: $dms" "39.73917 -104.98472" "$(scene_parse_coords "$dms")"
  done
  t_eq "$tag scene_parse_coords: decimal seconds" "39.73919 -104.99031" "$(scene_parse_coords "39°44'21.1''N 104°59'25.1''W")"
  # Decimal commas, as much of Europe writes them; a single comma between
  # numbers still parts them.
  for form in "48,8566 2,3522" "48,8566; 2,3522" "48,8566, 2,3522" "lat 48,8566 lon 2,3522" "Lat. 48,8566 Lon. 2,3522" \
              "lat. 48,8566, long. 2,3522"; do
    t_eq "$tag scene_parse_coords: $form" "48.8566 2.3522" "$(scene_parse_coords "$form")"
  done
  t_eq "$tag scene_parse_coords: 52,520008; 13,404954" "52.520008 13.404954" "$(scene_parse_coords "52,520008; 13,404954")"
  t_eq "$tag scene_parse_coords: decimal-comma minutes" "48.85667 2.35167" "$(scene_parse_coords "48°51,4′N 2°21,1′E")"
  t_eq "$tag scene_parse_coords: 39,104 is two numbers" "39 104" "$(scene_parse_coords "39,104")"
  # A decimal and a whole number joined by a sign, and a sign straight after
  # a label.
  t_eq "$tag scene_parse_coords: 39.74-104" "39.74 -104" "$(scene_parse_coords "39.74-104")"
  t_eq "$tag scene_parse_coords: 39-104.99" "39 -104.99" "$(scene_parse_coords "39-104.99")"
  t_eq "$tag scene_parse_coords: lat-39 lon-104" "-39 -104" "$(scene_parse_coords "lat-39 lon-104")"
  for form in "39.7410" "39.74 -104.99 7" "-39.74 N 104.99 W" "95.1, 10" "Englewood, CO" "" "39°61′N 104°W" \
              "39.74E 104.99E" "N39.74 W104.99 E" "lat 39.74 lat 104.99" "lon 10 lon 20" "lat 39.74 W 104.99 N" \
              "39.74 - 104.99" "+394421-1045903" "Denver 39.74 -104.99" "530034 180381" "1,2,3,4" "48,85,2,35" \
              "01.310-100" "LV-1050" "N2N 1E5" "E-11"; do
    t_not "$tag scene_parse_coords: not coordinates: '$form'" scene_parse_coords "$form"
  done
  for form in "39.7410 -104.9903 55" '40°26′46″N 79°58′56″X' "lat 39.74" "+394421-1045903" "39.7410" \
              "39.74 - 104.99" "Denver 39.74 -104.99" "Lat: 39.7392 Lon: -104.9903 Long: 5" "530034 180381" \
              "48,85,2,35" "1,5 km north of Lyon" "39-51-42.3000N 104-40-23.4000W" "39-51.705000N 104-40.390000W" \
              "N39-44.35 W104-59.42" "39.7392-104.9903+1600" "PX7V+4H Denver" "8FW4V75V+8Q" "V75V+8Q Paris" "40N-74W" \
              "1234 56" "53003 18038"; do
    n=$(fetches)
    SETTINGS[sceneLocation]=$form
    scene_resolve_location
    t_eq "$tag scene_resolve_location: '$form' (unreadable coordinates) is never sent to the geocoder" "$n" "$(fetches)"
    t_not "$tag scene_resolve_location: ... nor taken for a place" test "$LOC_SOURCE" = geocode
  done
  t_ok "$tag scene_coords_like: Sydney's" scene_coords_like "33.87°S 151.21°E"
  t_ok "$tag scene_coords_like: two bare numbers" scene_coords_like "39.7410 -104.9903 55"
  t_ok "$tag scene_coords_like: a degree mark among words" scene_coords_like "Denver 39°44′N"
  for form in "+39.7392-104.9903" "+394421-1045903" "39.74-104.99" "39.7410" "(39.7392, -104.9903)" \
              "Lat: 39.7392 Lon: -104.9903" "39 -104" "39 104" "39N 104W" "lat 39" "48,8566 2,3522" \
              "52,520008; 13,404954" "39,104" "1,2,3,4" "530034 180381" "39 44 21 104 59 5" "45 90" \
              "39-51-42.3000N 104-40-23.4000W" "39.74-104" "39-104.99" "PX7V+4H" "85FPPX7V+4H" "8FW40000+" \
              "40N-74W" "lat-39 lon-104"; do
    t_ok "$tag scene_coords_like: '$form'" scene_coords_like "$form"
  done
  for form in "Sewanee" "Area 51, NV" "80202" "10115" "SW1" "NE1 4ST" "75001 Paris" "L'Aquila" "Long Beach 90802" "Lone Pine" \
              "80202-1234" "30-001" "060-0001" "01310-100" "SE11 5EW" "E14 5NS" "N1 1NE" "W1 1SE" "N16" "114 55" \
              "110 001" "040 01" "64140 Lons" "78980 Longnes" "West End 2" "2 West" "Westbury" "St. John's" "Saint-Étienne" \
              "02134" "01.310-100" "São Paulo, 01.310-100" "20.040-020" "30.130-910" "LV-1050" "Riga, LV-1050" \
              "LT-01100" "MD-2001" "D-10115" "A-1010" "CH-8001" "F-7, Islamabad" "E-11, Islamabad" "Sector-62" \
              "DHA Phase-5" "N2N 1E5" "S7N 5E5" "N2N1E5" "N2N-1E5" "E1E 1N1" "1107 2020" "80202 1234" "100 0001" \
              "1000 001" "01310 100" "832 0000" "E-11"; do
    t_not "$tag scene_coords_like: a place or a postcode: '$form'" scene_coords_like "$form"
  done
  n=$(fetches)
  SETTINGS[sceneLocation]=80202
  scene_resolve_location
  t_eq "$tag scene_resolve_location: a postcode is looked up like a place" "$(( n + 1 )) geocode" "$(fetches) $LOC_SOURCE"
  for form in "SE11 5EW" "114 55" "64140 Lons" "01.310-100" "Riga, LV-1050" "E-11, Islamabad" "N2N 1E5" "02134" \
              "80202 1234" "1107 2020"; do
    n=$(fetches)
    SETTINGS[sceneLocation]=$form
    scene_resolve_location
    t_eq "$tag scene_resolve_location: '$form' is asked for too" "$(( n + 1 ))" "$(fetches)"
  done
  SETTINGS[sceneLocation]="lon -74.006 lat 40.7128"
  scene_resolve_location
  t_eq "$tag scene_resolve_location: labels say which number is which" "40.7128 -74.006 setting" "$LOC_LAT $LOC_LON $LOC_SOURCE"
  n=$(fetches)
  SETTINGS[sceneLocation]="48,8566 2,3522"
  scene_resolve_location
  t_eq "$tag scene_resolve_location: decimal commas are coordinates" "48.8566 2.3522 setting $n" "$LOC_LAT $LOC_LON $LOC_SOURCE $(fetches)"
  SETTINGS[sceneLocation]="Englewood, CO"
  scene_resolve_location
  t_eq "$tag scene_resolve_location: a place name is geocoded" "39.64777 -104.98776 geocode Englewood, Colorado" "$LOC_LAT $LOC_LON $LOC_SOURCE $LOC_NAME"
  if [[ -r /usr/share/zoneinfo/zone1970.tab ]]; then
    SETTINGS[sceneLocation]=auto
    TZ=America/Denver scene_resolve_location
    t_eq "$tag scene_resolve_location: auto, with no pin and no network answer, uses the time zone's city" \
      "timezone Denver here" "$LOC_SOURCE $LOC_NAME $LOC_CLOCK"
    t_eq "$tag scene_resolve_location: ... after asking the network once" 1 "$(grep -c '^https://geo.omarchy.org/ 4096$' "$T/fetches")"
    TZ=America/Denver scene_resolve_location
    t_eq "$tag scene_resolve_location: ... and not again within the hour" 1 "$(grep -c 'geo.omarchy.org' "$T/fetches")"

    # Where the network is, from the lookup Omarchy's weather panel uses.
    reset_cache
    printf '%s' '{"name":"Littleton\u0007","latitude":39.61,"longitude":-105.02,"country":"US","timezone":"America/Denver"}' >"$T/geo.json"
    GEO_FIXTURE="$T/geo.json"
    TZ=America/Denver scene_resolve_location
    t_eq "$tag scene_resolve_location: auto uses the network's place on this computer's clock" \
      "network|39.61|-105.02|Littleton|" "$LOC_SOURCE|$LOC_LAT|$LOC_LON|$LOC_NAME|$LOC_ELSEWHERE"
    n=$(fetches)
    TZ=America/Denver scene_resolve_location
    t_eq "$tag scene_resolve_location: ... asked at most every six hours" "$n network" "$(fetches) $LOC_SOURCE"
    # A VPN: the network says Amsterdam, the clock says Denver.
    reset_cache
    printf '{"name":"Amsterdam","latitude":52.37,"longitude":4.89,"timezone":"Europe/Amsterdam"}' >"$T/geo.json"
    TZ=America/Denver scene_resolve_location
    t_eq "$tag scene_resolve_location: a network place on another clock is not used, but named" \
      "timezone|Denver|Amsterdam" "$LOC_SOURCE|$LOC_NAME|$LOC_ELSEWHERE"
    # An answer that names no time zone cannot be checked, so it is taken as
    # being on this computer's clock.
    reset_cache
    printf '{"name":"Littleton","latitude":39.61,"longitude":-105.02,"country":"US"}' >"$T/geo.json"
    TZ=America/Denver scene_resolve_location
    t_eq "$tag scene_resolve_location: a network answer with no time zone is used" \
      "network|Littleton|" "$LOC_SOURCE|$LOC_NAME|$LOC_ELSEWHERE"
    for bad in '{"name":"x","latitude":123,"longitude":4}' '{"name":"x","latitude":"52; id","longitude":4}' 'not json' '[]'; do
      reset_cache
      printf '%s' "$bad" >"$T/geo.json"
      TZ=America/Denver scene_resolve_location
      t_eq "$tag scene_resolve_location: a network answer of $bad is not used" timezone "$LOC_SOURCE"
    done
    # A stale answer stands in while the network cannot be asked.
    reset_cache
    printf '{"name":"Littleton","latitude":39.61,"longitude":-105.02,"timezone":"America/Denver"}' >"$T/geo.json"
    TZ=America/Denver scene_resolve_location
    touch -d '-1 day' "$SCENE_CACHE/network-location.json"
    FETCH_FAILS=1
    TZ=America/Denver scene_resolve_location
    t_eq "$tag scene_resolve_location: offline, yesterday's network answer stands in" network "$LOC_SOURCE"
    touch -d '-4 days' "$SCENE_CACHE/network-location.json"
    rm -f "$SCENE_CACHE/network-location.attempt"
    TZ=America/Denver scene_resolve_location
    t_eq "$tag scene_resolve_location: ... but not one four days old" timezone "$LOC_SOURCE"
    FETCH_FAILS=0

    # The place pinned for Omarchy's weather comes first, and needs no network.
    reset_cache
    printf '{"name":"Englewood","latitude":39.65,"longitude":-104.99,"country":"US"}' >"$OMARCHY_WEATHER_FILE"
    TZ=America/Denver scene_resolve_location
    t_eq "$tag scene_resolve_location: auto uses the place pinned for Omarchy's weather" \
      "omarchy|39.65|-104.99|Englewood|0" "$LOC_SOURCE|$LOC_LAT|$LOC_LON|$LOC_NAME|$(fetches)"
    printf '{"name":"Englewood, CO"}' >"$OMARCHY_WEATHER_FILE"
    TZ=America/Denver scene_resolve_location
    t_eq "$tag scene_resolve_location: a pin with only a name is looked up" \
      "omarchy 39.64777 -104.98776 1" "$LOC_SOURCE $LOC_LAT $LOC_LON $(grep -c geocoding "$T/fetches")"
    # A pinned name that is really coordinates is never sent to the geocoder,
    # which would get them at full precision: read here, or not used at all.
    reset_cache
    printf '{"name":"39.739236, -104.990251"}' >"$OMARCHY_WEATHER_FILE"
    TZ=America/Denver scene_resolve_location
    t_eq "$tag scene_resolve_location: a pinned name of coordinates is read as them, not looked up" \
      "omarchy|39.739236|-104.990251|0" "$LOC_SOURCE|$LOC_LAT|$LOC_LON|$(fetches)"
    for name in '39.739236 -104.990251x' '85GCQ2XR+4H' '39.7392N 104.9903W?'; do
      reset_cache
      jq -n --arg n "$name" '{name: $n, latitude: null}' >"$OMARCHY_WEATHER_FILE"
      TZ=America/Denver scene_resolve_location
      t_eq "$tag scene_resolve_location: a pinned name like $name is never sent to the geocoder" \
        0 "$(cat "$T/fetches" 2>/dev/null | grep -c geocoding)"
    done
    for bad in '{"latitude":95,"longitude":0}' 'not json' '"Englewood"'; do
      reset_cache
      printf '%s' "$bad" >"$OMARCHY_WEATHER_FILE"
      TZ=America/Denver scene_resolve_location
      t_not "$tag scene_resolve_location: a pin of $bad is not used" test "$LOC_SOURCE" = omarchy
    done
    head -c 5000 /dev/zero | tr '\0' ' ' >"$OMARCHY_WEATHER_FILE"
    TZ=America/Denver scene_resolve_location
    t_not "$tag scene_resolve_location: nor an oversized one" test "$LOC_SOURCE" = omarchy
    rm -f "$OMARCHY_WEATHER_FILE"

    # sceneLocation timezone: the time zone's city, with nothing looked up.
    reset_cache
    SETTINGS[sceneLocation]=timezone
    TZ=America/Denver scene_resolve_location
    t_eq "$tag scene_resolve_location: timezone asks nobody" "timezone Denver 0" "$LOC_SOURCE $LOC_NAME $(fetches)"
    GEO_FIXTURE=""
  fi
  SETTINGS[sceneClock]=scene
  STATE=([lat]=53.19 [lon]=-2.53 [mapPlace]="Cheshire, England")
  scene_resolve_location
  t_eq "$tag scene_resolve_location: sceneClock=scene uses the picture's place" "53.19 -2.53 picture scene Cheshire, England" \
    "$LOC_LAT $LOC_LON $LOC_SOURCE $LOC_CLOCK $LOC_NAME"
  STATE=([lat]=53.19 [lon]=-2.53 [copyright]="Fallow deer, Cheshire, England (© Ben Hall/Nature Picture Library)")
  scene_resolve_location
  t_eq "$tag scene_resolve_location: without a map place the credit is trimmed off the copyright" \
    "Fallow deer, Cheshire, England" "$LOC_NAME"
  STATE=()
  # shellcheck disable=SC2034  # read by lib/scene-data.sh
  SETTINGS[sceneClock]=here SETTINGS[sceneLocation]=auto

  # --------------------------------------------------------------- weather
  reset_cache
  mkdir -p "$SCENE_CACHE"
  t_not "$tag scene_weather_at: no forecast yet" scene_weather_at 1796955300
  t_ok "$tag scene_weather_refresh: fetches a forecast" scene_weather_refresh 39.64777 -104.98776
  url=$(head -1 "$T/fetches")
  t_match "$tag scene_weather_refresh: sends coordinates rounded to two decimals" \
    '^https://api\.open-meteo\.com/v1/forecast\?latitude=39\.65&longitude=-104\.99&' "$url"
  t_match "$tag scene_weather_refresh: unix times, two days ahead, one behind" \
    '&timezone=auto&timeformat=unixtime&forecast_days=2&past_days=1 262144$' "$url"
  t_eq "$tag scene_weather_refresh: remembers the place" "39.65,-104.99" "$(cat "$SCENE_CACHE/weather.key")"
  t_ok "$tag scene_weather_refresh: a fresh forecast is reused" scene_weather_refresh 39.6501 -104.9899
  t_eq "$tag scene_weather_refresh: ... without a request" 1 "$(fetches)"

  # Fresh: the current conditions answer for the current quarter-hour's hour.
  touch "$SCENE_CACHE/weather.json"
  cur=1796955300
  t_eq "$tag scene_weather_at: current conditions while fresh" "3 88 0 0 6.6 15000 11 200 -25200 America/Denver -999" "$(scene_weather_at $(( cur + 600 )))"
  t_eq "$tag scene_weather_at: current conditions shortly before their time" "3 88 0 0 6.6 15000 11 200 -25200 America/Denver -999" "$(scene_weather_at $(( cur - 600 )))"
  t_eq "$tag scene_weather_at: the hourly forecast well before" "1 20 0 0 7.5 28000 6 190 -25200 America/Denver -999" "$(scene_weather_at $(( cur - 1000 )))"
  t_eq "$tag scene_weather_at: the hourly forecast an hour on" "3 95 0 0 6 20000 12 270 -25200 America/Denver -999" "$(scene_weather_at $(( cur + 3600 )))"
  # Stale: the hourly forecast even for now.
  touch -d "@$(( $(date +%s) - 7200 ))" "$SCENE_CACHE/weather.json"
  t_eq "$tag scene_weather_at: the hourly forecast when the cache is old" "2 50 0 0 7.1 25000 9.7 136 -25200 America/Denver -999" "$(scene_weather_at $(( cur + 600 )))"
  t_eq "$tag scene_weather_at: rain hour" "61 100 1.2 0 5 8000 15 300 -25200 America/Denver -999" "$(scene_weather_at 1796963400)"
  t_eq "$tag scene_weather_at: last second of an hour" "73 100 0 2.4 1 900 20 10 -25200 America/Denver -999" "$(scene_weather_at 1796972399)"
  t_eq "$tag scene_weather_at: missing visibility reads -1" "45 100 0 0 -2 -1 3 90 -25200 America/Denver -999" "$(scene_weather_at 1796973000)"
  t_not "$tag scene_weather_at: an hour without a weather code" scene_weather_at 1796967000
  t_not "$tag scene_weather_at: before the forecast" scene_weather_at 1796947199
  t_not "$tag scene_weather_at: after the forecast" scene_weather_at 1796976000
  t_eq "$tag scene_weather_at: the place's own forecast" "61 100 1.2 0 5 8000 15 300 -25200 America/Denver -999" \
    "$(scene_weather_at 1796963400 "39.65,-104.99")"
  t_not "$tag scene_weather_at: never another place's forecast" scene_weather_at 1796963400 "48.21,16.37"
  "$JQ" -c '.timezone = "America/Denver; rm -rf ~" | del(.utc_offset_seconds)' "$FIX/forecast-englewood.json" >"$SCENE_CACHE/weather.json"
  touch -d "@$(( $(date +%s) - 7200 ))" "$SCENE_CACHE/weather.json"
  t_eq "$tag scene_weather_at: an odd time zone name is not passed on" "0 5 0 0 8 30000 5 180 0 - -999" "$(scene_weather_at 1796947200)"

  # Offline: a failed refresh keeps a usable forecast for the same place only.
  cp "$FIX/forecast-englewood.json" "$SCENE_CACHE/weather.json"
  touch -d "@$(( $(date +%s) - 7200 ))" "$SCENE_CACHE/weather.json"
  rm -f "$SCENE_CACHE/weather.attempt"
  FETCH_FAILS=1
  t_ok "$tag scene_weather_refresh: offline, a recent forecast for this place still counts" scene_weather_refresh 39.65 -104.99
  rm -f "$SCENE_CACHE/weather.attempt"
  t_not "$tag scene_weather_refresh: offline, another place's forecast does not" scene_weather_refresh 40.89 -73.97
  touch -d "@$(( $(date +%s) - 200000 ))" "$SCENE_CACHE/weather.json"
  rm -f "$SCENE_CACHE/weather.attempt"
  t_not "$tag scene_weather_refresh: offline, a forecast older than 36 hours does not" scene_weather_refresh 39.65 -104.99
  n=$(fetches)
  scene_weather_refresh 39.65 -104.99
  t_eq "$tag scene_weather_refresh: one attempt per ten minutes while offline" "$n" "$(fetches)"
  FETCH_FAILS=0
done

t_done
