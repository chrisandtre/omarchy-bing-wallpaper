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
  [scene]=true [sceneClock]=here [sceneLocation]=auto [sceneEngine]=auto [sceneLayer]=true
  [sceneMotion]=true [sceneCaption]=true [units]=auto [aiProvider]=auto [aiModel]=auto
  [aiClaudeModel]=claude-opus-5-5 [aiCritic]=true [aiDailyLimit]=12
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

accept sceneEngine auto; accept sceneEngine local
reject sceneEngine ai; reject sceneEngine ""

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

accept aiDailyLimit 0; accept aiDailyLimit 12; accept aiDailyLimit 48
reject aiDailyLimit 49; reject aiDailyLimit -1; reject aiDailyLimit 12a; reject aiDailyLimit ""; reject aiDailyLimit 1e3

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
accept screensaverStyle depth; reject screensaverStyle sepia

# `set` writes each value with its default's JSON type: numbers stay numbers
# and switches booleans, but free text is a string whatever it looks like, so
# a postcode keeps its leading zeros.
setter=$(sed -n '/^set_setting() {/,/^}/p' "$SCRIPT")
[[ -n $setter ]] || { echo "Bail out! set_setting not found in $SCRIPT"; exit 1; }
eval "$setter"
fail() { echo "fail: $*" >&2; return 1; }
# shellcheck disable=SC2034  # read by set_setting
JQ=$(command -v jq) MV=$(command -v mv)
PLUGIN_ID="io.github.chrisandtre.bing-wallpaper"
t_tmpdir; SHELL_JSON="$T_TMP/shell.json"
printf '{"bar":{"layout":{"right":[{"id":"%s"}]}}}\n' "$PLUGIN_ID" >"$SHELL_JSON"
stored() { jq -c --arg id "$PLUGIN_ID" --arg k "$1" '.bar.layout.right[] | select(.id == $id) | .[$k]' "$SHELL_JSON"; }
set_setting sceneLocation 02134
t_eq "set: a postcode with a leading zero is stored as text" '"02134"' "$(stored sceneLocation)"
set_setting sceneLocation "040 01"
t_eq "set: a postcode with a space likewise" '"040 01"' "$(stored sceneLocation)"
set_setting sceneLocation true
t_eq "set: a place that reads like a switch is still text" '"true"' "$(stored sceneLocation)"
set_setting retentionDays 30
t_eq "set: a number setting is stored as a number" '30' "$(stored retentionDays)"
set_setting notify false
t_eq "set: a switch is stored as a boolean" 'false' "$(stored notify)"
set_setting market en-GB
t_eq "set: other text is a string" '"en-GB"' "$(stored market)"

t_done
