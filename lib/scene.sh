# shellcheck shell=bash
# shellcheck disable=SC2034  # PIC_* and SC_* are shared across scene helpers
#
# scene.sh -- live weather & atmosphere orchestration.
#
# Resolves location, current weather (Open-Meteo) and solar elevation, then
# writes ~/.local/state/bing-wallpaper/scene.json for LivingLayer.qml's GPU
# weather shader. The sharp original Bing photograph stays untouched as
# Omarchy's wallpaper (no ImageMagick sky replacement, no *-live-*.jpg clutter).
#
# If the user has opted into optional AI repainting (`bing-wallpaper ai-key`),
# `scene_ahead` paints one cached keyframe per (phase, weather) pair in the
# background and hands it to LivingLayer.qml, which keeps live weather on top.

SCENE_FILE="$STATE_DIR/scene.json"
SCENE_LOCK="${XDG_RUNTIME_DIR:-/tmp}/bing-wallpaper-scene.lock"
SCENE_AHEAD_LOCK="${XDG_RUNTIME_DIR:-/tmp}/bing-wallpaper-ahead.lock"
SCENE_USAGE="$SCENE_DIR/ai-usage.json"
SCENE_PREVIEW_FILE="$SCENE_DIR/preview"
SCENE_LIVE_GLOB='-live-[0-9][0-9]-[0-9][0-9][0-9][0-9][0-9].jpg'
CURRENT_BACKGROUND_LINKS=(
  "$STATE_HOME/omarchy/current/background"
  "$CONFIG_HOME/omarchy/current/background"
)

scene_enabled() { [[ ${SETTINGS[scene]} == true ]]; }

# ------------------------------------------------------------ the picture

scene_pic_from_state() {
  local state
  state=$(read_state)
  PIC_IMAGE=$("$JQ" -r '.image // ""' <<<"$state")
  PIC_ID=$("$JQ" -r '.imageId // ""' <<<"$state")
  PIC_TITLE=$("$JQ" -r '.title // ""' <<<"$state")
  PIC_COPYRIGHT=$("$JQ" -r '.copyright // ""' <<<"$state")
  PIC_PLACE=$("$JQ" -r '.mapPlace // ""' <<<"$state")
  PIC_DIR=""
  [[ $PIC_ID =~ ^[A-Za-z0-9_.-]{1,120}$ && -s $PIC_IMAGE ]] || return 1
  PIC_DIR="$SCENE_DIR/$PIC_ID"
}

