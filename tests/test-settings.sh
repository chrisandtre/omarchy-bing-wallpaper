#!/usr/bin/env bash
# valid_setting_value and DEFAULTS, taken straight out of bin/bing-wallpaper:
# every default must pass its own validator, and the living-scene and AI
# settings must accept what the README promises and refuse the rest. A
# setting's value ends up in shell.json, in URLs and in prompts, so the free
# text one (sceneLocation) must never carry quotes, $, backticks, backslashes
# or control characters.

# shellcheck source=tests/helpers.sh
source "$(dirname "$0")/helpers.sh"

SCRIPT="$ROOT/bin/bing-wallpaper"
fn=$(sed -n '/^valid_setting_value() {/,/^}/p' "$SCRIPT")
defaults=$(sed -n '/^declare -A DEFAULTS=(/,/^)/p' "$SCRIPT")
[[ -n $fn ]] || { echo "Bail out! valid_setting_value not found in $SCRIPT"; exit 1; }
[[ -n $defaults ]] || { echo "Bail out! DEFAULTS not found in $SCRIPT"; exit 1; }
eval "$fn"
eval "$defaults"

valid() { valid_setting_value "$1" "$2" 2>/dev/null; }
accept() { t_ok "$1 accepts '$2'" valid "$1" "$2"; }
reject() { t_not "$1 rejects '$(printf '%q' "$2")'" valid "$1" "$2"; }

for key in $(printf '%s\n' "${!DEFAULTS[@]}" | sort); do
  t_ok "the default for $key ('${DEFAULTS[$key]}') is valid" valid "$key" "${DEFAULTS[$key]}"
done

# The defaults the README and the contract document.
declare -A WANT=(
  [scene]=true [sceneClock]=here [sceneLocation]=auto [sceneLayer]=true
  [sceneMotion]=true [sceneCaption]=true [units]=auto [aiProvider]=auto [aiModel]=auto
  [aiClaudeModel]=claude-opus-5-5 [aiCritic]=true [aiDailyLimit]=8
)
for key in $(printf '%s\n' "${!WANT[@]}" | sort); do
  t_eq "default $key" "${WANT[$key]}" "${DEFAULTS[$key]:-<missing>}"
done

t_not "an unknown key is refused" valid sceneColour blue

for key in scene sceneLayer sceneMotion sceneCaption aiCritic; do
  accept "$key" true; accept "$key" false
  reject "$key" yes; reject "$key" TRUE; reject "$key" ""; reject "$key" "true "
done

accept sceneClock here; accept sceneClock scene
reject sceneClock there; reject sceneClock ""; reject sceneClock Here

# AI paintings a day at Off (0) replaced the engine switch.
t_eq "sceneEngine is no longer a setting" "" "${DEFAULTS[sceneEngine]-}"
reject sceneEngine auto

accept units auto; accept units metric; accept units imperial
reject units kelvin; reject units ""

accept aiProvider auto; accept aiProvider gemini; accept aiProvider openai; accept aiProvider off
reject aiProvider anthropic; reject aiProvider Gemini; reject aiProvider ""

accept aiModel auto; accept aiModel gemini-nano-banana-3; accept aiModel gpt-image-2.6-sunburst; accept aiModel ab
reject aiModel Gemini-3; reject aiModel ../x; reject aiModel a; reject aiModel "gemini nano"
reject aiModel -gemini; reject aiModel "a$(printf 'b%.0s' {1..64})"; reject aiModel 'gemini;id'; reject aiModel ""

accept aiClaudeModel claude-opus-5-5; accept aiClaudeModel claude-sonnet-4-6; accept aiClaudeModel claude-haiku-4.5
reject aiClaudeModel gpt-4; reject aiClaudeModel claude-; reject aiClaudeModel claude-Opus
reject aiClaudeModel "claude-opus-5-5; rm -rf ~"; reject aiClaudeModel "claude-$(printf 'x%.0s' {1..61})"; reject aiClaudeModel ""

for n in 0 4 8 12 24 48 08 09; do accept aiDailyLimit "$n"; done
for n in 49 -1 12a "" 1e3 100 008 " 8" Off off; do reject aiDailyLimit "$n"; done

