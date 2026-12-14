#!/usr/bin/env bash
# Is this plugin still at home in the Omarchy installed here? Run it on an
# Omarchy machine after `omarchy update` (and before a release):
#
#   tests/omarchy-check.sh          # everything
#   tests/omarchy-check.sh --quick  # without the test suite
#
# It checks, against the shell actually installed:
#   1. the manifest, with Omarchy's own validator;
#   2. every piece of Omarchy the QML leans on -- each Color, Style and Util
#      member and each qs.Ui component -- still exists under that name, so a
#      rename in an update is named here rather than found as a blank panel;
#      and each compiled shader is still built from its source;
#   3. the widget renders in Omarchy's preview with no QML problems;
#   4. the running shell has logged no errors from this plugin since it started;
#   5. ShellCheck (when installed) and the test suite.
# Exit status: 0 all good, 1 something to fix. CI cannot run this: 1, 3 and 4
# need a real Omarchy desktop.
set -o pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
SHELL_DIR=${OMARCHY_SHELL_DIR:-/usr/share/omarchy/shell}
ID=$(jq -r .id "$ROOT/manifest.json" 2>/dev/null)
QUICK=0
[[ ${1:-} == --quick ]] && QUICK=1

fails=0 warns=0
ok() { printf '  ok    %s\n' "$*"; }
bad() { printf '  FAIL  %s\n' "$*"; fails=$(( fails + 1 )); }
warn() { printf '  warn  %s\n' "$*"; warns=$(( warns + 1 )); }
section() { printf '\n%s\n' "$*"; }

command -v omarchy >/dev/null 2>&1 && [[ -d $SHELL_DIR ]] ||
  { echo "This needs an Omarchy machine (no omarchy command, or no $SHELL_DIR)." >&2; exit 2; }

printf 'Omarchy %s, plugin %s %s\n' "$(omarchy version 2>/dev/null | head -1)" "$ID" \
  "$(jq -r .version "$ROOT/manifest.json" 2>/dev/null)"

# ------------------------------------------------------------------ manifest
section "1. Manifest"
if out=$(omarchy plugin validate "$ROOT" 2>&1); then ok "omarchy plugin validate"
else bad "omarchy plugin validate: $out"; fi

