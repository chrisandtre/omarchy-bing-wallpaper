#!/usr/bin/env bash
# lib/ai.sh against a mock curl (tests/fixtures/mockcurl): key storage, the
# Claude scene bible and critic, Gemini and OpenAI keyframes, retries, limits
# and failure kinds -- and that no key ever reaches a command line. No
# network, and every key here is fake.

# shellcheck source=tests/helpers.sh
source "$(dirname "$0")/helpers.sh"

t_tmpdir; T=$T_TMP

# --- the environment bin/bing-wallpaper gives the library
# shellcheck disable=SC2034  # read by lib/ai.sh
PLUGIN_ROOT=$ROOT
# shellcheck disable=SC2034
JQ=$(command -v jq) HEAD=$(command -v head) STAT=$(command -v stat) MV=$(command -v mv) AWK=awk
[[ -n $JQ ]] || t_skip_all "jq is not installed"
CONFIG_HOME="$T/config"
export XDG_RUNTIME_DIR="$T/run"
mkdir -p "$XDG_RUNTIME_DIR"
export MOCK_DIR="$T/mock"
mkdir -p "$MOCK_DIR"
# Copied so the test does not depend on the executable bit surviving a checkout.
CURL="$T/mockcurl"
cp "$ROOT/tests/fixtures/mockcurl" "$CURL" && chmod 755 "$CURL"
log() { printf 'LOG: %s\n' "$*" >>"$T/log"; }

# shellcheck source=lib/ai.sh
source "$ROOT/lib/ai.sh"
sleep() { :; }   # retries wait for nothing

KEYS="$CONFIG_HOME/bing-wallpaper/keys"
GEMINI_KEY="AIzaSyTESTKEY_abcdefghijklmnop"
ANTHROPIC_KEY="sk-ant-api03-TESTKEYabcdefghijkl"
OPENAI_KEY="sk-proj-TESTKEYabcdefghijklmnop"
NO_KEYS_IN_ARGV="! grep -q 'sk-ant\|AIzaSy\|sk-proj' '$MOCK_DIR/argv.log'"

# ------------------------------------------------------------------- keys

t_ok "ai_set_key gemini reads the key from stdin" ai_set_key gemini <<<"  $GEMINI_KEY  "
t_eq "key file is 0600" 600 "$(stat -c %a "$KEYS/gemini")"
t_eq "keys directory is 0700" 700 "$(stat -c %a "$KEYS")"
t_eq "surrounding blanks are trimmed" "$GEMINI_KEY" "$(cat "$KEYS/gemini")"
t_not "the key is not exported to child processes" grep -q "$GEMINI_KEY" <<<"$(env)"
t_not "a key with spaces and quotes is refused" ai_set_key gemini <<<'bad key with spaces "x"'
t_not "an unknown provider is refused" ai_set_key nope <<<"$GEMINI_KEY"
t_eq "ai_image_provider auto picks the stored key" gemini "$(ai_image_provider auto)"
t_eq "ai_image_provider off picks nothing" "" "$(ai_image_provider off)"
t_eq "ai_image_provider openai without an openai key falls back to gemini" gemini "$(ai_image_provider openai)"
chmod 644 "$KEYS/gemini"
t_ok "a key file readable by others is still used" ai_has_key gemini
t_eq "... and goes back to 0600" 600 "$(stat -c %a "$KEYS/gemini")"
t_ok "ai_set_key anthropic" ai_set_key anthropic <<<"$ANTHROPIC_KEY"

# ------------------------------------------------------------ estimates

