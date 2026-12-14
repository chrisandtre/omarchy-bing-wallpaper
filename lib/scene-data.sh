# shellcheck shell=bash
# shellcheck disable=SC2034  # LOC_*, SUN_* and friends are read by scene.sh
#
# scene-data.sh -- where, when and under what sky. Sourced by bin/bing-wallpaper
# after it has pinned PATH and resolved its tools; uses its helpers
# (fetch_bounded, log, state_get, SETTINGS, $JQ, $AWK, $STAT, $MV).
#
#   Location  the picture's own place (from Bing's metadata), or "here": the
#             sceneLocation setting -- "auto" (the place pinned for Omarchy's
#             weather; else where the network is, from geo.omarchy.org, if it
#             keeps this computer's clock; else the time zone's principal city
#             from zone1970.tab), "timezone" (that city, no network), "lat,lon",
#             or a place name geocoded once by Open-Meteo and cached.
#   Weather   Open-Meteo's forecast for those coordinates, rounded to two
#             decimals (about a kilometre), refreshed at most hourly and kept
#             for a day and a half so an offline stretch still has the right
#             hour's weather.
#   Sun       lib/sun.awk, computed here; no network.
#
# Open-Meteo data is CC BY 4.0: "Weather data by Open-Meteo.com" is shown in the
# panel and the README.

SCENE_DIR="$STATE_DIR/scene"
SCENE_CACHE="$SCENE_DIR/cache"
SUN_AWK="$PLUGIN_ROOT/lib/sun.awk"

OPEN_METEO_FORECAST="https://api.open-meteo.com/v1/forecast"
OPEN_METEO_GEOCODE="https://geocoding-api.open-meteo.com/v1/search"
# Two days of hourly data for nine variables is about 11 KB; a geocoding
# answer for ten places about 5 KB.
WEATHER_MAX_BYTES=262144
GEOCODE_MAX_BYTES=65536
# Where Omarchy keeps the place its weather panel reports for, when pinned
# (omarchy-weather-location --set), and the lookup it uses when not: the
# network's address to a city (geo.omarchy.org answers with name, latitude,
# longitude, country and time zone in under 200 bytes).
OMARCHY_WEATHER_FILE="$HOME/.local/state/omarchy/settings/weather.json"
OMARCHY_GEO_URL="https://geo.omarchy.org/"
GEO_MAX_BYTES=4096
GEO_FRESH_SECONDS=21600           # ask again after six hours (a VPN switched on or off)
GEO_RETRY_SECONDS=3600            # after a failed lookup, wait an hour
GEO_KEEP_SECONDS=259200           # an older answer stands in for up to three days
WEATHER_FRESH_SECONDS=3300        # refresh after 55 minutes
WEATHER_KEEP_SECONDS=129600       # use a stale forecast for up to 36 hours

ZONE_TABS=(/usr/share/zoneinfo/zone1970.tab /usr/share/zoneinfo/zone.tab)

# ------------------------------------------------------------------ helpers

# Numbers that came from the network or a setting are only ever used once they
# look like numbers.
scene_is_number() { [[ $1 =~ ^-?[0-9]+(\.[0-9]+)?$ ]]; }

scene_valid_coords() {
  scene_is_number "$1" && scene_is_number "$2" &&
    "$AWK" -v a="$1" -v o="$2" 'BEGIN { exit !(a >= -90 && a <= 90 && o >= -180 && o <= 180) }'
}

# Two decimals: about a kilometre, which is all the weather needs and all we
# send anywhere.
scene_round2() { "$AWK" -v v="$1" 'BEGIN { printf "%.2f", v }'; }

# ------------------------------------------------------------------ location

# IANA name of the system time zone, or nothing.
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

# "lat lon" of a time zone's principal city, from the tz database's own table.
# zone1970.tab writes coordinates as +DDMM[SS]+DDDMM[SS].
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
  # A backward name ("US/Mountain", "Asia/Calcutta"): follow its link once.
  local target
  target=$("$AWK" -v zone="$zone" '$1 == "L" && $3 == zone { print $2; exit }' /usr/share/zoneinfo/tzdata.zi 2>/dev/null)
  [[ -n $target && $target != "$zone" && ${2:-} != linked ]] && scene_tz_coords "$target" linked && return 0
  return 1
}

