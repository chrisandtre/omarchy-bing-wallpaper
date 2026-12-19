#!/usr/bin/env bash
# Settings validation, defaults, reading across every bar section (including
# centerEnd), symlink-safe writes, and unreadable shell.json safety.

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
  t_ok "default for $key ('${DEFAULTS[$key]}') is valid" valid "$key" "${DEFAULTS[$key]}"
done

declare -A WANT=(
  [scene]=true [sceneClock]=here [sceneLocation]=auto [units]=auto
  [aiProvider]=auto [aiModel]=auto [aiDailyLimit]=4
)
for key in $(printf '%s\n' "${!WANT[@]}" | sort); do
  t_eq "default $key" "${WANT[$key]}" "${DEFAULTS[$key]:-<missing>}"
done

t_not "unknown key is refused" valid sceneColour blue
accept scene true; accept scene false
reject scene yes; reject scene TRUE; reject scene ""

accept sceneClock here; accept sceneClock scene
reject sceneClock there; reject sceneClock ""

accept units auto; accept units metric; accept units imperial
reject units kelvin; reject units ""

accept aiProvider auto; accept aiProvider gemini; accept aiProvider openai; accept aiProvider off
reject aiProvider anthropic; reject aiProvider ""

accept aiModel auto; accept aiModel gemini-nano-banana-3; accept aiModel gpt-image-2.6-sunburst
reject aiModel ../x; reject aiModel "gemini nano"; reject aiModel ""

for n in 0 4 8 12 24 08; do accept aiDailyLimit "$n"; done
for n in 25 -1 12a "" 100 " 4" off; do reject aiDailyLimit "$n"; done

accept sceneLocation auto
accept sceneLocation timezone
accept sceneLocation "39.74,-104.99"
accept sceneLocation "39.74, -104.99"
accept sceneLocation "Englewood, CO"
accept sceneLocation "Zürich"
reject sceneLocation ""
reject sceneLocation 'Denver$HOME'
reject sceneLocation 'Denver`id`'
reject sceneLocation $'Denver\nX'
reject sceneLocation $'39.74,\t-104.99'

input=$(sed -n '/^setting_input() {/,/^}/p' "$SCRIPT")
eval "$input"
setting_input aiDailyLimit off
t_eq "setting_input: off -> 0" 0 "$REPLY"
setting_input aiDailyLimit OFF
t_eq "setting_input: OFF -> 0" 0 "$REPLY"

setter=$(sed -n '/^setting_entries_jq() {/,/^}/p; /^set_setting_check() {/,/^}/p; /^set_setting() {/,/^}/p' "$SCRIPT")
eval "$setter"
fail() { echo "fail: $*" >&2; exit 1; }
# shellcheck disable=SC2034
JQ=$(command -v jq) MV=$(command -v mv)
PLUGIN_ID="io.github.chrisandtre.bing-wallpaper"
t_tmpdir; SHELL_JSON="$T_TMP/shell.json"

for section in centerEnd centerBegin tray left right; do
  printf '{"bar":{"layout":{"center":[{"id":"clock"}],"%s":[{"id":"%s"}]}}}\n' "$section" "$PLUGIN_ID" >"$SHELL_JSON"
  t_ok "set finds entry in $section" set_setting scene false
  t_eq "... stores false in $section" false \
    "$(jq -c --arg id "$PLUGIN_ID" --arg s "$section" '.bar.layout[$s][] | select(.id == $id) | .scene' "$SHELL_JSON")"
done

printf '{"bar":{"layout":{"centerEnd":["clock","%s"]}}}\n' "$PLUGIN_ID" >"$SHELL_JSON"
t_ok "set handles bare id entry" set_setting scene false
t_eq "... promotes bare id to object" '["clock",{"id":"'"$PLUGIN_ID"'","scene":false}]' \
  "$(jq -c '.bar.layout.centerEnd' "$SHELL_JSON")"

for fn in setting_entries_jq setting_entry load_settings; do
  eval "$(sed -n "/^$fn() {/,/^}/p" "$SCRIPT")"
done

printf '{"bar":{"layout":{"centerEnd":[{"id":"%s","scene":false,"aiDailyLimit":0,"lockScreen":true}]}}}\n' "$PLUGIN_ID" >"$SHELL_JSON"
load_settings
t_eq "load_settings reads centerEnd booleans & numbers" "false|0|true|0" \
  "${SETTINGS[scene]}|${SETTINGS[aiDailyLimit]}|${SETTINGS[lockScreen]}|$SETTINGS_UNREADABLE"

printf '{"bar":{"layout":{"centerEnd":[{"id":"%s",}]}}}\n' "$PLUGIN_ID" >"$SHELL_JSON"
load_settings
t_eq "unreadable shell.json marks unreadable and turns AI off" "0|1" "${SETTINGS[aiDailyLimit]}|$SETTINGS_UNREADABLE"

mkdir -p "$T_TMP/dot"
printf '{"bar":{"layout":{"centerEnd":[{"id":"%s"}]}}}\n' "$PLUGIN_ID" >"$T_TMP/dot/shell.json"
chmod 644 "$T_TMP/dot/shell.json"
rm -f -- "$SHELL_JSON"
ln -s "$T_TMP/dot/shell.json" "$SHELL_JSON"
t_ok "set writes through symlinked shell.json" set_setting units metric
t_eq "... preserves link and mode" 'link|644|"metric"' \
  "$([[ -L $SHELL_JSON ]] && echo link || echo file)|$(stat -c %a "$T_TMP/dot/shell.json")|$(jq -c '.bar.layout.centerEnd[0].units' "$SHELL_JSON")"

t_done
