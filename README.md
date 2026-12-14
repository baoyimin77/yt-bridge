# yt-bridge

![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)
![Release](https://img.shields.io/github/v/release/baoyimin77/yt-bridge)
![Shell](https://img.shields.io/badge/shell-bash-lightgrey.svg)

A small, reliable download bridge for video creators: **yt-dlp + a local
PO-token provider**, wired together so downloads just work — no account
cookies, no browser session, no missing formats.

![yt-bridge doctor output and fail-loud refusal, real output from a test install](docs/demo-terminal.png)

## Plain yt-dlp vs yt-bridge

| Situation | Plain yt-dlp | yt-bridge |
|---|---|---|
| No PO token | Higher formats silently missing | Local provider mints tokens; full format list |
| Vertical 720p with `height=720` | Silently falls back to 360p | Selector tries `width=720` next; keeps 720p |
| Token provider down/stale | Downloads degraded formats, no error | Health-checks `/ping`, restarts stale listener, **refuses to download blind** |
| Something broken | Guess which piece failed | `./doctor.sh` names the failing piece |
| Setup | Manual venv + provider wiring | `./install.sh` builds everything in-repo |

I maintain this because I use it every day in my own video production
pipeline (downloading my own and licensed source material for editing).
It is deliberately boring: two shell scripts, one health check, and a
format selector that does the right thing for both landscape and
vertical video.

## Why

Plain yt-dlp downloads often fail or silently degrade:

- YouTube increasingly requires a **PO token** for many formats. Without
  one, higher resolutions simply disappear from the format list.
- A height-only format selector (`height=720`) silently falls back to
  360p on **vertical** videos, because 720p vertical is 720×1280.
- If the token server is down or stale, yt-dlp happily downloads the
  wrong thing instead of telling you.

yt-bridge fixes these three failure modes:

1. It starts (and health-checks) a local
   [bgutil PO-token provider](https://github.com/Brainicism/bgutil-ytdlp-pot-provider)
   on `127.0.0.1:4416` before downloading, and refuses to download
   blind if the provider does not answer its `/ping` endpoint.
2. Its format selector tries landscape-720, then vertical-720
   (`width=720`), then best ≤720 — so Shorts keep their resolution.
3. It passes a JS runtime (Node) to yt-dlp so no formats go missing
   for lack of one.

## Architecture

```
                ┌──────────────────────────────┐
  you ──URL──▶  │ yt-bridge.sh                 │
                │  1. health-check :4416/ping  │
                │  2. start provider if down   │
                │  3. run yt-dlp (venv)        │
                └──────┬───────────────┬───────┘
                       │               │
            PO tokens  │               │  video formats
                       ▼               ▼
              bgutil server      YouTube / other sites
              (Node, :4416)      via yt-dlp extractors
```

Everything runs locally. The provider only mints PO tokens; it does not
proxy your traffic.

## Requirements

- Linux or macOS with `bash`, `curl`, `python3` (3.10+)
- Node.js 18+ (runs the PO-token provider and serves as yt-dlp's JS runtime)
- `git` (used once by the installer)
- Optional: `ffmpeg` (yt-dlp needs it to merge separate audio/video streams)

## Install

```bash
git clone https://github.com/baoyimin77/yt-bridge.git
cd yt-bridge
./install.sh
```

The installer creates a Python venv with `yt-dlp` and the
`bgutil-ytdlp-pot-provider` plugin, clones and builds the provider
server, and verifies both. Everything lives inside the repo directory
(`.venv/`, `bgutil/`), so deleting the folder uninstalls it.

## Usage

```bash
# Download at 720p (default) into ./inbox
./yt-bridge.sh "https://www.youtube.com/watch?v=VIDEO_ID"

# 1080p into a chosen directory
./yt-bridge.sh "https://www.youtube.com/watch?v=VIDEO_ID" 1080 ~/videos

# With subtitles and thumbnail
./yt-bridge.sh --subs --thumb "https://www.youtube.com/watch?v=VIDEO_ID"

# Check the whole stack
./doctor.sh
```

Run downloads one at a time — concurrent instances can race on the
provider port.

## Troubleshooting

**"provider is not built yet"** — run `./install.sh`, then `./doctor.sh`.
The bridge now fails fast with this message instead of waiting out a
startup loop.

**"provider did not come up"** — run `./doctor.sh`; it checks python,
node, ffmpeg, the venv, the plugin, the provider build and the live
`/ping` answer, and names the failing piece. Provider logs land in
`provider.log` in the repo directory.

**Downloads still look low-resolution** — check the format list with
`./.venv/bin/yt-dlp -F <url>`. If high formats are missing there, the
provider is not minting tokens (see `provider.log`); if they are
present, the selector picked correctly and the source itself is low.

**Port 4416 already in use** — a stale provider from an earlier run is
normal: the bridge health-checks it and reuses it if healthy, or kills
it by PID and starts a fresh one. To use another port, set `POT_PORT`.

## Configuration

Environment variables (all optional):

| Variable | Default | Meaning |
|---|---|---|
| `YTBRIDGE_HOME` | repo directory | Where the venv and provider live |
| `POT_PORT` | `4416` | PO-token provider port |
| `YTBRIDGE_OUT` | `./inbox` | Default output directory |
| `YTBRIDGE_HEIGHT` | `720` | Default max height/width |
| `YTBRIDGE_RETRIES` | `3` | Download retries |

## FAQ

**Do I need a YouTube account or cookies?**
No. That is the point: the PO-token provider replaces the cookie dance
for most public videos. Age-restricted or members-only content still
needs your own account, which is out of scope here.

**Why does the script refuse to download sometimes?**
If the provider does not answer `/ping` with a healthy response after
a restart attempt, the script exits instead of downloading degraded
formats. Run `./doctor.sh` to see which piece is unhappy.

**Is this affiliated with yt-dlp or bgutil?**
No. yt-bridge is just glue and operational hardening around two
excellent upstream projects:
[yt-dlp](https://github.com/yt-dlp/yt-dlp) and
[bgutil-ytdlp-pot-provider](https://github.com/Brainicism/bgutil-ytdlp-pot-provider).
All the hard extraction work is theirs.

**What should I download with it?**
Your own content and material you have the rights to use. Respect
creators' rights and each site's terms.

## License

MIT — see [LICENSE](LICENSE). Upstream components keep their own
licenses (yt-dlp: Unlicense; bgutil provider: GPL-3.0).
