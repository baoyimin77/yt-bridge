#!/bin/bash
# yt-bridge: download video with yt-dlp + a local PO-token provider.
#
# Usage:
#   yt-bridge.sh [--subs] [--thumb] [--allow-degraded] <url> [max_size=720] [outdir]
#   yt-bridge.sh --version | --help
#
# The provider is health-checked before every download: the /ping
# endpoint must return its real JSON body ("server_uptime"). A stale
# listener that fails the check is killed by PID and a fresh server is
# started, fully detached. If the provider still does not come up, the
# script exits 4 instead of downloading degraded formats.
#
# Before downloading, the script probes the format list and computes
# the best quality its selector can reach (landscape: height,
# portrait: width). If that is below the requested size, it refuses
# (exit 5, no download) unless --allow-degraded is given, in which
# case it downloads and exits 7. After a download, the actual
# resolution is verified with ffprobe when available.
#
# Exit codes:
#   0  downloaded at the requested quality
#   2  usage error (missing URL, bad size, unknown option)
#   3  yt-dlp missing/too old, or python3 missing (run ./install.sh)
#   4  PO-token provider unavailable (nothing downloaded)
#   5  requested quality unreachable; refused to degrade
#   6  probe or download failure (yt-dlp side)
#   7  downloaded, but below the requested quality (degraded)
#
# Every run ends with a machine-readable summary line on stderr:
#   yt-bridge: result=ok|degraded|refused|error requested=<n> got=<n|none|unknown> [ytdlp_exit=<n>]
#
# The format selector tries landscape-<size>, then vertical-<size>
# (width=<size>), then best <=<size>, so vertical videos keep their
# resolution instead of silently falling back to 360p.
#
# Run downloads one at a time; concurrent instances can race on the
# provider port.
set -uo pipefail

VERSION="1.0.2"
YTDLP_MIN="2025.01.01"

YTBRIDGE_HOME="${YTBRIDGE_HOME:-$(cd "$(dirname "$0")" && pwd)}"
POT_PORT="${POT_PORT:-4416}"
RETRIES="${YTBRIDGE_RETRIES:-3}"

usage() {
  cat >&2 <<EOF
Usage: $0 [--subs] [--thumb] [--allow-degraded] <url> [max_size=720] [outdir]
       $0 --version | --help

Options:
  --subs            also download subtitles (en.*, zh.*)
  --thumb           also download the thumbnail
  --allow-degraded  download even if the requested quality is
                    unreachable (exit 7 instead of refusing with 5)
  --version         print version and exit
  --help            show this help and exit

Exit codes: 0 ok | 2 usage | 3 yt-dlp missing/old | 4 provider down |
            5 quality refused | 6 probe/download failure | 7 degraded
EOF
}

summary() {
  # summary <result> <got> [ytdlp_exit]
  local line="yt-bridge: result=$1 requested=${SIZE:-?} got=$2"
  if [ -n "${3:-}" ]; then line="$line ytdlp_exit=$3"; fi
  echo "$line" >&2
}

SUBS=0
THUMB=0
ALLOW_DEGRADED=0
ARGS=()
for a in "$@"; do
  case "$a" in
    --subs) SUBS=1 ;;
    --thumb) THUMB=1 ;;
    --allow-degraded) ALLOW_DEGRADED=1 ;;
    --version) echo "yt-bridge $VERSION"; exit 0 ;;
    --help|-h) usage; exit 0 ;;
    --*)
      echo "[yt-bridge] ERROR: unknown option: $a" >&2
      usage
      summary error none
      exit 2
      ;;
    *) ARGS+=("$a") ;;
  esac
done
URL="${ARGS[0]:-}"
SIZE="${ARGS[1]:-${YTBRIDGE_HEIGHT:-720}}"
OUT="${ARGS[2]:-${YTBRIDGE_OUT:-$YTBRIDGE_HOME/inbox}}"
if [ -z "$URL" ]; then
  usage
  summary error none
  exit 2
fi
case "$SIZE" in
  ''|*[!0-9]*)
    echo "[yt-bridge] ERROR: max_size must be a positive integer, got: $SIZE" >&2
    summary error none
    exit 2
    ;;
esac
if [ "$SIZE" -le 0 ]; then
  echo "[yt-bridge] ERROR: max_size must be a positive integer, got: $SIZE" >&2
  summary error none
  exit 2