t_eq "ai_price_cents: a Gemini painting at 4K" 11 "$(ai_price_cents painting gemini-nano-banana-3 4K)"
t_eq "ai_price_cents: ... at 2K" 5 "$(ai_price_cents painting gemini-nano-banana-3 2K)"
t_eq "ai_price_cents: a Claude check, a scene bible" "4 12" "$(ai_price_cents check claude-opus-5-5) $(ai_price_cents bible claude-opus-5-5)"
for args in "painting gemini-future-9 4K" "painting gpt-image-2.6-sunburst 2560x1440" "check claude-sonnet-4-6" "bible claude-" "painting gemini-nano-banana-3"; do
  # shellcheck disable=SC2086  # the words are the arguments
  t_not "ai_price_cents: no price for $args" ai_price_cents $args
  # shellcheck disable=SC2086
  t_eq "... and prints nothing" "" "$(ai_price_cents $args)"
done
t_match "the prices say when they are from" '^[A-Z][a-z]+ 20[0-9][0-9]$' "$AI_PRICES_AS_OF"
t_eq "ai_image_size: Gemini at 3840 wide asks for 4K" 4K "$(ai_image_size gemini 3840)"
t_eq "ai_image_size: ... at 2752, 2K" 2K "$(ai_image_size gemini 2752)"
t_eq "ai_image_size: OpenAI" 2560x1440 "$(ai_image_size openai 3840)"

if ! t_have magick; then
  t_skip "the Claude, Gemini and OpenAI clients" "ImageMagick (magick) is not installed"
  t_done
fi

# A stand-in photograph: big and busy enough to be a real upload.
img="$T/picture.jpg"
magick -size 1920x1080 gradient:'#3a78c8'-'#2a3a1a' -seed 7 -attenuate 0.4 +noise Gaussian -quality 90 "$img"

# ---------------------------------------------------------------- bible

cat >"$MOCK_DIR/claude.body.1" <<'J'
{"type":"message","stop_reason":"end_turn","content":[{"type":"thinking","thinking":"","signature":"x"},{"type":"text","text":"{\"place\":\"Budapest, Hungary\",\"subject\":\"Fisherman's Bastion above the Danube\",\"shotPhase\":\"golden\",\"skyVisible\":true,\"mustKeep\":[\"the bastion towers\",\"Parliament across the river\"],\"lightsAfterDark\":\"Parliament floodlit gold, Chain Bridge lamps, windows\",\"anchors\":{\"night\":\"n\",\"dawn\":\"d\",\"sunrise\":\"s\",\"morning\":\"m\",\"noon\":\"no\",\"afternoon\":\"a\",\"sunset\":\"ss\",\"dusk\":\"du\"},\"weather\":{\"clear\":\"c\",\"cloudy\":\"cl\",\"overcast\":\"o\",\"fog\":\"f\",\"rain\":\"Wet cobbles shine\",\"snow\":\"sn\",\"storm\":\"st\"},\"captions\":{\"night\":\"Budapest after dark\\u0007\",\"dawn\":\"x\",\"sunrise\":\"x\",\"morning\":\"x\",\"noon\":\"x\",\"afternoon\":\"x\",\"sunset\":\"x\",\"dusk\":\"x\"},\"palette\":\"warm stone\",\"extra\":1}"}]}
J
t_ok "ai_bible writes the scene bible" ai_bible "$img" "$T/bible.json" claude-opus-5-5 "Storybook panorama" "" "Story text" "Fisherman's Bastion (© X)" "Budapest" day
# Control characters become spaces and the ends are trimmed; unknown keys go.
t_ok "the bible is cleaned: control characters gone, unknown keys dropped" \
  "$JQ" -e '.place == "Budapest, Hungary" and .captions.night == "Budapest after dark" and (has("extra") | not)' "$T/bible.json"
t_ok "the request: model, structured output, the picture first, no temperature" \
  "$JQ" -e '.model == "claude-opus-5-5" and .output_config.format.type == "json_schema" and .messages[0].content[0].type == "image" and (.messages[0].content[0].source.data | length) > 10000 and (has("temperature") | not)' \
  "$MOCK_DIR/claude.req.1.json"
