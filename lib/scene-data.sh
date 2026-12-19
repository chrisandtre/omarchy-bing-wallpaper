# shellcheck shell=bash
# shellcheck disable=SC2034  # LOC_* and SUN_* are read by lib/scene.sh
#
# scene-data.sh -- location, weather (Open-Meteo) and solar position.
# Sourced by bin/bing-wallpaper after PATH is pinned and tools are resolved.
#
# Open-Meteo data is CC BY 4.0: "Weather data by Open-Meteo.com" is shown in
# the panel and README whenever weather is displayed.

SCENE_DIR="$STATE_DIR/scene"
SCENE_CACHE="$SCENE_DIR/cache"
SUN_AWK="$PLUGIN_ROOT/lib/sun.awk"

OPEN_METEO_FORECAST="https://api.open-meteo.com/v1/forecast"
OPEN_METEO_GEOCODE="https://geocoding-api.open-meteo.com/v1/search"
WEATHER_MAX_BYTES=262144
GEOCODE_MAX_BYTES=65536

OMARCHY_WEATHER_FILE="$STATE_HOME/omarchy/settings/weather.json"
OMARCHY_GEO_URL="https://geo.omarchy.org/"
GEO_MAX_BYTES=4096
GEO_FRESH_SECONDS=21600           # re-check IP geolocation every 6 hours
GEO_RETRY_SECONDS=3600            # wait an hour after a failed lookup
GEO_KEEP_SECONDS=259200           # reuse last IP lookup up to 3 days offline
WEATHER_FRESH_SECONDS=3300        # refresh forecast every 55 minutes
WEATHER_KEEP_SECONDS=129600       # keep cached forecast up to 36 hours offline
GEOCODE_MISS_SECONDS=86400

ZONE_TABS=(/usr/share/zoneinfo/zone1970.tab /usr/share/zoneinfo/zone.tab)

# ------------------------------------------------------------------ helpers

scene_is_number() { [[ $1 =~ ^-?[0-9]+(\.[0-9]+)?$ ]]; }

scene_valid_coords() {
  scene_is_number "$1" && scene_is_number "$2" &&
    "$AWK" -v a="$1" -v o="$2" 'BEGIN { exit !(a >= -90 && a <= 90 && o >= -180 && o <= 180) }'
}

# Two decimals (~1 km): all the precision weather needs.
scene_round2() { "$AWK" -v v="$1" 'BEGIN { printf "%.2f", v }'; }

SCENE_PLACE_NAME_JQ='tostring | gsub("[[:cntrl:]]"; " ") | gsub("^ +| +$"; "") | .[0:80]'

# ------------------------------------------------------------------ location

