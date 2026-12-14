# Contributing to yt-bridge

Thanks for your interest. yt-bridge is intentionally small — two shell scripts and a health check — so contributions that keep it small and boring are the most welcome.

## Before you open an issue

1. Run `./doctor.sh` and include its full output.
2. Run `yt-dlp --version` and include the version.
3. If a download failed, include the exact command you ran and the error output (redact any URLs you consider private).

## Bug reports

Use the bug report template. The most useful reports include: OS and shell, yt-dlp version, whether the video was vertical or landscape, and what you expected vs. what you got (e.g. "expected 720p, got 360p").

## Pull requests

- Keep changes focused: one fix or one feature per PR.
- Shell scripts must pass `bash -n` and should stay POSIX-friendly where practical (bash features are fine if the shebang says bash).
- Don't add account-cookie handling or anything that requires a logged-in session — the project's whole point is cookie-free downloads.
- Update the README if you change flags, defaults, or behaviour.

## What probably won't be merged

- GUI wrappers, daemon modes, or download queues — use yt-dlp directly or a dedicated tool for those.
- Format selectors that silently degrade quality. If yt-bridge can't get what you asked for, it should say so loudly.

## License

By contributing, you agree your contributions are licensed under the MIT License (see `LICENSE`).