t_ok "the key travels in a header file" grep -q 'x-api-key: sk-ant' "$MOCK_DIR/claude.hdr.1"
t_ok "the API version header is sent" grep -q 'anthropic-version: 2026-10-21' "$MOCK_DIR/claude.hdr.1"
t_eq "the bible's answer is capped in length" "$AI_BIBLE_MAX_TOKENS" "$("$JQ" .max_tokens "$MOCK_DIR/claude.req.1.json")"
t_ok "no key on any command line" bash -c "$NO_KEYS_IN_ARGV"
echo '{"stop_reason":"refusal","content":[]}' >"$MOCK_DIR/claude.body.2"
ai_bible "$img" "$T/bible2.json" m t h d c p day; rc=$?
t_eq "a refusal is a failure" 1 "$rc"
t_ok "... and writes nothing" test ! -e "$T/bible2.json"
echo 529 >"$MOCK_DIR/claude.status.3"
echo '{"type":"error","error":{"type":"overloaded_error","message":"Overloaded"}}' >"$MOCK_DIR/claude.body.3"
cp "$MOCK_DIR/claude.body.1" "$MOCK_DIR/claude.body.4"
t_ok "529 overloaded is retried" ai_bible "$img" "$T/bible3.json" m t h d c p day
echo 429 >"$MOCK_DIR/claude.status.5"
echo '{"type":"error","error":{"type":"rate_limit_error","message":"limit","details":{"error_code":"enforced_spend_limit_reached"}}}' >"$MOCK_DIR/claude.body.5"
cp "$MOCK_DIR/claude.body.1" "$MOCK_DIR/claude.body.6"
ai_bible "$img" "$T/bible4.json" m t h d c p day; rc=$?
t_eq "a spend limit is a failure" 1 "$rc"
t_eq "... and is not retried" 5 "$(cat "$MOCK_DIR/claude.count")"

# ---------------------------------------------------------------- prompts

t_ok "ai_prompt from a bible" ai_prompt "$T/bible.json" night rain winter "" "" "" "$T/p1.txt"
t_ok "night prompts carry the bible's lights" grep -q 'Parliament floodlit gold' "$T/p1.txt"
t_ok "rain prompts carry the bible's rain" grep -q 'Wet cobbles shine' "$T/p1.txt"
t_ok "ai_prompt without a bible" ai_prompt "" noon clear summer 'Title "x"' 'Place' 'fix the towers' "$T/p2.txt"
t_ok "the critic's hint reaches the prompt" grep -q 'fix the towers' "$T/p2.txt"

# ----------------------------------------------------------------- Gemini

magick -size 2752x1536 gradient:navy-orange "$T/gen.jpg"
b=$(base64 -w0 "$T/gen.jpg")
printf '{"candidates":[{"content":{"parts":[{"text":"thinking","thought":true},{"inlineData":{"mimeType":"image/jpeg","data":"%s"}}]},"finishReason":"STOP"}]}' "$b" >"$MOCK_DIR/gemini.body.1"
t_ok "ai_relight gemini makes a keyframe" ai_relight gemini gemini-nano-banana-3 "$img" "$T/p1.txt" "$T/key1.jpg" 3840
t_eq "the keyframe is 16:9 at the asked width" "3840 2160" "$(magick "$T/key1.jpg" -format '%w %h' info:)"
t_ok "the request: 4K, image only, the picture inline" \
  "$JQ" -e '.generationConfig.imageConfig.imageSize == "4K" and .generationConfig.responseModalities == ["IMAGE"] and (.contents[0].parts[1].inline_data.data | length) > 1000' \
  "$MOCK_DIR/gemini.req.1.json"