fi

# --- stack checks: yt-dlp presence and version floor (exit 3) ---
YTDLP="$YTBRIDGE_HOME/.venv/bin/yt-dlp"
if [ ! -x "$YTDLP" ]; then
  echo "[yt-bridge] ERROR: yt-dlp not found at $YTDLP — run ./install.sh (./doctor.sh diagnoses the stack)." >&2
  summary error none
  exit 3
fi
if ! command -v python3 >/dev/null; then
  echo "[yt-bridge] ERROR: python3 not found — run ./doctor.sh." >&2
  summary error none
  exit 3
fi
YTDLP_VER="$("$YTDLP" --version 2>/dev/null || true)"
if [ -z "$YTDLP_VER" ]; then
  echo "[yt-bridge] ERROR: yt-dlp at $YTDLP does not run — run ./install.sh." >&2
  summary error none
  exit 3
fi
ver_num() { echo "$1" | awk -F. '{printf "%04d%02d%02d", $1, $2, $3}'; }
case "$YTDLP_VER" in
  [0-9][0-9][0-9][0-9].[0-9]*.[0-9]*)
    if [ "$(ver_num "$YTDLP_VER")" -lt "$(ver_num "$YTDLP_MIN")" ]; then
      echo "[yt-bridge] ERROR: yt-dlp $YTDLP_VER is older than the supported floor $YTDLP_MIN — run ./install.sh to upgrade." >&2
      summary error none
      exit 3
    fi
    ;;
esac

# --- PO-token provider health check (exit 4) ---
server_healthy() {
  curl -s --max-time 3 "http://127.0.0.1:${POT_PORT}/ping" 2>/dev/null | grep -q server_uptime
}

# Fail fast if the provider was never built: without this check the
# script would wait out the full startup loop before erroring.
if [ ! -f "$YTBRIDGE_HOME/bgutil/server/build/main.js" ] && ! server_healthy; then
  echo "[yt-bridge] ERROR: PO-token provider is not built yet. Run ./install.sh first, then ./doctor.sh." >&2
  summary error none
  exit 4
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
  summary error none
  exit 4
fi

# --- probe formats and decide on degradation (exit 5 / 6) ---
echo "[yt-bridge] probing available formats..."
PROBE_ERR="$(mktemp)"
PROBE_JSON="$("$YTDLP" --no-playlist --no-check-certificates --js-runtimes node -J "$URL" 2>"$PROBE_ERR")"
PROBE_EXIT=$?
if [ "$PROBE_EXIT" -ne 0 ] || [ -z "$PROBE_JSON" ]; then
  echo "[yt-bridge] ERROR: format probe failed (yt-dlp exit $PROBE_EXIT):" >&2
  tail -n 5 "$PROBE_ERR" >&2
  rm -f "$PROBE_ERR"
  summary error none "$PROBE_EXIT"
  exit 6
fi
rm -f "$PROBE_ERR"

read -r PREDICTED BEST HAS_VIDEO HAS_DIMMED <<<"$(printf '%s' "$PROBE_JSON" | python3 -c '
import json, sys
size = int(sys.argv[1])
try:
    data = json.load(sys.stdin)
except Exception:
    print("ERR 0 0 0")
    sys.exit(0)
fmts = data.get("formats") or []
def metric(f):
    w = f.get("width") or 0
    h = f.get("height") or 0
    if w > h:
        return h
    if h > w:
        return w
    return h
vids = [f for f in fmts if f.get("vcodec") not in (None, "none")]
dimmed = [f for f in vids if (f.get("width") or 0) > 0 and (f.get("height") or 0) > 0]
best = max([metric(f) for f in dimmed], default=0)
if any((f.get("height") or 0) == size for f in dimmed):
    predicted = size
elif any((f.get("width") or 0) == size for f in dimmed):
    predicted = size
else:
    under = [metric(f) for f in dimmed if (f.get("height") or 0) <= size]
    predicted = max(under, default=0)
print(f"{predicted} {best} {1 if vids else 0} {1 if dimmed else 0}")
' "$SIZE")"

if [ "$PREDICTED" = "ERR" ]; then
  echo "[yt-bridge] ERROR: could not parse yt-dlp probe output." >&2
  summary error none
  exit 6
fi

