# Changelog

## v1.0.2 — distinct exit codes, explicit degradation

Adopts feedback from r/SideProject: failures are now distinguishable
by exit code, and degraded downloads are explicit instead of silent.
Thank you to the r/SideProject commenter who suggested both.

- Distinct exit codes: 0 downloaded at requested quality; 2 usage
  error; 3 yt-dlp missing or too old; 4 PO-token provider
  unavailable; 5 requested quality unreachable (refused, no
  download); 6 probe/download failure; 7 downloaded but degraded.
  Success stays 0 and failures stay non-zero, so existing callers
  keep working.
- New `--allow-degraded` flag. yt-bridge now probes the format list
  before downloading: without the flag it refuses (exit 5) when the
  requested quality is unreachable; with it, it downloads the best
  reachable quality and reports requested vs actual (exit 7).
- Post-download verification of the actual resolution with ffprobe
  when available.
- Machine-readable summary line on stderr for every run:
  `yt-bridge: result=ok|degraded|refused|error requested=<n> got=<n>`
  (download failures also carry `ytdlp_exit=<n>`).
- Unknown options and non-numeric sizes are usage errors (exit 2)
  instead of being silently swallowed as positional arguments.
- `--version` and `--help`.
- yt-dlp version floor: 2025.01.01 (exit 3 below it; `doctor.sh`
  checks it too).

## v1.0.1 — fail faster, work on macOS

- `yt-bridge.sh`: fail fast when the PO-token provider was never built
  (previously waited out the full ~30s startup loop before erroring;
  now errors in under a second with "Run ./install.sh first").
- `yt-bridge.sh`: stale-listener PID lookup now falls back to `lsof`
  on macOS, where `ss` does not exist. Linux behavior unchanged.
- README: comparison table (plain yt-dlp vs yt-bridge), real demo
  output image, troubleshooting section, badges.

## v1.0.0 — first release

- `yt-bridge.sh`: health-checked local PO-token provider (real `/ping`
  JSON required), stale-listener restart by PID, refuses to download
  degraded formats; vertical-safe format selector
  (landscape → vertical → best-under).
- `install.sh`: in-repo venv + provider build; deleting the folder
  uninstalls.
- `doctor.sh`: checks every piece of the stack and names failures.
