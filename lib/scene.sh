# shellcheck shell=bash
# shellcheck disable=SC2034  # PIC_* and SC_* are shared with the other scene files
#
# scene.sh -- the living scene: today's picture as it would look right now.
# Sourced by bin/bing-wallpaper after scene-data.sh, relight.sh and ai.sh.
#
# Every hour (and on every fetch) scene_sync works out where "now" is -- the
# sun's height and side of the sky, the weather -- for either the user's place
# (sceneClock=here, the default) or the picture's own (sceneClock=scene), and
# puts a frame for that hour on the desktop:
#
#   * an AI keyframe for this part of the day and this sky, fine-graded to the
#     exact hour, when one exists (lib/ai.sh makes them, ahead of time);
#   * otherwise the local engine's relight of the original (lib/relight.sh).
#
# It writes scene.json for the living layer and the panel. Frames go to
# $SCENE_DIR/<imageId>/; the one on screen is linked into the theme's
# backgrounds folder so Omarchy, its lock screen and its picker all see it.
#
# AI work never happens inside a fetch: it runs as `bing-wallpaper scene
# --ahead`, a separate, lower-priority job the service starts after a fetch
# when scene.json asks for it, so a slow image model never holds up switching
# pictures or the theme.

SCENE_FILE="$STATE_DIR/scene.json"
SCENE_LOCK="${XDG_RUNTIME_DIR:-/tmp}/bing-wallpaper-scene.lock"
SCENE_AHEAD_LOCK="${XDG_RUNTIME_DIR:-/tmp}/bing-wallpaper-ahead.lock"
SCENE_USAGE="$SCENE_DIR/ai-usage.json"
# The tail of a frame's name in the backgrounds folder (see scene_set_background),
# as a glob: use it unquoted.
SCENE_LIVE_GLOB='-live-[0-9][0-9]-[0-9][0-9][0-9][0-9][0-9].jpg'
SCENE_KEEP_FRAMES=30             # a day and a bit of hourly frames
SCENE_AHEAD_SECONDS=400          # stop starting AI work after this long
SCENE_AHEAD_CUTOFF=540           # and cut every AI request off here (the shell kills at 600)
CURRENT_BACKGROUND_LINKS=(
  "$STATE_HOME/omarchy/current/background"
  "$CONFIG_HOME/omarchy/current/background"
)

scene_enabled() { [[ ${SETTINGS[scene]} == true ]]; }

# ------------------------------------------------------------ the picture

# Today's picture as the scene sees it. Sets PIC_IMAGE PIC_ID PIC_TITLE
# PIC_COPYRIGHT PIC_HEADLINE PIC_DESC PIC_LAT PIC_LON PIC_PLACE PIC_DIR.
scene_pic_from_state() {
  local state
  state=$(read_state)
  PIC_IMAGE=$("$JQ" -r '.image // ""' <<<"$state")
  PIC_ID=$("$JQ" -r '.imageId // ""' <<<"$state")
  PIC_TITLE=$("$JQ" -r '.title // ""' <<<"$state")
  PIC_COPYRIGHT=$("$JQ" -r '.copyright // ""' <<<"$state")
  PIC_HEADLINE=$("$JQ" -r '.headline // ""' <<<"$state")
  PIC_DESC=$("$JQ" -r '.description // ""' <<<"$state")
  PIC_LAT=$("$JQ" -r '.lat // ""' <<<"$state")
  PIC_LON=$("$JQ" -r '.lon // ""' <<<"$state")
  PIC_PLACE=$("$JQ" -r '.mapPlace // ""' <<<"$state")
  scene_pic_dir
}

scene_pic_dir() {
  PIC_DIR=""
  [[ $PIC_ID =~ ^[A-Za-z0-9_.-]{1,120}$ && -s $PIC_IMAGE ]] || return 1
  PIC_DIR="$SCENE_DIR/$PIC_ID"
}

