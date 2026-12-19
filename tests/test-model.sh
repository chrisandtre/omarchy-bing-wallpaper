#!/usr/bin/env bash
# Model.js unit tests under node. Skipped if node is not installed.

# shellcheck source=tests/helpers.sh
source "$(dirname "$0")/helpers.sh"

t_have node || t_skip_all "node is not installed"

LOADER='
const fs = require("fs")
const src = fs.readFileSync(process.argv[1], "utf8").replace(/^\.pragma library\s*$/m, "")
const names = [...src.matchAll(/^(?:function|var) ([A-Za-z_][A-Za-z0-9_]*)/gm)].map(m => m[1])
const M = new Function("Qt", src + "\nreturn {" + names.join(",") + "}")({})
const v = new Function("M", "return (" + process.argv[2] + ")")(M)
process.stdout.write(typeof v === "string" ? v : JSON.stringify(v))
'
m() { node -e "$LOADER" "$ROOT/Model.js" "$1"; }

t_ok "Model.js loads" m 'typeof M.sceneBadge === "function"'
t_eq "safeLink accepts bing.com https" "https://www.bing.com/search?q=test" "$(m 'M.safeLink("https://www.bing.com/search?q=test")')"
t_eq "safeLink rejects non-bing host" "" "$(m 'M.safeLink("https://evil.example/foo")')"
t_eq "resolveUnits auto en-US is imperial" "imperial" "$(m 'M.resolveUnits("auto", "en-US")')"
t_eq "resolveUnits auto de-DE is metric" "metric" "$(m 'M.resolveUnits("auto", "de-DE")')"
t_eq "temperature imperial" "68°F" "$(m 'M.temperature(20, "imperial", "en-US")')"
t_eq "temperature metric negative" "−3°C" "$(m 'M.temperature(-3, "metric", "de-DE")')"

SCENE='{"enabled":true,"engine":"shader","place":"Englewood","sun":{"phase":"night"},"weather":{"sky":"rain","label":"Rain","temperature":15}}'
t_eq "sceneBadge" "RAIN 59°F" "$(m "M.sceneBadge($SCENE, 'auto', 'en-US')")"
t_eq "sceneLine" "Night  ·  Rain 59°F  ·  Englewood" "$(m "M.sceneLine($SCENE, 'auto', 'en-US')")"
t_eq "aiStatusLine hidden without key" "" "$(m "M.aiStatusLine({enabled:true,ai:{hasKey:false}})")"
t_eq "aiStatusLine shown with key" "AI repainted  ·  Gemini (1/4 today)" \
  "$(m "M.aiStatusLine({enabled:true,engine:'ai',ai:{hasKey:true,enabled:true,painter:'gemini',imagesToday:1,limit:4,lastError:''}})")"
t_eq "statusLine up to date" "Theme and wallpaper up to date" "$(m 'M.statusLine({status:"ok",theme:"applied"})')"

t_done