# Whether time zone ZONE keeps the same clock as this computer right now. A
# place found from the network that does not is taken to be a VPN's.
scene_tz_same_clock() {
  local zone="$1"
  [[ $zone =~ ^[A-Za-z0-9_+-]+(/[A-Za-z0-9_+-]+)*$ && -e /usr/share/zoneinfo/$zone ]] || return 1
  [[ $(TZ=":$zone" date +%z) == "$(date +%z)" ]]
}

# A place's name as the panel may show it: one line, no control characters,
# at most 80 characters. Reads a JSON string expression's value from stdin.
SCENE_PLACE_NAME_JQ='tostring | gsub("[[:cntrl:]]"; " ") | gsub("^ +| +$"; "") | .[0:80]'

# Omarchy's own weather location, when one is pinned: "lat lon name". A pin
# with only a name is looked up like sceneLocation's names, and under the same
# rule: a name that is really coordinates is read here when it can be, and is
# never sent to the geocoder (it would give the place away at full precision).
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
  [[ -n $name ]] || return 1
  if lat=$(scene_parse_coords "$name"); then
    printf '%s %s %s, %s\n' "${lat% *}" "${lat#* }" "${lat% *}" "${lat#* }"
    return 0
  fi
  scene_coords_like "$name" && return 1
  scene_geocode "$name"
}

# The place this network's address is in, from the lookup Omarchy's weather
# panel uses: "lat lon zone name", zone "-" when not given. Asked at most every
# six hours, and after a failure not again for an hour; a previous answer up
# to three days old stands in meanwhile.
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

# "America/New_York" -> "New York"
scene_tz_city() {
  local city="${1##*/}"
  printf '%s' "${city//_/ }"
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
    AB) r=Alberta ;; BC) r="British Columbia" ;; MB) r=Manitoba ;; NB) r="New Brunswick" ;; NL) r="Newfoundland and Labrador" ;;
    NS) r="Nova Scotia" ;; ON) r=Ontario ;; PE) r="Prince Edward Island" ;; QC) r=Quebec ;; SK) r=Saskatchewan ;;
    NSW) r="New South Wales" ;; QLD) r=Queensland ;; VIC) r=Victoria ;; TAS) r=Tasmania ;;
    UK) r="United Kingdom" ;; USA|US) r="United States" ;;
    *) r="$1" ;;
  esac
  printf '%s' "$r"
}

# Geocode a place name with Open-Meteo, once: answers are cached by query,
# and so is a name it does not know (for a day, so a typo is not asked about
# every tick). A failed request is not cached. "Englewood, CO" searches for
# Englewood and prefers a result whose region or country matches the rest.
# Prints "lat lon name".
GEOCODE_MISS_SECONDS=86400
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
  # "Englewood, NJ": a two-letter region means a US state (or a Canadian or
  # Australian one); Open-Meteo knows them by their full names.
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
    log "bing-wallpaper: Open-Meteo does not know the place \"$query\"; asking again tomorrow"
    scene_geocode_store "$query" "{\"miss\": $now}"
    return 1
  fi
  scene_geocode_store "$query" "$hit"
  printf '%s %s %s\n' "$lat" "$lon" "$place"
}

# Remember one geocoding answer (JSON) for QUERY.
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

