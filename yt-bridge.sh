#!/bin/bash
# yt-bridge: download video with yt-dlp + a local PO-token provider.
#
# Usage:
#   yt-bridge.sh [--subs] [--thumb] <url> [max_size=720] [outdir]
#
# The provider is health-checked before every download: the /ping
# endpoint must return its real JSON body ("server_uptime"). A stale
# listener that fails the check is killed by PID and a fresh server is
# started, fully detached. If the provider still does not come up, the
# script exits 1 instead of downloading degraded formats.
#
# The format selector tries landscape-<size>, then vertical-<size>
# (width=<size>), then best <=<size>, so vertical videos keep their
# resolution instead of silently falling back to 360p.
#
# Run downloads one at a time; concurrent instances can race on the
# provider port.
set -uo pipefail

YTBRIDGE_HOME="${YTBRIDGE_HOME:-$(cd "$(dirname "$0")" && pwd)}"
POT_PORT="${POT_PORT:-4416}"
RETRIES="${YTBRIDGE_RETRIES:-3}"
SUBS=0
THUMB=0
ARGS=()
for a in "$@"; do
  case "$a" in
    --subs) SUBS=1 ;;
    --thumb) THUMB=1 ;;
    *) ARGS+=("$a") ;;
  esac
done
URL="${ARGS[0]:-}"
SIZE="${ARGS[1]:-${YTBRIDGE_HEIGHT:-720}}"
OUT="${ARGS[2]:-${YTBRIDGE_OUT:-$YTBRIDGE_HOME/inbox}}"
if [ -z "$URL" ]; then
  echo "Usage: $0 [--subs] [--thumb] <url> [max_size=720] [outdir]" >&2
  exit 2
fi
mkdir -p "$OUT"

server_healthy() {
  curl -s --max-time 3 "http://127.0.0.1:${POT_PORT}/ping" 2>/dev/null | grep -q server_uptime
}

# Fail fast if the provider was never built: without this check the
# script would wait out the full startup loop before erroring.
if [ ! -f "$YTBRIDGE_HOME/bgutil/server/build/main.js" ] && ! server_healthy; then
  echo "[yt-bridge] ERROR: PO-token provider is not built yet. Run ./install.sh first, then ./doctor.sh." >&2
  exit 1
fi

listener_pid() {
  # Linux: ss. macOS: lsof (ss does not exist there).
  if command -v ss >/dev/null 2>&1; then
    ss -ltnp 2>/dev/null | grep ":${POT_PORT} " | grep -o 'pid=[0-9]*' | head -1 | cut -d= -f2
  elif command -v lsof >/dev/null 2>&1; then
    lsof -ti "tcp:${POT_PORT}" -sTCP:LISTEN 2>/dev/null | head -1
  fi
}

if ! server_healthy; then
  echo "[yt-bridge] PO-token provider not answering on :${POT_PORT}; starting it..."
  STALE_PID=$(listener_pid)
  if [ -n "$STALE_PID" ]; then
    echo "[yt-bridge] stale listener on :${POT_PORT} (pid $STALE_PID); killing it..."
    kill "$STALE_PID" 2>/dev/null
    sleep 2
  fi
  (cd "$YTBRIDGE_HOME/bgutil/server" && setsid nohup node build/main.js >> "$YTBRIDGE_HOME/provider.log" 2>&1 < /dev/null & disown)
  for i in $(seq 1 15); do
    sleep 2
    if server_healthy; then
      echo "[yt-bridge] provider up after ~$((i * 2))s."
      break
    fi
  done
fi
if ! server_healthy; then
  echo "[yt-bridge] ERROR: provider did not come up on :${POT_PORT}; refusing to download blind (higher formats need it). Run ./doctor.sh." >&2
  exit 1
fi

EXTRA=()
[ "$SUBS" = 1 ] && EXTRA+=(--write-subs --write-auto-subs --sub-langs "en.*,zh.*")
[ "$THUMB" = 1 ] && EXTRA+=(--write-thumbnail)

exec "$YTBRIDGE_HOME/.venv/bin/yt-dlp" \
  --no-playlist --no-check-certificates --js-runtimes node \
  --retries "$RETRIES" --fragment-retries "$RETRIES" \
  -f "bv[height=$SIZE]+ba/bv[width=$SIZE]+ba/bv*[height<=$SIZE]+ba/b[height<=$SIZE]" \
  --merge-output-format mp4 \
  "${EXTRA[@]}" \
  -o "$OUT/%(title).80s [%(id)s].%(ext)s" "$URL"
