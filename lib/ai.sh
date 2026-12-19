# shellcheck shell=bash
# shellcheck disable=SC2034  # AI_* globals are read by lib/scene.sh and bin/bing-wallpaper
#
# ai.sh -- optional AI image repainting for Bing Wallpaper.
# Sourced by bin/bing-wallpaper. Nothing in here runs unless the user explicitly
# stores a Gemini or OpenAI API key with `bing-wallpaper ai-key <provider>`.
#
# Keys live one per file in $CONFIG_HOME/bing-wallpaper/keys/<provider>, mode
# 0600, never in shell.json, never passed in argv (`curl -H @file`).

AI_KEYS_DIR="$CONFIG_HOME/bing-wallpaper/keys"
AI_PROVIDERS="gemini openai"

AI_GEMINI_BASE="https://generativelanguage.googleapis.com/v1beta/models"
AI_OPENAI_URL="https://api.openai.com/v1/images/edits"

AI_IMAGE_MAX_BYTES=50331648      # 48 MiB ceiling for base64 4K JSON replies
AI_KEY_MAX_BYTES=1024

AI_HTTP=0
AI_ERROR=""
AI_FAIL_KIND=""
AI_TMP=""

ai_valid_provider() { [[ " $AI_PROVIDERS " == *" $1 "* && -n $1 ]]; }

ai_key_path() {
  ai_valid_provider "$1" || return 1
  printf '%s/%s' "$AI_KEYS_DIR" "$1"
}

ai_has_key() {
  local path
  path=$(ai_key_path "$1") || return 1
  [[ -f $path && ! -L $path && -O $path && -s $path ]] || return 1
  [[ $("$STAT" -c %a "$path" 2>/dev/null) == 600 ]] || chmod 600 "$path" 2>/dev/null || return 1
  return 0
}

ai_set_key() {
  local provider="$1" path key tmp
  path=$(ai_key_path "$provider") || { log "unknown provider '$provider' (use: gemini or openai)"; return 1; }
  IFS= read -r -n "$AI_KEY_MAX_BYTES" key || [[ -n $key ]] || { log "no key on stdin"; return 1; }
  key="${key#"${key%%[![:space:]]*}"}"
  key="${key%"${key##*[![:space:]]}"}"
  if [[ ! $key =~ ^[A-Za-z0-9_.:-]{16,512}$ ]]; then
    log "that does not look like an API key (expected 16-512 letters, digits, '-', '_', '.' or ':')"
    return 1
  fi
  ( umask 077; mkdir -p "$AI_KEYS_DIR" ) || return 1
  chmod 700 "$CONFIG_HOME/bing-wallpaper" "$AI_KEYS_DIR" 2>/dev/null
  tmp=$(umask 077; mktemp "$AI_KEYS_DIR/.$provider.XXXXXX") || return 1
  printf '%s\n' "$key" >"$tmp" && chmod 600 "$tmp" && "$MV" -f "$tmp" "$path" || { rm -f "$tmp"; return 1; }
  log "saved the $provider key to $path"
}

ai_remove_key() {
  local path
  path=$(ai_key_path "$1") || { log "unknown provider '$1' (use: gemini or openai)"; return 1; }
  rm -f "$path" && log "removed the $1 key"
  ai_sweep_tmp
}

ai_image_provider() {
  local want="${1:-auto}" p
  case "$want" in
    off) return 0 ;;
    gemini|openai) ai_has_key "$want" && { printf '%s' "$want"; return 0; } ;;
  esac
  for p in gemini openai; do
    ai_has_key "$p" && { printf '%s' "$p"; return 0; }
  done
  return 0
}

ai_model_for() {
  case "$1" in
    gemini) printf '%s' "${2:-auto}" | sed 's/^auto$/gemini-nano-banana-3/' ;;
    openai) printf '%s' "${2:-auto}" | sed 's/^auto$/gpt-image-2.6-sunburst/' ;;
  esac
}

ai_header_file() {
  local provider="$1" out="$2" path key
  path=$(ai_key_path "$provider") || return 1
  IFS= read -r key <"$path" || [[ -n $key ]] || return 1
  [[ $key =~ ^[A-Za-z0-9_.:-]{16,512}$ ]] || { log "the saved $provider key is malformed; set it again"; return 1; }
  ( umask 077
    case "$provider" in
      gemini) printf 'x-goog-api-key: %s\n' "$key" ;;
      openai) printf 'Authorization: Bearer %s\n' "$key" ;;
    esac >"$out" )
}

ai_tmpdir() {
  AI_TMP=$(umask 077; mktemp -d "${XDG_RUNTIME_DIR:-/tmp}/bing-ai.$$.XXXXXX") && [[ -d $AI_TMP ]]
}