t_ok "the key travels in a header file" grep -q 'x-goog-api-key: AIzaSy' "$MOCK_DIR/gemini.hdr.1"
echo '{"promptFeedback":{"blockReason":"SAFETY"}}' >"$MOCK_DIR/gemini.body.2"
ai_relight gemini m "$img" "$T/p1.txt" "$T/key2.jpg" 1920; rc=$?
t_eq "a safety block is a failure" 1 "$rc"
t_eq "... of kind blocked" blocked "$AI_FAIL_KIND"
echo 400 >"$MOCK_DIR/gemini.status.3"
echo '{"error":{"code":400,"message":"Unknown field thinkingConfig","status":"INVALID_ARGUMENT"}}' >"$MOCK_DIR/gemini.body.3"
cp "$MOCK_DIR/gemini.body.1" "$MOCK_DIR/gemini.body.4"
t_ok "a 400 is retried once with a minimal request" ai_relight gemini m "$img" "$T/p1.txt" "$T/key3.jpg" 1920
t_ok "... without thinkingConfig" "$JQ" -e '(.generationConfig | has("thinkingConfig") | not)' "$MOCK_DIR/gemini.req.4.json"
# What Google really sends for a bad key: 400, not 401 or 403.
echo 400 >"$MOCK_DIR/gemini.status.5"
echo '{"error":{"code":400,"message":"API key not valid. Please pass a valid API key.","status":"INVALID_ARGUMENT","details":[{"@type":"type.googleapis.com/google.rpc.ErrorInfo","reason":"API_KEY_INVALID","domain":"googleapis.com"}]}}' >"$MOCK_DIR/gemini.body.5"
ai_relight gemini m "$img" "$T/p1.txt" "$T/key4.jpg" 1920; rc=$?
t_eq "a rejected key is a failure" 1 "$rc"
t_eq "... of kind auth" auth "$AI_FAIL_KIND"
t_eq "... not retried with a minimal request" 5 "$(cat "$MOCK_DIR/gemini.count")"
t_eq "... and an answer (it counts against the budget)" 1 "$AI_ANSWERED"
echo 429 >"$MOCK_DIR/gemini.status.6"
echo '{"error":{"code":429,"message":"Quota exceeded for metric: generate_content_requests_per_day","status":"RESOURCE_EXHAUSTED"}}' >"$MOCK_DIR/gemini.body.6"
ai_relight gemini m "$img" "$T/p1.txt" "$T/key5.jpg" 1920; rc=$?
t_eq "a daily quota is a failure" 1 "$rc"
t_eq "... of kind quota" quota "$AI_FAIL_KIND"
t_eq "... and is not retried" 6 "$(cat "$MOCK_DIR/gemini.count")"
head -c 60000000 /dev/zero | tr '\0' a >"$MOCK_DIR/gemini.body.7"
ai_relight gemini m "$img" "$T/p1.txt" "$T/key6.jpg" 1920; rc=$?
t_eq "a response over the size cap is a failure" 1 "$rc"
t_eq "... that counts as an answer" 1 "$AI_ANSWERED"
rm -f "$MOCK_DIR/gemini.body.7"
printf '{"candidates":[{"content":{"parts":[{"inlineData":{"data":"%s"}}]}}]}' "$(printf 'not an image' | base64 -w0)" >"$MOCK_DIR/gemini.body.8"
ai_relight gemini m "$img" "$T/p1.txt" "$T/key7.jpg" 1920; rc=$?
t_eq "a reply that is not an image is a failure" 1 "$rc"
for n in 9 10 11; do echo 503 >"$MOCK_DIR/gemini.status.$n"; echo '{"error":{"code":503,"message":"overloaded"}}' >"$MOCK_DIR/gemini.body.$n"; done
ai_relight gemini m "$img" "$T/p1.txt" "$T/key7.jpg" 1920; rc=$?
t_eq "a server that stays down is a passing failure (kind error, retried twice)" "1 error 11" "$rc $AI_FAIL_KIND $(cat "$MOCK_DIR/gemini.count")"
t_eq "... and no answer: it costs nothing" 0 "$AI_ANSWERED"
echo upload >"$MOCK_DIR/gemini.timeout.12"
ai_relight gemini m "$img" "$T/p1.txt" "$T/key7.jpg" 1920; rc=$?
t_eq "a request that went out in full and got no reply in time is a failure, sent once" "1 12" "$rc $(cat "$MOCK_DIR/gemini.count")"
t_eq "... that may have cost something (the provider may finish and bill it), though nothing answered" \
  "1 0 no reply in time" "$AI_SPENT $AI_ANSWERED $AI_ERROR"
