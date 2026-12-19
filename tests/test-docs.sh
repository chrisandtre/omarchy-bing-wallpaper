#!/usr/bin/env bash
# Docs, manifest, changelog, and QML conventions stay in sync with the code.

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
[[ -n $cmds ]] || t_result 1 "command list in bin/bing-wallpaper main() found"
for cmd in $cmds; do
  t_ok "README's CLI section has '$cmd'" grep -qE "^bing-wallpaper $cmd( |$)" "$README"
done

t_tmpdir; T=$T_TMP
mkdir -p "$T/home"
help=$(env -i HOME="$T/home" XDG_RUNTIME_DIR="$T" PATH=/usr/bin:/bin bash "$SCRIPT" help 2>&1)
for cmd in $cmds; do
  t_ok "bing-wallpaper help mentions '$cmd'" grep -q "bing-wallpaper $cmd" <<<"$help"
done
t_ok "bing-wallpaper help prints no code" eval '! grep -q "set -o pipefail" <<<"$help"'

has_host() { grep -qE "(^|[^A-Za-z0-9.-])${1//./\\.}([^A-Za-z0-9.-]|\\.?$|\\.[^A-Za-z0-9])"; }
for url in $(grep -ohE 'https://[A-Za-z0-9.-]+' "$SCRIPT" "$ROOT"/lib/*.sh | sort -u); do
  t_ok "README names host ${url#https://}" has_host "${url#https://}" <"$README"
done
t_ok "README credits Open-Meteo (CC BY 4.0)" grep -q 'Weather data by Open-Meteo.com' "$README"

for img in $(grep -oE 'src="[^"]+"|\]\([^)]+\.(png|jpg|jpeg|webp|gif|svg)\)' "$README" |
             sed -E 's/^src="(.*)"$/\1/; s/^\]\((.*)\)$/\1/' | grep -v '^https\?:' | sort -u); do
  t_ok "README's picture $img exists" test -f "$ROOT/$img"
done

bare=$(grep -nE '(^|[^A-Za-z.])Color\.[a-z]' "$ROOT"/*.qml "$ROOT"/scene/*.qml "$ROOT"/lock/*.qml | sed "s|$ROOT/||")
t_eq "every theme colour in QML uses Commons.Color" "" "$bare"

t_done