# Bing's homepage model carries what the archive API does not: the headline,
# the story, and the picture's coordinates (in its map link). One request per
# market per day, capped like every other read.
BING_MODEL_MAX_BYTES=1048576
scene_bing_model() {
  local market="$1" day="$2" cache tmp
  mkdir -p "$SCENE_CACHE"
  cache="$SCENE_CACHE/model-$market.json"
  if [[ ! -s $cache ]] || ! "$JQ" -e --arg d "$day" '[.MediaContents[]? | select(.Ssd == $d)] | length > 0' "$cache" >/dev/null 2>&1; then
    # Once an hour at most when today's entry is missing.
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
  # headline, description, lat, lon, place -- as one compact object.
  "$JQ" -c --arg d "$day" '
    def str: if type == "string" then gsub("[[:cntrl:]]"; " ") else "" end;
    [.MediaContents[]? | select(.Ssd == $d)][0] // empty
    | .ImageContent // {} | . as $c
    | ((.MapLink.Url // "") | str) as $map
    | ($map | capture("/(?<lat>-?[0-9]{1,2}\\.[0-9]+),(?<lon>-?[0-9]{1,3}\\.[0-9]+)/") // {}) as $ll
    | ($map | capture("pp=[^;&]*;[^;&]*;(?<place>[^&]*)") // {}) as $pp
    | {headline: ($c.Headline | str | .[:300]), description: ($c.Description | str | .[:3000]),
       lat: ($ll.lat // ""), lon: ($ll.lon // ""),
       mapPlace: (($pp.place // "") | gsub("%20"; " ") | gsub("%2C"; ",") | gsub("[^[:alnum:] ,.()'"'"'-]"; "") | .[:120])}
  ' "$cache" 2>/dev/null
}

# Fill the scene fields of state.json for the picture on screen. Fails when
# Bing has no entry for that day (yet).
scene_update_story() {
  local market="$1" startdate="$2" model lat lon
  model=$(scene_bing_model "$market" "$startdate") || return 1
  [[ -n $model ]] || return 1
  lat=$("$JQ" -r '.lat' <<<"$model"); lon=$("$JQ" -r '.lon' <<<"$model")
  scene_valid_coords "$lat" "$lon" || { lat=""; lon=""; }
  write_state headline="$("$JQ" -r '.headline' <<<"$model")" description="$("$JQ" -r '.description' <<<"$model")" \
    lat="$lat" lon="$lon" mapPlace="$("$JQ" -r '.mapPlace' <<<"$model")"
}

# Make sure the story in state.json is the picture's own, however the scene
# was reached (a new picture, the scene switched on later, a setting). The
# last picture's headline and coordinates are cleared at once, so they can
# never place or caption this one; Bing's entry fills them when it appears
# (scene_bing_model asks once an hour at most). A picture older than
# everything Bing's homepage still carries (a week) is settled without one.
# Succeeds when state changed.
scene_ensure_story() {
  local id="$PIC_ID" market changed=1
  [[ -n $id && $(state_get storyFor) != "$id" ]] || return 1
  if [[ $(state_get storyCleared) != "$id" ]]; then
    write_state headline="" description="" lat="" lon="" mapPlace="" storyFor="" \
      storyCleared="$id" storyClearedAt="$(now_epoch)"
    changed=0
  fi
  market=$(state_get market)
  [[ -n $market ]] || return "$changed"
  # A cached model that already starts after the picture's day settles it
  # without asking Bing.
  if scene_story_gone "$market" "${id%%-*}" || scene_update_story "$market" "${id%%-*}"; then
    write_state storyFor="$id"
    changed=0
  fi
  return "$changed"
}

# Whether Bing's homepage can no longer describe DAY: the cached model (a
# week of entries) starts after it, and a newer copy would only move on.
scene_story_gone() {
  local cache="$SCENE_CACHE/model-$1.json"
  [[ -s $cache ]] &&
    "$JQ" -e --arg d "$2" '[.MediaContents[]? | .Ssd | strings] | length > 0 and min > $d' "$cache" >/dev/null 2>&1
}

# The story is settled once Bing gave it (or can no longer), or three hours
# after the picture arrived without one: the scene bible waits for it, since
# it is written once, but a picture Bing's homepage never describes still
# gets one.
SCENE_STORY_WAIT_SECONDS=10800
scene_story_settled() {
  local at
  [[ $(state_get storyFor) == "$PIC_ID" ]] && return 0
  [[ $(state_get storyCleared) == "$PIC_ID" ]] || return 1
  at=$(state_get storyClearedAt)
  [[ $at =~ ^[0-9]{1,12}$ ]] || return 0
  (( $(now_epoch) - at >= SCENE_STORY_WAIT_SECONDS ))
}

# ---------------------------------------------------------------- the hour

# Local UTC offset for the place, in seconds: Open-Meteo's when we have it,
# the system's for "here", else the longitude's.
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

# Everything about one instant at the scene's place. Sets
#   SC_ELEV SC_AZ SC_MORNING SC_ANCHOR SC_ANCHOR_ELEV SC_OFFSET
#   SC_CLASS SC_INTEN SC_COVER SC_LABEL SC_TEMP SC_FEELS SC_WIND SC_WINDDIR SC_CODE SC_WX (1 when weather is real)
#   SUN_* (see sun_day)
scene_compute() {
  local at="$1" w code cover precip snow temp vis wind dir feels
  SC_OFFSET=$(scene_utc_offset)
  read -r SC_ELEV SC_AZ < <(sun_pos "$LOC_LAT" "$LOC_LON" "$at")
  sun_day "$LOC_LAT" "$LOC_LON" "$at" "$SC_OFFSET" || return 1
  SC_MORNING=0
  "$AWK" -v a="$at" -v n="$SUN_NOON" 'BEGIN { exit !(a < n) }' && SC_MORNING=1
  SC_ANCHOR=$(scene_anchor "$SC_ELEV" "$SC_MORNING" "$SUN_MAX")
  SC_ANCHOR_ELEV=$(scene_anchor_elevation "$SC_ANCHOR" "$SUN_MAX")

  SC_WX=0 SC_CLASS=clear SC_INTEN=0 SC_COVER=0.15 SC_LABEL="" SC_TEMP="" SC_FEELS="" SC_WIND=0 SC_WINDDIR=0 SC_CODE=""
  if w=$(scene_weather_at "$at" "$(scene_round2 "$LOC_LAT"),$(scene_round2 "$LOC_LON")"); then
    read -r code cover precip snow temp vis wind dir _ _ feels _ <<<"$w"
    read -r SC_CLASS SC_INTEN SC_COVER SC_LABEL <<<"$(scene_wmo "$code" "$cover" "$precip" "$snow" "$vis")"
    SC_WX=1 SC_CODE=$code SC_TEMP=$temp SC_WIND=$wind SC_WINDDIR=$dir
    if [[ $feels != -999 ]]; then SC_FEELS=$feels; fi
  fi
}

# --------------------------------------------------------------- the frame

scene_hour_key() { date -u -d "@$1" +%Y%m%d%H; }

# Which photograph phase the original shows: the bible's verdict, else a guess
# from Bing's words and the picture's brightness.
scene_shot() {
  local shot lum
  shot=$("$JQ" -r '.shotPhase // empty' "$PIC_DIR/bible.json" 2>/dev/null)
  if [[ ! $shot =~ ^(night|dusk|golden|day)$ ]]; then
    lum=$("$AWK" -F= '$1 == "meanLum" { print $2 }' "$PIC_DIR/analysis.env" 2>/dev/null)
    shot=$(relight_shot_phase "$PIC_TITLE" "$PIC_HEADLINE" "$PIC_DESC" "${lum:-0.5}")
  fi
  printf '%s' "$shot"
}

# A precipitation class the living layer animates gets a frame without baked
# streaks or flakes.
scene_layer_animates() {
  [[ ${SETTINGS[sceneLayer]} == true ]] && [[ $1 =~ ^(rain|snow|storm)$ ]]
}

scene_render_width() {
  local w
  w=$("$AWK" -F= '$1 == "width" { print $2 }' "$PIC_DIR/analysis.env" 2>/dev/null)
  [[ $w =~ ^[0-9]+$ ]] || w=3840
  (( w > 3840 )) && w=3840
  printf '%s' "$w"
}

# Render (or reuse) the frame for the hour containing AT. Sets SCENE_FRAME,
# SCENE_ENGINE (ai|local), SCENE_SIG and the SC_* values of scene_compute --
# call it directly, not in $(...), or those are lost with the subshell.
scene_frame_for() {
  local at="$1" mid hk frame key sig shot clean="" width seed
  SCENE_FRAME=""
  mid=$(( at / 3600 * 3600 + 1800 ))
  scene_compute "$mid" || return 1
  hk=$(scene_hour_key "$mid")
  frame="$PIC_DIR/frame-$hk.jpg"
  key="$PIC_DIR/key-$SC_ANCHOR-$SC_CLASS.jpg"
  scene_layer_animates "$SC_CLASS" && clean=clean
  if [[ -s $key ]]; then
    SCENE_ENGINE=ai
    sig="ai $SC_ANCHOR $SC_CLASS $("$STAT" -c %Y "$key")"
  else
    SCENE_ENGINE=local
    sig="local $SC_ANCHOR $SC_CLASS $("$AWK" -v e="$SC_ELEV" -v c="$SC_COVER" -v i="$SC_INTEN" 'BEGIN { printf "%.1f %.2f %.2f", e, c, i }') $clean"
  fi
  SCENE_SIG=$sig
  if [[ -s $frame && $(cat "$frame.sig" 2>/dev/null) == "$sig" ]]; then
    SCENE_FRAME=$frame; return 0
  fi
  width=$(scene_render_width)
  if [[ $SCENE_ENGINE == ai ]]; then
    relight_finegrade "$key" "$SC_ELEV" "$SC_ANCHOR_ELEV" "$SC_MORNING" "$frame" || return 1
  else
    shot=$(scene_shot)
    seed=$(( 10#${hk:6:4} % 997 + 11 ))
    relight_render "$PIC_IMAGE" "$PIC_DIR" "$SC_ELEV" "$SC_MORNING" "$SC_CLASS" "$SC_COVER" "$SC_INTEN" \
      "$shot" "$seed" "$frame" "$width" "$clean" || return 1
  fi
  printf '%s' "$sig" >"$frame.sig"
  mkdir -p "$PIC_DIR/thumbs"
  relight_thumb "$frame" "$PIC_DIR/thumbs/frame-$hk.jpg" || true
  SCENE_FRAME=$frame
}

# --------------------------------------------------------- the background

# The file Omarchy draws now, resolved.
scene_current_background() {
  local link
  for link in "${CURRENT_BACKGROUND_LINKS[@]}"; do
    [[ -e $link || -L $link ]] && { readlink -f "$link"; return 0; }
  done
  return 1
}

# Ours means a picture of this plugin's: one in the Bing theme's folder.
# Ours to change: a living-scene frame, or today's picture as the plugin set
# it. An older Bing picture the user went back to (omarchy theme bg next) is
# their choice and stays. Paths are compared resolved, so a symlinked config
# folder (stow, a linked $HOME) still matches.
scene_background_is_ours() {
  local cur dir
  cur=$(scene_current_background) || return 0   # nothing set yet: ours to set
  dir=$(readlink -f -- "$SCENE_DIR" 2>/dev/null) && [[ -n $dir && $cur == "$dir"/* ]] && return 0
  dir=$(readlink -f -- "$BACKGROUNDS_DIR" 2>/dev/null) && [[ -n $dir && $cur == "$dir"/*$SCENE_LIVE_GLOB ]] && return 0
  [[ -n $PIC_IMAGE && $cur == "$(readlink -f -- "$PIC_IMAGE" 2>/dev/null)" ]]
}

# Put a frame on the desktop under its own name in the theme's folder,
# "<picture>-live-HH-NNNNN.jpg": the UTC hour, then five digits of the frame's
# signature, so a frame redrawn within the hour (the weather turned) gets a
# new path. Omarchy's renderer and lock screen key images by path and would
# not notice new pixels under an old one. The previous copy is removed.
# Prints the path set.
scene_set_background() {
  local frame="$1" hk="$2" live old rev
  rev=$(cksum <<<"${SCENE_SIG:-$frame}" 2>/dev/null)
  printf -v rev '%05d' "$(( ${rev%% *} % 100000 ))"
  live="$BACKGROUNDS_DIR/${PIC_IMAGE##*/}"
  live="${live%.jpg}-live-${hk:8:2}-$rev.jpg"
  if [[ ! $frame -ef $live ]] && ! cmp -s "$frame" "$live" 2>/dev/null; then
    ln -f "$frame" "$live.part" 2>/dev/null || cp -f "$frame" "$live.part" || return 1
    "$MV" -f "$live.part" "$live" || return 1
  fi
  if [[ $(scene_current_background) != "$(readlink -f -- "$live")" ]]; then
    omarchy-theme-bg-set "$live" >/dev/null 2>&1 || return 1
  fi
  for old in "$BACKGROUNDS_DIR"/*$SCENE_LIVE_GLOB; do
    [[ -f $old && $old != "$live" ]] && rm -f -- "$old"
  done
  printf '%s' "$live"
}

# Hand the desktop back to the original picture (scene turned off). A frame
# still on screen (the original is gone, or would not go up) stays until the
# desktop has something else to show.
scene_restore_background() {
  local old cur
  cur=$(scene_current_background)
  if [[ $cur == *$SCENE_LIVE_GLOB && $cur == "$(readlink -f -- "$BACKGROUNDS_DIR")"/* && -s $PIC_IMAGE ]] &&
     omarchy-theme-bg-set "$PIC_IMAGE" >/dev/null 2>&1; then
    cur=""
  fi
  for old in "$BACKGROUNDS_DIR"/*$SCENE_LIVE_GLOB; do
    [[ -f $old && $(readlink -f -- "$old") != "$cur" ]] && rm -f -- "$old"
  done
  write_state sceneImage=""
}

# ------------------------------------------------------------ AI bookkeeping

# The day's AI allowance. aiDailyLimit (AI paintings a day in the panel) is
# the most image generations the scene may ask for in a day, a painting the
# critic sends back included; Claude stays within the same number plus two (a
# check per painting, two tries a day at a scene bible); 0 sends nothing to
# any AI service. Every request takes its share before it is sent, under a
# lock, and gets it back only when the request cost nothing (AI_SPENT=0:
# offline, the upload was cut off, or the provider was busy or failed itself,
# after retries). The day is this computer's own: counts start again at its
# midnight, whatever TZ the caller has (Exec.qml passes none).
#
# ai-usage.json: {date, images, claude, bible, paused-<p>, retry-<p>, lastError}
# ("claude" includes the bible tries). Every write goes through
# scene_ai_update; reads are lock-free.
SCENE_USAGE_LOCK="$SCENE_DIR/ai-usage.lock"
SCENE_USAGE_LOCK_WAIT=10
SCENE_AI_BIBLE_TRIES=2

scene_ai_today() { ( unset TZ; date -d "@$(now_epoch)" +%F ); }
scene_ai_on() { (( ${SETTINGS[aiDailyLimit]:-0} > 0 )); }

# Today's caps as JSON: {"images":L,"claude":L+2,"bible":2}, all 0 when off.
scene_ai_caps() {
  local n=${SETTINGS[aiDailyLimit]:-0} b=$SCENE_AI_BIBLE_TRIES
  (( n > 0 )) || b=0
  printf '{"images":%d,"claude":%d,"bible":%d}' "$n" "$(( n > 0 ? n + b : 0 ))" "$b"
}

# Today's record. Another day's is a fresh one, except a record dated
# tomorrow (the clock was set back): that day's use stands. A record that
# cannot be read fails closed: written today, it reads as used up (and says
# why); written before today, it reads as a fresh day.
scene_ai_usage() {
  local today
  today=$(scene_ai_today)
  if [[ ! -e $SCENE_USAGE ]]; then
    printf '{"date":"%s","images":0,"claude":0,"bible":0}\n' "$today"
    return 0
  fi
  "$JQ" -ce --arg d "$today" '
    (($d + "T12:00:00Z") | fromdateiso8601 + 86400 | strftime("%Y-%m-%d")) as $next
    | if type != "object" or any(.images, .claude, .bible; . != null and type != "number") then error("unreadable")
      elif .date == $d or .date == $next then .
      else {date: $d, images: 0, claude: 0, bible: 0} end' "$SCENE_USAGE" 2>/dev/null && return 0
  if [[ $( unset TZ; date -r "$SCENE_USAGE" +%F 2>/dev/null ) < "$today" ]]; then
    printf '{"date":"%s","images":0,"claude":0,"bible":0}\n' "$today"
    return 0
  fi
  printf '{"date":"%s","images":48,"claude":50,"bible":2,"unreadable":true,"lastError":"AI use today could not be read, so AI waits until tomorrow"}\n' "$today"
}

# Apply a jq FILTER (with its jq ARGS) to today's record, under the lock. A
# filter that yields false or null changes nothing and fails, as does a lock
# not had within SCENE_USAGE_LOCK_WAIT seconds or a write that fails.
#   scene_ai_update FILTER [ARGS...]
scene_ai_update() {
  local filter="$1"
  shift
  mkdir -p "$SCENE_DIR" || return 1
  (
    flock -w "$SCENE_USAGE_LOCK_WAIT" 5 || exit 1
    usage=$(scene_ai_usage) || exit 1
    tmp=$(mktemp "$SCENE_DIR/usage.XXXXXX") || exit 1
    if "$JQ" -ce "$@" "$filter" <<<"$usage" >"$tmp" 2>/dev/null && "$MV" -f "$tmp" "$SCENE_USAGE"; then exit 0; fi
    rm -f "$tmp"
    exit 1
  ) 5>"$SCENE_USAGE_LOCK"
}

# Whether every counter in $keys is still under its cap in $caps.
SCENE_AI_FITS='. as $u | ($keys | split(" ")) as $k
  | ((.unreadable // false) | not) and all($k[]; ($u[.] // 0) < ($caps[.] // 0))'

# Whether a request counting against KEYS (images, claude, bible) would fit
# today. Reads only: scene_ai_take is what reserves.
scene_ai_has() {
  scene_ai_on || return 1
  "$JQ" -e --arg keys "$*" --argjson caps "$(scene_ai_caps)" "$SCENE_AI_FITS" <<<"$(scene_ai_usage)" >/dev/null 2>&1
}

# Take one share of each counter in KEYS, all or none, before a request is
# sent. Fails (and nothing may be sent) when any is at its cap, the AI is off,
# or the record cannot be read or written.
scene_ai_take() {
  scene_ai_on || return 1
  # shellcheck disable=SC2016  # jq's own $variables
  scene_ai_update "if $SCENE_AI_FITS then reduce (\$keys | split(\" \"))[] as \$x (.; .[\$x] = ((.[\$x] // 0) + 1)) else false end" \
    --arg keys "$*" --argjson caps "$(scene_ai_caps)" || return 1
  SCENE_AI_TAKEN=$(scene_ai_today)
}

# Give back what scene_ai_take took, for a request that cost nothing
# (AI_SPENT=0); not across midnight, when the day has started again.
scene_ai_give_back() {
  [[ ${SCENE_AI_TAKEN:-} == "$(scene_ai_today)" ]] || return 0
  # shellcheck disable=SC2016  # jq's own $variables
  scene_ai_update 'reduce ($keys | split(" "))[] as $x (.; .[$x] = ([(.[$x] // 0) - 1, 0] | max))' --arg keys "$*"
}

scene_ai_note() {
  # shellcheck disable=SC2016  # jq's own $variables
  scene_ai_update '.[$k] = $v' --arg k "$1" --arg v "$2"
}

# The image provider in use, or nothing when the AI is off, unkeyed, paused
# for the day (quota, bad key), waiting out a passing failure or out of
# today's paintings.
scene_ai_provider() {
  local provider paused
  scene_ai_on || return 0
  provider=$(ai_image_provider "${SETTINGS[aiProvider]}")
  [[ -n $provider ]] || return 0
  paused=$(scene_ai_usage | "$JQ" -r --arg p "$provider" '.["paused-" + $p] // empty')
  [[ -n $paused ]] && return 0
  scene_ai_waiting "$provider" && return 0
  scene_ai_has images || return 0
  printf '%s' "$provider"
}

# A passing failure (offline, a timeout, a server error) costs nothing and is
# not the picture's fault: the provider is left alone for an hour, then tried
# again. True while that hour is not up.
SCENE_AI_RETRY_SECONDS=3600
scene_ai_waiting() {
  local at
  at=$(scene_ai_usage | "$JQ" -r --arg p "$1" '.["retry-" + $p] // empty')
  [[ $at =~ ^[0-9]{1,12}$ ]] && (( $(now_epoch) < at ))
}
scene_ai_wait() { scene_ai_note "retry-$1" "$(( $(now_epoch) + SCENE_AI_RETRY_SECONDS ))"; }

scene_ai_model() {
  case "$1" in
    gemini) printf '%s' "${SETTINGS[aiModel]:-auto}" | sed 's/^auto$/gemini-nano-banana-3/' ;;
    openai) printf '%s' "${SETTINGS[aiModel]:-auto}" | sed 's/^auto$/gpt-image-2.6-sunburst/' ;;
  esac
}

# Keyframes this picture still needs, soonest first: this hour's (anchor, sky)
# as it is now, then one per later part of the day with the sky the forecast
# gives most often in it -- a forecast that wavers between "clear" and
# "cloudy" must not cost three paintings of the same night. Nothing past the
# next Bing picture's arrival: those hours will show a different picture. When
# that arrival is overdue (Bing is late, or could not be asked), the next
# picture may land any minute, so only this hour is planned.
scene_plan() {
  local now="$1" t step=1800 end next first="" anchors=" " a c pair line
  local -A count=() order=()
  end=$(( now + 18 * 3600 ))
  next=$(state_get nextImage)
  if [[ $next =~ ^[0-9]+$ ]]; then
    if (( next <= now )); then end=$now; elif (( next < end )); then end=$next; fi
  fi
  for (( t = now; t <= end; t += step )); do
    scene_compute "$t" || continue
    pair="$SC_ANCHOR-$SC_CLASS"
    if [[ -z $first ]]; then
      first=$pair
      [[ -s $PIC_DIR/key-$pair.jpg || -e $PIC_DIR/key-$pair.failed ]] ||
        printf '%s %s %s %s\n' "$SC_ANCHOR" "$SC_CLASS" "$t" "$SC_ELEV"
      anchors+="$SC_ANCHOR "
      continue
    fi
    [[ $anchors == *" $SC_ANCHOR "* ]] && continue
    count[$pair]=$(( ${count[$pair]:-0} + 1 ))
    [[ -n ${order[$SC_ANCHOR]:-} ]] || order[$SC_ANCHOR]="$t $SC_ELEV"
  done
  # Later anchors in the order they come up, each with its likeliest sky.
  for line in $(for a in "${!order[@]}"; do printf '%s:%s\n' "${order[$a]%% *}" "$a"; done | sort -n); do
    a=${line#*:}
    local best="" bestn=0
    for pair in "${!count[@]}"; do
      [[ $pair == "$a"-* ]] || continue
      (( count[$pair] > bestn )) && { best=$pair; bestn=${count[$pair]}; }
    done
    [[ -n $best ]] || continue
    c=${best#"$a"-}
    [[ -s $PIC_DIR/key-$best.jpg || -e $PIC_DIR/key-$best.failed ]] && continue
    printf '%s %s %s\n' "$a" "$c" "${order[$a]}"
  done
}

# Make one keyframe. Returns 0 when it exists afterwards.
scene_make_keyframe() {
  local provider="$1" anchor="$2" class="$3" at="$4" model prompt key hint="" verdict vf crc tries=0 rejected=0 season month
  model=$(scene_ai_model "$provider")
  key="$PIC_DIR/key-$anchor-$class.jpg"
  month=$(date -d "@$at" +%-m)
  season=$(scene_season "$LOC_LAT" "$month")
  prompt=$(mktemp "$PIC_DIR/prompt.XXXXXX") || return 1
  while (( tries < 2 )); do
    tries=$(( tries + 1 ))
    # Settings may have changed while this pass ran (the scene or its AI
    # turned off, another provider, a removed key, a lower limit): the whole
    # gate again, before every upload.
    load_settings
    scene_enabled && [[ $(scene_ai_provider) == "$provider" ]] || break
    # An image and a critique take a minute or two; do not start one late.
    (( $(ai_time_left) >= 120 )) || break
    ai_prompt "$PIC_DIR/bible.json" "$anchor" "$class" "$season" "$PIC_TITLE" "${PIC_PLACE:-$PIC_COPYRIGHT}" "$hint" "$prompt" || break
    # The painting's share of today's allowance, before anything is sent.
    scene_ai_take images || break
    log "bing-wallpaper: painting $anchor / $class with $provider ($model)"
    if ! ai_relight "$provider" "$model" "$PIC_IMAGE" "$prompt" "$key.new.jpg" "$(scene_render_width)"; then
      # A request that cost nothing gives its share back (see AI_SPENT); one
      # that may have cost something keeps it.
      (( AI_SPENT )) || scene_ai_give_back images
      case "$AI_FAIL_KIND" in
        blocked) : >"$PIC_DIR/key-$anchor-$class.failed"; scene_ai_note lastError "$AI_ERROR" ;;
        auth) scene_ai_note "paused-$provider" "the $provider key was rejected"; scene_ai_note lastError "the $provider key was rejected" ;;
        quota) scene_ai_note "paused-$provider" "$provider quota reached for today"; scene_ai_note lastError "$AI_ERROR" ;;
        *) scene_ai_wait "$provider"; scene_ai_note lastError "${AI_ERROR:-the image request failed}" ;;
      esac
      log "bing-wallpaper: $provider: ${AI_ERROR:-failed}"
      break
    fi
    # The critic is a filter, not a gate: if it cannot judge (or may no
    # longer be asked, or today's Claude requests are used), the frame stands.
    load_settings
    if scene_enabled && scene_ai_on && [[ ${SETTINGS[aiCritic]} == true ]] && ai_has_key anthropic &&
       [[ -s $PIC_DIR/bible.json ]]; then
      crc=2
      if ! scene_ai_take claude; then
        log "bing-wallpaper: $anchor / $class kept without a check: today's Claude requests are used"
      elif ! vf=$(mktemp "$PIC_DIR/critic.XXXXXX"); then
        scene_ai_give_back claude
      else
        # Not in $(...): AI_SPENT must reach this shell.
        ai_critic "$PIC_IMAGE" "$key.new.jpg" "${SETTINGS[aiClaudeModel]}" "$PIC_DIR/bible.json" "$anchor" "$class" >"$vf"
        crc=$?
        (( AI_SPENT )) || scene_ai_give_back claude
        verdict=$(<"$vf")
        rm -f "$vf"
      fi
      if (( crc == 1 )); then
        hint=${verdict:-"Keep the composition and every structure exactly as in the original."}
        rejected=$(( rejected + 1 ))
        log "bing-wallpaper: the critic sent $anchor / $class back: $hint"
        rm -f "$key.new.jpg"
        continue
      fi
    fi
    # Gone from under us (nothing else should touch it): not made.
    "$MV" -f "$key.new.jpg" "$key" || break
    scene_ai_note lastError ""
    rm -f "$prompt"
    return 0
  done
  rm -f "$prompt" "$key.new.jpg"
  # Two rejections: the local engine is better than a wrong picture today.
  (( rejected >= 2 )) && : >"$PIC_DIR/key-$anchor-$class.failed"
  # One, and no painting left today for the second try: this part of the day
  # stays local for this picture (no .failed: a later day may try again).
  (( rejected == 1 )) && scene_ai_on && ! scene_ai_has images &&
    scene_ai_note lastError "the critic sent a painting back and today's AI paintings are used"
  return 1
}

# ------------------------------------------------------------- scene.json

scene_write_json() {
  local frame="$1" live="$2" at="$3" ai_state="$4" want_ahead="$5" tmp captions
  scene_is_number "$SC_ELEV" || SC_ELEV=0
  scene_is_number "$SC_AZ" || SC_AZ=0
  scene_is_number "$SC_COVER" || SC_COVER=0
  scene_is_number "$SC_INTEN" || SC_INTEN=0
  [[ $SC_OFFSET =~ ^-?[0-9]+$ ]] || SC_OFFSET=0
  local day_json
  mkdir -p "$STATE_DIR"
  captions="{}"
  [[ -s $PIC_DIR/bible.json ]] && captions=$("$JQ" -c '.captions // {}' "$PIC_DIR/bible.json" 2>/dev/null || echo '{}')
  # Today's filmstrip: every frame of this picture, oldest first.
  day_json=$(
    for f in "$PIC_DIR"/thumbs/frame-??????????.jpg; do
      [[ -f $f ]] || continue
      hk=${f##*/frame-}; hk=${hk%.jpg}
      printf '%s\t%s\t%s\n' "$hk" "$f" "$(cat "$PIC_DIR/frame-$hk.jpg.sig" 2>/dev/null)"
    done | "$JQ" -Rsc 'split("\n") | map(select(length > 0) | split("\t") | (.[2] // "") as $raw | ($raw | split(" ")) as $sig |
        {hour: .[0], at: (.[0] | strptime("%Y%m%d%H") | mktime), thumb: .[1],
         engine: ($sig[0] // ""), phase: ($sig[1] // ""), sky: ($sig[2] // ""),
         revision: ($raw | gsub("[^A-Za-z0-9.-]"; "_"))}) | .[-24:]'
  )
  # "auto" units: Fahrenheit for the en-US market, Celsius elsewhere -- the
  # panel's rule, resolved here so the desktop caption cannot differ.
  local units="${SETTINGS[units]}"
  [[ $units == auto ]] && { [[ ${SETTINGS[market]} == en-US ]] && units=imperial || units=metric; }
  # The sky, for the living layer's stars and fog.
  local skymask="" horizon skyok
  skyok=$("$AWK" -F= '$1 == "skyOk" { print $2 }' "$PIC_DIR/analysis.env" 2>/dev/null)
  horizon=$("$AWK" -F= '$1 == "horizon" { print $2 + 0 }' "$PIC_DIR/analysis.env" 2>/dev/null)
  if [[ $skyok == 1 ]]; then
    skymask="$PIC_DIR/skymask.png"
    if [[ ! -s $skymask ]]; then
      magick "$PIC_DIR/sky.pgm" -resize '960x540!' -blur 0x4 "$skymask.part.png" 2>/dev/null &&
        "$MV" -f "$skymask.part.png" "$skymask" 2>/dev/null
    fi
    [[ -s $skymask ]] || skymask=""
  fi
  tmp=$(mktemp "$STATE_DIR/scene.XXXXXX") || return 1
  "$JQ" -n \
    --arg title "$PIC_TITLE" --arg copyright "$PIC_COPYRIGHT" --arg skymask "$skymask" --argjson horizon "${horizon:-0.4}" \
    --arg imageId "$PIC_ID" --arg frame "$frame" --arg live "${live:+$(readlink -f -- "$live")}" --arg original "$PIC_IMAGE" \
    --arg engine "$SCENE_ENGINE" --arg clock "$LOC_CLOCK" --arg place "$LOC_NAME" --arg source "$LOC_SOURCE" --arg elsewhere "$LOC_ELSEWHERE" \
    --arg anchor "$SC_ANCHOR" --arg sky "$SC_CLASS" --arg label "$SC_LABEL" \
    --argjson at "$at" --argjson elev "$SC_ELEV" --argjson az "$SC_AZ" --argjson morning "$SC_MORNING" \
    --argjson cover "$SC_COVER" --argjson inten "$SC_INTEN" --arg temp "$SC_TEMP" --arg feels "$SC_FEELS" --arg wind "$SC_WIND" --arg winddir "$SC_WINDDIR" \
    --argjson wx "$SC_WX" --argjson offset "$SC_OFFSET" \
    --arg rise "$SUN_RISE" --arg set "$SUN_SET" --arg polar "$SUN_POLAR" \
    --argjson captions "$captions" --argjson day "${day_json:-[]}" \
    --argjson ai "$ai_state" --argjson ahead "$want_ahead" \
    --arg layer "${SETTINGS[sceneLayer]}" --arg motion "${SETTINGS[sceneMotion]}" --arg showCaption "${SETTINGS[sceneCaption]}" \
    --arg units "$units" --arg sig "$SCENE_SIG" '
    def num: tonumber? // null;
    {
      version: 1, enabled: true,
      imageId: $imageId, frame: $frame, background: $live, original: $original,
      engine: $engine, at: $at, updatedAt: now | floor,
      revision: ($sig | gsub("[^A-Za-z0-9.-]"; "_")),
      clock: $clock, place: $place, placeSource: $source, placeElsewhere: $elsewhere, utcOffset: $offset,
      sun: {elevation: $elev, azimuth: $az, morning: ($morning == 1), phase: $anchor,
            sunrise: ($rise | num), sunset: ($set | num), polar: $polar},
      weather: (if $wx == 1 then {sky: $sky, label: $label, cover: $cover, intensity: $inten,
                 temperature: ($temp | num), feelsLike: ($feels | num), wind: ($wind | num), windDirection: ($winddir | num),
                 source: "Open-Meteo.com"} else null end),
      title: $title,
      picturePlace: ($copyright | sub("\\s*\\(©[^)]*\\)\\s*$"; "")),
      credit: (($copyright | capture("\\((?<c>©[^)]*)\\)") // {c: ""}).c),
      caption: ($captions[$anchor] // ""),
      skyMask: $skymask, horizon: $horizon,
      layer: {
        enabled: ($layer == "true"), motion: ($motion == "true"), caption: ($showCaption == "true"),
        rain: (if $sky == "rain" then $inten elif $sky == "storm" then ([$inten, 0.7] | max) else 0 end),
        snow: (if $sky == "snow" then $inten else 0 end),
        fog: (if $sky == "fog" then ([0.35 + 0.5 * $inten, 0.85] | min) else 0 end),
        lightning: ($sky == "storm"),
        # Heat haze: from a feels-like of 35 C (95 F), full at 42 C (108 F),
        # with the sun up and the air dry (clear or partly cloudy), over a
        # picture with a horizon to shimmer along (not a close-up).
        heat: (($feels | num) as $f
               | if $f != null and $elev > 3 and ($sky == "clear" or $sky == "cloudy")
                    and $skymask != "" and $horizon > 0.1 and $horizon < 0.9
                 then ([[($f - 35) / 7, 1] | min, 0] | max) else 0 end),
        stars: (if $skymask != "" and $elev < -10 and $cover < 0.5 then (1 - $cover * 2) else 0 end),
        wind: (($wind | num // 0) as $w | ($winddir | num // 0) as $d
               | ([[$w / 40, 1] | min, 0] | max) * (if (($d + 360) % 360) < 180 then -1 else 1 end)),
        units: $units
      },
      day: $day,
      ai: $ai, wantsAhead: $ahead
    }' >"$tmp" && "$MV" "$tmp" "$SCENE_FILE"
}

# The AI's state for scene.json (.ai) and `ai-key status`: today's use against
# the allowance, what would be used, and the estimate's prices (null when the
# plugin has none for a model; unpriced names the first such model in use).
scene_ai_state() {
  local provider="$1" painter critic=false image_model="" claude_model paint check bible size
  painter=$(ai_image_provider "${SETTINGS[aiProvider]}")
  claude_model=${SETTINGS[aiClaudeModel]}
  ai_has_key anthropic && [[ ${SETTINGS[aiCritic]} == true ]] && critic=true
  if [[ -n $painter ]]; then
    image_model=$(scene_ai_model "$painter")
    size=$(ai_image_size "$painter" "$(scene_render_width)")
    paint=$(ai_price_cents painting "$image_model" "$size") || paint=null
  else
    paint=null
  fi
  check=$(ai_price_cents check "$claude_model") || check=null
  bible=$(ai_price_cents bible "$claude_model") || bible=null
  "$JQ" -nc --argjson usage "$(scene_ai_usage)" --arg provider "$provider" \
    --arg want "${SETTINGS[aiProvider]}" --argjson limit "${SETTINGS[aiDailyLimit]}" \
    --argjson caps "$(scene_ai_caps)" --arg painter "$painter" --argjson critic "$critic" \
    --arg imageModel "$image_model" --arg claudeModel "$claude_model" \
    --argjson paint "$paint" --argjson check "$check" --argjson bible "$bible" --arg asOf "$AI_PRICES_AS_OF" \
    --arg anthropic "$(ai_has_key anthropic && echo 1)" --arg gemini "$(ai_has_key gemini && echo 1)" \
    --arg openai "$(ai_has_key openai && echo 1)" '
    {provider: $provider, setting: $want, on: ($limit > 0), critic: $critic, painter: $painter,
     keys: {anthropic: ($anthropic == "1"), gemini: ($gemini == "1"), openai: ($openai == "1")},
     imagesToday: ($usage.images // 0), claudeToday: ($usage.claude // 0), bibleToday: ($usage.bible // 0),
     limit: $limit, claudeLimit: $caps.claude, unreadable: ($usage.unreadable // false),
     imageModel: $imageModel, claudeModel: $claudeModel,
     estimate: {asOf: $asOf, paintingCents: $paint, checkCents: $check, bibleCents: $bible,
       unpriced: (if $painter != "" and $paint == null then $imageModel
                  elif $anthropic == "1" and ($bible == null or ($critic and $painter != "" and $check == null)) then $claudeModel
                  else "" end)},
     lastError: ($usage.lastError // ""),
     paused: ([$usage | to_entries[] | select(.key | startswith("paused-")) | .value] | first // "")}'
}

# Estimates from scene_ai_state's JSON, in cents, or null when a price that
# applies is missing (no partial sums). Model.js computes the same.
#   day($n): $n paintings, a check for each (critic on) and the bible tries
#            (one, or as many as were made today, so never below spent)
#   spent: today's use so far
# shellcheck disable=SC2016  # jq's own $variables
SCENE_AI_CENTS_JQ='
  def times($a; $b): if $a == 0 then 0 elif $b == null then null else $a * $b end;
  def total: if any(.[]; . == null) then null else add end;
  def day($n): .estimate as $e | if $n == 0 then 0 else
    [ (if .painter != "" then times($n; $e.paintingCents) else 0 end),
      (if .painter != "" and .critic then times($n; $e.checkCents) else 0 end),
      (if .keys.anthropic then times([.bibleToday // 0, 1] | max; $e.bibleCents) else 0 end) ] | total end;
  def spent: .estimate as $e |
    [ times(.imagesToday; $e.paintingCents),
      times(([.claudeToday - .bibleToday, 0] | max); $e.checkCents),
      times(.bibleToday; $e.bibleCents) ] | total;'

# Cents as dollars: 132 -> $1.32.
scene_ai_money() { printf '$%d.%02d' "$(( $1 / 100 ))" "$(( $1 % 100 ))"; }

# The estimate for a whole day at N paintings, in cents; fails when unpriced.
#   scene_ai_day_cents N [STATE_JSON]
scene_ai_day_cents() {
  local state="${2:-}" c
  [[ -n $state ]] || state=$(scene_ai_state "")
  c=$("$JQ" -r --argjson n "$1" "$SCENE_AI_CENTS_JQ day(\$n) // empty" <<<"$state") || return 1
  [[ $c =~ ^[0-9]+$ ]] && printf '%s' "$c"
}

# `bing-wallpaper ai-key status`, after the key lines: the allowance, today's
# use and its estimated cost.
scene_ai_status() {
  local state n paused spent day
  if ! scene_enabled; then
    echo "The living scene is off, so no AI is used (bing-wallpaper set scene true)"
    return 0
  fi
  n=${SETTINGS[aiDailyLimit]}
  if (( n == 0 )); then
    echo "AI paintings a day: off, so nothing is sent to an AI service (bing-wallpaper set aiDailyLimit 8, or the Bing panel)"
    return 0
  fi
  state=$(scene_ai_state "")
  echo "AI paintings a day: $n (bing-wallpaper set aiDailyLimit 0-48, or off; or the Bing panel)"
  if [[ $("$JQ" -r '.unreadable' <<<"$state") == true ]]; then
    echo "Today: AI use could not be read, so AI waits until tomorrow"
    return 0
  fi
  "$JQ" -r '"Today: \(.imagesToday) of \(.limit) paintings, \(.claudeToday) of \(.claudeLimit) Claude requests (counts start again at midnight on this computer)"' <<<"$state"
  paused=$("$JQ" -r '.paused' <<<"$state")
  [[ -n $paused ]] && printf 'Paused until tomorrow: %s\n' "$paused"
  # The panel's order (Model.aiBudgetLine): money only while something paints.
  case $("$JQ" -r 'if .painter != "" then "paint" elif .keys.gemini or .keys.openai then "off"
                    elif .keys.anthropic then "claude" else "none" end' <<<"$state") in
    none)
      echo "Nothing is sent until a key is stored: bing-wallpaper ai-key gemini (the README says what it costs)"
      return 0 ;;
    off)
      echo "AI provider is None, so nothing is painted (bing-wallpaper set aiProvider auto, or the Bing panel)"
      return 0 ;;
    claude)
      echo "Claude writes the captions; for paintings, store an image key: bing-wallpaper ai-key gemini"
      return 0 ;;
  esac
  spent=$("$JQ" -r "$SCENE_AI_CENTS_JQ spent // empty" <<<"$state")
  day=$(scene_ai_day_cents "$n" "$state")
  if [[ $spent =~ ^[0-9]+$ && $day =~ ^[0-9]+$ ]]; then
    printf 'Estimated cost: about %s so far, about %s if all %s are used (%s list prices; your provider'\''s bill is what counts)\n' \
      "$(scene_ai_money "$spent")" "$(scene_ai_money "$day")" "$n" "$AI_PRICES_AS_OF"
  else
    printf 'Estimated cost: none for %s; the limit still applies\n' \
      "$("$JQ" -r '.estimate.unpriced | if . == "" then "this model" else . end' <<<"$state")"
  fi
}

# What a newly stored key will be used for, within today's allowance.
#   scene_ai_consent PROVIDER
scene_ai_consent() {
  local provider="$1" n painter model cents
  n=${SETTINGS[aiDailyLimit]}
  if ! scene_enabled; then
    echo "The living scene is off, so nothing is sent yet: bing-wallpaper set scene true."
    return 0
  fi
  if (( n == 0 )); then
    echo "AI paintings a day is Off, so nothing is sent yet: choose a number in the Bing panel, or bing-wallpaper set aiDailyLimit 8."
    return 0
  fi
  if [[ $provider == anthropic ]]; then
    echo "Claude will write each picture's scene bible and check paintings, within the same daily allowance: at most $(( n + SCENE_AI_BIBLE_TRIES )) Claude requests a day at $n paintings."
    return 0
  fi
  painter=$(ai_image_provider "${SETTINGS[aiProvider]}")
  if [[ -z $painter ]]; then
    echo "AI provider is None in the Bing panel, so nothing is painted (Claude may still write captions)."
    return 0
  fi
  if [[ $painter != "$provider" ]]; then
    echo "The living scene paints with $painter for now; AI provider in the Bing panel chooses which key is used."
    return 0
  fi
  model=$(scene_ai_model "$provider")
  if cents=$(ai_price_cents painting "$model" "$(ai_image_size "$provider" "$(scene_render_width)")"); then
    cents="about $(scene_ai_money "$(( n * cents ))") a day if all are used, at $AI_PRICES_AS_OF list prices"
  else
    cents="no cost estimate for $model"
  fi
  echo "The living scene may now paint up to $n pictures a day with $provider ($cents). Change it under AI paintings a day in the Bing panel, or: bing-wallpaper set aiDailyLimit 4 (off for none)."
}

scene_write_disabled() {
  local tmp
  mkdir -p "$STATE_DIR"
  tmp=$(mktemp "$STATE_DIR/scene.XXXXXX") || return 1
  "$JQ" -n --arg why "$1" '{version: 1, enabled: false, reason: $why, updatedAt: (now | floor)}' >"$tmp" && "$MV" "$tmp" "$SCENE_FILE"
}

# ------------------------------------------------------------------ prune

scene_prune() {
  local dir frames n
  # Other pictures' folders, two days after they stop being today's.
  for dir in "$SCENE_DIR"/*/; do
    dir=${dir%/}
    [[ -d $dir && $dir != "$PIC_DIR" && ${dir##*/} != cache ]] || continue
    [[ $(find "$dir" -maxdepth 0 -mmin +2880 2>/dev/null) ]] && rm -rf -- "${dir:?}"
  done
  # This picture's hourly frames beyond the last day or so.
  mapfile -t frames < <(ls -1 "$PIC_DIR"/frame-??????????.jpg 2>/dev/null | sort)
  n=${#frames[@]}
  if (( n > SCENE_KEEP_FRAMES )); then
    local f
    for f in "${frames[@]:0:n-SCENE_KEEP_FRAMES}"; do
      rm -f -- "$f" "$f.sig" "$PIC_DIR/thumbs/${f##*/}"
    done
  fi
  # Scratch a killed render or AI pass left behind. Only stale scratch: the
  # AI pass (up to ten minutes) may be holding a painting for the critic.
  [[ -d $PIC_DIR ]] && find "$PIC_DIR" -maxdepth 1 -type f \( -name '*.part.jpg' -o -name 'key-*.new.jpg' \) \
    -mmin +15 -delete 2>/dev/null
  return 0
}

# ------------------------------------------------------------------- sync

# Put the right frame for this hour on screen. Cheap when nothing changed.
#   scene_sync [--at EPOCH] [--no-apply] [--own]
# shellcheck disable=SC2120  # the options come from bin/bing-wallpaper
scene_sync() {
  local at apply=1 own=0 frame live hk provider want_ahead=false
  at=$(now_epoch)
  while (( $# )); do
    case "$1" in
      --at) at="$2"; shift ;;
      --no-apply) apply=0 ;;
      --own) own=1 ;;   # the caller just made this picture the wallpaper
    esac
    shift
  done
  # A shell.json that cannot be read gives no settings to act on (see main
  # in bin/bing-wallpaper): the scene stays as it is, whatever asks.
  (( ${SETTINGS_UNREADABLE:-0} )) && return 0
  if ! scene_enabled; then
    # The picture goes back whenever a frame of ours may still be up: one
    # written while the scene ran, whatever scene.json has said since (it is
    # marked disabled for other reasons too, with the frame left showing).
    if { [[ -s $SCENE_FILE ]] && "$JQ" -e '.enabled == true' "$SCENE_FILE" >/dev/null 2>&1; } ||
       compgen -G "$BACKGROUNDS_DIR/*$SCENE_LIVE_GLOB" >/dev/null; then
      scene_pic_from_state
      scene_restore_background
    fi
    [[ $("$JQ" -r '.reason // empty' "$SCENE_FILE" 2>/dev/null) == off ]] || scene_write_disabled "off"
    # Its folders still go two days after their picture stops being today's.
    scene_pic_from_state && scene_prune
    return 0
  fi
  relight_available || { scene_write_disabled "imagemagick-missing"; log "bing-wallpaper: the living scene needs ImageMagick (bing-wallpaper install-deps)"; return 0; }
  scene_pic_from_state || return 0

  exec 7>"$SCENE_LOCK"
  flock -w 60 7 || { log "bing-wallpaper: another scene render is running"; return 0; }
  # Every way out lets the lock go: a job this one starts may outlive it.
  if scene_ensure_story; then scene_pic_from_state || { flock -u 7; return 0; }; fi

  scene_resolve_location || { scene_write_disabled "no-location"; flock -u 7; return 0; }
  scene_weather_refresh "$LOC_LAT" "$LOC_LON" || true
  relight_analyze "$PIC_IMAGE" "$PIC_DIR" || { scene_write_disabled "analysis-failed"; flock -u 7; return 0; }

  scene_frame_for "$at" || { log "bing-wallpaper: could not render this hour's scene"; flock -u 7; return 0; }
  frame=$SCENE_FRAME
  hk=$(scene_hour_key "$(( at / 3600 * 3600 + 1800 ))")
  live=""
  if (( apply )); then
    if (( own )) || scene_background_is_ours; then
      live=$(scene_set_background "$frame" "$hk") || live=""
      [[ -n $live ]] && write_state sceneImage="$live"
    fi
  fi

  # The AI pass is asked for only when it has something to do: a bible to
  # write or a keyframe still to paint today (and free to be painted).
  provider=$(scene_ai_provider)
  if scene_wants_bible ||
     { [[ -n $provider ]] && ! scene_keyframes_wait && [[ -n $(scene_plan "$at" | "$HEAD" -1) ]]; }; then
    want_ahead=true
  fi
  scene_write_json "$frame" "$live" "$at" "$(scene_ai_state "$provider")" "$want_ahead"
  scene_prune
  flock -u 7
  [[ -n $live ]] && scene_introduce
  return 0
}

# The first time the living scene changes the wallpaper, say so once, and
# where it is switched off. The flag is written first, so a notification
# that fails (or notify=false) is never repeated.
scene_introduce() {
  [[ -z $(state_get sceneIntroduced) ]] || return 0
  write_state sceneIntroduced="$(now_iso)"
  declare -F notify >/dev/null || return 0
  notify 'Bing: your wallpaper now follows the day' \
    'Today'\''s picture is relit every hour for the sun and the weather. To keep it as Bing took it, switch off Living scene in the Bing panel, or run: bing-wallpaper set scene false' -t 10000
}

# Whether this picture is still owed a scene bible, now or later, and
# today's allowance has a try left for one. AI paintings a day at Off keeps
# everything on this computer; aiProvider=off still allows Claude. A bible
# the allowance cannot pay for holds nothing back: the keyframes go ahead
# without it, and a later day may try again.
scene_bible_due() {
  scene_ai_on && ai_has_key anthropic &&
    [[ ! -s $PIC_DIR/bible.json && ! -e $PIC_DIR/bible.failed ]] &&
    scene_ai_has claude bible
}

# Whether the AI pass should ask for the bible now.
scene_wants_bible() {
  scene_bible_due && ! scene_ai_waiting anthropic && scene_story_settled
}

# Keyframes follow the bible and are painted once a day: while the bible
# waits for Bing's story, so do they. (Claude being unreachable holds nothing
# back: the keyframes go ahead without it.)
scene_keyframes_wait() {
  scene_bible_due && ! scene_story_settled
}

# The AI pass: the scene bible, then keyframes for this hour and the rest of
# the day. Runs on its own (bing-wallpaper scene --ahead), never inside fetch.
scene_ahead() {
  local start provider line anchor class t made=0
  scene_enabled || return 0
  relight_available || return 0
  scene_pic_from_state || return 0
  exec 6>"$SCENE_AHEAD_LOCK"
  flock -n 6 || { log "bing-wallpaper: the AI pass is already running"; return 0; }
  start=$(now_epoch)
  # The deadline runs on the wall clock, as ai_time_left reads it.
  printf -v AI_DEADLINE '%(%s)T' -1
  AI_DEADLINE=$(( AI_DEADLINE + SCENE_AHEAD_CUTOFF ))
  # Holding the pass's lock: no other AI call is running, so whatever scratch
  # a killed pass left behind can go.
  ai_sweep_tmp
  scene_resolve_location || return 0
  relight_analyze "$PIC_IMAGE" "$PIC_DIR" || return 0

  # Only the picture's own place goes to Claude, never where the user is.
  load_settings
  if scene_enabled && scene_wants_bible && scene_ai_take claude bible; then
    log "bing-wallpaper: asking Claude for the scene bible"
    if ! ai_bible "$PIC_IMAGE" "$PIC_DIR/bible.json" "${SETTINGS[aiClaudeModel]}" "$PIC_TITLE" "$PIC_HEADLINE" \
         "$PIC_DESC" "$PIC_COPYRIGHT" "$PIC_PLACE" "$(scene_shot)"; then
      # A request that cost nothing gives its share back.
      (( AI_SPENT )) || scene_ai_give_back claude bible
      # A real answer that was no use is final for this picture; no answer
      # (offline, a server error, no reply in time) is tried again in an hour.
      if (( AI_ANSWERED )); then : >"$PIC_DIR/bible.failed"; else scene_ai_wait anthropic; fi
      scene_ai_note lastError "Claude: ${AI_ERROR:-no answer}"
    fi
  fi

  while (( $(now_epoch) - start < SCENE_AHEAD_SECONDS )); do
    # Settings may change while the pass runs (the scene or the AI turned
    # off, another provider, a lower limit): read them before each step.
    load_settings
    scene_enabled || break
    provider=$(scene_ai_provider)
    [[ -n $provider ]] || break
    scene_keyframes_wait && break
    line=$(scene_plan "$(now_epoch)" | "$HEAD" -1)
    [[ -n $line ]] || break
    read -r anchor class t _ <<<"$line"
    if scene_make_keyframe "$provider" "$anchor" "$class" "$t"; then
      made=$(( made + 1 ))
    elif [[ ! -e $PIC_DIR/key-$anchor-$class.failed ]]; then
      # A passing failure (network, server): try again on a later tick.
      break
    fi
    # Show the new keyframe straight away if it is this hour's.
    load_settings
    scene_sync
  done
  (( made > 0 )) && log "bing-wallpaper: painted $made keyframe(s)"
  load_settings
  scene_sync
}

# `bing-wallpaper day [--class C]`: render the whole of today, hour by hour,
# into a contact sheet -- a preview of what the screen will do.
scene_day_sheet() {
  local out="$1" class="${2:-}" t start hk frame list=() f
  scene_pic_from_state || { log "no picture yet; run fetch first"; return 1; }
  # This picture's story (and place), never the last one's.
  exec 7>"$SCENE_LOCK"
  if flock -w 60 7; then
    if scene_ensure_story; then scene_pic_from_state || { flock -u 7; return 1; }; fi
    flock -u 7
  fi
  scene_resolve_location || return 1
  scene_weather_refresh "$LOC_LAT" "$LOC_LON" || true
  relight_analyze "$PIC_IMAGE" "$PIC_DIR" || return 1
  local off now
  off=$(scene_utc_offset); now=$(now_epoch)
  start=$(( now - (now + off) % 86400 ))
  mkdir -p "$PIC_DIR/preview"
  for (( t = start; t < start + 86400; t += 3600 )); do
    scene_compute "$(( t + 1800 ))" || continue
    [[ -n $class ]] && { SC_CLASS=$class; SC_COVER=0.95; SC_INTEN=0.6; [[ $class == clear ]] && SC_COVER=0.05; [[ $class == cloudy ]] && SC_COVER=0.5; }
    hk=$(date -u -d "@$(( t + off ))" +%H)
    f="$PIC_DIR/preview/$hk.jpg"
    if [[ -s $PIC_DIR/key-$SC_ANCHOR-$SC_CLASS.jpg ]]; then
      relight_finegrade "$PIC_DIR/key-$SC_ANCHOR-$SC_CLASS.jpg" "$SC_ELEV" "$SC_ANCHOR_ELEV" "$SC_MORNING" "$f" || continue
    else
      relight_render "$PIC_IMAGE" "$PIC_DIR" "$SC_ELEV" "$SC_MORNING" "$SC_CLASS" "$SC_COVER" "$SC_INTEN" \
        "$(scene_shot)" "$(( 10#$hk + 11 ))" "$f" 640 || continue
    fi
    list+=( -label "$hk:00 ${SC_ANCHOR} ${SC_CLASS}" "$f" )
  done
  (( ${#list[@]} )) || return 1
  montage "${list[@]}" -tile 6x -geometry 480x270+4+4 -background '#111' -fill '#ddd' -pointsize 18 "$out" 2>/dev/null ||
    magick montage "${list[@]}" -tile 6x -geometry 480x270+4+4 -background '#111' -fill '#ddd' -pointsize 18 "$out"
}
