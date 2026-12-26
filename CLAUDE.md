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
  It answers the app's `-J` details request from `tests/stub/info.json`
  (logged to `$STUB_LOG.info`; `STUB_INFO_ERR` makes it fail). Like real
  yt-dlp, `--print` silences its `[info]` line unless `--no-quiet` is given.
- `Package.swift`, `Sources/VDLCore/` — the macOS app's UI-free core (same layout
  as `../hap-cutter`): a Swift port of `bin/vdl`'s logic, plus `DownloadQueue`
  (one download at a time, saved between launches), `ToolLocator` (which
  yt-dlp/deno/ffmpeg to use) and `ToolUpdater` (keeps the app's yt-dlp and deno
  current in Application Support). `tests/stub/deno` fakes `deno upgrade`.
- `Sources/VDLApp/` — the SwiftUI app: link field, queue rows, settings panel.
  `make app` runs it, with logs in `sandbox/logs`.
- `tests/VDLCoreTests/` — swift-testing suite. `ParityTests` runs `bin/vdl` and
  `VDLCore` against the same stub and requires identical yt-dlp argv.
- `scripts/` — building VDL.app (adapted from `../hap-cutter`):
  `build-ffmpeg.sh` (LGPL ffmpeg with dav1d and LAME, from source),
  `fetch-tools.sh` (pinned, checksummed yt-dlp folder build and deno),
  `build-app.sh` (assemble, sign; `--release` notarizes with the `hapcutter`
  profile and makes the zip and dmg), `publish-release.sh` (GitHub release
  and Sparkle appcast in `docs/`), `try-sparkle.sh` (a Sparkle update from a
  local feed). Output in `build/` (gitignored). How to release: `RELEASING.md`;
  release notes: `CHANGELOG.md`.
- `Sources/VDLApp/Updater.swift` — Sparkle (2.10.1, as in HAP Cutter): VDL's own
  updates. `VDL_FEED_URL` overrides the feed for local tests.
- `design/AppIcon.svg` — the app icon's source (HAP Cutter's squircle and
  colours); `make icon` renders `assets/AppIcon.png`, which build-app.sh uses.
- `TODO.md` — known gaps and bugs; the backlog.
- `plans/` — design plans, one markdown file per piece of work. Each opens with
  "Where things stand": keep it current when work moves.
- `qa/` — manual QA checklists (standalone HTML, ticks and notes saved in the
  browser, "Copy results" for pasting back). One per phase or feature.

## Commands

- `make test` — bash tests and `swift test`; run after every change to
  `bin/vdl` or `Sources/`. Must stay offline. (`make test-sh` / `make test-swift`
  for one side.)
- `make lint` — shellcheck (`uvx --from shellcheck-py shellcheck ...` if not installed).
- `make install` — real install on this machine.
- `make hooks` — points git at `.githooks/` (also run by `make install` and
  `make test`). `commit-msg` strips `Co-Authored-By: Claude` and "Generated
  with" lines. Don't add them in the first place.
- `make try` — manual real-network run of `bin/vdl` on `sandbox/links.txt`
  (gitignored); output in `sandbox/downloads`, logs in `sandbox/logs`.
- `make ffmpeg`, `make tools`, `make bundle` (ad-hoc `build/VDL.app`),
  `make release` (signed, notarized; needs a clean tree). To try VDL.app's
  tool updates without touching the real copies, `make try-update` (or run its
  executable with `VDL_SUPPORT_DIR=… VDL_QUEUE_FILE=… VDL_LOG_DIR=…`); for
  Sparkle, `make try-sparkle` (`VDL_SPARKLE_AUTO=1` for no clicks).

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
- `bin/vdl` and `Sources/VDLCore` implement the same rules (format selector,
  player clients, retryable and login errors, Vimeo rewrite, transcripts). Change
  both together; the parity tests fail otherwise. Flags only the app passes
  (progress template, `--print`, `--no-quiet`, `--ffmpeg-location`) are listed
  in `YtDlpArguments.appOnlyFlags` with how many values each takes.
- Keep logic in `VDLCore` where the stub can test it; `VDLApp` is views and
  AppKit glue. To look at the app offline, run it with
  `VDL_TOOLS_DIR=tests/stub STUB_LOG=… VDL_QUEUE_FILE=… VDL_LOG_DIR=…` (add
  `STUB_SLEEP=600` to keep a download "running").
- The Sparkle private key (account `vdl`) stays in the login keychain, never
  in the repo; local tests use a throwaway key in `sandbox/sparkle-test/`.
- Don't re-sign deno: it keeps Deno's Developer ID signature (and its JIT
  entitlements), which `ToolUpdater` checks after `deno upgrade`. yt-dlp's
  folder build goes in `Contents/Resources`, not `Helpers`: it mixes code and
  data, which codesign refuses in a code location.
- Real-network checks are manual. Good test URLs: a short public YouTube video
  for the default path and `-e`, and `vdl -i URL` before anything long.