BING_MODEL_MAX_BYTES=1048576
scene_bing_model() {
  local market="$1" day="$2" cache tmp
  mkdir -p "$SCENE_CACHE"
  cache="$SCENE_CACHE/model-$market.json"
  if [[ ! -s $cache ]] || ! "$JQ" -e --arg d "$day" '[.MediaContents[]? | select(.Ssd == $d)] | length > 0' "$cache" >/dev/null 2>&1; then
    if [[ -f $cache.attempt ]] && (( $(now_epoch) - $("$STAT" -c %Y "$cache.attempt" 2>/dev/null || echo 0) < 3600 )); then
      :
    else
      : >"$cache.attempt"
      tmp=$(mktemp "$SCENE_CACHE/model.XXXXXX") || return 1
      if fetch_bounded "$BING_HOST/hp/api/model?mkt=$market" "$tmp" "$BING_MODEL_MAX_BYTES" 20 &&
         "$JQ" -e '(.MediaContents | type) == "array"' "$tmp" >/dev/null 2>&1; then
        "$MV" "$tmp" "$cache"
      else
        rm -f "$tmp"
      fi
    fi
  fi
  [[ -s $cache ]] || return 1
  "$JQ" -c --arg d "$day" '
    def str: if type == "string" then gsub("[[:cntrl:]]"; " ") else "" end;
    [.MediaContents[]? | select(.Ssd == $d)][0] // empty
    | .ImageContent // {} | . as $c
    | ((.MapLink.Url // "") | str) as $map
    | ($map | capture("/(?<lat>-?[0-9]{1,2}\\.[0-9]+),(?<lon>-?[0-9]{1,3}\\.[0-9]+)/") // {}) as $ll
    | ($map | capture("pp=[^;&]*;[^;&]*;(?<place>[^&]*)") // {}) as $pp
    | {lat: ($ll.lat // ""), lon: ($ll.lon // ""),
       mapPlace: (($pp.place // "") | gsub("%20"; " ") | gsub("%2C"; ",") | gsub("[^[:alnum:] ,.()'"'"'-]"; "") | .[:120])}
  ' "$cache" 2>/dev/null
}

scene_ensure_coords() {
  local id="$PIC_ID" market model lat lon
  [[ -n $id && $(state_get storyFor) != "$id" ]] || return 1
  market=$(state_get market)
  [[ -n $market ]] || return 1
  if model=$(scene_bing_model "$market" "${id%%-*}") && [[ -n $model ]]; then
    lat=$("$JQ" -r '.lat' <<<"$model"); lon=$("$JQ" -r '.lon' <<<"$model")
    scene_valid_coords "$lat" "$lon" || { lat=""; lon=""; }
    write_state lat="$lat" lon="$lon" mapPlace="$("$JQ" -r '.mapPlace' <<<"$model")" storyFor="$id"
    return 0
  fi
  return 1
}

# ---------------------------------------------------------------- the hour

scene_utc_offset() {
  local off z
  off=$("$JQ" -r '.utc_offset_seconds // empty' "$SCENE_CACHE/weather.json" 2>/dev/null)
  if [[ $off =~ ^-?[0-9]+$ && $(cat "$SCENE_CACHE/weather.key" 2>/dev/null) == "$(scene_round2 "$LOC_LAT"),$(scene_round2 "$LOC_LON")" ]]; then
    printf '%s' "$off"; return
  fi
  if [[ $LOC_CLOCK == here ]]; then
    z=$(date +%z)
    printf '%s' "$(( ${z:0:1}1 * (10#${z:1:2} * 3600 + 10#${z:3:2} * 60) ))"
    return
  fi
  "$AWK" -v lon="$LOC_LON" 'BEGIN { printf "%d", int((lon + (lon < 0 ? -7.5 : 7.5)) / 15) * 3600 }'
}

scene_compute() {
  local at="$1" w code cover precip snow temp vis wind dir feels
  SC_OFFSET=$(scene_utc_offset)
  read -r SC_ELEV SC_AZ < <(sun_pos "$LOC_LAT" "$LOC_LON" "$at")
  sun_day "$LOC_LAT" "$LOC_LON" "$at" "$SC_OFFSET" || return 1
  SC_MORNING=0
  "$AWK" -v a="$at" -v n="$SUN_NOON" 'BEGIN { exit !(a < n) }' && SC_MORNING=1
  SC_ANCHOR=$(scene_anchor "$SC_ELEV" "$SC_MORNING" "$SUN_MAX")

  SC_WX=0 SC_CLASS=clear SC_INTEN=0 SC_COVER=0.15 SC_LABEL="" SC_TEMP="" SC_FEELS="" SC_WIND=0 SC_WINDDIR=0
  if w=$(scene_weather_at "$at" "$(scene_round2 "$LOC_LAT"),$(scene_round2 "$LOC_LON")"); then
    read -r code cover precip snow temp vis wind dir _ _ feels _ <<<"$w"
    read -r SC_CLASS SC_INTEN SC_COVER SC_LABEL <<<"$(scene_wmo "$code" "$cover" "$precip" "$snow" "$vis")"
    SC_WX=1 SC_TEMP=$temp SC_WIND=$wind SC_WINDDIR=$dir
    [[ $feels != -999 ]] && SC_FEELS=$feels
  fi
}

# Apply an optional preview override (rain|storm|snow|fog|overcast|clear|night|sunset).
scene_apply_preview() {
  local mode="$1"
  [[ -n $mode ]] || return 0
  SC_WX=1
  case "$mode" in
    rain)     SC_CLASS=rain;     SC_INTEN=0.72; SC_COVER=0.95; SC_LABEL="Rain (preview)";         SC_WIND=16; SC_WINDDIR=250 ;;
    storm)    SC_CLASS=storm;    SC_INTEN=0.90; SC_COVER=1.00; SC_LABEL="Thunderstorm (preview)"; SC_WIND=30; SC_WINDDIR=240 ;;
    snow)     SC_CLASS=snow;     SC_INTEN=0.75; SC_COVER=0.90; SC_LABEL="Snow (preview)";         SC_WIND=12; SC_WINDDIR=260 ;;
    fog)      SC_CLASS=fog;      SC_INTEN=0.75; SC_COVER=0.85; SC_LABEL="Fog (preview)";          SC_WIND=6;  SC_WINDDIR=220 ;;
    overcast) SC_CLASS=overcast; SC_INTEN=0.00; SC_COVER=1.00; SC_LABEL="Overcast (preview)";     SC_WIND=10; SC_WINDDIR=220 ;;
    clear)    SC_CLASS=clear;    SC_INTEN=0.00; SC_COVER=0.05; SC_LABEL="Clear (preview)";        SC_ELEV=35; SC_ANCHOR=noon ;;
    sunset)   SC_CLASS=clear;    SC_INTEN=0.00; SC_COVER=0.15; SC_LABEL="Clear (preview)";        SC_ELEV=2.0; SC_MORNING=0; SC_ANCHOR=sunset ;;
    night)    SC_CLASS=clear;    SC_INTEN=0.00; SC_COVER=0.05; SC_LABEL="Clear (preview)";        SC_ELEV=-30; SC_MORNING=0; SC_ANCHOR=night ;;
  esac
}

