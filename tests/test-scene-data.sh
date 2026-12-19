#!/usr/bin/env bash
# shellcheck disable=SC2034  # SETTINGS is read by lib/scene-data.sh
# Location resolution, Open-Meteo weather lookup, WMO mapping, and seasons.

# shellcheck source=tests/helpers.sh
source "$(dirname "$0")/helpers.sh"

t_have jq || t_skip_all "jq is not installed"

t_tmpdir; T=$T_TMP
t_setup_env "$T"
# shellcheck source=lib/scene-data.sh
source "$ROOT/lib/scene-data.sh"

# Coordinates parsing
t_eq "parse valid coords" "39.74 -104.99" "$(scene_parse_coords "39.74, -104.99")"
t_eq "parse negative coords" "-33.87 151.21" "$(scene_parse_coords "-33.87,151.21")"
t_not "reject out of range lat" scene_parse_coords "95.0,10.0"
t_not "reject city name as coords" scene_parse_coords "Englewood, CO"

# WMO weather mapping
t_eq "WMO 0 clear" "clear 0.00 0.05 Clear" "$(scene_wmo 0 -1 0 0 -1)"
t_eq "WMO 3 overcast" "overcast 0.00 0.95 Overcast" "$(scene_wmo 3 -1 0 0 -1)"
t_eq "WMO 63 rain" "rain 0.68 1.00 Rain" "$(scene_wmo 63 -1 0 0 -1)"
t_eq "WMO 73 snow" "snow 0.65 1.00 Snow" "$(scene_wmo 73 -1 0 0 -1)"
t_eq "WMO 95 thunderstorm" "storm 0.85 1.00 Thunderstorm" "$(scene_wmo 95 -1 0 0 -1)"
t_eq "WMO 45 fog" "fog 0.70 0.80 Fog" "$(scene_wmo 45 -1 0 0 -1)"
t_eq "low visibility turns clear into fog" "fog 0.60 0.80 Fog" "$(scene_wmo 0 10 0 0 500)"

# Omarchy weather location takes priority for auto
mkdir -p "$(dirname "$OMARCHY_WEATHER_FILE")"
printf '{"latitude":26.96,"longitude":-82.35,"name":"Englewood"}\n' >"$OMARCHY_WEATHER_FILE"
SETTINGS[sceneClock]=here
SETTINGS[sceneLocation]=auto
scene_resolve_location; rc=$?
t_eq "resolve omarchy weather location" 0 "$rc"
t_eq "... uses omarchy source" "omarchy|Englewood|26.96|-82.35" "$LOC_SOURCE|$LOC_NAME|$LOC_LAT|$LOC_LON"

# Explicit lat,lon beats auto
SETTINGS[sceneLocation]="48.85, 2.35"
scene_resolve_location; rc=$?
t_eq "resolve explicit coords" 0 "$rc"
t_eq "... uses setting source" "setting|48.85|2.35" "$LOC_SOURCE|$LOC_LAT|$LOC_LON"

# Cached Open-Meteo forecast lookup (timestamp inside fixture: 1796954400)
mkdir -p "$SCENE_CACHE"
cp "$FIXTURES/forecast-englewood.json" "$SCENE_CACHE/weather.json"
printf '39.65,-104.99' >"$SCENE_CACHE/weather.key"
t_ok "weather lookup from fixture" scene_weather_at 1796954400 "39.65,-104.99"
t_not "weather lookup rejects mismatched location key" scene_weather_at 1796954400 "48.85,2.35"

# Seasons
t_eq "north winter" winter "$(scene_season 45 12)"
t_eq "south summer in Dec" summer "$(scene_season -33 12)"
t_eq "tropics" tropical "$(scene_season 10 6)"

t_done
