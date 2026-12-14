#!/usr/bin/env bash
# Model.js, the panel's logic, under node: the AI paintings a day setting as
# the script reads it, the dropdown's options, the budget line and the AI
# lines -- and that its cost estimates agree with `bing-wallpaper ai-key
# status` (lib/scene.sh). Skipped without node.

# shellcheck source=tests/helpers.sh
source "$(dirname "$0")/helpers.sh"

t_have node || t_skip_all "node is not installed"

# Model.js is a QML JavaScript library: without its pragma it is plain
# JavaScript. m EXPR prints what EXPR gives, with M the library (strings as
# they are, anything else as JSON).
LOADER='
const fs = require("fs")
const src = fs.readFileSync(process.argv[1], "utf8").replace(/^\.pragma library\s*$/m, "")
const names = [...src.matchAll(/^(?:function|var) ([A-Za-z_][A-Za-z0-9_]*)/gm)].map(m => m[1])
const M = new Function("Qt", src + "\nreturn {" + names.join(",") + "}")({})
const v = new Function("M", "return (" + process.argv[2] + ")")(M)
process.stdout.write(typeof v === "string" ? v : JSON.stringify(v))
'
m() { node -e "$LOADER" "$ROOT/Model.js" "$1"; }

t_ok "Model.js loads" m 'typeof M.aiLimit === "function"'

# The setting, read as bin/bing-wallpaper reads it.
t_eq "aiLimit: '8', 8 and '08' are 8" "[8,8,8]" "$(m '[M.aiLimit("8"), M.aiLimit(8), M.aiLimit("08")]')"
t_eq "aiLimit: 'off' and 'OFF' are 0, as is 0" "[0,0,0]" "$(m '[M.aiLimit("off"), M.aiLimit("OFF"), M.aiLimit(0)]')"
t_eq "aiLimit: 48 is the most" "[48,48]" "$(m '[M.aiLimit(48), M.aiLimit("48")]')"
t_eq "aiLimit: a value it cannot read is Off, not the default" "[0,0,0,0,0,0,0,0,0,0,0,0]" \
  "$(m '[M.aiLimit("49"), M.aiLimit("abc"), M.aiLimit(-1), M.aiLimit(8.5), M.aiLimit("008"), M.aiLimit(true), M.aiLimit(false), M.aiLimit(" 8"), M.aiLimit(NaN), M.aiLimit({}), M.aiLimit("8\n"), M.aiLimit("\u00008")]')"
t_eq "aiLimit: missing or empty is the default 8" "[8,8,8]" \
  "$(m '[M.aiLimit(null), M.aiLimit(undefined), M.aiLimit("")]')"
t_eq "aiLimit: a JSON 4.0, -0 or 1e1 is the number it says, as load_settings reads it" "[4,0,10]" \
  "$(m '[M.aiLimit(JSON.parse("4.0")), M.aiLimit(JSON.parse("-0")), M.aiLimit(JSON.parse("1e1"))]')"
t_eq "the default is the script's" "$(sed -n 's/^  \[aiDailyLimit\]="\([0-9]*\)"$/\1/p' "$ROOT/bin/bing-wallpaper")" "$(m 'M.AI_LIMIT_DEFAULT')"

# A day as `ai-key status` shows it: 3 paintings, 4 Claude requests (one a
# bible), at 8 a day with every key, the critic on and Gemini at 4K.
AI='{"on":true,"critic":true,"painter":"gemini","setting":"auto","provider":"gemini","keys":{"anthropic":true,"gemini":true,"openai":true},"imagesToday":3,"claudeToday":4,"bibleToday":1,"limit":8,"claudeLimit":10,"estimate":{"asOf":"December 2026","paintingCents":11,"checkCents":4,"bibleCents":12,"unpriced":""}}'
t_eq "aiDayCents: a whole day at 8 is 132 cents, as the CLI says" 132 "$(m "M.aiDayCents($AI, 8)")"
t_eq "aiSpentCents: today so far is 57, as the CLI says" 57 "$(m "M.aiSpentCents($AI)")"
t_eq "aiDayCents: at 4, 12 and 24 (the README's table)" "[72,192,372]" "$(m "[M.aiDayCents($AI, 4), M.aiDayCents($AI, 12), M.aiDayCents($AI, 24)]")"
t_eq "aiDayCents: Off costs nothing" 0 "$(m "M.aiDayCents($AI, 0)")"
t_eq "aiDayCents: a missing price gives no figure, not a part of one" null \
  "$(m "M.aiDayCents(Object.assign({}, $AI, {estimate: {paintingCents: null, checkCents: 4, bibleCents: 12}}), 8)")"