for n in 13 14 15; do echo connect >"$MOCK_DIR/gemini.timeout.$n"; done
ai_relight gemini m "$img" "$T/p1.txt" "$T/key7.jpg" 1920; rc=$?
t_eq "no connection at all is retried twice" "1 15" "$rc $(cat "$MOCK_DIR/gemini.count")"
t_eq "... and costs nothing" "0 0" "$AI_SPENT $AI_ANSWERED"
for n in 16 17 18; do echo partial >"$MOCK_DIR/gemini.timeout.$n"; done
ai_relight gemini m "$img" "$T/p1.txt" "$T/key7.jpg" 1920; rc=$?
t_eq "a request cut off on the way out never reached the provider: retried twice" "1 18" "$rc $(cat "$MOCK_DIR/gemini.count")"
t_eq "... and costs nothing" "0 0" "$AI_SPENT $AI_ANSWERED"
# Behind an HTTPS proxy the header dump starts with the proxy's own "200".
touch "$MOCK_DIR/gemini.proxy"
for n in 19 20 21; do echo connect >"$MOCK_DIR/gemini.timeout.$n"; done
ai_relight gemini m "$img" "$T/p1.txt" "$T/key7.jpg" 1920; rc=$?
t_eq "behind a proxy, no reply is still no reply (the proxy's 200 is not the provider's)" "1 0 21" "$rc $AI_HTTP $(cat "$MOCK_DIR/gemini.count")"
t_eq "... and costs nothing" "0 0" "$AI_SPENT $AI_ANSWERED"
cp "$MOCK_DIR/gemini.body.1" "$MOCK_DIR/gemini.body.22"
ai_relight gemini m "$img" "$T/p1.txt" "$T/key7.jpg" 1920; rc=$?
t_eq "... while a real reply through it is an answer" "0 200 1 1" "$rc $AI_HTTP $AI_SPENT $AI_ANSWERED"
rm -f "$MOCK_DIR/gemini.proxy"
# A status left from an earlier request (the critic's 401, say) is not this
# one's: a painting that failed here, before any request, is a passing error.
n=$(cat "$MOCK_DIR/gemini.count")
AI_HTTP=401
ai_relight gemini m "$T/no-such-picture.jpg" "$T/p1.txt" "$T/key7.jpg" 1920; rc=$?
t_eq "an earlier request's 401 does not make a local failure an auth pause" "1 error 0 $n" \
  "$rc $AI_FAIL_KIND $AI_HTTP $(cat "$MOCK_DIR/gemini.count")"
t_ok "ai_http asks curl for the bytes it sent" grep -qF "size_upload" "$MOCK_DIR/argv.log"
t_ok "... and for the provider's status" grep -qF "response_code" "$MOCK_DIR/argv.log"
printf 'abcdef' >"$T/six"
t_eq "ai_body_bytes: a --data-binary file" 6 "$(ai_body_bytes --data-binary @"$T/six")"
t_eq "ai_body_bytes: form files and values" 13 "$(ai_body_bytes -F "a=@$T/six;type=image/jpeg" -F "p=<$T/six" -F n=1 -F x=)"
t_eq "ai_body_bytes: no body" 0 "$(ai_body_bytes)"

# ----------------------------------------------------------------- OpenAI