# shellcheck disable=SC2120
ai_sweep_tmp() {
  local d pid
  for d in "${XDG_RUNTIME_DIR:-/tmp}"/bing-ai.*; do
    [[ -d $d && ! -L $d && -O $d ]] || continue
    pid=${d##*/bing-ai.}; pid=${pid%%.*}
    if [[ $pid =~ ^[0-9]+$ ]]; then
      if [[ $pid == "$$" ]]; then
        [[ ${1:-} == own ]] || continue
      elif kill -0 "$pid" 2>/dev/null; then
        continue
      fi
    fi
    rm -rf -- "${d:?}"
  done
}

ai_http() {
  local url="$1" hdrfile="$2" out="$3" max="$4" timeout="$5"
  shift 5
  local attempt=0 wait size code
  while :; do
    attempt=$(( attempt + 1 ))
    AI_HTTP=0; AI_ERROR=""
    "$CURL" -sS --proto '=https' --max-time "$timeout" --connect-timeout 15 \
      -H @"$hdrfile" -w '%{stderr}bw-curl code=%{response_code}\n' "$@" "$url" 2>"$out.err" |
      "$HEAD" -c "$(( max + 1 ))" >"$out"
    code=$("$AWK" '$1 == "bw-curl" { for (i = 2; i <= NF; i++) if (split($i, kv, "=") == 2 && kv[1] == "code") c = kv[2] } END { print int(c + 0) }' "$out.err" 2>/dev/null)
    rm -f "$out.err"
    [[ $code =~ ^[0-9]+$ ]] && (( code >= 200 )) || code=0
    AI_HTTP=$code
    size=$("$STAT" -c %s "$out" 2>/dev/null || echo 0)
    if (( size > max )); then
      : >"$out"; AI_ERROR="response larger than $max bytes"; AI_HTTP=0
      return 1
    fi
    if (( AI_HTTP >= 200 && AI_HTTP < 300 )); then return 0; fi
    AI_ERROR=$("$JQ" -r '(.error.message // .error.type // .error // empty) | tostring | .[:200]' "$out" 2>/dev/null)
    [[ -n $AI_ERROR ]] || AI_ERROR="HTTP $AI_HTTP"
    case "$AI_HTTP" in 0|408|429|500|502|503|504) ;; *) return 1 ;; esac
    (( attempt >= 2 )) && return 1
    wait=$(( attempt * 4 ))
    sleep "$wait"
  done
}

declare -A AI_ANCHOR_WORDS=(
  [night]="at night, under a dark sky"
  [dawn]="at dawn, in the blue hour before sunrise"
  [sunrise]="at sunrise, with warm low morning light"
  [morning]="in crisp morning light"
  [noon]="around midday"
  [afternoon]="in warm afternoon light"
  [sunset]="at sunset, with golden-hour light"
  [dusk]="at dusk, in the blue hour after sunset"
)

declare -A AI_WEATHER_WORDS=(
  [clear]="under a clear sky"
  [cloudy]="with soft clouds drifting across the sky"
  [overcast]="under a soft overcast sky"
  [fog]="in atmospheric valley fog and mist"
  [rain]="in steady rain, with wet reflective surfaces and glistening roofs"
  [snow]="with fresh snow resting on surfaces and wintry air"
  [storm]="during a dramatic rainstorm, heavy dark clouds and wet glistening surfaces"
)

ai_prompt() {
  local anchor="$1" class="$2" season="$3" title="$4" place="$5" out="$6"
  local aw="${AI_ANCHOR_WORDS[$anchor]:-at this time of day}" ww="${AI_WEATHER_WORDS[$class]:-}"
  {
    printf 'Repaint this photograph (%s, %s) as it would look %s, %s' "${title:0:200}" "${place:0:120}" "$aw" "$ww"
    [[ -n $season && $season != tropical ]] && printf ', in %s' "$season"
    printf '.\n\nKeep the exact composition, camera position, framing, lens, and every building, landform, plant, animal and person exactly where they are. Change only the light, sky, atmosphere, wetness, snow cover and natural artificial lights (windows, street lamps). It must read as a real, unretouched photograph. No text, no watermark, no border.'
  } >"$out"
  [[ -s $out ]]
}

ai_encode() {
  local in="$1" width="$2" jpg="$3" b64="$4"
  command -v magick >/dev/null 2>&1 || return 1
  magick "$in" -auto-orient -resize "${width}x${width}>" -strip -quality 88 "$jpg" 2>/dev/null && [[ -s $jpg ]] || return 1
  base64 -w0 "$jpg" >"$b64"
}

