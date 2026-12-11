#!/usr/bin/env bash
# The places that describe the plugin agree with the code: the manifest's
# version has a changelog entry, and the README documents every setting,
# every command and every host the scripts talk to.

# shellcheck source=tests/helpers.sh
source "$(dirname "$0")/helpers.sh"

t_have jq || t_skip_all "jq is not installed"
SCRIPT="$ROOT/bin/bing-wallpaper"
README="$ROOT/README.md"

version=$(jq -r .version "$ROOT/manifest.json")
t_match "manifest version is x.y.z" '^[0-9]+\.[0-9]+\.[0-9]+$' "$version"
t_ok "CHANGELOG.md has an entry for $version" grep -q "^## \[$version\] - [0-9]\{4\}-[0-9]\{2\}-[0-9]\{2\}$" "$ROOT/CHANGELOG.md"

eval "$(sed -n '/^declare -A DEFAULTS=(/,/^)/p' "$SCRIPT")"
for key in $(printf '%s\n' "${!DEFAULTS[@]}" | sort); do
  t_ok "README's settings table has $key (default ${DEFAULTS[$key]})" grep -qF "| \`$key\` | \`${DEFAULTS[$key]}\` |" "$README"
done

# The AI allowance: what the README says about it is what the code does.
t_not "README no longer mentions sceneEngine" grep -q sceneEngine "$README"
asof=$(sed -n 's/^AI_PRICES_AS_OF="\(.*\)"$/\1/p' "$ROOT/lib/ai.sh")
t_ok "README's estimates are dated as lib/ai.sh's ($asof)" grep -qF "$asof list prices" "$README"
price() { bash -c 'source "$1/lib/ai.sh" 2>/dev/null; shift; ai_price_cents "$@"' _ "$ROOT" "$@"; }
paint=$(price painting gemini-nano-banana-3 4K) check=$(price check claude-opus-5-5) bible=$(price bible claude-opus-5-5)
for n in 4 8 12 24; do
  c=$(( n * paint + n * check + bible ))
  dollars=$(printf '%d.%02d' "$(( c / 100 ))" "$(( c % 100 ))")
  t_ok "README's cost table: $n a day is about \$$dollars" grep -qE "^\| $n( \(default\))? \| \\\$${dollars/./\\.} \|$" "$README"
done
eval "$(sed -n '/^valid_setting_value() {/,/^}/p' "$SCRIPT")"
presets=$(sed -n 's/^var AI_LIMIT_PRESETS = \[\(.*\)\]$/\1/p' "$ROOT/Model.js" | tr -d ' ' | tr ',' ' ')
[[ -n $presets ]] || t_result 1 "Model.js's AI_LIMIT_PRESETS can be found"
for n in $presets; do
  t_ok "the panel's $n AI paintings a day is a value the script accepts" valid_setting_value aiDailyLimit "$n"
done
t_eq "the panel's default AI paintings a day is the script's" "${DEFAULTS[aiDailyLimit]}" \
  "$(sed -n 's/^var AI_LIMIT_DEFAULT = \([0-9]*\)$/\1/p' "$ROOT/Model.js")"

cmds=$(sed -n "s/.*unknown command '\$cmd' (\([a-z|-]*\)).*/\1/p" "$SCRIPT" | tr '|' ' ')
[[ -n $cmds ]] || t_result 1 "the command list in bin/bing-wallpaper's main() can be found"
for cmd in $cmds; do
  t_ok "README's CLI section has '$cmd'" grep -qE "^bing-wallpaper $cmd( |$)" "$README"
done

# `bing-wallpaper help` prints the usage block at the top of the script.
t_tmpdir; T=$T_TMP
mkdir -p "$T/home"
help=$(env -i HOME="$T/home" XDG_RUNTIME_DIR="$T" PATH=/usr/bin:/bin bash "$SCRIPT" help 2>&1)
for cmd in $cmds; do
  t_ok "bing-wallpaper help mentions '$cmd'" grep -q "bing-wallpaper $cmd" <<<"$help"
done
t_ok "bing-wallpaper help shows the whole usage block (ai-key status)" grep -q "ai-key status" <<<"$help"
t_ok "bing-wallpaper help ends with the BING_WALLPAPER_<KEY> note" grep -q "BING_WALLPAPER_MARKET" <<<"$help"
t_ok "bing-wallpaper help prints no code" eval '! grep -q "set -o pipefail" <<<"$help"'
fhelp=$(env -i HOME="$T/home" XDG_RUNTIME_DIR="$T" PATH=/usr/bin:/bin bash "$SCRIPT" fetch --help 2>&1)
t_eq "bing-wallpaper fetch --help prints the same usage" "$help" "$fhelp"

for url in $(grep -ohE 'https://[A-Za-z0-9.-]+' "$SCRIPT" "$ROOT"/lib/*.sh | sort -u); do
  t_ok "README names the host ${url#https://}" grep -qF "${url#https://}" "$README"
done
t_ok "README credits Open-Meteo (CC BY 4.0)" grep -q 'Weather data by Open-Meteo.com' "$README"

t_done