# sceneLocation: auto, "lat,lon", or a place name for the geocoder.
accept sceneLocation auto
accept sceneLocation "39.74,-104.99"
accept sceneLocation "39.74, -104.99"
accept sceneLocation "-33.87,151.21"
accept sceneLocation "Englewood, CO"
accept sceneLocation "O'Fallon, MO"
accept sceneLocation "Saint-Jean-de-Luz (France)"
accept sceneLocation "Zürich"
accept sceneLocation '40°26′46″N 79°58′56″W'
accept sceneLocation "39°44'N 104°59'W"
accept sceneLocation "80202"
accept sceneLocation "$(printf 'x%.0s' {1..80})"
reject sceneLocation ""
reject sceneLocation "$(printf 'x%.0s' {1..81})"
reject sceneLocation 'Denver"'
# ... but seconds as a map writes them, with a double quote, are kept as ''.
input=$(sed -n '/^setting_input() {/,/^}/p' "$SCRIPT")
[[ -n $input ]] || { echo "Bail out! setting_input not found in $SCRIPT"; exit 1; }
eval "$input"
setting_input sceneLocation "39°44'21.1\"N 104°59'25.1\"W"
t_eq "setting_input: a map's seconds mark becomes ''" "39°44'21.1''N 104°59'25.1''W" "$REPLY"
accept sceneLocation "$REPLY"
setting_input sceneLocation 'Denver"'
t_eq "setting_input: any double quote does" "Denver''" "$REPLY"
setting_input aiModel 'a"b'
t_eq "setting_input: other settings are left alone" 'a"b' "$REPLY"
setting_input aiDailyLimit off
t_eq "setting_input: off is 0 AI paintings a day" 0 "$REPLY"
setting_input aiDailyLimit OFF
t_eq "setting_input: ... in any case" 0 "$REPLY"
setting_input sceneLocation off
t_eq "setting_input: a place called off is left alone" off "$REPLY"
reject sceneLocation 'Denver$HOME'
reject sceneLocation '$(id)'
reject sceneLocation 'Denver`id`'
reject sceneLocation 'Den\ver'
reject sceneLocation $'Denver\nX'
reject sceneLocation $'Den\tver'
reject sceneLocation $'Denver\r'
reject sceneLocation $'Denver\x1b[31m'
reject sceneLocation $'Denver\x7f'

# The same in a UTF-8 locale, as a user's terminal runs `set`.
utf8=$(locale -a 2>/dev/null | grep -i -m1 -E '^(C|en_US)\.utf-?8$')
if [[ -n $utf8 ]]; then
  t_ok "[$utf8] sceneLocation accepts 'Zürich'" env LC_ALL="$utf8" bash -c "$fn"$'\nvalid_setting_value sceneLocation Zürich'
  t_not "[$utf8] sceneLocation rejects a backtick" env LC_ALL="$utf8" bash -c "$fn"$'\nvalid_setting_value sceneLocation "a\\`b"'
  t_not "[$utf8] sceneLocation rejects a control character" env LC_ALL="$utf8" bash -c "$fn"$'\nvalid_setting_value sceneLocation "$(printf \'a\\001b\')"'
else
  t_skip "sceneLocation in a UTF-8 locale" "no UTF-8 locale installed"
fi

# The settings that existed before still behave.
accept market en-GB; reject market EN-gb
accept retentionDays 7; reject retentionDays 0
# Numbers are decimal, whatever their leading zeros: "08" is an hour, and
# "0400" is 400 days (too many), not octal 256.
accept lightStart 08; accept lightStart 09; accept lightEnd 08; accept retentionDays 030; reject lightEnd 024
reject lightStart 24; reject lightEnd 25; reject retentionDays 0400; reject retentionDays 366
reject retentionDays 18446744073709551623; reject lightStart 0008; reject lightStart -1; reject lightStart ""
accept screensaverStyle depth; reject screensaverStyle sepia