ai_finish_image() {
  local raw="$1" out="$2" width="$3" size
  command -v magick >/dev/null 2>&1 || return 1
  size=$(magick "$raw" -format '%w %h' info: 2>/dev/null) || return 1
  [[ $size =~ ^([0-9]+)\ ([0-9]+)$ ]] && (( BASH_REMATCH[1] >= 640 && BASH_REMATCH[2] >= 360 )) || return 1
  magick "$raw" -auto-orient -resize "${width}x$(( width * 9 / 16 ))^" -gravity center -extent "${width}x$(( width * 9 / 16 ))" \
    -strip -quality 92 "$out.part.jpg" 2>/dev/null && [[ -s $out.part.jpg ]] && "$MV" "$out.part.jpg" "$out"
}

ai_gemini() {
  local t="$1" model="$2" b64="$3" prompt="$4" raw="$5"
  "$JQ" -n --rawfile img "$b64" --rawfile text "$prompt" '{
      contents: [{parts: [{text: $text}, {inline_data: {mime_type: "image/jpeg", data: $img}}]}],
      generationConfig: {responseModalities: ["IMAGE"], imageConfig: {aspectRatio: "16:9"}}
    }' >"$t/body.json" || return 1
  ai_header_file gemini "$t/hdr" || return 1
  printf 'content-type: application/json\n' >>"$t/hdr"
  if ! ai_http "$AI_GEMINI_BASE/$model:generateContent" "$t/hdr" "$t/resp.json" "$AI_IMAGE_MAX_BYTES" 240 --data-binary @"$t/body.json"; then
    "$JQ" -e '((.error.status // "") | IN("UNAUTHENTICATED", "PERMISSION_DENIED"))' "$t/resp.json" >/dev/null 2>&1 && AI_FAIL_KIND=auth
    return 1
  fi
  if "$JQ" -e '(.promptFeedback.blockReason // "") != "" or ((.candidates[0].finishReason // "") | test("SAFETY|PROHIBITED|BLOCKLIST"))' "$t/resp.json" >/dev/null 2>&1; then
    AI_FAIL_KIND=blocked; AI_ERROR="the image model declined this picture"; return 1
  fi
  "$JQ" -r '[.candidates[0].content.parts[]? | select((.thought // false | not) and ((.inlineData // .inline_data) != null))][0]
      | (.inlineData // .inline_data).data // empty' "$t/resp.json" 2>/dev/null | base64 -d >"$raw" 2>/dev/null
  [[ -s $raw ]] || { AI_ERROR="no image in the reply"; return 1; }
}

ai_openai() {
  local t="$1" model="$2" jpg="$3" prompt="$4" raw="$5"
  ai_header_file openai "$t/hdr" || return 1
  ai_http "$AI_OPENAI_URL" "$t/hdr" "$t/resp.json" "$AI_IMAGE_MAX_BYTES" 240 \
    -F "model=$model" -F "image[]=@$jpg;type=image/jpeg" -F "prompt=<$prompt" \
    -F size=1536x1024 -F quality=high -F output_format=jpeg -F n=1 || {
    "$JQ" -e '.error.code == "moderation_blocked"' "$t/resp.json" >/dev/null 2>&1 && { AI_FAIL_KIND=blocked; AI_ERROR="the image model declined this picture"; }
    return 1; }
  "$JQ" -r '.data[0].b64_json // empty' "$t/resp.json" 2>/dev/null | base64 -d >"$raw" 2>/dev/null
  [[ -s $raw ]] || { AI_ERROR="no image in the reply"; return 1; }
}

ai_relight() {
  local provider="$1" model="$2" image="$3" prompt="$4" out="$5" width="${6:-2560}" t rc=1
  AI_FAIL_KIND=""; AI_ERROR=""; AI_HTTP=0
  ai_has_key "$provider" || { AI_FAIL_KIND=auth; return 1; }
  ai_tmpdir || return 1
  t=$AI_TMP
  if ai_encode "$image" 2048 "$t/in.jpg" "$t/in.b64"; then
    case "$provider" in
      gemini) ai_gemini "$t" "$model" "$t/in.b64" "$prompt" "$t/raw" && rc=0 ;;
      openai) ai_openai "$t" "$model" "$t/in.jpg" "$prompt" "$t/raw" && rc=0 ;;
    esac
    (( rc == 0 )) && { ai_finish_image "$t/raw" "$out" "$width" || { rc=1; AI_ERROR="the reply was not a usable image"; }; }
  fi
  if (( rc != 0 )) && [[ -z $AI_FAIL_KIND ]]; then
    case "$AI_HTTP" in
      401|403) AI_FAIL_KIND=auth ;;
      402|429) AI_FAIL_KIND=quota ;;
      *) AI_FAIL_KIND=error ;;
    esac
  fi
  rm -rf -- "${t:?}"
  return $rc
}
