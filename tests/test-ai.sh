#!/usr/bin/env bash
# shellcheck disable=SC2034  # CURL and MOCK_DIR are read by lib/ai.sh and mockcurl
# Optional AI key storage, prompts, and Gemini/OpenAI API calls against mockcurl.

# shellcheck source=tests/helpers.sh
source "$(dirname "$0")/helpers.sh"

t_have jq magick || t_skip_all "jq and magick are required"

t_tmpdir; T=$T_TMP
t_setup_env "$T"
# shellcheck source=lib/ai.sh
source "$ROOT/lib/ai.sh"

t_not "no gemini key initially" ai_has_key gemini
t_not "rejects short key" bash -c 'source "$1/lib/ai.sh"; printf "short\n" | ai_set_key gemini' _ "$ROOT"
t_not "rejects unknown provider anthropic" bash -c 'source "$1/lib/ai.sh"; printf "sk-1234567890abcdef1234567890\n" | ai_set_key anthropic' _ "$ROOT"

t_ok "stores valid gemini key" eval 'printf "AIzaSyTestKey1234567890abcdef\n" | ai_set_key gemini'
t_ok "ai_has_key gemini true" ai_has_key gemini
t_eq "key file is mode 600" 600 "$(stat -c %a "$AI_KEYS_DIR/gemini")"
t_eq "auto selects gemini" gemini "$(ai_image_provider auto)"
t_eq "off selects nothing" "" "$(ai_image_provider off)"
t_eq "default gemini model" gemini-nano-banana-3 "$(ai_model_for gemini auto)"
t_eq "default openai model" gpt-image-2.6-sunburst "$(ai_model_for openai auto)"
t_eq "custom model override" my-custom-model "$(ai_model_for gemini my-custom-model)"

# Prompt generation
t_ok "builds repaint prompt" ai_prompt night rain winter "Harbor Lights" "Porto Venere, Italy" "$T/prompt.txt"
t_ok "prompt mentions rain and night" grep -q "steady rain" "$T/prompt.txt"
t_ok "prompt preserves composition" grep -q "exact composition" "$T/prompt.txt"

# Mocked Gemini image edit
magick -size 640x360 xc:#335577 "$T/in.jpg"
b64=$(base64 -w0 "$T/in.jpg")
MOCK_DIR="$T/mock"
mkdir -p "$MOCK_DIR"
export MOCK_DIR
printf '200\n' >"$MOCK_DIR/gemini.status"
printf '{"candidates":[{"content":{"parts":[{"inlineData":{"mimeType":"image/jpeg","data":"%s"}}]}}]}\n' "$b64" >"$MOCK_DIR/gemini.body"
CURL="$FIXTURES/mockcurl"

t_ok "ai_relight with gemini succeeds" ai_relight gemini gemini-nano-banana-3 "$T/in.jpg" "$T/prompt.txt" "$T/out.jpg" 640
t_ok "output JPEG exists" test -s "$T/out.jpg"

t_ok "removes gemini key" ai_remove_key gemini
t_not "key gone after removal" ai_has_key gemini

t_done
