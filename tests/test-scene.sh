#!/usr/bin/env bash
# lib/scene.sh end to end, on a synthetic picture: scene_sync writes this
# hour's frame, puts it on the desktop as <picture>-live-HH-NNNNN.jpg and writes a
# scene.json of the shape the QML side reads; the hour turning, a wallpaper
# that is not ours, the scene switched off, no ImageMagick, the AI gating, and
# Bing's homepage model. The state helpers come straight out of
# bin/bing-wallpaper; the network and omarchy-theme-bg-set are stubs.

# shellcheck source=tests/helpers.sh
source "$(dirname "$0")/helpers.sh"

t_have jq || t_skip_all "jq is not installed"
t_have magick || t_skip_all "ImageMagick (magick) is not installed"

t_tmpdir; T=$T_TMP
FIX="$ROOT/tests/fixtures"
SCRIPT="$ROOT/bin/bing-wallpaper"

# --- the environment bin/bing-wallpaper gives the libraries
# shellcheck disable=SC2034  # read by the libraries
{
  PLUGIN_ROOT=$ROOT
  JQ=$(command -v jq) HEAD=$(command -v head) STAT=$(command -v stat) MV=$(command -v mv) AWK=awk CURL=/bin/false
  CONFIG_HOME="$T/config"
  STATE_HOME="$T/state"
  STATE_DIR="$STATE_HOME/bing-wallpaper"
  STATE_FILE="$STATE_DIR/state.json"
  SHELL_JSON="$CONFIG_HOME/omarchy/shell.json"
  PLUGIN_ID="io.github.chrisandtre.bing-wallpaper"
  BACKGROUNDS_DIR="$CONFIG_HOME/omarchy/themes/bing/backgrounds"
  BING_HOST="https://www.bing.com"
}
export XDG_RUNTIME_DIR="$T/run"
mkdir -p "$XDG_RUNTIME_DIR" "$BACKGROUNDS_DIR" "$STATE_DIR" "$STATE_HOME/omarchy/current"
for fn in setting_entries_jq setting_entry setting_input load_settings valid_setting_value read_state state_get write_state notify; do
  body=$(sed -n "/^$fn() {/,/^}/p" "$SCRIPT")
  [[ -n $body ]] || { echo "Bail out! $fn not found in $SCRIPT"; exit 1; }
  eval "$body"
done
eval "$(sed -n '/^declare -A DEFAULTS=(/,/^)/p' "$SCRIPT")"
log() { printf 'LOG: %s\n' "$*" >>"$T/log"; }
NOW=1796955900   # 2026-12-11 02:25 UTC, inside the forecast fixture
now_epoch() { echo "$NOW"; }
now_iso() { date -u -d "@$NOW" -Iseconds; }
# Notifications, as notify sends them.
omarchy-notification-send() { printf '%s|%s\n' "$1" "$2" >>"$T/notices"; }
notices() { if [[ -f $T/notices ]]; then wc -l <"$T/notices" | tr -d ' '; else echo 0; fi; }
fetch_bounded() {
  local src=""
  printf '%s\n' "$1" >>"$T/fetches"
  case "$1" in
    "https://geocoding-api.open-meteo.com/v1/search?"*) src="$FIX/geocode-englewood.json" ;;
    "https://api.open-meteo.com/v1/forecast?"*) src="$FIX/forecast-englewood.json" ;;
    "https://www.bing.com/hp/api/model?mkt=en-US") src="$FIX/bing-model.json" ;;
  esac
  [[ -n $src ]] && cp "$src" "$2"
}
CURRENT="$STATE_HOME/omarchy/current/background"
omarchy-theme-bg-set() { printf '%s\n' "$1" >>"$T/bg-set"; ln -sfn "$1" "$CURRENT"; }
bg_sets() { if [[ -f $T/bg-set ]]; then wc -l <"$T/bg-set" | tr -d ' '; else echo 0; fi; }

# shellcheck source=lib/scene-data.sh
source "$ROOT/lib/scene-data.sh"
# shellcheck source=lib/relight.sh
source "$ROOT/lib/relight.sh"
# shellcheck source=lib/ai.sh
source "$ROOT/lib/ai.sh"
# shellcheck source=lib/scene.sh
source "$ROOT/lib/scene.sh"
sleep() { :; }

