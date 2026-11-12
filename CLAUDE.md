# vdl

A standalone command-line video downloader: a bash wrapper over yt-dlp that
bakes in fixes for site-specific failures (YouTube 403s, Vimeo passwords,
editor-hostile codecs, subtitle rate limits). It started life as the
`video-download` Claude skill; this repo turns it into a tool that runs without
Claude.

## Layout

- `bin/vdl` — the tool. Single bash file, no dependencies beyond yt-dlp + ffmpeg.
- `install.sh` — installs ffmpeg and yt-dlp (uv > pipx > brew), pins
  `curl_cffi>=0.15,<0.16` for Vimeo, symlinks `bin/vdl` into `~/.local/bin`.
- `tests/run.sh` — offline tests. `tests/stub/yt-dlp` is a fake yt-dlp that logs
  the argv vdl builds and can fail N times (`STUB_FAIL=N`) to simulate 403s.
- `TODO.md` — known gaps and bugs; the backlog.

## Commands

- `make test` — run after every change to `bin/vdl`. Must stay offline.
- `make lint` — shellcheck (`uvx --from shellcheck-py shellcheck ...` if not installed).
- `make install` — real install on this machine.
- `make try` — manual real-network run of `bin/vdl` on `sandbox/links.txt`
  (gitignored); output in `sandbox/downloads`, logs in `sandbox/logs`.

## Rules

- Keep `bin/vdl` a single file with no dependencies beyond yt-dlp, ffmpeg and
  ffprobe. It must run on macOS's bash 3.2 as well as Linux: no `mapfile`,
  no associative arrays, no `${var,,}`. Stay compatible with BSD and GNU
  `sed`/`find`/`stat`.
- Every behavior change gets a test in `tests/run.sh` using the stub. Never make
  tests hit the network.
- The domain knowledge is in the comments of `bin/vdl` (why the YouTube player
  clients are tried in that order, why Vimeo passwords need the player URL, why
  subtitles are `en,en-orig` and never `en.*`). Preserve it when refactoring.
- Real-network checks are manual. Good test URLs: a short public YouTube video
  for the default path and `-e`, and `vdl -i URL` before anything long.