if [ "$HAS_VIDEO" = "0" ]; then
  echo "[yt-bridge] ERROR: no video formats found for this URL." >&2
  summary refused none
  exit 5
fi

if [ "$HAS_DIMMED" = "0" ]; then
  echo "[yt-bridge] WARN: formats carry no dimensions; quality cannot be verified before download." >&2
  PREDICTED="$SIZE"
elif [ "$PREDICTED" = "0" ]; then
  echo "[yt-bridge] ERROR: no format is reachable by the selector at or below ${SIZE}p (best format overall: ${BEST}p). Nothing to download." >&2
  summary refused none
  exit 5
elif [ "$PREDICTED" -lt "$SIZE" ]; then
  if [ "$ALLOW_DEGRADED" != "1" ]; then
    echo "[yt-bridge] ERROR: requested ${SIZE}p is not reachable (best this selector can get: ${PREDICTED}p; best format overall: ${BEST}p). Refusing to download degraded quality." >&2
    echo "[yt-bridge] Re-run with --allow-degraded to accept ~${PREDICTED}p, or lower max_size." >&2
    summary refused "$PREDICTED"
    exit 5
  fi
  echo "[yt-bridge] WARN: requested ${SIZE}p unreachable; --allow-degraded given, downloading at ~${PREDICTED}p." >&2
fi

# --- download (exit 6 on yt-dlp failure) ---
mkdir -p "$OUT"

EXTRA=()
[ "$SUBS" = 1 ] && EXTRA+=(--write-subs --write-auto-subs --sub-langs "en.*,zh.*")
[ "$THUMB" = 1 ] && EXTRA+=(--write-thumbnail)

echo "[yt-bridge] downloading (requested ${SIZE}p)..."
PATH_FILE="$(mktemp)"
"$YTDLP" \
  --no-playlist --no-check-certificates --js-runtimes node \
  --retries "$RETRIES" --fragment-retries "$RETRIES" \
  -f "bv[height=$SIZE]+ba/bv[width=$SIZE]+ba/bv*[height<=$SIZE]+ba/b[height<=$SIZE]" \
  --merge-output-format mp4 \
  "${EXTRA[@]}" \
  --print-to-file "after_move:%(filepath)s" "$PATH_FILE" \
  -o "$OUT/%(title).80s [%(id)s].%(ext)s" "$URL"
DL_EXIT=$?
FILEPATH="$(tail -n 1 "$PATH_FILE" 2>/dev/null)"
rm -f "$PATH_FILE"
if [ "$DL_EXIT" -ne 0 ]; then
  echo "[yt-bridge] ERROR: download failed (yt-dlp exit $DL_EXIT)." >&2
  summary error none "$DL_EXIT"
  exit 6
fi

# --- verify actual quality with ffprobe when available (0 vs 7) ---
GOT="$PREDICTED"
VERIFIED=0
if [ -n "$FILEPATH" ] && [ -f "$FILEPATH" ] && command -v ffprobe >/dev/null; then
  DIMS="$(ffprobe -v error -select_streams v:0 -show_entries stream=width,height -of csv=p=0 "$FILEPATH" 2>/dev/null | head -n 1)"
  W="${DIMS%,*}"
  H="${DIMS#*,}"
  case "$W" in ''|*[!0-9]*) W="" ;; esac
  case "$H" in ''|*[!0-9]*) H="" ;; esac
  if [ -n "$W" ] && [ -n "$H" ]; then
    if [ "$W" -gt "$H" ]; then GOT="$H"; elif [ "$H" -gt "$W" ]; then GOT="$W"; else GOT="$H"; fi
    VERIFIED=1
  fi
fi

if [ "$VERIFIED" = "0" ] && [ "$HAS_DIMMED" = "0" ]; then
  echo "[yt-bridge] done (quality unverified: no dimensions from probe or ffprobe) -> ${FILEPATH:-$OUT}"
  summary ok unknown
  exit 0
fi

if [ "$GOT" -ge "$SIZE" ]; then
  echo "[yt-bridge] done: ${GOT}p (requested ${SIZE}p) -> ${FILEPATH:-$OUT}"
  summary ok "$GOT"
  exit 0
else
  echo "[yt-bridge] WARN: downloaded at ${GOT}p, below requested ${SIZE}p -> ${FILEPATH:-$OUT}" >&2
  summary degraded "$GOT"
  exit 7
fi
