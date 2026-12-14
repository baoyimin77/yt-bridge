#!/bin/bash
# yt-bridge installer: Python venv (yt-dlp + PO-token plugin) and the
# bgutil PO-token provider server, built in place. Idempotent: safe to
# re-run; it upgrades yt-dlp and rebuilds the server if sources changed.
set -euo pipefail

YTBRIDGE_HOME="${YTBRIDGE_HOME:-$(cd "$(dirname "$0")" && pwd)}"
cd "$YTBRIDGE_HOME"

echo "[install] Python venv + yt-dlp ..."
python3 -m venv .venv
./.venv/bin/pip install -q -U pip
./.venv/bin/pip install -q -U -r requirements.txt
echo "[install] yt-dlp $(./.venv/bin/yt-dlp --version)"

if [ ! -d bgutil ]; then
  echo "[install] Cloning bgutil PO-token provider ..."
  git clone --depth 1 https://github.com/Brainicism/bgutil-ytdlp-pot-provider bgutil
fi

echo "[install] Building provider server ..."
cd bgutil/server
npm install --no-audit --no-fund >/dev/null 2>&1
npx tsc
test -f build/main.js
cd "$YTBRIDGE_HOME"

echo "[install] Done. Try: ./doctor.sh"