declare -A SETTINGS=()
# Settings as the user stores them (shell.json), so that the AI pass, which
# reads them again as it goes, sees them too.
setting() {
  [[ -s $SHELL_JSON ]] || { mkdir -p "${SHELL_JSON%/*}"; echo '{"plugins":[]}' >"$SHELL_JSON"; }
  "$JQ" --arg id "$PLUGIN_ID" --arg k "$1" --arg v "$2" '
    .plugins = ((.plugins // []) | if any(.id == $id) then . else . + [{id: $id}] end
                | map(if .id == $id then .[$k] = (try ($v | fromjson) catch $v) else . end))' \
    "$SHELL_JSON" >"$SHELL_JSON.tmp" && mv "$SHELL_JSON.tmp" "$SHELL_JSON"
  SETTINGS[$1]=$2
}
load_settings
setting sceneLocation "Englewood, CO"

# Today's picture, as a fetch leaves it.
pic="$BACKGROUNDS_DIR/2026-12-10-TestPicture-en-US.jpg"
magick -size 960x324 gradient:'#2f6fc4'-'#bcd6f0' \
  \( -size 960x216 xc:'#33421f' -seed 3 -attenuate 0.8 +noise Gaussian \) -append -quality 92 "$pic"
write_state image="$pic" imageId=20261210-en-US-TestPicture market=en-US title="Fallow deer at dawn, Cheshire, England" \
  copyright="Fallow deer, Cheshire, England (© Ben Hall/Nature Picture Library)" lat=53.24 lon=-2.53 \
  mapPlace="Cheshire, England" nextImage=1797000000
ln -sfn "$pic" "$CURRENT"
scene() { "$JQ" -r "$1" "$SCENE_FILE"; }

# ------------------------------------------------------------- this hour

t_ok "scene_sync" scene_sync --at "$NOW"
t_ok "scene.json is enabled, version 1" "$JQ" -e '.version == 1 and .enabled == true' "$SCENE_FILE"
for key in version enabled imageId frame background original engine at updatedAt clock place placeSource \
           sun weather title picturePlace credit caption skyMask horizon layer day ai wantsAhead; do
  t_ok "scene.json has $key" "$JQ" -e --arg k "$key" 'has($k)' "$SCENE_FILE"
done
t_ok "scene.json sun, layer and ai have every field" "$JQ" -e '
  (.sun | has("elevation") and has("azimuth") and has("morning") and has("phase") and has("sunrise") and has("sunset") and has("polar")) and
  (.layer | has("enabled") and has("motion") and has("caption") and has("rain") and has("snow") and has("fog") and has("lightning") and has("heat") and has("stars") and has("wind") and has("units")) and
  (.ai | has("provider") and has("setting") and has("on") and has("critic") and has("painter") and has("keys") and
         has("imagesToday") and has("claudeToday") and has("bibleToday") and has("limit") and has("claudeLimit") and
         has("unreadable") and has("imageModel") and has("claudeModel") and has("lastError") and has("paused") and
         (.estimate | has("asOf") and has("paintingCents") and has("checkCents") and has("bibleCents") and has("unpriced")) and
         (has("engine") | not))' "$SCENE_FILE"
t_ok "scene.json ai fields have the types the panel reads" "$JQ" -e '.ai |
  ([.on, .critic, .unreadable, .keys.anthropic, .keys.gemini, .keys.openai] | all(type == "boolean")) and
  ([.imagesToday, .claudeToday, .bibleToday, .limit, .claudeLimit] | all(type == "number")) and
  ([.provider, .setting, .painter, .imageModel, .claudeModel, .lastError, .paused, .estimate.asOf, .estimate.unpriced] | all(type == "string")) and
  ([.estimate.paintingCents, .estimate.checkCents, .estimate.bibleCents] | all(type == "number" or type == "null"))' "$SCENE_FILE"
t_eq "the first frame put up says so once" "1" "$(notices)"
t_match "... with a title that says what changed" "^Bing: your wallpaper now follows the day\|" "$(head -1 "$T/notices")"
t_match "... and names the switch in the panel" "switch off Living scene in the Bing panel" "$(head -1 "$T/notices")"
t_match "... and the command" "bing-wallpaper set scene false" "$(head -1 "$T/notices")"
t_ok "... and remembers it said so" test -n "$(state_get sceneIntroduced)"
frame=$(scene .frame)
live=$(scene .background)
t_eq "the frame is this hour's" "$STATE_DIR/scene/20261210-en-US-TestPicture/frame-2026121102.jpg" "$frame"
t_eq "... a 960x540 JPEG" "960 540 JPEG" "$(magick "$frame" -format '%w %h %m' info: 2>/dev/null)"
t_match "the background is <picture>-live-HH-NNNNN.jpg (UTC hour, revision)" \
  "^$BACKGROUNDS_DIR/2026-12-10-TestPicture-en-US-live-02-[0-9]{5}\.jpg\$" "$live"
t_ok "... with the frame's pixels" cmp -s "$frame" "$live"
t_eq "... and it is on the desktop" "$live" "$(readlink -f "$CURRENT")"
t_eq "state.json records it as sceneImage" "$live" "$(state_get sceneImage)"
t_eq "the original is named" "$pic" "$(scene .original)"
t_eq "the place is the geocoded one" "here|Englewood, Colorado|geocode" "$(scene '[.clock, .place, .placeSource] | join("|")')"
t_eq "19:25 in Denver in December is night" night "$(scene .sun.phase)"
t_ok "sunrise and sunset are epochs around it" "$JQ" -e '.sun.sunrise < .at and .at < .sun.sunset + 86400 and (.sun.elevation < -10)' "$SCENE_FILE"
t_eq "the weather is this quarter-hour's" "overcast|Overcast|6.6|Open-Meteo.com" "$(scene '[.weather.sky, .weather.label, .weather.temperature, .weather.source] | map(tostring) | join("|")')"
t_eq "the picture's place and credit come from the copyright" "Fallow deer, Cheshire, England|© Ben Hall/Nature Picture Library" "$(scene '[.picturePlace, .credit] | join("|")')"
t_ok "no stars under 88% cloud, no rain, no lightning" "$JQ" -e '.layer.stars == 0 and .layer.rain == 0 and .layer.lightning == false' "$SCENE_FILE"
t_ok "the wind leans the rain: -1..1" "$JQ" -e '.layer.wind >= -1 and .layer.wind <= 1' "$SCENE_FILE"
t_ok "the layer mirrors the settings" "$JQ" -e '.layer.enabled == true and .layer.motion == true and .layer.caption == true and .layer.units == "imperial"' "$SCENE_FILE"
t_eq "local engine, no AI wanted" "local|false|" "$(scene '[.engine, .wantsAhead, .ai.provider] | map(tostring) | join("|")')"
t_eq "the filmstrip has this hour" 2026121102 "$(scene '.day[-1].hour')"
t_eq "... with a 480-wide thumbnail" "480 270" "$(magick "$(scene '.day[-1].thumb')" -format '%w %h' info: 2>/dev/null)"
if [[ $(scene .skyMask) != "" ]]; then
  t_eq "the sky mask is 960x540" "960 540" "$(magick "$(scene .skyMask)" -format '%w %h' info: 2>/dev/null)"
else
  t_result 1 "the picture's sky is found and a sky mask written"
fi
t_match "the forecast was asked for Englewood's rounded coordinates" 'latitude=39\.65&longitude=-104\.99&' "$(grep forecast "$T/fetches")"

n=$(bg_sets); stamp=$(stat -c %Y "$frame")
touch -d '@1000000000' "$frame"
t_ok "scene_sync again within the hour" scene_sync --at "$(( NOW + 600 ))"
t_eq "... sets no wallpaper" "$n" "$(bg_sets)"
t_eq "... and renders nothing" 1000000000 "$(stat -c %Y "$frame")"
t_ok "... and keeps the sky mask (stars and lightning need it)" "$JQ" -e '.skyMask != "" and .skyMask != null' "$SCENE_FILE"
touch -d "@$stamp" "$frame"

# The weather turns within the hour: a new frame, under a new name, so that
# Omarchy (which keys images by path) shows it.
cp "$SCENE_CACHE/weather.json" "$T/weather.saved"
"$JQ" -c '.current.weather_code = 63 | .current.precipitation = 2 | .current.cloud_cover = 100' "$T/weather.saved" >"$SCENE_CACHE/weather.json"
n=$(bg_sets)
t_ok "scene_sync after the weather turned" scene_sync --at "$(( NOW + 900 ))"
t_eq "... redraws the hour as rain" rain "$(scene .weather.sky)"
t_eq "... and sets it under a new name" "$(( n + 1 ))|true" "$(bg_sets)|$([[ $(readlink -f "$CURRENT") != "$live" ]] && echo true)"
t_ok "... with the new pixels" cmp -s "$(scene .frame)" "$(readlink -f "$CURRENT")"
t_eq "... and the old name is gone" "" "$(ls -- "$live" 2>/dev/null)"
cp "$T/weather.saved" "$SCENE_CACHE/weather.json"
scene_sync --at "$NOW" >/dev/null 2>&1

# ------------------------------------------------------------ next hour

t_ok "scene_sync an hour later" scene_sync --at "$(( NOW + 3600 ))"
t_match "... puts up the next hour's frame" "^$BACKGROUNDS_DIR/2026-12-10-TestPicture-en-US-live-03-[0-9]{5}\.jpg\$" "$(readlink -f "$CURRENT")"
t_eq "... and removes the last hour's" "" "$(cd "$BACKGROUNDS_DIR" && ls -- *-live-02-*.jpg 2>/dev/null)"
live3=$(readlink -f "$CURRENT")
t_eq "... and the filmstrip has both hours" "2026121102 2026121103" "$(scene '[.day[].hour] | join(" ")')"
t_eq "... without a second notice" 1 "$(notices)"
# With notify=false nothing is shown, and it is still not shown later.
write_state sceneIntroduced=""
setting notify false
scene_sync --at "$(( NOW + 3600 ))" >/dev/null 2>&1
ln -sfn "$pic" "$CURRENT"
scene_sync --at "$(( NOW + 3600 ))" >/dev/null 2>&1
t_eq "notify=false: no notice" 1 "$(notices)"
t_ok "... but it counts as said" test -n "$(state_get sceneIntroduced)"
setting notify true
ln -sfn "$live3" "$CURRENT"

# ------------------------------------------------ a wallpaper of your own

magick -size 64x36 xc:'#884422' "$T/mine.jpg"
ln -sfn "$T/mine.jpg" "$CURRENT"
n=$(bg_sets)
t_ok "scene_sync with your own wallpaper on" scene_sync --at "$(( NOW + 7200 ))"
t_eq "... leaves it alone" "$T/mine.jpg" "$(readlink -f "$CURRENT")"
t_eq "... without calling omarchy-theme-bg-set" "$n" "$(bg_sets)"
t_eq "... and tells the layer to stay hidden (background empty)" "" "$(scene .background)"
# Nothing was put up, so nothing is said, and it is still to be said later.
introduced=$(state_get sceneIntroduced) n=$(notices)
write_state sceneIntroduced=""
scene_sync --at "$(( NOW + 7200 ))" >/dev/null 2>&1
t_eq "... with no notice, as nothing of the scene is shown" "$n|" "$(notices)|$(state_get sceneIntroduced)"
write_state sceneIntroduced="$introduced"

# An older Bing picture you went back to (omarchy theme bg next) is yours too.
old_pic="$BACKGROUNDS_DIR/2026-12-09-OlderPicture-en-US.jpg"
magick -size 64x36 xc:'#224488' "$old_pic"
ln -sfn "$old_pic" "$CURRENT"
n=$(bg_sets)
t_ok "scene_sync with an older Bing picture on" scene_sync --at "$(( NOW + 7200 ))"
t_eq "... leaves it alone" "$old_pic" "$(readlink -f "$CURRENT")"
t_eq "... without calling omarchy-theme-bg-set" "$n" "$(bg_sets)"

# Today's original, as the plugin set it, is ours to replace.
ln -sfn "$pic" "$CURRENT"
t_ok "scene_sync with today's original on" scene_sync --at "$(( NOW + 7200 ))"
t_match "... replaces it with this hour's frame" "^$BACKGROUNDS_DIR/2026-12-10-TestPicture-en-US-live-04-[0-9]{5}\.jpg\$" "$(readlink -f "$CURRENT")"
live4=$(readlink -f "$CURRENT")

# A symlinked config folder (stow, a linked $HOME) still counts as ours.
mkdir -p "$T/linked"
ln -sfn "$BACKGROUNDS_DIR" "$T/linked/backgrounds"
ln -sfn "$T/linked/backgrounds/${live4##*/}" "$CURRENT"
(
  BACKGROUNDS_DIR="$T/linked/backgrounds"
  write_state image="$T/linked/backgrounds/2026-12-10-TestPicture-en-US.jpg"
  n=$(bg_sets)
  t_ok "scene_sync through a symlinked backgrounds folder" scene_sync --at "$(( NOW + 7200 ))"
  t_eq "... does not set the same frame again" "$n" "$(bg_sets)"
  t_eq "... and names the resolved path for the layer" "$(readlink -f "$CURRENT")" "$(scene .background)"
  write_state image="$pic"
)
ln -sfn "$live3" "$CURRENT"

# ------------------------------------------------- what the QML side keys on

t_ok "scene_sync" scene_sync --at "$NOW"
t_ok "scene.json has a URL-safe frame revision" "$JQ" -e '.revision | type == "string" and length > 0 and test("^[A-Za-z0-9._-]+$")' "$SCENE_FILE"
t_ok "... and every filmstrip frame has one" "$JQ" -e '[.day[].revision | type == "string" and test("^[A-Za-z0-9._-]+$")] | all' "$SCENE_FILE"
t_eq "the hour's revision is the frame's signature" "$(tr -c 'A-Za-z0-9.\n-' _ <"$(scene .frame).sig")" "$(scene .revision)"
t_ok "scene.json has the clock's UTC offset in seconds" "$JQ" -e '.utcOffset | type == "number" and . > -50400 and . < 50400' "$SCENE_FILE"
setting units auto; setting market de-DE
scene_sync --at "$NOW"
t_eq "units auto resolves to metric outside en-US" metric "$(scene .layer.units)"
setting units imperial
scene_sync --at "$NOW"
t_eq "an explicit unit passes through" imperial "$(scene .layer.units)"
setting units auto; setting market en-US

# ------------------------------------------------------- the AI gating

usage_reset() { rm -f "$SCENE_USAGE"; }
# shellcheck disable=SC2016  # jq's own $variables
unwait() { scene_ai_update 'del(.["retry-" + $p])' --arg p "$1"; }
claude_used() { scene_ai_usage | "$JQ" -r '.claude // 0'; }
bible_used() { scene_ai_usage | "$JQ" -r '.bible // 0'; }

ai_set_key anthropic <<<"sk-ant-api03-TESTKEYabcdefghijkl" 2>/dev/null
t_ok "scene_sync with an Anthropic key" scene_sync --at "$NOW"
t_eq "... asks for the AI pass (the scene bible)" true "$(scene .wantsAhead)"
t_eq "... and says which keys are stored" "true false false" "$(scene '[.ai.keys.anthropic, .ai.keys.gemini, .ai.keys.openai] | map(tostring) | join(" ")')"

# The stub logs the place (argument 8) to bible-calls and every text argument
# to bible-args.
BIBLE_CALLS="$T/bible-calls" BIBLE_ARGS="$T/bible-args"
bibles() { if [[ -f $BIBLE_CALLS ]]; then wc -l <"$BIBLE_CALLS" | tr -d ' '; else echo 0; fi; }
# shellcheck disable=SC2034  # AI_ERROR is read by lib/scene.sh
# STUB_ANSWERED=0 plays a request that never got an answer (offline);
# STUB_SPENT=1 with it, one sent in full that got no reply in time.
ai_bible() {
  printf '%s\n' "$8" >>"$BIBLE_CALLS"; printf '%s\n' "${@:3}" >>"$BIBLE_ARGS"
  echo "$(claude_used) $(bible_used)" >>"$T/bible-at-call"
  AI_ERROR="stub" AI_ANSWERED=${STUB_ANSWERED:-1} AI_SPENT=${STUB_SPENT:-${STUB_ANSWERED:-1}}
  return 1
}
setting aiDailyLimit 0
scene_sync --at "$NOW"
# The README promises that Off never calls an AI service: these and the place
# check below are privacy promises, so they fail the run.
t_eq "AI paintings a day Off: no AI pass wanted" false "$(scene .wantsAhead)"
rm -f "$BIBLE_CALLS"
scene_ahead >/dev/null 2>&1
t_ok "AI paintings a day Off: the AI pass never calls Claude (no upload to Anthropic)" test ! -s "$BIBLE_CALLS"
setting aiDailyLimit 12
rm -f "$BIBLE_CALLS" "$T/bible-at-call" "$STATE_DIR/scene/20261210-en-US-TestPicture/bible.failed"
scene_ahead >/dev/null 2>&1
t_eq "with AI on, the AI pass asks Claude for the bible once" 1 "$(wc -l <"$BIBLE_CALLS" 2>/dev/null | tr -d ' ')"
t_eq "... after taking its share of Claude requests and bible tries" "1 1" "$(head -1 "$T/bible-at-call")"
t_eq "... with the picture's place" "Cheshire, England" "$(head -1 "$BIBLE_CALLS")"
t_eq "... which took its share of today's Claude requests and bible tries" "1 1" "$(claude_used) $(bible_used)"
t_ok "... and a failure is remembered, not retried every tick" test -e "$STATE_DIR/scene/20261210-en-US-TestPicture/bible.failed"
# No answer at all (offline): not the picture's fault, so asked again in an hour.
rm -f "$BIBLE_CALLS" "$STATE_DIR/scene/20261210-en-US-TestPicture/bible.failed"
STUB_ANSWERED=0 scene_ahead >/dev/null 2>&1
t_not "no answer from Claude is not a failure for the picture" test -e "$STATE_DIR/scene/20261210-en-US-TestPicture/bible.failed"
t_eq "... and a request that never reached Anthropic gives its share back" "1 1" "$(claude_used) $(bible_used)"
STUB_ANSWERED=0 scene_ahead >/dev/null 2>&1
t_eq "... but Claude is left alone for an hour" 1 "$(wc -l <"$BIBLE_CALLS" 2>/dev/null | tr -d ' ')"
scene_sync --at "$NOW"
t_eq "... and no AI pass is asked for meanwhile" false "$(scene .wantsAhead)"
unwait anthropic
# Without a map place from Bing, the user's own place must not stand in.
write_state mapPlace=""
rm -f "$BIBLE_CALLS" "$BIBLE_ARGS" "$STATE_DIR/scene/20261210-en-US-TestPicture/bible.failed"
scene_ahead >/dev/null 2>&1
t_ok "the bible is asked for without a map place" test -s "$BIBLE_ARGS"
t_not "... and the request never names the user's own place" grep -qs "Englewood" "$BIBLE_ARGS"
write_state mapPlace="Cheshire, England"
# Two tries at a bible a day, whatever happens to them.
usage_reset
rm -f "$BIBLE_CALLS"
for i in 1 2 3; do
  rm -f "$STATE_DIR/scene/20261210-en-US-TestPicture/bible.failed"
  STUB_ANSWERED=0 STUB_SPENT=1 scene_ahead >/dev/null 2>&1
  unwait anthropic
done
t_eq "three passes at a bible sent in full with no reply: two tries a day" "2 2 2" "$(bibles) $(bible_used) $(claude_used)"
scene_sync --at "$NOW"
t_eq "... then no AI pass is asked for" false "$(scene .wantsAhead)"
usage_reset
rm -f "$BIBLE_CALLS"
STUB_ANSWERED=0 STUB_SPENT=0 scene_ahead >/dev/null 2>&1
t_eq "a bible request that never reached Anthropic counts nothing" "1 0 0" "$(bibles) $(bible_used) $(claude_used)"
unwait anthropic
usage_reset

# Keyframes. The stub paints a flat frame (STUB_OK=1) or fails; STUB_ANSWERED
# says whether the provider answered at all, STUB_THEN runs after the call.
ai_set_key gemini <<<"AIzaSyTESTKEYabcdefghijklmnop" 2>/dev/null
RELIGHT_LOG="$T/relight-calls"
ai_relight() {
  echo "$3" >>"$RELIGHT_LOG"
  images >>"$T/images-at-call"
  AI_ANSWERED=${STUB_ANSWERED:-1} AI_SPENT=${STUB_SPENT:-${STUB_ANSWERED:-1}} AI_FAIL_KIND=${STUB_KIND:-error} AI_ERROR=stub
  [[ ${STUB_OK:-0} == 1 ]] && magick -size 1920x1080 xc:'#556677' "$5"
  [[ -n ${STUB_THEN:-} ]] && eval "$STUB_THEN"
  [[ ${STUB_OK:-0} == 1 ]]
}
relight_stub=$(declare -f ai_relight)
relights() { if [[ -f $RELIGHT_LOG ]]; then wc -l <"$RELIGHT_LOG" | tr -d ' '; else echo 0; fi; }
images() { scene_ai_usage | "$JQ" -r '.images // 0'; }
scene_sync --at "$NOW"
t_eq "with an image key and frames to paint, the AI pass is wanted" "true|gemini" "$(scene '[.wantsAhead, .ai.provider] | map(tostring) | join("|")')"
# Bing's next picture overdue (late, or Bing could not be asked): it may land
# any minute, so the outgoing picture gets this hour at most, not a day.
n=$(scene_plan "$NOW" | wc -l | tr -d ' ')
write_state nextImage=$(( NOW - 600 ))
t_eq "with the next picture overdue, only this hour is planned" "1" "$(scene_plan "$NOW" | wc -l | tr -d ' ')"
t_ok "... where the rest of the day was planned before" test "$n" -gt 1
write_state nextImage=1797000000
STUB_ANSWERED=0 scene_ahead >/dev/null 2>&1
t_eq "a keyframe request that got no answer was sent once" 1 "$(relights)"
t_eq "... after taking its share of today's paintings" 1 "$(head -1 "$T/images-at-call")"
t_eq "... which it gave back, as it never reached the provider" 0 "$(images)"
t_eq "... and leaves the provider alone for an hour" "" "$(scene_ai_provider)"
STUB_ANSWERED=0 scene_ahead >/dev/null 2>&1
t_eq "... so the next pass sends nothing" 1 "$(relights)"
unwait gemini
STUB_ANSWERED=1 scene_ahead >/dev/null 2>&1
t_eq "a refused request counts against the budget" 1 "$(images)"
unwait gemini
STUB_ANSWERED=0 STUB_SPENT=1 scene_ahead >/dev/null 2>&1
t_eq "one sent in full with no reply in time counts too (the provider may bill it)" 2 "$(images)"
t_eq "... and the provider is left alone for an hour" "" "$(scene_ai_provider)"
unwait gemini
# The scene's AI turned off while the pass paints: nothing more is sent. The
# panel changes settings from another process, so this does too: the pass
# sees only what it reads back from shell.json.
n=$(relights)
STUB_OK=1 STUB_THEN='( setting aiDailyLimit 0 )' scene_ahead >/dev/null 2>&1
t_eq "AI paintings a day set to Off during the pass stops it after the frame in hand" "$(( n + 1 ))" "$(relights)"
t_eq "... which counts once" 3 "$(images)"
setting aiDailyLimit 12
# The critic sends the first try back, and meanwhile the user turns the AI or
# the scene off, or lowers the limit: no second upload, and no critic call
# with the scene off.
picdir="$STATE_DIR/scene/20261210-en-US-TestPicture"
echo '{}' >"$picdir/bible.json"
CRITIC_LOG="$T/critic-calls"
saved_ai=$(declare -f ai_prompt ai_critic)
ai_prompt() { echo "repaint" >"$8"; }
# The critic stub sends every painting back (CRITIC_RC=1) unless told
# otherwise; CRITIC_SPENT=0 plays a check that never reached Anthropic.
ai_critic() {
  echo x >>"$CRITIC_LOG"; claude_used >>"$T/claude-at-call"; AI_SPENT=${CRITIC_SPENT:-1}; echo "Keep the towers"
  [[ -n ${CRITIC_THEN:-} ]] && eval "$CRITIC_THEN"
  return "${CRITIC_RC:-1}"
}
critics() { if [[ -f $CRITIC_LOG ]]; then wc -l <"$CRITIC_LOG" | tr -d ' '; else echo 0; fi; }
stubs_ai=$(declare -f ai_prompt ai_critic)
ai_set_key anthropic <<<"sk-ant-api03-TESTKEYabcdefghijkl" 2>/dev/null
for change in "aiProvider off" "scene false" "aiDailyLimit $(( $(images) + 1 ))" "aiDailyLimit 0"; do
  n=$(relights)
  STUB_OK=1 CRITIC_THEN="( setting $change )" scene_ahead >/dev/null 2>&1
  t_eq "set $change while the critic judges: no second upload" "$(( n + 1 ))" "$(relights)"
  setting aiProvider auto; setting scene true; setting aiDailyLimit 12
done
n=$(relights); c=$(critics)
STUB_OK=1 STUB_THEN='( setting scene false )' scene_ahead >/dev/null 2>&1
t_eq "set scene false while a frame is painted: no critic, no second upload" "$(( n + 1 )) $c" "$(relights) $(critics)"
setting scene true
scene_sync --at "$NOW" >/dev/null 2>&1
rm -f "$picdir/bible.json" "$CONFIG_HOME/bing-wallpaper/keys/anthropic"
eval "$saved_ai"
n=$(relights) i=$(images)
STUB_OK=1 scene_ahead >/dev/null 2>&1
t_ok "the pass paints the rest of the day" test "$(relights)" -gt "$n"
t_eq "... one count each" "$(( i + $(relights) - n ))" "$(images)"
scene_sync --at "$NOW"
t_eq "with every frame painted, no AI pass is asked for" false "$(scene .wantsAhead)"
t_ok "... and no AI scratch directory is left behind" bash -c "! compgen -G '$XDG_RUNTIME_DIR/bing-ai.*' >/dev/null"

# ------------------------------------------------ the day's AI allowance

saved_ai=$(declare -f ai_prompt ai_critic)
eval "$stubs_ai"
ai_set_key anthropic <<<"sk-ant-api03-TESTKEYabcdefghijkl" 2>/dev/null
# Today's use cleared and every keyframe to paint again, with a bible.
fresh() {
  usage_reset
  rm -f "$picdir"/key-* "$RELIGHT_LOG" "$CRITIC_LOG" "$BIBLE_CALLS" "$T/images-at-call" "$T/claude-at-call"
  echo '{}' >"$picdir/bible.json"
}

# Every request takes its share before it is sent, and keeps it unless it
# provably never reached the provider.
fresh; setting aiDailyLimit 12
STUB_OK=1 STUB_THEN='( setting aiDailyLimit 0 )' scene_ahead >/dev/null 2>&1
t_eq "set aiDailyLimit 0 while a frame is painted: no check, no second upload" "1 0" "$(relights) $(critics)"
fresh; setting aiDailyLimit 12
# A pass in a subshell needs the AI pass's lock, which this shell holds.
exec 6>&-
( STUB_OK=1 STUB_THEN='kill -KILL $BASHPID' scene_ahead ) >/dev/null 2>&1
t_eq "a pass killed while a painting is on its way keeps its share" "1 1" "$(relights) $(images)"
fresh; setting aiDailyLimit 1
CRITIC_SPENT=0 CRITIC_RC=2 STUB_OK=1 scene_ahead >/dev/null 2>&1
t_eq "a check takes its share of Claude requests before it is sent" 1 "$(head -1 "$T/claude-at-call")"
t_eq "... and one that cost nothing gives it back (the frame stands)" "1 1 0 1" \
  "$(relights) $(critics) $(claude_used) $(cd "$picdir" && ls key-*.jpg | wc -l | tr -d ' ')"

# Fails closed: a share that cannot be taken sends nothing.
fresh; setting aiDailyLimit 12
take_unwritable() { local MV=false; scene_ai_take images; }
t_not "a share that cannot be written is not taken" take_unwritable
exec 6>&-
( MV=false; STUB_OK=1 scene_ahead ) >/dev/null 2>&1
t_eq "... and nothing is sent" "0 0" "$(relights) $(images)"
( exec 5>"$SCENE_USAGE_LOCK"; flock 5; : >"$T/held"; exec "$(type -P sleep)" 30 ) &
holder=$!
while [[ ! -e $T/held ]]; do :; done
SCENE_USAGE_LOCK_WAIT=1 STUB_OK=1 scene_ahead >/dev/null 2>&1
t_eq "with today's record locked by someone else, nothing is sent" "0 0" "$(relights) $(images)"
kill "$holder"; wait "$holder" 2>/dev/null
rm -f "$T/held"
echo 'not json' >"$SCENE_USAGE"; touch -d "@$NOW" "$SCENE_USAGE"
t_eq "an unreadable record written today: no painting until tomorrow" "" "$(scene_ai_provider)"
scene_sync --at "$NOW" >/dev/null 2>&1
t_eq "... and scene.json says why" "true|false" "$(scene '[.ai.unreadable, .wantsAhead] | map(tostring) | join("|")')"
scene_ai_note lastError ""
t_ok "... a note repairs it into a record that still waits" "$JQ" -e '.unreadable == true and .images == 48' "$SCENE_USAGE"
echo 'not json' >"$SCENE_USAGE"; touch -d "@$(( NOW - 86400 ))" "$SCENE_USAGE"
t_eq "one last written yesterday starts the day fresh" gemini "$(scene_ai_provider)"
printf '{"date":"%s","images":"3"}' "$(scene_ai_today)" >"$SCENE_USAGE"; touch -d "@$NOW" "$SCENE_USAGE"
t_eq "a count that is not a number fails closed" "" "$(scene_ai_provider)"

# The caps.
fresh; setting aiDailyLimit 4
scene_ai_update '.images = 3'
STUB_OK=1 scene_ahead >/dev/null 2>&1
t_eq "the critic sends back the day's last painting: no second try" "1 4" "$(relights) $(images)"
t_eq "... nothing kept, nothing given up on for good" "" "$(cd "$picdir" && ls key-* 2>/dev/null)"
t_match "... and the panel says why" "today's AI paintings are used" "$(scene_ai_usage | "$JQ" -r .lastError)"
fresh; setting aiDailyLimit 2
for i in 1 2 3; do STUB_OK=1 scene_ahead >/dev/null 2>&1; done
t_eq "at 2 a day with every painting sent back, three passes: 2 paintings, 2 checks" "2 2 2 2" \
  "$(relights) $(critics) $(images) $(claude_used)"
fresh; setting aiDailyLimit 1
scene_ai_update '.claude = 3'
STUB_OK=1 scene_ahead >/dev/null 2>&1
t_eq "with today's Claude requests used, a painting stands without a check" "1 0 1" \
  "$(relights) $(critics) $(cd "$picdir" && ls key-*.jpg | wc -l | tr -d ' ')"
usage_reset; setting aiDailyLimit 5
for i in $(seq 12); do scene_ai_take images & done
wait
t_eq "12 shares taken at once at 5 a day: exactly 5" 5 "$(images)"

# Off sends nothing, keys or not.
fresh; rm -f "$picdir/bible.json"
ai_set_key openai <<<"sk-proj-TESTKEYabcdefghijklmnop" 2>/dev/null
setting aiDailyLimit 0
scene_sync --at "$NOW" >/dev/null 2>&1
t_eq "Off with all three keys stored: no AI pass wanted" "false|false" "$(scene '[.wantsAhead, .ai.on] | map(tostring) | join("|")')"
STUB_OK=1 scene_ahead >/dev/null 2>&1
t_eq "... and the pass sends nothing to any AI service" "0 0 0" "$(relights) $(bibles) $(critics)"
setting scene false; setting aiDailyLimit 12
# A forecast that is due, so a request would be made if the scene were on.
touch -d "@$(( $(date +%s) - 7200 ))" "$SCENE_CACHE/weather.json"
rm -f "$SCENE_CACHE/weather.attempt"
n=$(wc -l <"$T/fetches")
scene_sync --at "$NOW" >/dev/null 2>&1
STUB_OK=1 scene_ahead >/dev/null 2>&1
t_eq "scene=false: no requests and no AI at all" "$n 0 0 0" "$(wc -l <"$T/fetches") $(relights) $(bibles) $(critics)"
setting scene true
rm -f "$CONFIG_HOME/bing-wallpaper/keys/openai"

# The day turns at midnight on this computer.
setting aiDailyLimit 5
printf '{"date":"2000-01-01","images":99,"claude":99,"bible":2}' >"$SCENE_USAGE"
t_eq "another day's record reads as a fresh day" "0 0 0" "$(scene_ai_usage | "$JQ" -r '"\(.images) \(.claude) \(.bible)"')"
scene_ai_update '.images = 5'
t_eq "at the cap, no painting" "" "$(scene_ai_provider)"
t_eq "... until midnight" gemini "$(NOW=$(( NOW + 86400 )) scene_ai_provider)"
printf '{"date":"%s","images":5,"claude":0,"bible":0}' "$(NOW=$(( NOW + 86400 )) scene_ai_today)" >"$SCENE_USAGE"
t_eq "a record dated tomorrow (the clock was set back) still counts" 5 "$(images)"
# The panel runs the script with no TZ, a terminal may have one: both must
# agree on which day it is, or ai-key from a terminal could clear the count.
t_eq "TZ in the environment does not move the AI day" \
  "$(NOW=$(( NOW + 43200 )) scene_ai_today)" "$(NOW=$(( NOW + 43200 )) TZ=Pacific/Kiritimati scene_ai_today)"
usage_reset

# A new key lifts the day's pause and keeps the count: the real command.
eval "$(sed -n '/^cmd_ai_key() {/,/^}/p' "$SCRIPT")"
need() { :; }
scene_ai_update '.["paused-gemini"] = "the gemini key was rejected" | .images = 2'
cmd_ai_key gemini <<<"AIzaSyTESTKEYabcdefghijklmnop" 2>/dev/null
t_eq "ai-key gemini lifts the pause and keeps today's count" "|2" "$(scene_ai_usage | "$JQ" -r '"\(.["paused-gemini"] // "")|\(.images)"')"

# The estimate: a model with no price gets none, and the limit still paints.
setting aiModel gemini-future-9
scene_sync --at "$NOW" >/dev/null 2>&1
t_eq "a model with no price: no estimate, and it still paints" "null|gemini-future-9|gemini" \
  "$(scene '[.ai.estimate.paintingCents, .ai.estimate.unpriced] | map(tostring) | join("|")')|$(scene_ai_provider)"
setting aiModel auto

# `ai-key status`.
ai_set_key openai <<<"sk-proj-TESTKEYabcdefghijklmnop" 2>/dev/null
setting aiDailyLimit 8; setting aiCritic true
printf '{"date":"%s","images":3,"claude":4,"bible":1}' "$(scene_ai_today)" >"$SCENE_USAGE"
out=$(PIC_DIR="$T/nowhere" scene_ai_status)
t_match "ai-key status: today's use" "Today: 3 of 8 paintings, 4 of 10 Claude requests" "$out"
t_match "... and what it costs, at 4K" 'about \$0\.57 so far, about \$1\.32 if all 8 are used \(December 2026 list prices' "$out"
out=$(scene_ai_status)
t_match "... at 2K for a smaller picture" 'about \$0\.39 so far, about \$0\.84 if all 8 are used' "$out"
t_eq "... with the scene off" "The living scene is off, so no AI is used (bing-wallpaper set scene true)" "$(SETTINGS[scene]=false; scene_ai_status)"
t_match "... with the AI off" "^AI paintings a day: off, so nothing is sent" "$(SETTINGS[aiDailyLimit]=0; scene_ai_status)"
t_match "... with an unpriced model" "Estimated cost: none for gemini-future-9; the limit still applies" "$(SETTINGS[aiModel]=gemini-future-9; scene_ai_status)"
t_match "... with AI provider None, as the panel says it" "AI provider is None, so nothing is painted \(bing-wallpaper set aiProvider auto" \
  "$(SETTINGS[aiProvider]=off; scene_ai_status)"
t_match "... with only a Claude key" "Claude writes the captions; for paintings, store an image key" \
  "$(ai_has_key() { [[ $1 == anthropic ]]; }; scene_ai_status)"
t_match "... with no key" "Nothing is sent until a key is stored" "$(ai_has_key() { return 1; }; scene_ai_status)"
printf '{"date":"%s","images":3,"claude":5,"bible":2}' "$(scene_ai_today)" >"$SCENE_USAGE"
t_match "... with both bible tries made, the day is never below what is spent" \
  'about \$0\.69 so far, about \$1\.44 if all 8 are used' "$(PIC_DIR="$T/nowhere" scene_ai_status)"
t_match "storing a key says what it may use" 'paint up to 8 pictures a day with gemini \(about \$0\.88 a day' "$(PIC_DIR="$T/nowhere" scene_ai_consent gemini)"
t_match "... and for Claude, within the same allowance" "at most 10 Claude requests a day at 8 paintings" "$(scene_ai_consent anthropic)"
t_match "... and that nothing is sent while Off" "^AI paintings a day is Off" "$(SETTINGS[aiDailyLimit]=0; scene_ai_consent gemini)"
usage_reset
rm -f "$CONFIG_HOME/bing-wallpaper/keys/openai" "$picdir/bible.json"
eval "$saved_ai"
setting aiDailyLimit 12

unset -f ai_relight
rm -f "$CONFIG_HOME/bing-wallpaper/keys/anthropic" "$CONFIG_HOME/bing-wallpaper/keys/gemini"

# ------------------------------------------------------------ heat haze

# Sydney, early afternoon at NOW, with a forecast that answers for it.
heat_at() {  # FEELS CODE [COVER%] -> "layer.heat weather.feelsLike"
  "$JQ" --argjson f "$1" --argjson c "$2" --argjson cv "${3:-10}" --argjson now "$NOW" '
    .current.time = $now | .current.apparent_temperature = $f | .current.weather_code = $c | .current.cloud_cover = $cv
    | .hourly.apparent_temperature = [.hourly.time[] | $f] | .hourly.weather_code = [.hourly.time[] | $c]
    | .hourly.cloud_cover = [.hourly.time[] | $cv]' \
    "$FIX/forecast-englewood.json" >"$SCENE_CACHE/weather.json"
  printf '%s' "-33.87,151.21" >"$SCENE_CACHE/weather.key"
  scene_sync --at "$NOW" >/dev/null 2>&1
  scene '"\(.layer.heat) \(.weather.feelsLike)"'
}
setting sceneLocation "-33.87,151.21"
cp "$SCENE_CACHE/weather.json" "$T/weather.before-heat"
t_eq "heat haze: none at a feels-like of 30 C" "0 30" "$(heat_at 30 0)"
t_eq "heat haze: it starts at 35 C (95 F)" "0 35" "$(heat_at 35 0)"
t_eq "heat haze: half at 38.5 C" "0.5 38.5" "$(heat_at 38.5 0)"
t_eq "heat haze: full from 42 C (108 F)" "1 45" "$(heat_at 45 0)"
t_eq "heat haze: under a partly cloudy sky too" "1 45" "$(heat_at 45 2 50)"
t_eq "heat haze: not under an overcast sky" "0 45" "$(heat_at 45 3 95)"
for a in "$SCENE_DIR"/*/analysis.env; do cp "$a" "$a.keep"; sed -i 's/^skyOk=.*/skyOk=0/' "$a"; done
t_eq "heat haze: not over a picture with no sky (a close-up)" "0 45" "$(heat_at 45 0)"
for a in "$SCENE_DIR"/*/analysis.env; do mv "$a.keep" "$a"; done
t_eq "heat haze: ... and back when the sky is" "1 45" "$(heat_at 45 0)"
t_eq "heat haze: not in the rain, however hot" "0 45" "$(heat_at 45 61)"
t_eq "heat haze: nor in fog" "0 45" "$(heat_at 45 45)"
t_eq "heat haze: nor at night" "0" "$(NOW_SAVED=$NOW; NOW=$(( NOW + 43200 )); heat_at 45 0 | cut -d' ' -f1; NOW=$NOW_SAVED)"
"$JQ" 'del(.current.apparent_temperature, .hourly.apparent_temperature)' "$FIX/forecast-englewood.json" >"$T/nofeels.json"
"$JQ" '.current.time = '"$NOW"' | .current.weather_code = 0 | .current.cloud_cover = 10' "$T/nofeels.json" >"$SCENE_CACHE/weather.json"
scene_sync --at "$NOW" >/dev/null 2>&1
t_eq "heat haze: none from a forecast without a feels-like" "0 null" "$(scene '"\(.layer.heat) \(.weather.feelsLike)"')"
cp "$T/weather.before-heat" "$SCENE_CACHE/weather.json"
printf '%s' "39.65,-104.99" >"$SCENE_CACHE/weather.key"
setting sceneLocation "Englewood, CO"

# ------------------------------------------- a shell.json it cannot read
# No settings to act on: the scene stays exactly as it is.
sets_before=$(bg_sets) json_before=$(cksum <"$SCENE_FILE")
(setting scene false; load_settings; SETTINGS_UNREADABLE=1; scene_sync --at "$(( NOW + 7200 ))")
t_eq "with a shell.json it cannot read, scene_sync changes nothing" "$sets_before|$json_before" \
  "$(bg_sets)|$(cksum <"$SCENE_FILE")"
setting scene true

# ------------------------------------------------------- turning it off

ln -sfn "$live3" "$CURRENT"
setting scene false
t_ok "scene_sync with the scene off" scene_sync --at "$NOW"
t_eq "... writes the disabled form" "false|off" "$(scene '[.enabled, .reason] | map(tostring) | join("|")')"
t_eq "... puts the original picture back" "$pic" "$(readlink -f "$CURRENT")"
t_eq "... removes every live frame from the backgrounds" "" "$(cd "$BACKGROUNDS_DIR" && ls -- *-live-*.jpg 2>/dev/null)"
t_eq "... and clears sceneImage" "" "$(state_get sceneImage)"
# shellcheck disable=SC2034  # read by lib/scene.sh
setting scene true

mkdir -p "$T/nomagick"
for tool in date mkdir mktemp; do ln -s "$(command -v "$tool")" "$T/nomagick/$tool"; done
# shellcheck disable=SC2123  # a PATH without ImageMagick is the point
(PATH="$T/nomagick"; scene_sync --at "$NOW")
t_eq "without ImageMagick the scene says why" "false|imagemagick-missing" "$(scene '[.enabled, .reason] | map(tostring) | join("|")')"
# A frame still up while scene.json says something else (ImageMagick went
# missing after it was put up): switching the scene off puts the picture back.
scene_sync --at "$NOW" >/dev/null 2>&1
t_match "a frame is up again" "-live-[0-9]{2}-[0-9]{5}\.jpg\$" "$(readlink -f "$CURRENT")"
# shellcheck disable=SC2123  # a PATH without ImageMagick is the point
(PATH="$T/nomagick"; scene_sync --at "$NOW")
t_eq "... and stays up while ImageMagick is missing" "imagemagick-missing" \
  "$(scene .reason)$(readlink -f "$CURRENT" | grep -qE -- '-live-[0-9]{2}-[0-9]{5}\.jpg$' || echo ' (no frame)')"
setting scene false
scene_sync --at "$NOW" >/dev/null 2>&1
t_eq "the scene switched off after another reason still puts the picture back" "$pic|off|" \
  "$(readlink -f "$CURRENT")|$(scene .reason)|$(cd "$BACKGROUNDS_DIR" && ls -- *-live-*.jpg 2>/dev/null)"
# Another picture's folder still goes two days after, with the scene off.
mkdir -p "$SCENE_DIR/20261201-en-US-Old"
touch -d '-3 days' "$SCENE_DIR/20261201-en-US-Old"
scene_sync --at "$NOW" >/dev/null 2>&1
t_not "... and old folders are still pruned while it is off" test -d "$SCENE_DIR/20261201-en-US-Old"
# Scratch: a painting the AI pass is holding for the critic stays; one a
# killed pass left behind a while ago goes.
: >"$PIC_DIR/key-day-clear.jpg.new.jpg"
: >"$PIC_DIR/key-dusk-rain.jpg.new.jpg"
touch -d '-20 minutes' "$PIC_DIR/key-dusk-rain.jpg.new.jpg"
scene_sync --at "$NOW" >/dev/null 2>&1
t_eq "a painting held for the critic stays, a stale one goes" "kept|gone" \
  "$([[ -e $PIC_DIR/key-day-clear.jpg.new.jpg ]] && echo kept || echo gone)|$([[ -e $PIC_DIR/key-dusk-rain.jpg.new.jpg ]] && echo kept || echo gone)"
rm -f -- "$PIC_DIR"/key-*.new.jpg
# The original gone (deleted from the backgrounds by hand) while a frame is
# up: switching the scene off leaves that frame on screen, not a wallpaper of
# nothing, until the picture is back.
setting scene true
scene_sync --at "$NOW" >/dev/null 2>&1
frame=$(readlink -f "$CURRENT")
mv "$pic" "$T/pic.away"
setting scene false
scene_sync --at "$NOW" >/dev/null 2>&1
t_eq "with the original gone, switching the scene off keeps the frame on screen" "ok|$frame" \
  "$(readlink -e "$CURRENT" >/dev/null && echo ok)|$(readlink -f "$CURRENT")"
mv "$T/pic.away" "$pic"
scene_sync --at "$NOW" >/dev/null 2>&1
t_eq "... and once it is back, it goes up and the frame goes" "$pic|" \
  "$(readlink -f "$CURRENT")|$(cd "$BACKGROUNDS_DIR" && ls -- *-live-*.jpg 2>/dev/null)"
setting scene true

# ------------------------------------------------ Bing's homepage model

m=$(scene_bing_model en-US 20261210)
t_eq "scene_bing_model: coordinates from the map link" "53.238113 -2.534574" "$("$JQ" -r '"\(.lat) \(.lon)"' <<<"$m")"
t_eq "scene_bing_model: the place from the map link" "Cheshire, England" "$("$JQ" -r .mapPlace <<<"$m")"
t_eq "scene_bing_model: the headline" "Breath of the wild" "$("$JQ" -r .headline <<<"$m")"
t_not "scene_bing_model: control characters are gone from the story" grep -q $'\a' <<<"$("$JQ" -r .description <<<"$m")"
t_eq "scene_bing_model: one request a day" 1 "$(grep -c 'hp/api/model' "$T/fetches")"
m=$(scene_bing_model en-US 20261209)
t_not "scene_bing_model: no markup or escapes survive in the place" grep -q '[<>%]' <<<"$("$JQ" -r .mapPlace <<<"$m")"
m=$(scene_bing_model en-US 20261208)
t_eq "scene_bing_model: no map link, no coordinates" "|" "$("$JQ" -r '"\(.lat)|\(.lon)"' <<<"$m")"

# ------------------------------------------------------------- the story

t_eq "scene_sync filled today's story from Bing" "20261210-en-US-TestPicture|Breath of the wild|53.238113" \
  "$(state_get storyFor)|$(state_get headline)|$(state_get lat)"
# A new picture Bing's homepage does not know yet: the old story must go.
pic2="$BACKGROUNDS_DIR/2026-12-11-Other-en-US.jpg"
cp "$pic" "$pic2"
write_state image="$pic2" imageId=20261211-en-US-Other
scene_sync --at "$NOW" >/dev/null 2>&1
t_eq "a picture without a story clears the last one's" "|||" \
  "$(state_get headline)|$(state_get lat)|$(state_get lon)|$(state_get mapPlace)"
t_eq "... and asks again later (no storyFor yet)" "" "$(state_get storyFor)"
# The scene bible is written once: it waits for the story, for a while, and
# the keyframes (painted once, following it) wait with it.
ai_set_key anthropic <<<"sk-ant-api03-TESTKEYabcdefghijkl" 2>/dev/null
ai_set_key gemini <<<"AIzaSyTESTKEYabcdefghijklmnop" 2>/dev/null
setting aiDailyLimit 48
usage_reset
eval "$relight_stub"
scene_sync --at "$NOW" >/dev/null 2>&1
t_eq "... and the scene bible waits for it" false "$(scene .wantsAhead)"
picdir2="$STATE_DIR/scene/20261211-en-US-Other"
rm -f "$RELIGHT_LOG" "$BIBLE_CALLS"
STUB_OK=1 scene_ahead >/dev/null 2>&1
t_eq "... and so do the keyframes, even with an image key" "0 0" "$(relights) $(bibles)"
t_eq "... nothing painted for the picture yet" "" "$(cd "$picdir2" && ls key-*.jpg 2>/dev/null)"
# A bible today's allowance cannot pay for holds nothing back.
scene_ai_update '.bible = 2 | .claude = 2'
scene_sync --at "$NOW" >/dev/null 2>&1
t_eq "... unless today's bible tries are used: then the keyframes go ahead" true "$(scene .wantsAhead)"
usage_reset
write_state storyClearedAt="$(( NOW - 10800 ))"
scene_sync --at "$NOW" >/dev/null 2>&1
t_eq "... but not past three hours" true "$(scene .wantsAhead)"
# The stub bible fails as answered: final, and the keyframes go ahead.
STUB_OK=1 scene_ahead >/dev/null 2>&1
t_eq "... then the bible is asked for first" 1 "$(bibles)"
t_eq "... and the keyframes follow" "3 key-dawn-clear.jpg key-night-overcast.jpg key-sunrise-clear.jpg" "$(relights) $(cd "$picdir2" && echo key-*.jpg)"
# Claude unreachable holds no keyframe back: they go ahead without the bible.
rm -f "$picdir2"/key-*.jpg "$picdir2/bible.failed" "$RELIGHT_LOG"
scene_ai_wait anthropic
STUB_OK=1 scene_ahead >/dev/null 2>&1
t_ok "with Claude left alone for an hour, keyframes are still painted" test "$(relights)" -gt 0
unwait anthropic
unset -f ai_relight
rm -f "$CONFIG_HOME/bing-wallpaper/keys/anthropic" "$CONFIG_HOME/bing-wallpaper/keys/gemini"
setting aiDailyLimit 12
# A picture older than Bing's homepage week will never get one: settled.
pic3="$BACKGROUNDS_DIR/2026-12-01-Old-en-US.jpg"
cp "$pic" "$pic3"
# The last request for the model was over an hour ago, so one would be
# allowed; the cached copy already says the day is gone.
touch -d "@$(( $(date +%s) - 7200 ))" "$SCENE_CACHE/model-en-US.json.attempt"
n=$(grep -c 'hp/api/model' "$T/fetches")
write_state image="$pic3" imageId=20261201-en-US-Old
scene_sync --at "$NOW" >/dev/null 2>&1
t_eq "a picture older than Bing's week is settled without a story" "20261201-en-US-Old|" \
  "$(state_get storyFor)|$(state_get headline)"
t_eq "... without asking Bing" "$n" "$(grep -c 'hp/api/model' "$T/fetches")"
scene_sync --at "$NOW" >/dev/null 2>&1
t_eq "... and not asked about again" "$n" "$(grep -c 'hp/api/model' "$T/fetches")"
# The scene switched on after a picture arrived: the story still comes.
write_state image="$pic" imageId=20261210-en-US-TestPicture
scene_sync --at "$NOW" >/dev/null 2>&1
t_eq "... and the next picture with a story gets its own" "20261210-en-US-TestPicture|Cheshire, England" \
  "$(state_get storyFor)|$(state_get mapPlace)"
# `bing-wallpaper day` does not borrow the last picture's story either.
write_state storyFor="" storyCleared="" headline="Last picture's" lat=1 lon=1 mapPlace="Elsewhere"
scene_day_sheet "$T/today.jpg" "" >/dev/null 2>&1
t_eq "scene_day_sheet fetches the picture's own story first" "Breath of the wild|Cheshire, England" \
  "$(state_get headline)|$(state_get mapPlace)"

# ------------------------------------------------------------- the day

t_ok "scene_day_sheet renders today as a contact sheet" scene_day_sheet "$T/today.jpg" ""
t_match "... a JPEG" '^[0-9]+ [0-9]+ JPEG$' "$(magick "$T/today.jpg" -format '%w %h %m' info: 2>/dev/null)"

# ------------------------------------------------- a fetch with the scene on
# A new picture with the theme on: this hour's frame of it goes up first and
# the theme follows, so the wallpaper never points at the last picture's frame
# after that file is gone (the living layer hides itself on a dangling link).
for fn in cmd_fetch apply_theme_and_background; do
  body=$(sed -n "/^$fn() {/,/^}/p" "$SCRIPT")
  [[ -n $body ]] || { echo "Bail out! $fn not found in $SCRIPT"; exit 1; }
  eval "$body"
done
# shellcheck disable=SC2034  # read by cmd_fetch
THEME_NAME=bing LOCK_FILE="$T/fetch.lock"
pic4="$BACKGROUNDS_DIR/2026-12-11-NextPicture-en-US.jpg"
magick "$pic" -flop "$pic4"
need() { :; }
effective_mode() { echo dark; }
screensaver_signature() { :; }
effective_screensaver_style() { :; }
sync_screensaver() { :; }
sync_lock_screen() { :; }
check_update() { :; }
fetch_metadata() { echo '[{"startdate":"20261211"},{"startdate":"20261210"}]'; }
# Today's is the next picture; yesterday's, the test picture.
# shellcheck disable=SC2034  # read by cmd_fetch
parse_image_meta() {
  if [[ $1 == *20261210* ]]; then
    META_FULLSTART=202612100800 META_URLBASE="/th?id=OHR.TestPicture_EN-US0" META_TITLE="Test picture"
    META_COPYRIGHT="Somewhere (© Someone)" META_LINK="" META_ID=20261210-en-US-TestPicture
    META_DATE=2026-12-10 META_IMAGE="$pic"
    return 0
  fi
  META_FULLSTART=202612110800 META_URLBASE="/th?id=OHR.NextPicture_EN-US0" META_TITLE="Next picture"
  META_COPYRIGHT="Somewhere (© Someone)" META_LINK="" META_ID=20261211-en-US-NextPicture
  META_DATE=2026-12-11 META_IMAGE="$pic4"
}
next_image_epoch() { echo $(( NOW + 86400 )); }
next_mode_flip() { :; }
build_theme() { return 0; }
sync_archive() { :; }
prune_backgrounds() { :; }
# What the living layer checks: does the wallpaper link lead to a file?
omarchy-theme-set() {
  if readlink -e "$CURRENT" >/dev/null; then echo "ok $(readlink -f "$CURRENT")"; else echo dangling; fi >>"$T/theme-set"
}
setting scene true
setting applyTheme true
load_settings
write_state image="$pic" imageId=20261210-en-US-TestPicture sceneImage=""
scene_sync --at "$NOW" >/dev/null 2>&1
old_live=$(readlink -f "$CURRENT")
t_match "before the fetch, the last picture's frame is up" "TestPicture-en-US-live-" "$old_live"
rm -f "$T/theme-set"
(cmd_fetch --force) >/dev/null 2>&1
t_match "a new picture's theme goes on once its own frame is up" \
  "^ok $BACKGROUNDS_DIR/2026-12-11-NextPicture-en-US-live-[0-9]{2}-[0-9]{5}\.jpg\$" "$(cat "$T/theme-set" 2>/dev/null)"
t_not "... and the last picture's frame is gone from the theme's backgrounds" test -e "$old_live"
t_eq "... and the state says the theme was applied" applied "$(state_get theme)"
# A refresh cut off between the new picture's state and its frame leaves the
# theme owed, and maybe the last picture's original still on the desktop: the
# next tick redoes the refresh in full, so the picture goes up with its theme.
archive_get() {
  case "$1" in
    status) echo ready ;; market) echo "${SETTINGS[market]}" ;; mode) echo dark ;;
    extractMode) echo "${SETTINGS[extractMode]}" ;; wanted) echo 3 ;;
  esac
}
archive_count() { echo 3; }
write_state theme=pending
ln -sfn "$pic" "$CURRENT"
rm -f "$T/theme-set"
(cmd_fetch) >/dev/null 2>&1
t_match "a theme left owed by a cut-off refresh goes on at the next tick, over the new picture's frame" \
  "^ok $BACKGROUNDS_DIR/2026-12-11-NextPicture-en-US-live-[0-9]{2}-[0-9]{5}\.jpg\$" "$(cat "$T/theme-set" 2>/dev/null)"
t_eq "... which stays up, and the state says applied" "NextPicture|applied" \
  "$(readlink -f "$CURRENT" | grep -o NextPicture)|$(state_get theme)"
# With nothing new from Bing, the theme's last status stands: aether missing
# is not turned into "skipped" (which the panel shows as up to date).
write_state theme=aether-missing nextCheck=$(( NOW - 1 ))
rm -f "$T/theme-set"
(cmd_fetch) >/dev/null 2>&1
t_eq "with nothing new from Bing, the theme's last status stands" "aether-missing|0" \
  "$(state_get theme)|$(cat "$T/theme-set" 2>/dev/null | wc -l | tr -d ' ')"
# A refresh cut off partway leaves "fetching" behind; the next tick goes the
# full way and puts the status right.
write_state status=fetching theme=applied nextCheck=$(( NOW + 3600 ))
(cmd_fetch) >/dev/null 2>&1
t_eq "a status left at fetching by a cut-off refresh is put right at the next tick, on the same picture" \
  "ok|20261211-en-US-NextPicture" "$(state_get status)|$(state_get imageId)"
# A picture picked in the panel (yesterday's), cut off with its theme owed,
# and the next tick offline (the network not up yet): the scene still puts
# the picked picture's frame up, and the theme stays owed...
write_state image="$pic" imageId=20261210-en-US-TestPicture date=2026-12-10 day=1 theme=pending \
  nextCheck=$(( NOW + 3600 )) nextImage=$(( NOW + 3600 ))
(fetch_metadata() { return 1; }; cmd_fetch) >/dev/null 2>&1
t_match "offline with the theme owed, the scene still puts the picked picture's frame up" \
  "TestPicture-en-US-live-[0-9]{2}-[0-9]{5}\.jpg\$" "$(readlink -f "$CURRENT")"
t_eq "... and the theme stays owed" "pending|error" "$(state_get theme)|$(state_get status)"
# ... and the tick after, back online, redoes that picture, not today's.
rm -f "$T/theme-set"
(NOW=$(( NOW + 900 )); cmd_fetch) >/dev/null 2>&1
t_match "back online, a cut-off pick is redone with the picked picture" \
  "^ok $BACKGROUNDS_DIR/2026-12-10-TestPicture-en-US-live-[0-9]{2}-[0-9]{5}\.jpg\$" "$(cat "$T/theme-set" 2>/dev/null)"
t_eq "... which the state keeps" "20261210-en-US-TestPicture|1|applied|ok" \
  "$(state_get imageId)|$(state_get day)|$(state_get theme)|$(state_get status)"
# A pick cut off before it wrote anything (status left at fetching) keeps the
# picture on screen and puts it up again.
write_state status=fetching
rm -f "$T/theme-set"
(cmd_fetch) >/dev/null 2>&1
t_eq "a pick cut off before it wrote anything keeps the last pick, put up again" \
  "20261210-en-US-TestPicture|ok|1" "$(state_get imageId)|$(state_get status)|$(wc -l <"$T/theme-set" | tr -d ' ')"
# Past the picked picture's changeover, an owed refresh goes to today's.
write_state theme=pending nextImage=$(( NOW - 60 )) nextCheck=$(( NOW + 240 ))
(cmd_fetch) >/dev/null 2>&1
t_eq "past the picked picture's changeover, an owed refresh goes to today's picture" \
  "20261211-en-US-NextPicture|0|applied" "$(state_get imageId)|$(state_get day)|$(state_get theme)"
write_state theme=applied status=ok
unset -f archive_get archive_count
# Without ImageMagick, a theme that will not apply still leaves the new
# picture on the desktop.
omarchy-theme-set() { return 1; }
ln -sfn "$pic" "$CURRENT"
(relight_available() { return 1; }; cmd_fetch --force) >/dev/null 2>&1
t_eq "a theme that fails without ImageMagick still sets the new picture" "$pic4|apply-failed" \
  "$(readlink -f "$CURRENT")|$(state_get theme)"
unset -f omarchy-theme-set need effective_mode screensaver_signature effective_screensaver_style sync_screensaver \
  sync_lock_screen check_update fetch_metadata parse_image_meta next_image_epoch next_mode_flip build_theme \
  sync_archive prune_backgrounds
rm -f -- "$pic4" "$BACKGROUNDS_DIR"/2026-12-11-NextPicture-en-US-live-*.jpg
write_state image="$pic" imageId=20261210-en-US-TestPicture sceneImage="" theme=""

# ------------------------------------------------ pruning the backgrounds
# Pictures go by the date in their name, with a day's grace for a market whose
# day is behind this computer's (en-US seen from Europe in the morning: the
# oldest picture the panel offers is eight of this computer's days old). The
# picture in use, its frames and whatever the wallpaper shows stay.
body=$(sed -n "/^prune_backgrounds() {/,/^}/p" "$SCRIPT")
[[ -n $body ]] || { echo "Bail out! prune_backgrounds not found in $SCRIPT"; exit 1; }
eval "$body"
mkdir -p "$T/prune"
kept=$(
  BACKGROUNDS_DIR="$T/prune"; SETTINGS[retentionDays]=7
  d() { date -d "-$1 days" +%Y-%m-%d; }
  for n in 0 7 9 30 31; do : >"$BACKGROUNDS_DIR/$(d "$n")-Pic$n-en-US.jpg"; done
  : >"$BACKGROUNDS_DIR/$(d 30)-Pic30-en-US-live-03-12345.jpg"
  : >"$BACKGROUNDS_DIR/$(d 9)-Pic9-en-US-live-03-12345.jpg"
  write_state image="$BACKGROUNDS_DIR/$(d 30)-Pic30-en-US.jpg"
  ln -sfn "$BACKGROUNDS_DIR/$(d 31)-Pic31-en-US.jpg" "$CURRENT"
  prune_backgrounds
  cd "$BACKGROUNDS_DIR" && printf '%s\n' * | sed -E 's/^[0-9]{4}-[0-9]{2}-[0-9]{2}-//' | LC_ALL=C sort | paste -sd' ' -
)
t_eq "prune keeps the week with a day's grace, the picture in use with its frame, and the wallpaper" \
  "Pic0-en-US.jpg Pic30-en-US-live-03-12345.jpg Pic30-en-US.jpg Pic31-en-US.jpg Pic7-en-US.jpg" "$kept"
# However long the retention, the folder keeps room for one more picture under
# its cap: the oldest go first, never the picture in use.
eval "$(sed -n "/^backgrounds_bytes() {/,/^}/p" "$SCRIPT")"
mkdir -p "$T/prune-cap"
kept=$(
  BACKGROUNDS_DIR="$T/prune-cap"; SETTINGS[retentionDays]=365
  d() { date -d "-$1 days" +%Y-%m-%d; }
  for n in 1 2 3 4; do head -c 4000 /dev/zero >"$BACKGROUNDS_DIR/$(d "$n")-Pic$n-en-US.jpg"; done
  write_state image="$BACKGROUNDS_DIR/$(d 4)-Pic4-en-US.jpg"
  ln -sfn "$BACKGROUNDS_DIR/$(d 4)-Pic4-en-US.jpg" "$CURRENT"
  # Room for exactly two pictures fewer.
  # shellcheck disable=SC2034  # read by prune_backgrounds
  BING_IMAGE_MAX_BYTES=4000 BING_STORE_MAX_BYTES=$(( $(backgrounds_bytes) - 2000 ))
  prune_backgrounds
  cd "$BACKGROUNDS_DIR" && printf '%s\n' * | sed -E 's/^[0-9]{4}-[0-9]{2}-[0-9]{2}-//' | LC_ALL=C sort | paste -sd' ' -
)
t_eq "prune makes room under the folder's cap, oldest first, keeping the picture in use" \
  "Pic1-en-US.jpg Pic4-en-US.jpg" "$kept"
write_state image="$pic"
ln -sfn "$pic" "$CURRENT"

t_done