t_eq "aiDayCents: without the critic, no checks" 100 "$(m "M.aiDayCents(Object.assign({}, $AI, {critic: false}), 8)")"
t_eq "aiDayCents: both bible tries made today count, so the day is never below what is spent" 144 \
  "$(m "M.aiDayCents(Object.assign({}, $AI, {bibleToday: 2}), 8)")"
t_eq "aiDollars" '$1.32|$0.05|$12.00' "$(m 'M.aiDollars(132) + "|" + M.aiDollars(5) + "|" + M.aiDollars(1200)')"

# The dropdown.
t_eq "aiLimitOptions: Off, 4, 8, 12 and 24" '["0","4","8","12","24"]' "$(m "M.aiLimitOptions($AI, 8).map(o => o.value)")"
t_eq "... plus a value set in a terminal, in its place" '["0","4","6","8","12","24"]' "$(m "M.aiLimitOptions($AI, 6).map(o => o.value)")"
t_eq "... and nothing the script would refuse" '["0","4","8","12","24"]' "$(m "M.aiLimitOptions($AI, 99).map(o => o.value)")"
t_eq "the first is Off" "Off (no AI)" "$(m "M.aiLimitOptions($AI, 8)[0].label")"
t_eq "each says what a whole day of it costs" "8 a day  ·  about \$1.32" "$(m "M.aiLimitOptions($AI, 8)[2].label")"
t_eq "a custom value says so" "6 a day (custom)  ·  about \$1.02" "$(m "M.aiLimitOptions($AI, 6)[2].label")"
t_eq "without an estimate, no label has a price" false "$(m 'M.aiLimitOptions({}, 8).some(o => o.label.indexOf("$") >= 0)')"
t_eq "no label is over 40 characters" true "$(m "M.aiLimitOptions($AI, 48).every(o => o.label.length <= 40)")"

# The budget line.
budget() { m "M.aiBudgetLine(Object.assign({}, $AI, $1), ${2:-8})"; }
t_eq "budget: Off" "Off: every hour is relit on this computer and nothing is sent to an AI service" "$(budget '{}' 0)"
t_eq "budget: nothing known yet (another picture's scene)" "" "$(m 'M.aiBudgetLine({}, 8)')"
t_eq "budget: an unreadable record" "AI use today could not be read, so AI waits until tomorrow" "$(budget '{unreadable: true}')"
t_eq "budget: no keys" "Uses your own API keys, none stored yet: bing-wallpaper ai-key gemini (the README says what it costs)" \
  "$(budget '{keys: {anthropic: false, gemini: false, openai: false}}')"
t_eq "budget: a Claude key only" "Claude writes the captions; for paintings, store an image key: bing-wallpaper ai-key gemini" \
  "$(budget '{keys: {anthropic: true, gemini: false, openai: false}}')"
t_eq "budget: AI provider None" "AI provider is None: Claude writes the captions, nothing is painted" "$(budget '{setting: "off"}')"
t_eq "budget: today so far" "Today: 3 of 8 used  ·  about \$0.57 so far (estimate)" "$(budget '{}')"
t_eq "budget: all used" "All 8 used today; the rest of today is relit on this computer, more after midnight  ·  about \$1.12 (estimate)" \
  "$(budget '{imagesToday: 8}')"
