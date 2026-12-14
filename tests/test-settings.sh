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

# sceneLocation: auto, timezone, "lat,lon", or a place name for the geocoder.
accept sceneLocation auto
accept sceneLocation timezone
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
# Coordinates pasted with a tab or a line break are refused, not stored and
# then read back as no value.
reject sceneLocation $'39.74,\t-104.99'
reject sceneLocation $'39.74,\n-104.99'
reject sceneLocation $'39.74,\r-104.99'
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
setter=$(sed -n '/^setting_entries_jq() {/,/^}/p; /^set_setting_check() {/,/^}/p; /^set_setting() {/,/^}/p' "$SCRIPT")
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
# With no entry for the plugin (it was disabled), set says so rather than
# succeed at changing nothing; one in plugins[] (headless) counts.
cp "$SHELL_JSON" "$T_TMP/with-entry.json"
printf '{"bar":{"layout":{"right":[{"id":"some.other.plugin"}]}}}\n' >"$SHELL_JSON"
t_not "set refuses when shell.json has no entry for the plugin" set_setting scene false
printf '{"plugins":[{"id":"%s"}]}\n' "$PLUGIN_ID" >"$SHELL_JSON"
t_ok "set takes an entry in plugins[]" set_setting scene false
t_eq "... and stores it there" false "$(jq -c --arg id "$PLUGIN_ID" '.plugins[] | select(.id == $id) | .scene' "$SHELL_JSON")"
# Omarchy 4's bar has six sections, and `omarchy plugin add` puts a manifest's
# "center" widget in centerEnd, beside the clock.
for section in centerEnd centerBegin tray left; do
  printf '{"bar":{"layout":{"center":[{"id":"clock"}],"%s":[{"id":"%s"}]}}}\n' "$section" "$PLUGIN_ID" >"$SHELL_JSON"
  t_ok "set finds the entry in $section" set_setting scene false
  t_eq "... stores it there, and adds no other section" "false|[\"center\",\"$section\"]" \
    "$(jq -c --arg id "$PLUGIN_ID" --arg s "$section" '(.bar.layout[$s][] | select(.id == $id) | .scene), (.bar.layout | keys_unsorted)' "$SHELL_JSON" | paste -sd'|')"
done
# An entry written as the bare id (Omarchy reads it as {id}) becomes an object
# holding the setting.
printf '{"bar":{"layout":{"centerEnd":["clock","%s"]}}}\n' "$PLUGIN_ID" >"$SHELL_JSON"
t_ok "set takes an entry written as the bare id" set_setting scene false
t_eq "... and turns it into an object holding the setting" '["clock",{"id":"'"$PLUGIN_ID"'","scene":false}]' \
  "$(jq -c '.bar.layout.centerEnd' "$SHELL_JSON")"
# A shell.json that cannot be read is said to be that, not a missing entry.
printf '{"bar":{"layout":{"right":[{"id":"%s","scene":true,}]}}}\n' "$PLUGIN_ID" >"$SHELL_JSON"
t_match "set says a shell.json it cannot read is that, not a disabled plugin" "cannot be read as JSON" \
  "$( (set_setting scene false) 2>&1)"
mv "$T_TMP/with-entry.json" "$SHELL_JSON"

# Reading settings back: a number reaches the code that does arithmetic on it
# as plain decimal, from shell.json or from the environment.
for fn in setting_entries_jq setting_entry load_settings; do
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
t_eq "load_settings: a hand-edited abc turns the AI off, not on at the default 8" 0 "${SETTINGS[aiDailyLimit]}"
# A JSON number is read as the panel reads it (Model.aiLimit): the same value
# however it was written, a fraction refused in both. A value it cannot read
# turns the AI off; only a missing (null) or empty one is the default.
for pair in 4.0:4 -0:0 1e1:10 4.5:0 -1:0 49:0 false:0 true:0 null:8 \"\":8 \"none\":0 \"8\\n\":0 \"\\u00008\":0 \"4\\u00008\":0 12:12; do
  jq --argjson v "${pair%%:*}" '.bar.layout.right[0].aiDailyLimit = $v' "$SHELL_JSON" >"$T_TMP/s.json" &&
    mv "$T_TMP/s.json" "$SHELL_JSON"
  load_settings
  t_eq "load_settings: a stored ${pair%%:*} reads as ${pair#*:}" "${pair#*:}" "${SETTINGS[aiDailyLimit]}"
done

# A shell.json that cannot be read (a hand edit with a trailing comma, a write
# caught halfway) turns the AI off; every other setting is its default. With
# no shell.json at all, the AI is the default too.
cp "$SHELL_JSON" "$T_TMP/good.json"
printf '{"bar":{"layout":{"right":[{"id":"%s","aiDailyLimit":12,"scene":false,}]}}}\n' "$PLUGIN_ID" >"$SHELL_JSON"
load_settings
t_eq "load_settings: a shell.json that cannot be read turns the AI off, the rest default" "0|true" \
  "${SETTINGS[aiDailyLimit]}|${SETTINGS[scene]}"
