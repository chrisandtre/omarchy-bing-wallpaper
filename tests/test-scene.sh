#!/usr/bin/env bash
# shellcheck disable=SC2034  # SETTINGS is read by lib/scene.sh
# End-to-end tests for lib/scene.sh: v2 scene.json, preview overrides, legacy
# *-live-*.jpg cleanup, and optional AI daily cap.

# shellcheck source=tests/helpers.sh
source "$(dirname "$0")/helpers.sh"

t_have jq || t_skip_all "jq is not installed"

t_tmpdir; T=$T_TMP
t_setup_env "$T"
# shellcheck source=lib/scene-data.sh
source "$ROOT/lib/scene-data.sh"
# shellcheck source=lib/ai.sh
source "$ROOT/lib/ai.sh"
# shellcheck source=lib/scene.sh
source "$ROOT/lib/scene.sh"

# Stub omarchy-theme-bg-set to update the current background symlink.
mkdir -p "$T/bin" "$STATE_HOME/omarchy/current" "$BACKGROUNDS_DIR"
cat >"$T/bin/omarchy-theme-bg-set" <<SH
#!/usr/bin/env bash
ln -nsf "\$1" "$STATE_HOME/omarchy/current/background"
SH
chmod +x "$T/bin/omarchy-theme-bg-set"
PATH="$T/bin:$PATH"

# Create a sample wallpaper and a legacy *-live-*.jpg file.
printf 'fakejpeg' >"$BACKGROUNDS_DIR/2026-12-18-PortoVenere-en-US.jpg"
printf 'oldlive'  >"$BACKGROUNDS_DIR/2026-12-18-PortoVenere-en-US-live-02-12345.jpg"
ln -nsf "$BACKGROUNDS_DIR/2026-12-18-PortoVenere-en-US-live-02-12345.jpg" "$STATE_HOME/omarchy/current/background"

write_state imageId="20261218-en-US-PortoVenere" \
  image="$BACKGROUNDS_DIR/2026-12-18-PortoVenere-en-US.jpg" \
  title="The glow of inspiration" \
  copyright="Porto Venere, Italy (© Photographer)" \
  market="en-US" storyFor="20261218-en-US-PortoVenere"

mkdir -p "$SCENE_CACHE"
cp "$FIXTURES/forecast-englewood.json" "$SCENE_CACHE/weather.json"
printf '39.65,-104.99' >"$SCENE_CACHE/weather.key"
SETTINGS[scene]=true
SETTINGS[sceneClock]=here
SETTINGS[sceneLocation]="39.65,-104.99"
SETTINGS[units]=auto
SETTINGS[market]=en-US
SETTINGS[aiProvider]=auto
SETTINGS[aiModel]=auto
SETTINGS[aiDailyLimit]=4

t_ok "scene_sync runs cleanly" scene_sync --at 1796904000
t_ok "scene.json written" test -s "$SCENE_FILE"
t_eq "scene version is 2" 2 "$(jq -r .version "$SCENE_FILE")"
t_eq "engine is shader without AI key" shader "$(jq -r .engine "$SCENE_FILE")"
t_eq "frame is original Bing photo" "$BACKGROUNDS_DIR/2026-12-18-PortoVenere-en-US.jpg" "$(jq -r .frame "$SCENE_FILE")"
t_eq "legacy live file cleaned up" 0 "$(find "$BACKGROUNDS_DIR" -name '*-live-*.jpg' | wc -l | tr -d ' ')"
t_eq "current background restored to original" "$BACKGROUNDS_DIR/2026-12-18-PortoVenere-en-US.jpg" \
  "$(readlink -f "$STATE_HOME/omarchy/current/background")"
t_eq "wantsAhead is false without key" false "$(jq -r .wantsAhead "$SCENE_FILE")"

# Preview override
t_ok "scene_sync --preview rain" scene_sync --at 1796904000 --preview rain
t_eq "preview sky is rain" rain "$(jq -r .weather.sky "$SCENE_FILE")"
t_eq "preview rain layer > 0" 1 "$(jq -r 'if .layer.rain > 0.5 then 1 else 0 end' "$SCENE_FILE")"

# Disabled scene writes enabled:false
SETTINGS[scene]=false
t_ok "scene_sync when disabled" scene_sync --at 1796904000
t_eq "disabled scene.json enabled=false" false "$(jq -r .enabled "$SCENE_FILE")"

t_done