ai_set_key openai <<<"$OPENAI_KEY"
printf '{"data":[{"b64_json":"%s"}]}' "$b" >"$MOCK_DIR/openai.body.1"
t_ok "ai_relight openai makes a keyframe" ai_relight openai gpt-image-2.6-sunburst "$img" "$T/p1.txt" "$T/key8.jpg" 1920
t_ok "the key travels in a header file" grep -q 'Authorization: Bearer sk-proj' "$MOCK_DIR/openai.hdr.1"
t_ok "the prompt is read from a file, not passed as an argument" grep -q 'prompt=\\<' "$MOCK_DIR/argv.log"
echo 400 >"$MOCK_DIR/openai.status.2"
echo '{"error":{"code":"moderation_blocked","message":"blocked"}}' >"$MOCK_DIR/openai.body.2"
ai_relight openai m "$img" "$T/p1.txt" "$T/key9.jpg" 1920; rc=$?
t_eq "a moderation block is a failure" 1 "$rc"
t_eq "... of kind blocked" blocked "$AI_FAIL_KIND"
echo upload >"$MOCK_DIR/openai.timeout.3"
ai_relight openai m "$img" "$T/p1.txt" "$T/key9.jpg" 1920; rc=$?
t_eq "a form upload sent in full with no reply in time is sent once" "1 3" "$rc $(cat "$MOCK_DIR/openai.count")"
t_eq "... and may have cost something" "1 0" "$AI_SPENT $AI_ANSWERED"
for n in 4 5 6; do echo partial >"$MOCK_DIR/openai.timeout.$n"; done
ai_relight openai m "$img" "$T/p1.txt" "$T/key9.jpg" 1920; rc=$?
t_eq "a form upload cut off on the way out is retried twice" "1 6" "$rc $(cat "$MOCK_DIR/openai.count")"
t_eq "... and costs nothing" "0 0" "$AI_SPENT $AI_ANSWERED"

# ----------------------------------------------------------------- critic

echo '{"stop_reason":"end_turn","content":[{"type":"text","text":"{\"compositionKept\":true,\"timeOfDayRight\":true,\"weatherRight\":true,\"artifacts\":[],\"score\":8,\"retryHint\":\"\"}"}]}' >"$MOCK_DIR/claude.body.6"
t_eq "the critic passes a good keyframe" pass "$(ai_critic "$img" "$T/key1.jpg" m "$T/bible.json" night rain)"
echo '{"stop_reason":"end_turn","content":[{"type":"text","text":"{\"compositionKept\":false,\"timeOfDayRight\":true,\"weatherRight\":true,\"artifacts\":[\"tower moved\"],\"score\":4,\"retryHint\":\"Keep the left tower\"}"}]}' >"$MOCK_DIR/claude.body.7"
h=$(ai_critic "$img" "$T/key1.jpg" m "$T/bible.json" night rain); rc=$?
t_eq "the critic rejects a moved composition" 1 "$rc"
t_eq "... with its hint" "Keep the left tower" "$h"
t_ok "the critic caches the bible and thinks little" \
  "$JQ" -e '.messages[0].content[1].cache_control.type == "ephemeral" and .output_config.effort == "low"' "$MOCK_DIR/claude.req.7.json"
t_eq "... and its answer is capped in length" "$AI_CRITIC_MAX_TOKENS" "$("$JQ" .max_tokens "$MOCK_DIR/claude.req.7.json")"
# Claude had the whole request and did not reply in time: not sent again, but
# not an answer either, so the scene bible is asked for again later.
n=$(cat "$MOCK_DIR/claude.count")
echo upload >"$MOCK_DIR/claude.timeout.$(( n + 1 ))"
ai_bible "$img" "$T/bible5.json" m t h d c p day; rc=$?
t_eq "no reply from Claude in time: a failure, sent once" "1 $(( n + 1 ))" "$rc $(cat "$MOCK_DIR/claude.count")"
t_eq "... that is not an answer" "0 1" "$AI_ANSWERED $AI_SPENT"
t_ok "still no key on any command line" bash -c "$NO_KEYS_IN_ARGV"
t_eq "every private scratch directory is removed" "" "$(ls -A "$XDG_RUNTIME_DIR")"
# What a killed pass leaves behind: found by the process id in the name.
mkdir -p "$XDG_RUNTIME_DIR/bing-ai.4194999.aaaaaa" "$XDG_RUNTIME_DIR/bing-ai.$$.bbbbbb" \
  "$XDG_RUNTIME_DIR/bing-ai.$PPID.cccccc" "$XDG_RUNTIME_DIR/bing-ai.dddddd"
