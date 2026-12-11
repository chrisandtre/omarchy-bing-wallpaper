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
