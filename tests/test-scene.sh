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
for fn in setting_entry setting_input load_settings valid_setting_value read_state state_get write_state; do
  body=$(sed -n "/^$fn() {/,/^}/p" "$SCRIPT")
  [[ -n $body ]] || { echo "Bail out! $fn not found in $SCRIPT"; exit 1; }
  eval "$body"
done
eval "$(sed -n '/^declare -A DEFAULTS=(/,/^)/p' "$SCRIPT")"
log() { printf 'LOG: %s\n' "$*" >>"$T/log"; }
NOW=1796955900   # 2026-12-11 02:25 UTC, inside the forecast fixture
now_epoch() { echo "$NOW"; }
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
  (.layer | has("enabled") and has("motion") and has("caption") and has("rain") and has("snow") and has("fog") and has("lightning") and has("stars") and has("wind") and has("units")) and
  (.ai | has("provider") and has("setting") and has("engine") and has("keys") and has("imagesToday") and has("claudeToday") and has("limit") and has("lastError") and has("paused"))' "$SCENE_FILE"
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

# ------------------------------------------------ a wallpaper of your own

magick -size 64x36 xc:'#884422' "$T/mine.jpg"
ln -sfn "$T/mine.jpg" "$CURRENT"
n=$(bg_sets)
t_ok "scene_sync with your own wallpaper on" scene_sync --at "$(( NOW + 7200 ))"
t_eq "... leaves it alone" "$T/mine.jpg" "$(readlink -f "$CURRENT")"
t_eq "... without calling omarchy-theme-bg-set" "$n" "$(bg_sets)"
t_eq "... and tells the layer to stay hidden (background empty)" "" "$(scene .background)"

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

ai_set_key anthropic <<<"sk-ant-api03-TESTKEYabcdefghijkl" 2>/dev/null
t_ok "scene_sync with an Anthropic key" scene_sync --at "$NOW"
t_eq "... asks for the AI pass (the scene bible)" true "$(scene .wantsAhead)"
t_eq "... and says which keys are stored" "true false false" "$(scene '[.ai.keys.anthropic, .ai.keys.gemini, .ai.keys.openai] | map(tostring) | join(" ")')"

# The stub logs the place (argument 8) to bible-calls and every text argument
# to bible-args.
BIBLE_CALLS="$T/bible-calls" BIBLE_ARGS="$T/bible-args"
# shellcheck disable=SC2034  # AI_ERROR is read by lib/scene.sh
# STUB_ANSWERED=0 plays a request that never got an answer (offline).
ai_bible() {
  printf '%s\n' "$8" >>"$BIBLE_CALLS"; printf '%s\n' "${@:3}" >>"$BIBLE_ARGS"
  AI_ERROR="stub" AI_ANSWERED=${STUB_ANSWERED:-1}
  return 1
}
setting sceneEngine local
scene_sync --at "$NOW"
# The README promises that `local` never calls an AI service: these two and
# the place check below are privacy promises, so they fail the run.
t_eq "sceneEngine=local: no AI pass wanted" false "$(scene .wantsAhead)"
rm -f "$BIBLE_CALLS"
scene_ahead >/dev/null 2>&1
t_ok "sceneEngine=local: the AI pass never calls Claude (no upload to Anthropic)" test ! -s "$BIBLE_CALLS"
setting sceneEngine auto
rm -f "$BIBLE_CALLS" "$STATE_DIR/scene/20261210-en-US-TestPicture/bible.failed"
scene_ahead >/dev/null 2>&1
t_eq "sceneEngine=auto: the AI pass asks Claude for the bible once" 1 "$(wc -l <"$BIBLE_CALLS" 2>/dev/null | tr -d ' ')"
t_eq "... with the picture's place" "Cheshire, England" "$(head -1 "$BIBLE_CALLS")"
t_ok "... and a failure is remembered, not retried every tick" test -e "$STATE_DIR/scene/20261210-en-US-TestPicture/bible.failed"
# No answer at all (offline): not the picture's fault, so asked again in an hour.
rm -f "$BIBLE_CALLS" "$STATE_DIR/scene/20261210-en-US-TestPicture/bible.failed"
STUB_ANSWERED=0 scene_ahead >/dev/null 2>&1
t_not "no answer from Claude is not a failure for the picture" test -e "$STATE_DIR/scene/20261210-en-US-TestPicture/bible.failed"
STUB_ANSWERED=0 scene_ahead >/dev/null 2>&1
t_eq "... but Claude is left alone for an hour" 1 "$(wc -l <"$BIBLE_CALLS" 2>/dev/null | tr -d ' ')"
scene_sync --at "$NOW"
t_eq "... and no AI pass is asked for meanwhile" false "$(scene .wantsAhead)"
"$JQ" -c 'del(.["retry-anthropic"])' "$SCENE_USAGE" >"$T/usage.json" && mv "$T/usage.json" "$SCENE_USAGE"
# Without a map place from Bing, the user's own place must not stand in.
write_state mapPlace=""
rm -f "$BIBLE_CALLS" "$BIBLE_ARGS" "$STATE_DIR/scene/20261210-en-US-TestPicture/bible.failed"
scene_ahead >/dev/null 2>&1
t_ok "the bible is asked for without a map place" test -s "$BIBLE_ARGS"
t_not "... and the request never names the user's own place" grep -qs "Englewood" "$BIBLE_ARGS"
write_state mapPlace="Cheshire, England"