# Remove any leftover *-live-*.jpg files from earlier versions and restore the
# crisp original picture if Omarchy was still pointing at one.
scene_cleanup_legacy_live() {
  local link cur old
  for link in "${CURRENT_BACKGROUND_LINKS[@]}"; do
    [[ -e $link || -L $link ]] && { cur=$(readlink -f "$link"); break; }
  done
  if [[ -n ${cur:-} && $cur == *$SCENE_LIVE_GLOB && -n ${PIC_IMAGE:-} && -s $PIC_IMAGE ]]; then
    omarchy-theme-bg-set "$PIC_IMAGE" >/dev/null 2>&1 || true
  fi
  for old in "$BACKGROUNDS_DIR"/*$SCENE_LIVE_GLOB; do
    [[ -f $old ]] && rm -f -- "$old"
  done
  [[ -n $(state_get sceneImage) ]] && write_state sceneImage=""
}

# ------------------------------------------------------- optional AI quota

scene_ai_today() { ( unset TZ; date -d "@$(now_epoch)" +%F ); }
scene_ai_on() { (( ${SETTINGS[aiDailyLimit]:-0} > 0 )); }

scene_ai_usage() {
  local today
  today=$(scene_ai_today)
  if [[ ! -s $SCENE_USAGE ]]; then
    printf '{"date":"%s","images":0,"lastError":""}\n' "$today"
    return 0
  fi
  "$JQ" -ce --arg d "$today" '
    if type == "object" and .date == $d and ((.images // 0) | type) == "number" then .
    else {date: $d, images: 0, lastError: ""} end' "$SCENE_USAGE" 2>/dev/null ||
    printf '{"date":"%s","images":0,"lastError":""}\n' "$today"
}

scene_ai_save() {
  local tmp
  mkdir -p "$SCENE_DIR" || return 1
  tmp=$(mktemp "$SCENE_DIR/usage.XXXXXX") || return 1
  printf '%s\n' "$1" >"$tmp" && "$MV" -f "$tmp" "$SCENE_USAGE" || { rm -f "$tmp"; return 1; }
}

scene_ai_has_budget() {
  scene_ai_on || return 1
  local used
  used=$(scene_ai_usage | "$JQ" -r '.images // 0')
  (( used < SETTINGS[aiDailyLimit] ))
}

scene_ai_provider() {
  local p
  scene_ai_on || return 0
  p=$(ai_image_provider "${SETTINGS[aiProvider]}")
  [[ -n $p ]] || return 0
  scene_ai_has_budget || return 0
  printf '%s' "$p"
}

scene_ai_state_json() {
  local provider="$1" painter used limit err has_key=false
  painter=$(ai_image_provider "${SETTINGS[aiProvider]}")
  { ai_has_key gemini || ai_has_key openai; } && has_key=true
  used=$(scene_ai_usage | "$JQ" -r '.images // 0')
  err=$(scene_ai_usage | "$JQ" -r '.lastError // ""')
  limit=${SETTINGS[aiDailyLimit]:-0}
  "$JQ" -nc --arg provider "$provider" --arg painter "$painter" --argjson hasKey "$has_key" \
    --argjson enabled "$( (( limit > 0 )) && echo true || echo false )" \
    --argjson used "$used" --argjson limit "$limit" --arg lastError "$err" \
    '{enabled: $enabled, hasKey: $hasKey, provider: $provider, painter: $painter,
      imagesToday: $used, limit: $limit, lastError: $lastError}'
}

# ------------------------------------------------------------- scene.json

scene_write_disabled() {
  local tmp
  mkdir -p "$STATE_DIR"
  tmp=$(mktemp "$STATE_DIR/scene.XXXXXX") || return 1
  "$JQ" -n --arg why "$1" '{version: 2, enabled: false, reason: $why, updatedAt: (now | floor)}' >"$tmp" && "$MV" "$tmp" "$SCENE_FILE"
}

scene_write_json() {
  local frame="$1" engine="$2" at="$3" preview="$4" ai_state="$5" want_ahead="$6" tmp
  scene_is_number "$SC_ELEV" || SC_ELEV=0
  scene_is_number "$SC_AZ" || SC_AZ=0
  scene_is_number "$SC_COVER" || SC_COVER=0
  scene_is_number "$SC_INTEN" || SC_INTEN=0
  [[ $SC_OFFSET =~ ^-?[0-9]+$ ]] || SC_OFFSET=0
  local units="${SETTINGS[units]}" bg_real
  [[ $units == auto ]] && { [[ ${SETTINGS[market]} == en-US ]] && units=imperial || units=metric; }
  bg_real=$(readlink -f -- "$PIC_IMAGE" 2>/dev/null || printf '%s' "$PIC_IMAGE")
  local rev="${engine}_${SC_ANCHOR}_${SC_CLASS}_${preview}"
  mkdir -p "$STATE_DIR"
  tmp=$(mktemp "$STATE_DIR/scene.XXXXXX") || return 1
  "$JQ" -n \
    --arg imageId "$PIC_ID" --arg frame "$frame" --arg bg "$bg_real" --arg original "$PIC_IMAGE" \
    --arg engine "$engine" --arg rev "$rev" --arg preview "$preview" \
    --arg clock "$LOC_CLOCK" --arg place "$LOC_NAME" --arg source "$LOC_SOURCE" --arg elsewhere "$LOC_ELSEWHERE" \
    --arg anchor "$SC_ANCHOR" --arg sky "$SC_CLASS" --arg label "$SC_LABEL" \
    --argjson at "$at" --argjson elev "$SC_ELEV" --argjson az "$SC_AZ" --argjson morning "$SC_MORNING" \
    --argjson cover "$SC_COVER" --argjson inten "$SC_INTEN" --arg temp "$SC_TEMP" --arg feels "$SC_FEELS" \
    --arg wind "$SC_WIND" --arg winddir "$SC_WINDDIR" --argjson wx "$SC_WX" --argjson offset "$SC_OFFSET" \
    --arg rise "$SUN_RISE" --arg set "$SUN_SET" --arg units "$units" \
    --argjson ai "$ai_state" --argjson ahead "$want_ahead" '
    def num: tonumber? // null;
    {
      version: 2, enabled: true,
      imageId: $imageId, frame: $frame, background: $bg, original: $original,
      engine: $engine, revision: $rev, preview: $preview,
      at: $at, updatedAt: (now | floor),
      clock: $clock, place: $place, placeSource: $source, placeElsewhere: $elsewhere, utcOffset: $offset,
      sun: {elevation: $elev, azimuth: $az, morning: ($morning == 1), phase: $anchor,
            sunrise: ($rise | num), sunset: ($set | num)},
      weather: (if $wx == 1 then {sky: $sky, label: $label, cover: $cover, intensity: $inten,
                  temperature: ($temp | num), feelsLike: ($feels | num),
                  wind: ($wind | num), windDirection: ($winddir | num),
                  source: "Open-Meteo.com"} else null end),
      layer: {
        rain: (if $sky == "rain" then $inten elif $sky == "storm" then ([$inten, 0.8] | max) else 0 end),
        snow: (if $sky == "snow" then $inten else 0 end),
        fog: (if $sky == "fog" then ([0.45 + 0.45 * $inten, 0.85] | min) else 0 end),
        lightning: ($sky == "storm"),
        heat: (($feels | num) as $f
               | if $f != null and $elev > 3 and ($sky == "clear" or $sky == "cloudy")
                 then ([[($f - 34) / 8, 1] | min, 0] | max) else 0 end),
        stars: (if $elev < -10 and $cover < 0.45 then (1 - $cover * 2) else 0 end),
        wind: (($wind | num // 0) as $w | ($winddir | num // 0) as $d
               | ([[$w / 40, 1] | min, 0] | max) * (if (($d + 360) % 360) < 180 then -1 else 1 end)),
        units: $units
      },
      ai: $ai, wantsAhead: $ahead
    }' >"$tmp" && "$MV" "$tmp" "$SCENE_FILE"
}

scene_prune() {
  local dir
  for dir in "$SCENE_DIR"/*/; do
    dir=${dir%/}
    [[ -d $dir && $dir != "$PIC_DIR" && ${dir##*/} != cache ]] || continue
    [[ $(find "$dir" -maxdepth 0 -mmin +2880 2>/dev/null) ]] && rm -rf -- "${dir:?}"
  done
}

# ------------------------------------------------------------------- sync

# shellcheck disable=SC2120  # options come from bin/bing-wallpaper
scene_sync() {
  local at preview="" frame engine provider key want_ahead=false
  at=$(now_epoch)
  while (( $# )); do
    case "$1" in
      --at) at="$2"; shift ;;
      --preview) preview="$2"; shift ;;
      --no-apply|--own) ;;
    esac
    shift
  done

  if ! scene_enabled; then
    scene_pic_from_state && scene_cleanup_legacy_live
    scene_write_disabled "off"
    return 0
  fi

  scene_pic_from_state || return 0
  exec 7>"$SCENE_LOCK"
  flock -w 30 7 || return 0

  scene_cleanup_legacy_live
  scene_ensure_coords || true
  scene_resolve_location || { scene_write_disabled "no-location"; flock -u 7; return 0; }
  scene_weather_refresh "$LOC_LAT" "$LOC_LON" || true
  scene_compute "$at" || { flock -u 7; return 0; }

  # Persistent preview override (cleared with `bing-wallpaper preview off`).
  if [[ -z $preview && -s $SCENE_PREVIEW_FILE ]]; then
    preview=$(cat "$SCENE_PREVIEW_FILE" 2>/dev/null)
  fi
  [[ $preview =~ ^(rain|storm|snow|fog|overcast|clear|sunset|night)$ ]] || preview=""
  [[ -n $preview ]] && scene_apply_preview "$preview"

  frame="$PIC_IMAGE"
  engine="shader"
  key="$PIC_DIR/key-$SC_ANCHOR-$SC_CLASS.jpg"
  provider=$(scene_ai_provider)
  if [[ -z $preview && -s $key ]] && scene_ai_on && [[ ${SETTINGS[aiProvider]} != off ]]; then
    frame="$key"
    engine="ai"
  elif [[ -z $preview && -n $provider && ! -e $PIC_DIR/key-$SC_ANCHOR-$SC_CLASS.failed ]]; then
    want_ahead=true
  fi

  scene_write_json "$frame" "$engine" "$at" "$preview" "$(scene_ai_state_json "$provider")" "$want_ahead"
  scene_prune
  flock -u 7
  return 0
}

# Optional background AI repaint for the current (phase, weather) pair.
scene_ahead() {
  local provider model key prompt season month usage
  scene_enabled || return 0
  scene_pic_from_state || return 0
  exec 6>"$SCENE_AHEAD_LOCK"
  flock -n 6 || return 0
  ai_sweep_tmp

  load_settings
  provider=$(scene_ai_provider)
  [[ -n $provider ]] || return 0
  scene_resolve_location || return 0
  scene_weather_refresh "$LOC_LAT" "$LOC_LON" || true
  scene_compute "$(now_epoch)" || return 0

  mkdir -p "$PIC_DIR"
  key="$PIC_DIR/key-$SC_ANCHOR-$SC_CLASS.jpg"
  [[ -s $key || -e $PIC_DIR/key-$SC_ANCHOR-$SC_CLASS.failed ]] && return 0

  model=$(ai_model_for "$provider" "${SETTINGS[aiModel]}")
  month=$(date +%-m)
  season=$(scene_season "$LOC_LAT" "$month")
  prompt=$(mktemp "$PIC_DIR/prompt.XXXXXX") || return 1
  ai_prompt "$SC_ANCHOR" "$SC_CLASS" "$season" "$PIC_TITLE" "${PIC_PLACE:-$PIC_COPYRIGHT}" "$prompt" || { rm -f "$prompt"; return 1; }

  log "bing-wallpaper: AI repainting $SC_ANCHOR / $SC_CLASS with $provider ($model)"
  usage=$(scene_ai_usage)
  if ai_relight "$provider" "$model" "$PIC_IMAGE" "$prompt" "$key.new.jpg" 2560; then
    "$MV" -f "$key.new.jpg" "$key"
    usage=$("$JQ" -c '.images = ((.images // 0) + 1) | .lastError = ""' <<<"$usage")
    scene_ai_save "$usage"
  else
    rm -f "$key.new.jpg"
    [[ $AI_FAIL_KIND == blocked ]] && : >"$PIC_DIR/key-$SC_ANCHOR-$SC_CLASS.failed"
    usage=$("$JQ" -c --arg e "${AI_ERROR:-request failed}" '.lastError = $e' <<<"$usage")
    scene_ai_save "$usage"
    log "bing-wallpaper: $provider: ${AI_ERROR:-failed}"
  fi
  rm -f "$prompt"
  load_settings
  scene_sync
}