t_eq "... and marks the run, so that nothing acts on those defaults" 1 "$SETTINGS_UNREADABLE"
: >"$SHELL_JSON"
load_settings
t_eq "load_settings: an empty shell.json turns the AI off too" 0 "${SETTINGS[aiDailyLimit]}"
rm -f -- "$SHELL_JSON"
load_settings
t_eq "load_settings: with no shell.json the AI is the default" "${DEFAULTS[aiDailyLimit]}" "${SETTINGS[aiDailyLimit]}"
# The panel's settings are read from whichever bar section holds the widget.
for section in centerEnd centerBegin tray; do
  printf '{"bar":{"layout":{"%s":["clock",{"id":"%s","aiDailyLimit":0,"scene":false}]}}}\n' "$section" "$PLUGIN_ID" >"$SHELL_JSON"
  load_settings
  t_eq "load_settings: an entry in $section is read" "0|false" "${SETTINGS[aiDailyLimit]}|${SETTINGS[scene]}"
done
printf '{"bar":{"layout":{"centerEnd":["%s"]}}}\n' "$PLUGIN_ID" >"$SHELL_JSON"
load_settings
t_eq "load_settings: an entry written as the bare id has every default" \
  "${DEFAULTS[aiDailyLimit]}|${DEFAULTS[scene]}" "${SETTINGS[aiDailyLimit]}|${SETTINGS[scene]}"
mv "$T_TMP/good.json" "$SHELL_JSON"
# Text with a control character is no value for any setting, not one the
# shell's $(...) trimmed: "true\n" is not true.
jq '.bar.layout.right[0].scene = "false\n"' "$SHELL_JSON" >"$T_TMP/s.json" && mv "$T_TMP/s.json" "$SHELL_JSON"
load_settings
t_eq "load_settings: scene \"false\\n\" is no value, so the default" "${DEFAULTS[scene]}" "${SETTINGS[scene]}"
t_eq "load_settings: a shell.json that can be read does not mark the run" 0 "$SETTINGS_UNREADABLE"

# The entry read is the one the panel shows and `set` writes: a bare id in the
# bar comes before an entry with settings in plugins[], and setting something
# else changes nothing more.
cp "$SHELL_JSON" "$T_TMP/good.json"
printf '{"bar":{"layout":{"centerEnd":["clock","%s"]}},"plugins":[{"id":"%s","aiDailyLimit":0,"scene":false}]}\n' \
  "$PLUGIN_ID" "$PLUGIN_ID" >"$SHELL_JSON"
load_settings
before="${SETTINGS[aiDailyLimit]}|${SETTINGS[scene]}"
(set_setting market en-GB)
load_settings
t_eq "load_settings: a bare id in the bar is read before plugins[], and set changes nothing else" \
  "${DEFAULTS[aiDailyLimit]}|${DEFAULTS[scene]} ${DEFAULTS[aiDailyLimit]}|${DEFAULTS[scene]}|en-GB" \
  "$before ${SETTINGS[aiDailyLimit]}|${SETTINGS[scene]}|${SETTINGS[market]}"
# A shell.json that is a link (a dotfiles checkout) is written where it leads;
# the link and the file's permissions stay.
mkdir -p "$T_TMP/dot"
printf '{"bar":{"layout":{"centerEnd":[{"id":"%s"}]}}}\n' "$PLUGIN_ID" >"$T_TMP/dot/shell.json"
chmod 644 "$T_TMP/dot/shell.json"
rm -f -- "$SHELL_JSON"
ln -s "$T_TMP/dot/shell.json" "$SHELL_JSON"
t_ok "set writes a shell.json that is a link" set_setting units metric
t_eq "... where it leads, keeping the link and the permissions" 'link|644|"metric"' \
  "$([[ -L $SHELL_JSON ]] && echo link || echo file)|$(stat -c %a "$T_TMP/dot/shell.json")|$(jq -c '.bar.layout.centerEnd[0].units' "$T_TMP/dot/shell.json")"
# A link that leads nowhere (the dotfiles folder moved) is a shell.json that
# cannot be read, not a missing one: the AI is off and the run is marked.
rm -f -- "$SHELL_JSON"
ln -s "$T_TMP/moved/shell.json" "$SHELL_JSON"
load_settings
t_eq "load_settings: a link to nowhere reads as a shell.json it cannot read" "0|1" \
  "${SETTINGS[aiDailyLimit]}|$SETTINGS_UNREADABLE"
rm -f -- "$SHELL_JSON"
mv "$T_TMP/good.json" "$SHELL_JSON"

t_done