# --------------------------------------------------- the Omarchy API we use
section "2. Omarchy pieces the QML uses"
QML=("$ROOT"/*.qml "$ROOT"/scene/*.qml "$ROOT"/lock/*.qml)
# The qs.Ui components this plugin builds on. Kept by hand so a removal is a
# failure; the check below catches one used but missing from this list.
UI_TYPES=(BarWidget Button Dropdown KeyboardPanel Panel PanelKeyCatcher PanelSectionHeader
          PanelSeparator PanelToolTip Toggle WidgetButton)
missing=()
for t in "${UI_TYPES[@]}"; do
  [[ -f $SHELL_DIR/Ui/$t.qml ]] || grep -qE "^${t}[[:space:]]" "$SHELL_DIR/Ui/qmldir" 2>/dev/null || missing+=("$t")
done
if (( ${#missing[@]} )); then bad "qs.Ui no longer has: ${missing[*]}"
else ok "qs.Ui components: ${UI_TYPES[*]}"; fi
used=$(grep -hoE '^[[:space:]]*[A-Z][A-Za-z0-9]+[[:space:]]*\{' "${QML[@]}" | tr -d ' \t{' | sort -u)
unlisted=()
for t in $used; do
  [[ -f $SHELL_DIR/Ui/$t.qml && " ${UI_TYPES[*]} " != *" $t "* ]] && unlisted+=("$t")
done
(( ${#unlisted[@]} )) && warn "qs.Ui components used but not in UI_TYPES (add them): ${unlisted[*]}"

# member FILE NAME [top]: a property, a readonly property or a function NAME;
# with top, only one of the singleton's own (indented two spaces), not one of
# a nested group's (Color.accent, not Color.polkit's accent).
member() {
  local indent='[[:space:]]*'
  [[ ${3:-} == top ]] && indent='  '
  grep -qE "^$indent((readonly[[:space:]]+)?property[[:space:]]+[A-Za-z<>]+[[:space:]]+$2[[:space:]]*:|function[[:space:]]+$2[[:space:]]*\(|$2[[:space:]]*:)" "$1"
}
check_members() {
  local single="$1" file="$SHELL_DIR/Commons/$1.qml" name gone=() seen=()
  [[ -f $file ]] || { bad "qs.Commons no longer has $single"; return; }
  for name in $(grep -hoE "(^|[^A-Za-z.])(Commons\.)?$single\.[A-Za-z]+(\.[A-Za-z]+)?" "${QML[@]}" |
                sed -E "s/.*$single\.//" | sort -u); do
    seen+=("$name")
    # Style.font.caption: both the group and its member.
    local part where=top
    for part in ${name//./ }; do
      member "$file" "$part" "$where" || { gone+=("$single.$name"); break; }
      where=""
    done
  done
  if (( ${#gone[@]} )); then bad "renamed or removed in qs.Commons: ${gone[*]}"
  else ok "$single: ${seen[*]:-nothing used}"; fi
}
for single in Color Style Util; do check_members "$single"; done
# A bare Color can resolve to something else in a panel's scope; Omarchy's own
# panels write Commons.Color, and so does this plugin.
bare=$(grep -nE '(^|[^A-Za-z.])Color\.[a-z]' "${QML[@]}" | sed "s|$ROOT/||")
[[ -z $bare ]] && ok "every theme colour is read as Commons.Color" || bad "bare Color (write Commons.Color): $bare"

# Each compiled shader (.qsb) is built from the .frag beside it; Qt's compiler
# writes the same bytes each time, so a stale one shows.
qsb=$(command -v qsb || echo /usr/lib/qt6/bin/qsb)
for frag in "$ROOT"/scene/shaders/*.frag; do
  [[ -e $frag ]] || continue
  name=${frag#"$ROOT"/}
  if [[ ! -x $qsb ]]; then warn "Qt's shader compiler (qsb) is not installed; $name not checked"; break; fi
  fresh=$(mktemp)
  if ! "$qsb" --qt6 -o "$fresh" "$frag" >/dev/null 2>&1; then bad "$name does not compile"
  elif cmp -s "$fresh" "$frag.qsb"; then ok "$name.qsb is built from $name"
  else bad "$name.qsb is stale: $qsb --qt6 -o $name.qsb $name"; fi
  rm -f "$fresh"
done

# ---------------------------------------------------------- Omarchy preview
section "3. Omarchy's preview of the widget"
if out=$(timeout 120 omarchy agent look plugin "$ROOT" 2>&1); then
  problems=$(sed -n '/^problems:/,$p' <<<"$out" | tail -n +2)
  shot=$(sed -n 's/^screenshot: //p' <<<"$out")
  if [[ -z $problems ]]; then ok "omarchy agent look plugin: no problems (${shot:-no screenshot})"
  else bad "omarchy agent look plugin reports:"; sed 's/^/          /' <<<"$problems"; fi
else
  warn "omarchy agent look plugin did not run: $(tail -1 <<<"$out")"
fi

# ------------------------------------------------------ the running shell
section "4. The running shell's log"
pid=$(pgrep -xf 'quickshell -n -p /usr/share/omarchy/shell' | head -1)
if [[ -z $pid ]]; then
  warn "the Omarchy shell is not running; nothing to read"
else
  since=$(ps -o lstart= -p "$pid" | xargs -I{} date -d {} '+%F %T')
  dir="omarchy/plugins/$ID/"
  errs=$(journalctl --user --since "$since" --no-pager 2>/dev/null |
         grep -F "$dir" | grep -viE 'qmlscanner: Module path .* is outside of the config folder' | tail -20)
  if [[ -z $errs ]]; then ok "no errors from this plugin since the shell started ($since)"
  else bad "the shell logged, since $since:"; sed -E 's/^.*omarchy-shell\[[0-9]+\]: *//; s/^/          /' <<<"$errs"; fi
fi

# ------------------------------------------------------------ scripts
section "5. Scripts"
if command -v shellcheck >/dev/null 2>&1; then
  if out=$(cd "$ROOT" && shellcheck -S warning bin/bing-wallpaper lib/*.sh tests/*.sh tests/fixtures/mockcurl 2>&1); then ok "shellcheck"
  else bad "shellcheck:"; sed 's/^/          /' <<<"$out" | head -40; fi
else
  warn "shellcheck is not installed (omarchy pkg add shellcheck); CI runs it on pull requests"
fi
if (( QUICK )); then
  warn "test suite skipped (--quick)"
elif out=$("$ROOT/tests/run.sh" -q 2>&1); then ok "tests/run.sh: $(tail -2 <<<"$out" | head -1 | sed 's/^ *//')"
else bad "tests/run.sh:"; sed 's/^/          /' <<<"$out" | tail -30; fi

printf '\n%s\n' "$(( fails )) failed, $(( warns )) warnings"
(( fails == 0 ))