# `set` writes each value with its default's JSON type: numbers stay numbers
# and switches booleans, but free text is a string whatever it looks like, so
# a postcode keeps its leading zeros.
setter=$(sed -n '/^set_setting() {/,/^}/p' "$SCRIPT")
[[ -n $setter ]] || { echo "Bail out! set_setting not found in $SCRIPT"; exit 1; }
eval "$setter"
# As the real fail() does: stop the command. t_ok runs each `set` in a
# subshell, so a refusal fails that test instead of ending this file.
fail() { echo "fail: $*" >&2; exit 1; }
# shellcheck disable=SC2034  # read by set_setting
JQ=$(command -v jq) MV=$(command -v mv)
PLUGIN_ID="io.github.chrisandtre.bing-wallpaper"
t_tmpdir; SHELL_JSON="$T_TMP/shell.json"
printf '{"bar":{"layout":{"right":[{"id":"%s"}]}}}\n' "$PLUGIN_ID" >"$SHELL_JSON"
stored() { jq -c --arg id "$PLUGIN_ID" --arg k "$1" '.bar.layout.right[] | select(.id == $id) | .[$k]' "$SHELL_JSON"; }
while IFS='|' read -r key value want what; do
  t_ok "set $key '$value' is accepted" set_setting "$key" "$value"
  t_eq "set: $what" "$want" "$(stored "$key")"
done <<'SETS'
sceneLocation|02134|"02134"|a postcode with a leading zero is stored as text
sceneLocation|040 01|"040 01"|a postcode with a space likewise
sceneLocation|true|"true"|a place that reads like a switch is still text
retentionDays|30|30|a number setting is stored as a number
notify|false|false|a switch is stored as a boolean
market|en-GB|"en-GB"|other text is a string
lightStart|08|8|an hour with a leading zero is stored as its decimal number
retentionDays|030|30|so is a day count
aiDailyLimit|off|0|AI paintings a day off is stored as the number 0
aiDailyLimit|08|8|and 08 as 8
SETS
t_not "set refuses an invalid value" set_setting retentionDays 0
t_eq "set: ... and leaves the stored one alone" 30 "$(stored retentionDays)"
t_not "set refuses 0400 days (400, not octal 256)" set_setting retentionDays 0400

# Reading settings back: a number reaches the code that does arithmetic on it
# as plain decimal, from shell.json or from the environment.
for fn in setting_entry load_settings; do
  eval "$(sed -n "/^$fn() {/,/^}/p" "$SCRIPT")"
done
set_setting sceneLocation 02134
jq '.bar.layout.right[0].lightEnd = "019"' "$SHELL_JSON" >"$T_TMP/s.json" && mv "$T_TMP/s.json" "$SHELL_JSON"
BING_WALLPAPER_LIGHTSTART=08 BING_WALLPAPER_AIDAILYLIMIT=off load_settings
t_eq "load_settings: an hour of 08 from the environment reads as 8" 8 "${SETTINGS[lightStart]}"
t_eq "load_settings: 019 from shell.json reads as 19" 19 "${SETTINGS[lightEnd]}"
t_eq "load_settings: the stored text setting keeps its zeros" 02134 "${SETTINGS[sceneLocation]}"
t_eq "load_settings: AI paintings a day off from the environment reads as 0" 0 "${SETTINGS[aiDailyLimit]}"
jq '.bar.layout.right[0].aiDailyLimit = "abc"' "$SHELL_JSON" >"$T_TMP/s.json" && mv "$T_TMP/s.json" "$SHELL_JSON"
load_settings
t_eq "load_settings: a hand-edited abc reads as the default 8, not Off" 8 "${SETTINGS[aiDailyLimit]}"
# A JSON number is read as the panel reads it (Model.aiLimit): the same value
# however it was written, a fraction refused in both.
for pair in 4.0:4 -0:0 1e1:10 4.5:8 12:12; do
  jq --argjson v "${pair%%:*}" '.bar.layout.right[0].aiDailyLimit = $v' "$SHELL_JSON" >"$T_TMP/s.json" &&
    mv "$T_TMP/s.json" "$SHELL_JSON"
  load_settings
  t_eq "load_settings: a stored number ${pair%%:*} reads as ${pair#*:}" "${pair#*:}" "${SETTINGS[aiDailyLimit]}"
done

t_done