# Keyframes. The stub paints a flat frame (STUB_OK=1) or fails; STUB_ANSWERED
# says whether the provider answered at all, STUB_THEN runs after the call.
ai_set_key gemini <<<"AIzaSyTESTKEYabcdefghijklmnop" 2>/dev/null
RELIGHT_LOG="$T/relight-calls"
ai_relight() {
  echo "$3" >>"$RELIGHT_LOG"
  AI_ANSWERED=${STUB_ANSWERED:-1} AI_SPENT=${STUB_SPENT:-${STUB_ANSWERED:-1}} AI_FAIL_KIND=${STUB_KIND:-error} AI_ERROR=stub
  [[ ${STUB_OK:-0} == 1 ]] && magick -size 1920x1080 xc:'#556677' "$5"
  [[ -n ${STUB_THEN:-} ]] && eval "$STUB_THEN"
  [[ ${STUB_OK:-0} == 1 ]]
}
relight_stub=$(declare -f ai_relight)
relights() { if [[ -f $RELIGHT_LOG ]]; then wc -l <"$RELIGHT_LOG" | tr -d ' '; else echo 0; fi; }
bibles() { if [[ -f $BIBLE_CALLS ]]; then wc -l <"$BIBLE_CALLS" | tr -d ' '; else echo 0; fi; }
images() { scene_ai_usage | "$JQ" -r '.images // 0'; }
scene_sync --at "$NOW"
t_eq "with an image key and frames to paint, the AI pass is wanted" "true|gemini" "$(scene '[.wantsAhead, .ai.provider] | map(tostring) | join("|")')"
STUB_ANSWERED=0 scene_ahead >/dev/null 2>&1
t_eq "a keyframe request that got no answer was sent once" 1 "$(relights)"
t_eq "... costs nothing from the day's budget" 0 "$(images)"
t_eq "... and leaves the provider alone for an hour" "" "$(scene_ai_provider)"
STUB_ANSWERED=0 scene_ahead >/dev/null 2>&1
t_eq "... so the next pass sends nothing" 1 "$(relights)"
"$JQ" -c 'del(.["retry-gemini"])' "$SCENE_USAGE" >"$T/usage.json" && mv "$T/usage.json" "$SCENE_USAGE"
STUB_ANSWERED=1 scene_ahead >/dev/null 2>&1
t_eq "a refused request counts against the budget" 1 "$(images)"
"$JQ" -c 'del(.["retry-gemini"])' "$SCENE_USAGE" >"$T/usage.json" && mv "$T/usage.json" "$SCENE_USAGE"
STUB_ANSWERED=0 STUB_SPENT=1 scene_ahead >/dev/null 2>&1
t_eq "one sent in full with no reply in time counts too (the provider may bill it)" 2 "$(images)"
t_eq "... and the provider is left alone for an hour" "" "$(scene_ai_provider)"
"$JQ" -c 'del(.["retry-gemini"])' "$SCENE_USAGE" >"$T/usage.json" && mv "$T/usage.json" "$SCENE_USAGE"
# The scene's AI turned off while the pass paints: nothing more is sent.
n=$(relights)
STUB_OK=1 STUB_THEN='setting sceneEngine local' scene_ahead >/dev/null 2>&1
t_eq "sceneEngine=local set during the pass stops it after the frame in hand" "$(( n + 1 ))" "$(relights)"
t_eq "... which counts once" 3 "$(images)"
setting sceneEngine auto
# The critic sends the first try back, and meanwhile the user turns the AI or
# the scene off, or lowers the limit: no second upload, and no critic call
# with the scene off.
picdir="$STATE_DIR/scene/20261210-en-US-TestPicture"
echo '{}' >"$picdir/bible.json"
CRITIC_LOG="$T/critic-calls"
saved_ai=$(declare -f ai_prompt ai_critic)
ai_prompt() { echo "repaint" >"$8"; }
ai_critic() { echo x >>"$CRITIC_LOG"; echo "Keep the towers"; [[ -n ${CRITIC_THEN:-} ]] && eval "$CRITIC_THEN"; return 1; }
ai_set_key anthropic <<<"sk-ant-api03-TESTKEYabcdefghijkl" 2>/dev/null
for change in "aiProvider off" "scene false" "aiDailyLimit $(( $(images) + 1 ))" "sceneEngine local"; do
  n=$(relights)
  STUB_OK=1 CRITIC_THEN="setting $change" scene_ahead >/dev/null 2>&1
  t_eq "set ${change% *} while the critic judges: no second upload" "$(( n + 1 ))" "$(relights)"
  setting aiProvider auto; setting scene true; setting aiDailyLimit 12; setting sceneEngine auto
done
n=$(relights); c=$(wc -l <"$CRITIC_LOG")
STUB_OK=1 STUB_THEN='setting scene false' scene_ahead >/dev/null 2>&1
t_eq "set scene false while a frame is painted: no critic, no second upload" "$(( n + 1 )) $c" "$(relights) $(wc -l <"$CRITIC_LOG")"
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
unset -f ai_relight
rm -f "$CONFIG_HOME/bing-wallpaper/keys/anthropic" "$CONFIG_HOME/bing-wallpaper/keys/gemini"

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
eval "$relight_stub"
scene_sync --at "$NOW" >/dev/null 2>&1
t_eq "... and the scene bible waits for it" false "$(scene .wantsAhead)"
picdir2="$STATE_DIR/scene/20261211-en-US-Other"
rm -f "$RELIGHT_LOG" "$BIBLE_CALLS"
STUB_OK=1 scene_ahead >/dev/null 2>&1
t_eq "... and so do the keyframes, even with an image key" "0 0" "$(relights) $(bibles)"
t_eq "... nothing painted for the picture yet" "" "$(cd "$picdir2" && ls key-*.jpg 2>/dev/null)"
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
"$JQ" -c 'del(.["retry-anthropic"])' "$SCENE_USAGE" >"$T/usage.json" && mv "$T/usage.json" "$SCENE_USAGE"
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

t_done