t_eq "budget: more than a lowered limit" "10 used today, more than 8; the rest of today is relit on this computer" "$(budget '{imagesToday: 10}')"
t_eq "budget: a model with no price" "Today: 3 of 8 used  ·  no cost estimate for gpt-image-2.6-sunburst" \
  "$(budget '{estimate: {paintingCents: null, checkCents: 4, bibleCents: 12, unpriced: "gpt-image-2.6-sunburst"}}')"
t_eq "budget: the limit is the panel's, not the last scene.json's" "Today: 3 of 4 used  ·  about \$0.57 so far (estimate)" "$(budget '{}' 4)"

# Through the day.
SCENE="{enabled: true, engine: \"ai\", ai: $AI}"
t_eq "aiLine: painted, with today's count" "Painted by AI  ·  Gemini + Claude  ·  3 of 8 today" "$(m "M.aiLine($SCENE)")"
t_eq "aiLine: AI off" "Relit on this computer  ·  AI is off" \
  "$(m "M.aiLine({enabled: true, engine: \"local\", ai: Object.assign({}, $AI, {on: false, provider: \"\"})})")"
t_eq "aiLine: today's paintings used" "Relit on this computer  ·  today's 8 AI paintings are used; more after midnight" \
  "$(m "M.aiLine({enabled: true, engine: \"local\", ai: Object.assign({}, $AI, {provider: \"\", imagesToday: 8, paused: \"\"})})")"
t_eq "aiNote: quiet while AI is off" "" "$(m "M.aiNote({enabled: true, ai: {on: false, lastError: \"x\"}})")"
t_eq "aiNote: the last problem otherwise" "Last AI problem: x" "$(m "M.aiNote({enabled: true, ai: {on: true, lastError: \"x\"}})")"
t_eq "the provider None option says what is left" "None (captions only)" "$(m 'M.optionLabel(M.AI_PROVIDERS, "off", "")')"
t_eq "SCENE_ENGINES is gone" undefined "$(m 'typeof M.SCENE_ENGINES')"

# Where "here" is, always with where it came from: a VPN or a stale pin must
# be plain to see.
loc() { m "M.locationLine($1, Object.assign({enabled: true, clock: \"here\"}, $2), \"here\")"; }
t_eq "locationLine: Omarchy's weather location" "Englewood, the location set for Omarchy's weather" \
  "$(loc '"auto"' '{place: "Englewood", placeSource: "omarchy"}')"
t_match "locationLine: the network's, which a VPN can move" '^Englewood, found from your network \(a VPN can move it; pin yours with omarchy-weather-location --set\)$' \
  "$(loc '"auto"' '{place: "Englewood", placeSource: "network"}')"
t_eq "locationLine: the time zone's" "New York, from the system time zone" \
  "$(loc '"auto"' '{place: "New York", placeSource: "timezone"}')"
t_eq "locationLine: a network place on another clock is named, and not used" \
  "New York, from the system time zone: your network says Amsterdam, which keeps another clock (a VPN?)" \
  "$(loc '"auto"' '{place: "New York", placeSource: "timezone", placeElsewhere: "Amsterdam"}')"
t_eq "locationLine: sceneLocation timezone" "New York, from the system time zone" \
  "$(loc '"timezone"' '{place: "New York", placeSource: "timezone"}')"
t_eq "locationLine: a typed name that was found" "Englewood, FL (Englewood, Florida)" \
  "$(loc '"Englewood, FL"' '{place: "Englewood, Florida", placeSource: "geocode"}')"
# shellcheck disable=SC1111  # the panel's own curly quotes, on purpose
t_eq "locationLine: a typed name that was not" "Could not find “Nowhere”, so using New York" \
  "$(loc '"Nowhere"' '{place: "New York", placeSource: "timezone"}')"
t_eq "locationLine: no scene yet" "Automatic" "$(m 'M.locationLine("auto", {}, "here")')"

# The status line under the picture.
t_eq "statusLine: up to date" "Theme and wallpaper up to date" "$(m 'M.statusLine({status: "ok", theme: "applied"})')"
t_eq "statusLine: a theme owed by a cut-off refresh is not up to date" \
  "Theme not applied yet; it goes on at the next refresh" "$(m 'M.statusLine({status: "ok", theme: "pending"})')"

t_done
