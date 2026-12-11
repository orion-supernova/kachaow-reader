#!/usr/bin/env bash
# Switches the model behind "Ask" in the cloud, with no app release.
#
#   scripts/ask_provider.sh            show the current setting
#   scripts/ask_provider.sh gemini     use Gemini     (Keychain: kachaow.gemini.api_key)
#   scripts/ask_provider.sh anthropic  use Claude     (Keychain: kachaow.anthropic.api_key)
#   scripts/ask_provider.sh openai     use OpenAI     (Keychain: kachaow.openai.api_key)
#   scripts/ask_provider.sh auto       first with a key: Claude, then Gemini, then OpenAI
#   scripts/ask_provider.sh off        cloud Ask off (the app falls back to on-device)
#
# Optional model override: ASK_MODEL=gemini-3.5-flash scripts/ask_provider.sh gemini
# Keys are read from macOS Keychain and copied to the Convex server; never printed.
set -euo pipefail
cd "$(dirname "$0")/../server/convex"
export CONVEX_SELF_HOSTED_URL=https://kachaow-api.walhallaa.com
CONVEX_SELF_HOSTED_ADMIN_KEY="$(security find-generic-password -s kachaow.convex.admin_key -w)"
export CONVEX_SELF_HOSTED_ADMIN_KEY

cx() { npx convex env "$@" </dev/null; }

push_key() { # provider ENV_NAME keychain-service
  local k
  k="$(security find-generic-password -s "$3" -w 2>/dev/null || true)"
  if [ -z "$k" ]; then
    echo "No key in Keychain under $3. Add it in a normal Terminal window:" >&2
    echo "  security add-generic-password -U -s $3 -a kachaow -w" >&2
    exit 1
  fi
  cx set "$2" "$k" >/dev/null
  echo "  $2 set from Keychain"
}

choice="${1:-}"
case "$choice" in
  "")
    echo "ASK_PROVIDER = $(cx get ASK_PROVIDER 2>/dev/null || echo '(unset = auto)')"
    for v in ANTHROPIC_API_KEY GEMINI_API_KEY OPENAI_API_KEY; do
      if [ -n "$(cx get $v 2>/dev/null || true)" ]; then echo "  $v: set"; else echo "  $v: not set"; fi
    done
    exit 0 ;;
  gemini)    push_key gemini GEMINI_API_KEY kachaow.gemini.api_key ;;
  anthropic) push_key anthropic ANTHROPIC_API_KEY kachaow.anthropic.api_key ;;
  openai)    push_key openai OPENAI_API_KEY kachaow.openai.api_key ;;
  auto) ;;
  off)
    for v in ANTHROPIC_API_KEY GEMINI_API_KEY OPENAI_API_KEY ASK_PROVIDER; do cx remove $v >/dev/null 2>&1 || true; done
    echo "Cloud Ask is off."; exit 0 ;;
  *) echo "Unknown provider: $choice (use gemini, anthropic, openai, auto or off)" >&2; exit 1 ;;
esac

cx set ASK_PROVIDER "$choice" >/dev/null
if [ -n "${ASK_MODEL:-}" ] && [ "$choice" != auto ]; then
  upper="$(echo "$choice" | tr '[:lower:]' '[:upper:]')"
  cx set "ASK_MODEL_$upper" "$ASK_MODEL" >/dev/null
  echo "  ASK_MODEL_$upper = $ASK_MODEL"
fi
echo "Ask now uses: $choice"
