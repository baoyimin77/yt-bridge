#!/bin/bash
# yt-bridge doctor: check every piece of the stack and say what is wrong.
set -uo pipefail

YTBRIDGE_HOME="${YTBRIDGE_HOME:-$(cd "$(dirname "$0")" && pwd)}"
POT_PORT="${POT_PORT:-4416}"
FAIL=0

ok()   { echo "  OK   $1"; }
bad()  { echo "  FAIL $1"; FAIL=1; }
warn() { echo "  WARN $1"; }

echo "yt-bridge doctor (home: $YTBRIDGE_HOME)"

if command -v python3 >/dev/null; then ok "python3 $(python3 --version 2>&1 | awk '{print $2}')"; else bad "python3 not found"; fi
if command -v node >/dev/null; then ok "node $(node --version)"; else bad "node not found (provider and JS runtime need it)"; fi
if command -v ffmpeg >/dev/null; then ok "ffmpeg present"; else warn "ffmpeg not found (needed to merge audio+video)"; fi
if command -v deno >/dev/null; then ok "deno present (optional JS runtime)"; else warn "deno not found (optional; node is used instead)"; fi

if [ -x "$YTBRIDGE_HOME/.venv/bin/yt-dlp" ]; then
  ok "yt-dlp $("$YTBRIDGE_HOME/.venv/bin/yt-dlp" --version 2>/dev/null)"
else
  bad "yt-dlp venv missing — run ./install.sh"
fi

if "$YTBRIDGE_HOME/.venv/bin/python" -c "import yt_dlp_plugins" >/dev/null 2>&1 || \
   "$YTBRIDGE_HOME/.venv/bin/pip" show bgutil-ytdlp-pot-provider >/dev/null 2>&1; then
  ok "bgutil PO-token plugin installed"
else
  bad "bgutil plugin missing — run ./install.sh"
fi

if [ -f "$YTBRIDGE_HOME/bgutil/server/build/main.js" ]; then
  ok "provider server built"
else
  bad "provider server not built — run ./install.sh"
fi

if curl -s --max-time 3 "http://127.0.0.1:${POT_PORT}/ping" 2>/dev/null | grep -q server_uptime; then
  ok "provider answering on :${POT_PORT}"
else
  warn "provider not running on :${POT_PORT} (yt-bridge.sh will start it)"
fi

if [ "$FAIL" = 0 ]; then
  echo "All required pieces are in place."
else
  echo "Some required pieces are missing (see FAIL lines above)."
  exit 1
fi
