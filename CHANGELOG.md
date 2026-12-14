# Changelog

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