# Coordinates typed into sceneLocation, in the usual forms: "39.74,-104.99",
# "39.74 -104.99", "+39.74; -104.99", "(39.74, -104.99)", "39.74°N, 104.99°W",
# "N 39.74 W 104.99", "39.74 North 104.99 West", "lat 39.74 lon -104.99" (or
# "Lat: .., Lon: ..", either way round), ISO 6709's "+39.74-104.99", and
# degrees, minutes and seconds as Wikipedia or a map shows them,
# "39°44′21″N 104°59′05″W" (or with ' and '' or curly quotes for the marks),
# and decimal commas, "48,8566 2,3522". Prints "lat lon".
scene_parse_coords() {
  local out la lo
  out=$(scene_coords_awk parse "$1") || return 1
  la=${out% *} lo=${out#* }
  [[ $la =~ ^-?[0-9]{1,2}(\.[0-9]+)?$ && $lo =~ ^-?[0-9]{1,3}(\.[0-9]+)?$ ]] || return 1
  scene_valid_coords "$la" "$lo" || return 1
  printf '%s %s\n' "$la" "$lo"
}

# Text that is plainly meant as coordinates, readable or not: a number with a
# degree, minute or second mark, a decimal number (point or comma), a number
# with a sign in front, or a plus code ("PX7V+4H"), anywhere in it; or, with
# nothing else in it, a number labelled lat or lon, or two or more bare
# numbers that are not written as a postcode. Such text is never sent to the
# geocoder as a place name: it would give the place away at full precision
# for nothing. Postcodes are not coordinates and are looked up like any
# place: "80202", "02134", "80202-1234", "80202 1234", "30-001",
# "01.310-100", "LV-1050", "SE11 5EW", "N2N 1E5", "114 55".
scene_coords_like() { scene_coords_awk like "$1"; }

# The tokenizer behind both. The marks become d, m and s (lowercase: the
# text itself is upper-cased first, so they cannot clash with N S E W); the
# doubled and curly forms go before the single ones.
scene_coords_awk() {
  local s="${2^^}"
  s=${s//º/d}; s=${s//°/d}
  s=${s//\'\'/s}; s=${s//’’/s}; s=${s//′′/s}; s=${s//″/s}; s=${s//”/s}; s=${s//“/s}; s=${s//\"/s}
  s=${s//′/m}; s=${s//’/m}; s=${s//‘/m}; s=${s//\'/m}
  s=${s//−/-}; s=${s//–/-}
  "$AWK" -v mode="$1" -v s="$s" '
    function num(t) { return t ~ /^[-+]?[0-9]+(\.[0-9]+)?$/ }
    function hemi(t) { return t ~ /^[NSEW]$/ }
    function mark(t) { return t ~ /^[dms]$/ }
    BEGIN {
      n = 0; bad = 0; decimals = 0; signed = 0; labels = 0; compass = 0; pinned = 0
      # A decimal comma, as much of Europe writes it ("48,8566 2,3522"):
      # coordinates either way. Read as decimals only when there are exactly
      # two and no decimal point; otherwise the commas part the numbers
      # ("39,104").
      tmp = s
      dc = gsub(/[0-9],[0-9]/, "&", tmp)
      if (dc) decimals++
      if (dc == 2 && s !~ /[0-9]\.[0-9]/ && s !~ /[0-9],[0-9]+,[0-9]/)
        while (match(s, /[0-9],[0-9]/)) s = substr(s, 1, RSTART) "." substr(s, RSTART + 2)
      gsub(/[,;:=\/()\[\]{}\t]/, " ", s)
      # A Canadian postcode whose letters are all compass points ("N2N 1E5",
      # "N2N-1E5"): its hyphen is no sign.
      while (match(s, /(^| )[A-Z][0-9][A-Z]-[0-9][A-Z][0-9]( |$)/)) {
        p = RSTART + index(substr(s, RSTART), "-") - 1
        s = substr(s, 1, p - 1) " " substr(s, p + 1)
      }
      if (s ~ /(^| )[A-Z][0-9][A-Z] *[0-9][A-Z][0-9]( |$)/) bad = 1
      nw = split(s, w, " ")
      for (i = 1; i <= nw; i++) {
        x = w[i]
        if (x !~ /[0-9]/) gsub(/\./, "", x)
        if (x == "") continue
        # A plus code, as Google Maps gives one ("PX7V+4H", "8FW4V75V+8Q"),
        # pins a place to a few metres: coordinates, though not read here.
        if (x ~ /^[02-9CFGHJMPQRVWX][02-9CFGHJMPQRVWX][02-9CFGHJMPQRVWX][02-9CFGHJMPQRVWX]+[+][2-9CFGHJMPQRVWX]*$/ && x ~ /[0-9]/) {
          pinned = 1; bad = 1; continue
        }
        # Whole words only: "Lons" or "Westbury" are places.
        if (x == "LAT" || x == "LATITUDE") { t[++n] = "A"; labels++; continue }
        if (x == "LON" || x == "LONG" || x == "LNG" || x == "LONGITUDE") { t[++n] = "O"; labels++; continue }
        if (x == "NORTH" || x == "SOUTH" || x == "EAST" || x == "WEST") { t[++n] = substr(x, 1, 1); compass++; continue }
        # "80202-1234", "30-001": a postcode with a hyphen, and the Brazilian
        # one with its dot, "01.310-100". Two coordinates written without a
        # gap have a decimal point ("39.74-104.99", "39-51-42.3N") or a sign
        # in front.
        if (x ~ /[0-9][-+][0-9]/ && x !~ /^[-+]/ && (x !~ /\./ || x ~ /^[0-9][0-9]\.[0-9][0-9][0-9]-[0-9][0-9][0-9]$/)) {
          bad = 1; continue
        }
        L = length(x); signok = 0
        for (j = 1; j <= L; ) {
          c = substr(x, j, 1)
          # A sign starts a word or follows a number, a mark, a label or a
          # compass letter written against its number ("+39.74-104.99",
          # "40°-74°", "lat-39", "40N-74W"); after any other letter it is a
          # hyphen ("LV-1050", "F-7", "E-11", "Sector-62").
          if (c ~ /[-+]/ && j > 1 && substr(x, j - 1, 1) !~ /[0-9dms]/ && j != signok) { bad = 1; j++; continue }
          if (c ~ /[0-9.]/ || (c ~ /[-+]/ && substr(x, j + 1, 1) ~ /[0-9.]/)) {
            k = j + (c ~ /[-+]/ ? 1 : 0)
            while (k <= L && substr(x, k, 1) ~ /[0-9.]/) k++
            tok = substr(x, j, k - j)
            j = k
            if (tok ~ /^\.+$/) continue
            if (!num(tok)) { bad = 1; continue }
            t[++n] = tok
            if (tok ~ /\./) decimals++
            if (tok ~ /^[-+]/) signed++
            continue
          }
          if (mark(c)) { t[++n] = c; j++; continue }
          if (c ~ /[A-Z]/) {
            # A label or one compass letter, before or after a number;
            # "SE11 5EW" is a postcode.
            for (k = j; k <= L && substr(x, k, 1) ~ /[A-Z]/; k++) ;
            run = substr(x, j, k - j)
            signok = k
            if (run == "LAT" || run == "LATITUDE") { t[++n] = "A"; labels++ }
            else if (run == "LON" || run == "LONG" || run == "LNG" || run == "LONGITUDE") { t[++n] = "O"; labels++ }
            else if (k - j == 1 && hemi(c)) {
              t[++n] = c; compass++
              if (j == 1 || substr(x, j - 1, 1) !~ /[0-9dms]/) signok = 0
            } else { bad = 1; signok = 0 }
            j = k
            continue
          }
          bad = 1; j++
        }
      }
      # Empty tokens past the end: reading on is harmless, and gawk 5.2
      # aborts when an element never assigned is passed to a function.
      for (k = n + 1; k <= n + 8; k++) t[k] = ""
      marked = 0; nums = 0; first = ""; second = ""
      for (k = 1; k <= n; k++) {
        if (mark(t[k]) && k > 1 && num(t[k - 1])) marked = 1
        if (num(t[k])) { nums++; if (nums == 1) first = t[k]; if (nums == 2) second = t[k] }
      }
      if (mode == "like") {
        if (marked || decimals || signed || pinned) exit 0
        if (bad) exit 1
        if (labels && nums >= 1) exit 0
        # Bare whole numbers: one is a postcode ("10115"), and so are two in
        # the shapes postcodes are written ("114 55", "040 01", "110 001",
        # "100 0001", "1107 2020", "80202 1234"); a latitude has at most two
        # digits. Any other two or more are coordinates, or a grid reference
        # ("39 104", "530034 180381").
        a = length(first); b = length(second)
        if (nums == 2 && !compass && ((a == 3 && b >= 2 && b <= 4) || ((a == 4 || a == 5) && (b == 3 || b == 4)))) exit 1
        exit !(nums >= 2)
      }
      if (bad) exit 1
      k = 1
      for (c = 1; c <= 2; c++) {
        lab = ""; h = ""
        if (t[k] == "A" || t[k] == "O") { lab = t[k]; k++ }
        if (hemi(t[k])) { h = t[k]; k++ }
        if (!num(t[k])) exit 1
        raw = t[k]; k++
        neg = raw ~ /^-/
        sub(/^[-+]/, "", raw)
        if (t[k] == "d") k++
        mi = 0; se = 0; dms = 0
        if (num(t[k]) && t[k + 1] == "m") {
          mi = t[k] + 0; k += 2; dms = 1
          if (num(t[k]) && t[k + 1] == "s") { se = t[k] + 0; k += 2 }
        }
        if (mi < 0 || mi >= 60 || se < 0 || se >= 60) exit 1
        if (h == "" && hemi(t[k])) { h = t[k]; k++ }
        if (h != "" && neg) exit 1
        # What this one says it is: 1 a latitude, 2 a longitude, 0 nothing.
        kind = (h ~ /[NS]/) ? 1 : (h ~ /[EW]/) ? 2 : 0
        if (lab == "A") { if (kind == 2) exit 1; kind = 1 }
        if (lab == "O") { if (kind == 1) exit 1; kind = 2 }
        knd[c] = kind
        val[c] = dms ? sprintf("%.5f", raw + mi / 60 + se / 3600) : raw
        sgn[c] = (neg || h == "S" || h == "W") ? "-" : ""
      }
      if (k <= n) exit 1
      # "104.99W 39.74N", "lon -104.99 lat 39.74": the longitude first.
      if (knd[1] == 2 || knd[2] == 1) {
        if (!(knd[1] == 2 && knd[2] == 1)) exit 1
        tv = val[1]; val[1] = val[2]; val[2] = tv
        tv = sgn[1]; sgn[1] = sgn[2]; sgn[2] = tv
      }
      printf "%s%s %s%s\n", sgn[1], val[1], sgn[2], val[2]
    }'
}

# Decide where the scene's clock and weather come from. Sets
#   LOC_LAT LOC_LON LOC_NAME LOC_SOURCE (picture|omarchy|network|timezone|setting|geocode|fallback)
#   LOC_ELSEWHERE: with auto, a place the network gave that keeps another
#   clock (a VPN, most likely), so the time zone's city was used instead
#   LOC_CLOCK (here|scene): which one was actually used
scene_resolve_location() {
  local clock="${SETTINGS[sceneClock]}" want="${SETTINGS[sceneLocation]}" tz coords hit
  LOC_LAT="" LOC_LON="" LOC_NAME="" LOC_SOURCE="" LOC_CLOCK="$clock" LOC_ELSEWHERE=""

  if [[ $clock == here ]]; then
    if coords=$(scene_parse_coords "$want"); then
      LOC_LAT=${coords% *} LOC_LON=${coords#* } LOC_NAME="${coords% *}, ${coords#* }" LOC_SOURCE=setting
      return 0
    fi
    if [[ -n $want && $want != auto && $want != timezone ]] && ! scene_coords_like "$want" && hit=$(scene_geocode "$want"); then
      LOC_LAT=${hit%% *}; hit=${hit#* }
      LOC_LON=${hit%% *}; LOC_NAME=${hit#* }
      LOC_SOURCE=geocode
      return 0
    fi
    # auto: the place pinned for Omarchy's weather, else where the network
    # is, unless that keeps another clock than this computer's.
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
    # UTC or an unknown zone: there is no "here" to be had without asking.
    # The picture's own place is the honest fallback.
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
  # No coordinates from Bing for this picture: try its title, then give up and
  # use the system zone's city if there is one.
  local title
  title=$(state_get title)
  if [[ -n $title ]] && hit=$(scene_geocode "$(sed -E 's/^.*, ([^,]+, [^,]+)$/\1/' <<<"$title")"); then
    LOC_LAT=${hit%% *}; hit=${hit#* }
    LOC_LON=${hit%% *}; LOC_NAME=${hit#* }
    LOC_SOURCE=geocode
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

# Make sure $SCENE_CACHE/weather.json is a recent forecast for these
# coordinates. Returns 1 only when there is nothing usable at all.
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

  # One attempt per refresh window even when it fails, so being offline does
  # not mean a request every tick.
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
  log "bing-wallpaper: could not reach Open-Meteo; using the last forecast if there is one"
  scene_weather_usable "$key"
}

# A cached forecast for the same place that is not too old to trust.
scene_weather_usable() {
  local file="$SCENE_CACHE/weather.json" fetched
  [[ -s $file && $(cat "$SCENE_CACHE/weather.key" 2>/dev/null) == "$1" ]] || return 1
  fetched=$("$STAT" -c %Y "$file" 2>/dev/null || echo 0)
  (( $(date +%s) - fetched < WEATHER_KEEP_SECONDS ))
}

# The weather for the hour containing EPOCH, as one line:
#   code cover(0-100) precip(mm) snowfall(cm) temp(C) visibility(m) wind(km/h) winddir utcoffset tz feels(C)
# (-999 for a temperature not given)
# The current conditions answer for the current hour; the hourly forecast for
# any other (and for the current one when the cache is older than an hour).
# With KEY ("lat,lon" rounded as scene_weather_refresh keys it), a forecast
# for another place does not answer: after a move, offline, no weather beats
# the old place's.
#   scene_weather_at EPOCH [KEY]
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
             vis: .current.visibility,
             wind: .current.wind_speed_10m, dir: .current.wind_direction_10m}
       elif $i != null
       then {code: .hourly.weather_code[$i], cover: .hourly.cloud_cover[$i], precip: .hourly.precipitation[$i],
             snow: .hourly.snowfall[$i], temp: .hourly.temperature_2m[$i], feels: (.hourly.apparent_temperature // [])[$i],
             vis: .hourly.visibility[$i],
             wind: .hourly.wind_speed_10m[$i], dir: .hourly.wind_direction_10m[$i]}
       else null end) as $w
    | select($w != null and ($w.code | num) != null)
    | [($w.code | num), ($w.cover | num // -1), ($w.precip | num // 0), ($w.snow | num // 0),
       ($w.temp | num // -999), ($w.vis | num // -1), ($w.wind | num // 0), ($w.dir | num // 0),
       ($off | num // 0), (if ($tz | test("^[A-Za-z0-9_+/-]{1,64}$")) then $tz else "-" end), ($w.feels | num // -999)]
    | map(tostring) | join(" ")
  ' "$file" 2>/dev/null | "$HEAD" -1 | grep .
}

# WMO weather interpretation code (as Open-Meteo reports it) -> the classes the
# renderers know, an intensity, and a short label.
#   scene_wmo CODE COVER(0-100, -1 unknown) PRECIP(mm) SNOWFALL(cm) VISIBILITY(m, -1 unknown)
#   -> "class intensity cover(0-1) label..."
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
      else if (code >= 51 && code <= 57) { cls = "rain"; inten = (code == 53) ? 0.25 : ((code == 55 || code == 57) ? 0.3 : 0.2); cv = 0.95; label = code >= 56 ? "Freezing drizzle" : (code == 55 ? "Heavy drizzle" : "Drizzle") }
      else if (code == 61) { cls = "rain"; inten = 0.4;  cv = 1; label = "Light rain" }
      else if (code == 63) { cls = "rain"; inten = 0.6;  cv = 1; label = "Rain" }
      else if (code == 65) { cls = "rain"; inten = 0.85; cv = 1; label = "Heavy rain" }
      else if (code == 66 || code == 67) { cls = "rain"; inten = code == 67 ? 0.8 : 0.5; cv = 1; label = "Freezing rain" }
      else if (code == 71) { cls = "snow"; inten = 0.35; cv = 1; label = "Light snow" }
      else if (code == 73) { cls = "snow"; inten = 0.6;  cv = 1; label = "Snow" }
      else if (code == 75) { cls = "snow"; inten = 0.9;  cv = 1; label = "Heavy snow" }
      else if (code == 77) { cls = "snow"; inten = 0.3;  cv = 1; label = "Snow grains" }
      else if (code == 80) { cls = "rain"; inten = 0.45; cv = 0.85; label = "Showers" }
      else if (code == 81) { cls = "rain"; inten = 0.7;  cv = 0.9;  label = "Heavy showers" }
      else if (code == 82) { cls = "rain"; inten = 0.95; cv = 1;    label = "Violent showers" }
      else if (code == 85) { cls = "snow"; inten = 0.5;  cv = 0.9;  label = "Snow showers" }
      else if (code == 86) { cls = "snow"; inten = 0.85; cv = 1;    label = "Heavy snow showers" }
      else if (code == 95) { cls = "storm"; inten = 0.8; cv = 1; label = "Thunderstorm" }
      else if (code == 97) { cls = "storm"; inten = 0.95; cv = 1; label = "Heavy thunderstorm" }
      else if (code == 96 || code == 99) { cls = "storm"; inten = code == 99 ? 1 : 0.9; cv = 1; label = "Thunderstorm with hail" }
      # The measured cloud cover beats the code default when there is one.
      if (cover >= 0) {
        cv = cover / 100
        if (cls == "clear" && cv >= 0.35) { cls = cv >= 0.85 ? "overcast" : "cloudy"; label = cv >= 0.85 ? "Overcast" : "Partly cloudy" }
        if (cls == "cloudy" && cv >= 0.85) { cls = "overcast"; label = "Overcast" }
        if (cls == "cloudy" && cv < 0.2) { cls = "clear"; label = "Mainly clear" }
      }
      # Under a kilometre of visibility without precipitation is fog,
      # whatever the code says.
      if ((cls == "clear" || cls == "cloudy" || cls == "overcast") && vis >= 0 && vis < 1000) {
        cls = "fog"; inten = vis < 300 ? 0.85 : 0.6; label = "Fog"; if (cv < 0.8) cv = 0.8
      }
      # Measured precipitation sharpens the intensity a little.
      if (cls == "rain" && precip > 0) { p = precip / 8; if (p > 1) p = 1; if (p > inten) inten = (inten + p) / 2 }
      if (cls == "snow" && snow > 0) { p = snow / 3; if (p > 1) p = 1; if (p > inten) inten = (inten + p) / 2 }
      printf "%s %.2f %.2f %s\n", cls, inten, cv, label
    }'
}

# ------------------------------------------------------------------- the sun

# sun_pos LAT LON EPOCH -> "elevation azimuth"
sun_pos() {
  "$AWK" -v mode=pos -v lat="$1" -v lon="$2" -v epoch="$3" -f "$SUN_AWK" |
    "$AWK" -F= '{ v[$1] = $2 } END { print v["elevation"], v["azimuth"] }'
}

# sun_day LAT LON EPOCH TZOFFSET -> sets SUN_NOON SUN_MAX SUN_RISE SUN_SET
# SUN_DAWN SUN_DUSK SUN_POLAR for the local day containing EPOCH.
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

# The anchors keyframes are made for, along the sun's daily path:
#   night  dawn  sunrise  morning  noon  afternoon  sunset  dusk
# scene_anchor ELEVATION MORNING(1/0) MAXELEVATION -> anchor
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

# Nominal elevation of an anchor, for grading a keyframe to the actual hour.
scene_anchor_elevation() {
  "$AWK" -v a="$1" -v mx="$2" 'BEGIN {
    mx += 0
    if (a == "night") v = -15
    else if (a == "dawn" || a == "dusk") v = -5
    else if (a == "sunrise" || a == "sunset") v = 3
    else if (a == "noon") v = mx
    else { v = 0.6 * mx; if (v > 25) v = 25; if (v < 8) v = 8 }
    printf "%.1f\n", v }'
}

# Season at a latitude in a month (1-12): winter spring summer autumn, or
# "dry"/"wet" nowhere -- the tropics get "tropical".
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