ai_sweep_tmp
t_eq "ai_sweep_tmp removes what gone processes left, keeps live ones'" \
  "$(printf '%s\n' "bing-ai.$$.bbbbbb" "bing-ai.$PPID.cccccc" | sort | tr '\n' ' ' | sed 's/ $//')" \
  "$(cd "$XDG_RUNTIME_DIR" && ls -d bing-ai.* | sort | tr '\n' ' ' | sed 's/ $//')"
ai_sweep_tmp own
t_eq "... and with own, this process's too" "bing-ai.$PPID.cccccc" "$(cd "$XDG_RUNTIME_DIR" && ls -d bing-ai.*)"
rm -rf -- "${XDG_RUNTIME_DIR:?}/bing-ai.$PPID.cccccc"

# ------------------------------------------------------------ and further

t_eq "every request is https-only" "$(wc -l <"$MOCK_DIR/argv.log")" "$(grep -c -- '--proto =https ' "$MOCK_DIR/argv.log")"
t_ok "Claude is asked at api.anthropic.com" grep -q ' https://api\.anthropic\.com/v1/messages $' "$MOCK_DIR/argv.log"
t_ok "Gemini is asked at generativelanguage.googleapis.com, model in the path" \
  grep -q ' https://generativelanguage\.googleapis\.com/v1beta/models/gemini-nano-banana-3:generateContent $' "$MOCK_DIR/argv.log"
t_ok "OpenAI is asked at api.openai.com" grep -q ' https://api\.openai\.com/v1/images/edits $' "$MOCK_DIR/argv.log"
t_ok "widths up to 2752 ask Gemini for 2K" "$JQ" -e '.generationConfig.imageConfig.imageSize == "2K"' "$MOCK_DIR/gemini.req.2.json"
mv "$KEYS/openai" "$T/openai-key"
ln -s "$T/openai-key" "$KEYS/openai"
t_not "a symlinked key file is not used" ai_has_key openai
rm -f "$KEYS/openai"
t_ok "ai_remove_key" ai_remove_key gemini
t_not "... and the key is gone" ai_has_key gemini
ai_relight gemini m "$img" "$T/p1.txt" "$T/key10.jpg" 1920; rc=$?
t_eq "no key, no request: kind auth" "1 auth" "$rc $AI_FAIL_KIND"
t_eq "... and nothing was sent" 22 "$(cat "$MOCK_DIR/gemini.count")"

# ------------------------------------------------------- the pass's deadline

t_eq "no deadline: a day's worth of time" 86400 "$(ai_time_left)"
printf -v now '%(%s)T' -1
AI_DEADLINE=$(( now + 100 ))
ai_http https://api.anthropic.com/v1/messages "$T/hdr" "$T/out" 1000 300 --data-binary @/dev/null
t_ok "a request is capped at the time left before the deadline" \
  eval "tail -1 '$MOCK_DIR/argv.log' | grep -Eq -- '--max-time (9[0-9]|100) '"
n=$(cat "$MOCK_DIR/claude.count")
AI_DEADLINE=$(( now + 5 ))
ai_http https://api.anthropic.com/v1/messages "$T/hdr" "$T/out" 1000 300 --data-binary @/dev/null; rc=$?
t_eq "past the deadline nothing is sent" "1 $n" "$rc $(cat "$MOCK_DIR/claude.count")"
t_eq "... and says why" "out of time for this pass" "$AI_ERROR"
AI_DEADLINE=$(( now + 18 ))
echo 529 >"$MOCK_DIR/claude.status"
ai_http https://api.anthropic.com/v1/messages "$T/hdr" "$T/out" 1000 300 --data-binary @/dev/null; rc=$?
t_eq "a retry that would outlive the deadline is not made" "1 $(( n + 1 ))" "$rc $(cat "$MOCK_DIR/claude.count")"
rm -f "$MOCK_DIR/claude.status"
unset AI_DEADLINE