scene_tz_name() {
  local target name="${TZ#:}"
  [[ $name == /* || $name =~ [^A-Za-z0-9_+/-] ]] && name=""
  [[ -z $name ]] && target=$(readlink -f /etc/localtime 2>/dev/null)
  if [[ $target == */zoneinfo/* ]]; then
    name=${target#*/zoneinfo/}
    name=${name#posix/}
    name=${name#right/}
  fi
  if [[ -z $name ]] && command -v timedatectl >/dev/null 2>&1; then
    name=$(timedatectl show -p Timezone --value 2>/dev/null)
  fi
  [[ $name =~ ^[A-Za-z0-9_+-]+(/[A-Za-z0-9_+-]+)*$ ]] && printf '%s' "$name"
}

scene_tz_coords() {
  local zone="$1" tab
  [[ -n $zone ]] || return 1
  for tab in "${ZONE_TABS[@]}"; do
    [[ -r $tab ]] || continue
    "$AWK" -F'\t' -v zone="$zone" '
      function dms(s, sign, d, m, x) {
        sign = substr(s, 1, 1) == "-" ? -1 : 1; s = substr(s, 2)
        if (length(s) == 4 || length(s) == 6) { d = substr(s, 1, 2); m = substr(s, 3, 2); x = substr(s, 5, 2) }
        else { d = substr(s, 1, 3); m = substr(s, 4, 2); x = substr(s, 6, 2) }
        return sign * (d + m / 60 + x / 3600)
      }
      /^#/ { next }
      $3 == zone {
        c = $2
        if (!match(c, /^[+-][0-9]+[+-]/)) exit 1
        la = substr(c, 1, RLENGTH - 1); lo = substr(c, RLENGTH)
        printf "%.4f %.4f\n", dms(la), dms(lo); found = 1; exit 0
      }
      END { exit !found }' "$tab" && return 0
  done
  local target
  target=$("$AWK" -v zone="$zone" '$1 == "L" && $3 == zone { print $2; exit }' /usr/share/zoneinfo/tzdata.zi 2>/dev/null)
  [[ -n $target && $target != "$zone" && ${2:-} != linked ]] && scene_tz_coords "$target" linked && return 0
  return 1
}

scene_tz_same_clock() {
  local zone="$1"
  [[ $zone =~ ^[A-Za-z0-9_+-]+(/[A-Za-z0-9_+-]+)*$ && -e /usr/share/zoneinfo/$zone ]] || return 1
  [[ $(TZ=":$zone" date +%z) == "$(date +%z)" ]]
}

scene_tz_city() {
  local city="${1##*/}"
  printf '%s' "${city//_/ }"
}

scene_parse_coords() {
  local s="$1" la lo
  if [[ $s =~ ^[[:space:]]*(-?[0-9]{1,2}(\.[0-9]+)?)[[:space:]]*,[[:space:]]*(-?[0-9]{1,3}(\.[0-9]+)?)[[:space:]]*$ ]]; then
    la="${BASH_REMATCH[1]}"
    lo="${BASH_REMATCH[3]}"
    scene_valid_coords "$la" "$lo" || return 1
    printf '%s %s\n' "$la" "$lo"
    return 0
  fi
  return 1
}

# Omarchy's pinned weather location (omarchy-weather-location --set).
scene_omarchy_location() {
  local f="$OMARCHY_WEATHER_FILE" size out lat lon name
  [[ -f $f ]] || return 1
  size=$("$STAT" -c %s "$f" 2>/dev/null) || return 1
  (( size > 0 && size <= GEO_MAX_BYTES )) || return 1
  out=$("$JQ" -r "select(type == \"object\")
    | [(.latitude | tostring), (.longitude | tostring), ((.name // \"\") | $SCENE_PLACE_NAME_JQ)] | @tsv" "$f" 2>/dev/null) || return 1
  IFS=$'\t' read -r lat lon name <<<"$out"
  if scene_valid_coords "$lat" "$lon"; then
    printf '%s %s %s\n' "$lat" "$lon" "${name:-$lat, $lon}"
    return 0
  fi
  [[ -n $name ]] && scene_geocode "$name"
}

# IP geolocation via Omarchy's own endpoint (geo.omarchy.org).
scene_network_location() {
  local cache="$SCENE_CACHE/network-location.json" attempt="$SCENE_CACHE/network-location.attempt"
  local now age=-1 tmp out
  printf -v now '%(%s)T' -1
  mkdir -p "$SCENE_CACHE"
  [[ -s $cache ]] && age=$(( now - $("$STAT" -c %Y "$cache" 2>/dev/null || echo 0) ))
  if (( age < 0 || age >= GEO_FRESH_SECONDS )) &&
     ! { [[ -f $attempt ]] && (( now - $("$STAT" -c %Y "$attempt" 2>/dev/null || echo 0) < GEO_RETRY_SECONDS )); }; then
    : >"$attempt"
    tmp=$(mktemp "$SCENE_CACHE/network-location.XXXXXX") || return 1
    if fetch_bounded "$OMARCHY_GEO_URL" "$tmp" "$GEO_MAX_BYTES" 8 &&
       out=$("$JQ" -c "select(type == \"object\")
         | {lat: .latitude, lon: .longitude, name: ((.name // \"\") | $SCENE_PLACE_NAME_JQ),
            zone: ((.timezone // \"\") | tostring | .[0:64])}
         | select((.lat | type) == \"number\" and (.lon | type) == \"number\")" "$tmp" 2>/dev/null) && [[ -n $out ]] &&
       printf '%s\n' "$out" >"$tmp" && "$MV" -f "$tmp" "$cache"; then
      age=0
    else
      rm -f "$tmp"
    fi
  fi
  (( age >= 0 && age < GEO_KEEP_SECONDS )) || return 1
  out=$("$JQ" -r '[(.lat | tostring), (.lon | tostring), (if .zone == "" then "-" else .zone end), .name] | @tsv' "$cache" 2>/dev/null) || return 1
  local lat lon zone name
  IFS=$'\t' read -r lat lon zone name <<<"$out"
  scene_valid_coords "$lat" "$lon" || return 1
  printf '%s %s %s %s\n' "$lat" "$lon" "$zone" "${name:-$lat, $lon}"
}

scene_region_name() {
  local r="${1^^}"
  case "$r" in
    AL) r=Alabama ;; AK) r=Alaska ;; AZ) r=Arizona ;; AR) r=Arkansas ;; CA) r=California ;; CO) r=Colorado ;;
    CT) r=Connecticut ;; DE) r=Delaware ;; DC) r="District of Columbia" ;; FL) r=Florida ;; GA) r=Georgia ;;
    HI) r=Hawaii ;; ID) r=Idaho ;; IL) r=Illinois ;; IN) r=Indiana ;; IA) r=Iowa ;; KS) r=Kansas ;; KY) r=Kentucky ;;
    LA) r=Louisiana ;; ME) r=Maine ;; MD) r=Maryland ;; MA) r=Massachusetts ;; MI) r=Michigan ;; MN) r=Minnesota ;;
    MS) r=Mississippi ;; MO) r=Missouri ;; MT) r=Montana ;; NE) r=Nebraska ;; NV) r=Nevada ;; NH) r="New Hampshire" ;;
    NJ) r="New Jersey" ;; NM) r="New Mexico" ;; NY) r="New York" ;; NC) r="North Carolina" ;; ND) r="North Dakota" ;;
    OH) r=Ohio ;; OK) r=Oklahoma ;; OR) r=Oregon ;; PA) r=Pennsylvania ;; RI) r="Rhode Island" ;; SC) r="South Carolina" ;;
    SD) r="South Dakota" ;; TN) r=Tennessee ;; TX) r=Texas ;; UT) r=Utah ;; VT) r=Vermont ;; VA) r=Virginia ;;
    WA) r=Washington ;; WV) r="West Virginia" ;; WI) r=Wisconsin ;; WY) r=Wyoming ;;
    AB) r=Alberta ;; BC) r="British Columbia" ;; ON) r=Ontario ;; QC) r=Quebec ;;
    UK) r="United Kingdom" ;; USA|US) r="United States" ;;
    *) r="$1" ;;
  esac
  printf '%s' "$r"
}