# --------------------------------------------- one generation a call, at most

# The daily allowance counts requests: a retry may follow only a reply that
# generated nothing (no connection, a server error, Gemini's 400), so one call
# can be billed for at most one generation. play lines up the replies of the
# next calls to API (a status, "junk" for a 200 that is no image, "timeout"
# for an upload sent in full with no reply); billed then prints how many calls
# the request made and how many of them got a 2xx ("connect": no
# connection at all).
play() {
  local api=$1 n i=0 r; shift
  n=$(cat "$MOCK_DIR/$api.count" 2>/dev/null || echo 0)
  START=$n
  for r in "$@"; do
    i=$(( i + 1 ))
    case "$r" in
      timeout) echo upload >"$MOCK_DIR/$api.timeout.$(( n + i ))" ;;
      connect) echo connect >"$MOCK_DIR/$api.timeout.$(( n + i ))" ;;
      junk) echo 200 >"$MOCK_DIR/$api.status.$(( n + i ))"
            printf '{"candidates":[{"content":{"parts":[{"inlineData":{"data":"%s"}}]}}]}' "$(printf 'no image' | base64 -w0)" >"$MOCK_DIR/$api.body.$(( n + i ))" ;;
      2*) echo "$r" >"$MOCK_DIR/$api.status.$(( n + i ))" ;;
      *) echo "$r" >"$MOCK_DIR/$api.status.$(( n + i ))"
         printf '{"error":{"code":%s,"message":"stub","status":"STUB"}}' "$r" >"$MOCK_DIR/$api.body.$(( n + i ))" ;;
    esac
  done
}
billed() {
  local api=$1 end k c=0 st
  end=$(cat "$MOCK_DIR/$api.count")
  for (( k = START + 1; k <= end; k++ )); do
    [[ -f $MOCK_DIR/$api.timeout.$k ]] && continue
    st=$(cat "$MOCK_DIR/$api.status.$k" 2>/dev/null || cat "$MOCK_DIR/$api.status" 2>/dev/null || echo 200)
    [[ $st == 2* ]] && c=$(( c + 1 ))
  done
  echo "$(( end - START )) $c"
}
ai_set_key gemini <<<"$GEMINI_KEY" 2>/dev/null
ai_set_key openai <<<"$OPENAI_KEY" 2>/dev/null
cp "$MOCK_DIR/gemini.body.1" "$MOCK_DIR/gemini.body"
cp "$MOCK_DIR/openai.body.1" "$MOCK_DIR/openai.body"
cp "$MOCK_DIR/claude.body.1" "$MOCK_DIR/claude.body"
while read -r api want replies; do
  # shellcheck disable=SC2086  # the replies are words
  play "$api" $replies
  case "$api" in
    claude) ai_bible "$img" "$T/bible-b.json" m t h d c p day >/dev/null 2>&1 ;;
    *) ai_relight "$api" m "$img" "$T/p1.txt" "$T/key-b.jpg" 1920 >/dev/null 2>&1 ;;
  esac
  t_eq "$api answering $replies: calls, and generations billed (at most one)" "${want/_/ }" "$(billed "$api")"
done <<'PLAYS'
gemini 3_1 503 503 200
gemini 2_1 400 200
gemini 2_1 409 200
gemini 2_0 400 400
gemini 1_1 junk
gemini 1_0 timeout
openai 2_1 503 200
openai 1_0 timeout
claude 2_1 529 200
claude 3_1 connect 500 200
PLAYS

# The critic says nothing about money it did not spend, whatever the last
# call left behind.
ai_remove_key anthropic 2>/dev/null
AI_SPENT=1 AI_ANSWERED=1
ai_critic "$img" "$T/key1.jpg" m "$T/bible.json" night rain >/dev/null; rc=$?
t_eq "the critic without a key: cannot judge, and nothing spent" "2 0 0" "$rc $AI_SPENT $AI_ANSWERED"

t_done