scene_geocode_store() {
  local cache="$SCENE_CACHE/geocode.json" tmp
  tmp=$(mktemp "$SCENE_CACHE/geocode.XXXXXX") || return 1
  if { "$JQ" -c . "$cache" 2>/dev/null || echo '{}'; } |
     "$JQ" -c --arg q "$1" --argjson v "$2" 'if type == "object" then . else {} end | .[$q] = $v' >"$tmp"; then
    "$MV" "$tmp" "$cache"
  else
    rm -f "$tmp"
  fi
}

scene_geocode() {
  local query="$1" cache="$SCENE_CACHE/geocode.json" hit name rest tmp url now
  printf -v now '%(%s)T' -1
  mkdir -p "$SCENE_CACHE"
  hit=$("$JQ" -r --arg q "$query" --argjson now "$now" --argjson keep "$GEOCODE_MISS_SECONDS" '
    .[$q] // empty
    | if (.lat | type) == "number" and (.lon | type) == "number" then "\(.lat) \(.lon) \(.name)"
      elif (.miss | type) == "number" and $now - .miss < $keep then "-"
      else empty end' "$cache" 2>/dev/null)
  [[ $hit == - ]] && return 1
  if [[ -n $hit ]]; then printf '%s\n' "$hit"; return 0; fi

  name=${query%%,*}
  rest=""
  [[ $query == *,* ]] && rest=${query#*,}
  name=$(sed -E 's/^[[:space:]]+|[[:space:]]+$//g' <<<"$name")
  rest=$(sed -E 's/^[[:space:]]+|[[:space:]]+$//g' <<<"$rest")
  [[ -n $name ]] || return 1

  tmp=$(mktemp "$SCENE_CACHE/geocode.XXXXXX") || return 1
  url="$OPEN_METEO_GEOCODE?count=10&language=en&format=json&name=$("$JQ" -rn --arg v "$name" '$v | @uri')"
  if ! fetch_bounded "$url" "$tmp" "$GEOCODE_MAX_BYTES" 20; then
    rm -f "$tmp"
    return 1
  fi
  rest=$(scene_region_name "$rest")
  hit=$("$JQ" -c --arg rest "$rest" '
    def norm: ascii_downcase | gsub("[^a-z0-9]"; "");
    (.results // []) | map(select(type == "object" and (.latitude | type) == "number" and (.longitude | type) == "number")) as $all
    | ($rest | norm) as $r
    | (if $r == "" then $all else
         ($all | map(select(([.admin1, .admin2, .country, .country_code] | map(select(type == "string") | norm))
                            | any(.[]; . as $v | $v == $r or ($v | startswith($r)) or (($r | startswith($v)) and ($v | length) > 1))))) end) as $m
    | (if ($m | length) > 0 then $m[0] else $all[0] end)
    | select(. != null)
    | {lat: .latitude, lon: .longitude,
       name: ([.name, (.admin1 // empty)] | map(select(type == "string" and . != "")) | join(", ") | .[0:80])}
  ' "$tmp" 2>/dev/null)
  rm -f "$tmp"
  local lat="" lon="" place=""
  if [[ -n $hit ]]; then
    lat=$("$JQ" -r '.lat' <<<"$hit"); lon=$("$JQ" -r '.lon' <<<"$hit"); place=$("$JQ" -r '.name' <<<"$hit")
  fi
  if ! scene_valid_coords "$lat" "$lon"; then
    log "bing-wallpaper: Open-Meteo could not find \"$query\""
    scene_geocode_store "$query" "{\"miss\": $now}"
    return 1
  fi
  scene_geocode_store "$query" "$hit"
  printf '%s %s %s\n' "$lat" "$lon" "$place"
}

# Resolve location for weather & sun. Sets:
#   LOC_LAT LOC_LON LOC_NAME LOC_SOURCE LOC_CLOCK LOC_ELSEWHERE
scene_resolve_location() {
  local clock="${SETTINGS[sceneClock]}" want="${SETTINGS[sceneLocation]}" tz coords hit
  LOC_LAT="" LOC_LON="" LOC_NAME="" LOC_SOURCE="" LOC_CLOCK="$clock" LOC_ELSEWHERE=""

  if [[ $clock == here ]]; then
    if coords=$(scene_parse_coords "$want"); then
      LOC_LAT=${coords% *} LOC_LON=${coords#* } LOC_NAME="${coords% *}, ${coords#* }" LOC_SOURCE=setting
      return 0
    fi
    if [[ -n $want && $want != auto && $want != timezone ]] && hit=$(scene_geocode "$want"); then
      LOC_LAT=${hit%% *}; hit=${hit#* }
      LOC_LON=${hit%% *}; LOC_NAME=${hit#* }
      LOC_SOURCE=geocode
      return 0
    fi
    if [[ -z $want || $want == auto ]]; then
      if hit=$(scene_omarchy_location); then
        LOC_LAT=${hit%% *}; hit=${hit#* }
        LOC_LON=${hit%% *}; LOC_NAME=${hit#* }
        LOC_SOURCE=omarchy
        return 0
      fi
      if hit=$(scene_network_location); then
        local nlat nlon nzone
        nlat=${hit%% *}; hit=${hit#* }
        nlon=${hit%% *}; hit=${hit#* }
        nzone=${hit%% *}; hit=${hit#* }
        if [[ $nzone == - ]] || scene_tz_same_clock "$nzone"; then
          LOC_LAT=$nlat LOC_LON=$nlon LOC_NAME=$hit LOC_SOURCE=network
          return 0
        fi
        LOC_ELSEWHERE=$hit
      fi
    fi
    tz=$(scene_tz_name)
    if coords=$(scene_tz_coords "$tz"); then
      LOC_LAT=${coords% *} LOC_LON=${coords#* } LOC_NAME=$(scene_tz_city "$tz") LOC_SOURCE=timezone
      return 0
    fi
    LOC_CLOCK=scene
  fi

  local lat lon
  lat=$(state_get lat); lon=$(state_get lon)
  if scene_valid_coords "$lat" "$lon"; then
    LOC_LAT=$lat LOC_LON=$lon LOC_SOURCE=picture
    LOC_NAME=$(state_get mapPlace)
    [[ -n $LOC_NAME ]] || LOC_NAME=$(sed -E 's/[[:space:]]*\(©[^)]*\)[[:space:]]*$//' <<<"$(state_get copyright)")
    return 0
  fi
  tz=$(scene_tz_name)
  if coords=$(scene_tz_coords "$tz"); then
    LOC_LAT=${coords% *} LOC_LON=${coords#* } LOC_NAME=$(scene_tz_city "$tz") LOC_SOURCE=fallback LOC_CLOCK=here
    return 0
  fi
  return 1
}

# ------------------------------------------------------------------- weather

SCENE_WEATHER_VARS="temperature_2m,apparent_temperature,weather_code,cloud_cover,precipitation,snowfall,visibility,wind_speed_10m,wind_direction_10m"

scene_weather_refresh() {
  local lat lon key file="$SCENE_CACHE/weather.json" meta="$SCENE_CACHE/weather.key" now fetched tmp url
  lat=$(scene_round2 "$1"); lon=$(scene_round2 "$2")
  key="$lat,$lon"
  now=$(date +%s)
  mkdir -p "$SCENE_CACHE"
  if [[ -s $file && $(cat "$meta" 2>/dev/null) == "$key" ]]; then
    fetched=$("$STAT" -c %Y "$file" 2>/dev/null || echo 0)
    (( now - fetched < WEATHER_FRESH_SECONDS )) && return 0
  fi

  local attempt="$SCENE_CACHE/weather.attempt"
  if [[ -f $attempt && $(cat "$attempt" 2>/dev/null) == "$key" ]] &&
     (( now - $("$STAT" -c %Y "$attempt" 2>/dev/null || echo 0) < 600 )); then
    scene_weather_usable "$key"
    return
  fi
  printf '%s' "$key" >"$attempt"

  url="$OPEN_METEO_FORECAST?latitude=$lat&longitude=$lon&current=$SCENE_WEATHER_VARS&hourly=$SCENE_WEATHER_VARS"
  url+="&timezone=auto&timeformat=unixtime&forecast_days=2&past_days=1"
  tmp=$(mktemp "$SCENE_CACHE/weather.XXXXXX") || return 1
  if fetch_bounded "$url" "$tmp" "$WEATHER_MAX_BYTES" 20 &&
     "$JQ" -e '(.hourly.time | type) == "array" and (.hourly.weather_code | type) == "array"' "$tmp" >/dev/null 2>&1; then
    "$MV" "$tmp" "$file"
    printf '%s' "$key" >"$meta"
    return 0
  fi
  rm -f "$tmp"
  log "bing-wallpaper: could not reach Open-Meteo; using cached forecast if available"
  scene_weather_usable "$key"
}

scene_weather_usable() {
  local file="$SCENE_CACHE/weather.json" fetched
  [[ -s $file && $(cat "$SCENE_CACHE/weather.key" 2>/dev/null) == "$1" ]] || return 1
  fetched=$("$STAT" -c %Y "$file" 2>/dev/null || echo 0)
  (( $(date +%s) - fetched < WEATHER_KEEP_SECONDS ))
}

scene_weather_at() {
  local epoch="$1" file="$SCENE_CACHE/weather.json" fetched now
  [[ -s $file ]] || return 1
  [[ -z ${2:-} || $(cat "$SCENE_CACHE/weather.key" 2>/dev/null) == "$2" ]] || return 1
  fetched=$("$STAT" -c %Y "$file" 2>/dev/null || echo 0)
  now=$(date +%s)
  "$JQ" -r --argjson t "$epoch" --argjson fresh "$(( now - fetched < WEATHER_FRESH_SECONDS ? 1 : 0 ))" '
    def num: if type == "number" then . else null end;
    .utc_offset_seconds as $off | (.timezone // "") as $tz
    | (.hourly.time // []) as $times
    | ([range(0; $times | length) | select($times[.] <= $t and $t < $times[.] + 3600)] | first) as $i
    | (if $fresh == 1 and (.current.time | type) == "number" and ($t - .current.time) < 3600 and ($t - .current.time) > -900
       then {code: .current.weather_code, cover: .current.cloud_cover, precip: .current.precipitation,
             snow: .current.snowfall, temp: .current.temperature_2m, feels: .current.apparent_temperature,
             vis: .current.visibility, wind: .current.wind_speed_10m, dir: .current.wind_direction_10m}
       elif $i != null
       then {code: .hourly.weather_code[$i], cover: .hourly.cloud_cover[$i], precip: .hourly.precipitation[$i],
             snow: .hourly.snowfall[$i], temp: .hourly.temperature_2m[$i], feels: (.hourly.apparent_temperature // [])[$i],
             vis: .hourly.visibility[$i], wind: .hourly.wind_speed_10m[$i], dir: .hourly.wind_direction_10m[$i]}
       else null end) as $w
    | select($w != null and ($w.code | num) != null)
    | [($w.code | num), ($w.cover | num // -1), ($w.precip | num // 0), ($w.snow | num // 0),
       ($w.temp | num // -999), ($w.vis | num // -1), ($w.wind | num // 0), ($w.dir | num // 0),
       ($off | num // 0), (if ($tz | test("^[A-Za-z0-9_+/-]{1,64}$")) then $tz else "-" end), ($w.feels | num // -999)]
    | map(tostring) | join(" ")
  ' "$file" 2>/dev/null | "$HEAD" -1 | grep .
}

# WMO weather code -> "class intensity cover(0-1) label..."
scene_wmo() {
  "$AWK" -v code="$1" -v cover="${2:--1}" -v precip="${3:-0}" -v snow="${4:-0}" -v vis="${5:--1}" '
    BEGIN {
      code += 0; cover += 0; precip += 0; snow += 0; vis += 0
      cls = "clear"; inten = 0; cv = 0; label = "Clear"
      if (code == 0)       { cv = 0.05; label = "Clear" }
      else if (code == 1)  { cv = 0.2;  label = "Mainly clear" }
      else if (code == 2)  { cls = "cloudy"; cv = 0.5; label = "Partly cloudy" }
      else if (code == 3)  { cls = "overcast"; cv = 0.95; label = "Overcast" }
      else if (code == 45 || code == 48) { cls = "fog"; inten = code == 48 ? 0.85 : 0.7; cv = 0.8; label = code == 48 ? "Freezing fog" : "Fog" }
      else if (code >= 51 && code <= 57) { cls = "rain"; inten = (code == 53) ? 0.35 : ((code == 55 || code == 57) ? 0.45 : 0.28); cv = 0.95; label = code >= 56 ? "Freezing drizzle" : (code == 55 ? "Heavy drizzle" : "Drizzle") }
      else if (code == 61) { cls = "rain"; inten = 0.45; cv = 1; label = "Light rain" }
      else if (code == 63) { cls = "rain"; inten = 0.68; cv = 1; label = "Rain" }
      else if (code == 65) { cls = "rain"; inten = 0.90; cv = 1; label = "Heavy rain" }
      else if (code == 66 || code == 67) { cls = "rain"; inten = code == 67 ? 0.85 : 0.55; cv = 1; label = "Freezing rain" }
      else if (code == 71) { cls = "snow"; inten = 0.40; cv = 1; label = "Light snow" }
      else if (code == 73) { cls = "snow"; inten = 0.65; cv = 1; label = "Snow" }
      else if (code == 75) { cls = "snow"; inten = 0.92; cv = 1; label = "Heavy snow" }
      else if (code == 77) { cls = "snow"; inten = 0.35; cv = 1; label = "Snow grains" }
      else if (code == 80) { cls = "rain"; inten = 0.50; cv = 0.85; label = "Showers" }
      else if (code == 81) { cls = "rain"; inten = 0.75; cv = 0.9;  label = "Heavy showers" }
      else if (code == 82) { cls = "rain"; inten = 0.95; cv = 1;    label = "Violent showers" }
      else if (code == 85) { cls = "snow"; inten = 0.55; cv = 0.9;  label = "Snow showers" }
      else if (code == 86) { cls = "snow"; inten = 0.88; cv = 1;    label = "Heavy snow showers" }
      else if (code == 95) { cls = "storm"; inten = 0.85; cv = 1; label = "Thunderstorm" }
      else if (code == 97) { cls = "storm"; inten = 0.95; cv = 1; label = "Heavy thunderstorm" }
      else if (code == 96 || code == 99) { cls = "storm"; inten = code == 99 ? 1 : 0.92; cv = 1; label = "Thunderstorm with hail" }
      if (cover >= 0) {
        cv = cover / 100
        if (cls == "clear" && cv >= 0.35) { cls = cv >= 0.85 ? "overcast" : "cloudy"; label = cv >= 0.85 ? "Overcast" : "Partly cloudy" }
        if (cls == "cloudy" && cv >= 0.85) { cls = "overcast"; label = "Overcast" }
        if (cls == "cloudy" && cv < 0.2) { cls = "clear"; label = "Mainly clear" }
      }
      if ((cls == "clear" || cls == "cloudy" || cls == "overcast") && vis >= 0 && vis < 1000) {
        cls = "fog"; inten = vis < 300 ? 0.85 : 0.6; label = "Fog"; if (cv < 0.8) cv = 0.8
      }
      if (cls == "rain" && precip > 0) { p = precip / 8; if (p > 1) p = 1; if (p > inten) inten = (inten + p) / 2 }
      if (cls == "snow" && snow > 0) { p = snow / 3; if (p > 1) p = 1; if (p > inten) inten = (inten + p) / 2 }
      printf "%s %.2f %.2f %s\n", cls, inten, cv, label
    }'
}

# ------------------------------------------------------------------- the sun

sun_pos() {
  "$AWK" -v mode=pos -v lat="$1" -v lon="$2" -v epoch="$3" -f "$SUN_AWK" |
    "$AWK" -F= '{ v[$1] = $2 } END { print v["elevation"], v["azimuth"] }'
}

sun_day() {
  local line key value
  SUN_NOON="" SUN_MAX="" SUN_RISE="" SUN_SET="" SUN_DAWN="" SUN_DUSK="" SUN_POLAR=""
  while IFS= read -r line; do
    key=${line%%=*}; value=${line#*=}
    case "$key" in
      noon) SUN_NOON=$value ;; maxElevation) SUN_MAX=$value ;;
      sunrise) SUN_RISE=$value ;; sunset) SUN_SET=$value ;;
      dawn) SUN_DAWN=$value ;; dusk) SUN_DUSK=$value ;; polar) SUN_POLAR=$value ;;
    esac
  done < <("$AWK" -v mode=day -v lat="$1" -v lon="$2" -v epoch="$3" -v tzoffset="${4:-0}" -f "$SUN_AWK")
  [[ -n $SUN_NOON ]]
}

scene_anchor() {
  "$AWK" -v e="$1" -v m="$2" -v mx="$3" 'BEGIN {
    e += 0; mx += 0
    if (e < -10) a = "night"
    else if (e < -1.5) a = m ? "dawn" : "dusk"
    else if (e < 7) a = m ? "sunrise" : "sunset"
    else if (mx >= 14 && e >= 0.75 * mx) a = "noon"
    else a = m ? "morning" : "afternoon"
    print a }'
}

scene_season() {
  "$AWK" -v lat="$1" -v mon="$2" 'BEGIN {
    lat += 0; mon += 0
    if (lat < 23.5 && lat > -23.5) { print "tropical"; exit }
    if (lat < 0) mon = (mon + 5) % 12 + 1
    if (mon == 12 || mon <= 2) s = "winter"
    else if (mon <= 5) s = "spring"
    else if (mon <= 8) s = "summer"
    else s = "autumn"
    print s }'
}
