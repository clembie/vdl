# Backlog

Larger planned work lives in `plans/`; the current one is
`plans/formats-subtitles-ffmpeg.md` (output formats, subtitle languages,
bundled ffmpeg). Manual test checklists are in `qa/`.

The skill split its work between the script and Claude: `vdl` downloads, and
SKILL.md told Claude to check size first, verify the file with ffprobe, and
warn about AV1. As a standalone tool, those steps need to move into the script.

## Bring the skill's workflow into the script

- [ ] **Post-download report.** After a video download, run ffprobe on the
      file(s) yt-dlp actually wrote (use `--print after_move:filepath`) and
      print path, size, duration, resolution and codecs. Exit non-zero on a
      0-byte file or a file with no video stream.
- [ ] **Codec warning.** If the result is AV1/VP9 or Opus and `-e` wasn't
      used, print: "won't import into Resolve/Premiere/QuickTime — re-run
      with -e".
- [ ] **Size guard.** Before downloading, estimate size from
      `filesize`/`filesize_approx`; above a threshold (e.g. 2 GB, set via
      `VDL_CONFIRM_ABOVE`) ask to confirm when stdin is a TTY.
- [ ] **`vdl --update`** — upgrade yt-dlp via whichever installer was used
      (uv/pipx/brew). yt-dlp breaks whenever sites change, and this is always
      the first fix.
- [ ] **`vdl --doctor`** — print versions and the impersonation check that
      `install.sh` does, for troubleshooting later.

## Subtitles

- [x] `-s` / "Keep subtitles as .srt": the embedded English subtitles also
      saved next to the video.
- [ ] Regional English tracks are missed. `--sub-langs en,en-orig` matches
      whole language codes, so a track uploaded as `en-US` or `en-GB` isn't
      downloaded (the app warns about it). Don't fix it with `en.*`: with
      `--write-auto-subs` that pulls every auto-translation. Options: list
      `en,en-orig,en-US,en-GB,en-CA,en-AU` explicitly, or have the app pass
      the exact track from the details.
- [ ] Choice of subtitle language, and a way to turn embedding off.

## Mac app (Swift, same layout as ../hap-cutter)

- [x] `VDLCore`: Swift port of the download logic, with parity tests against
      `bin/vdl` through the stub.
- [x] App target: paste/drop links, queue rows with progress, per-row mode and
      quality, editable / logins / output folder panel, "needs login" →
      "Retry with <browser>". Queue saved between launches.
- [ ] A waiting row's options menu ("Video · best · editable") looks like
      plain text: nothing shows it can be clicked (QA, 2026-12-26). Give it a
      chevron or a bordered style, and say why it's fixed once a row starts.
      Worse: with nothing else downloading, a new link starts at once, so the
      menu is never there to find. The user had never seen it. Options: a
      short pause before the first download, a "review before downloading"
      setting, or letting a finished or failed row change options and
      download again.
- [ ] Vimeo passwords in the app: no field yet, so -w has no equivalent.
- [ ] Playlist links download only the one video (DownloadOptions.wholePlaylist
      is never set); comes with the playlist prompt below.
- [x] Metadata on add via `yt-dlp -J`: title, thumbnail, duration, available
      heights, subtitles, size estimate.
- [ ] Playlist prompt: the details already give `playlistCount` for a
      playlist link; ask "this video or all N?" and set wholePlaylist.
- [x] Size estimates are from the formats list, not yt-dlp's own selection;
      check them against real downloads. (QA 2026-12-25: within 1% on five
      downloads. `VideoInfo.pick` follows the selector's branches; the details
      line now says what height and codec the download gets.)
- [x] Log file per download in `~/Library/Logs/VDL/` (`sandbox/logs/` with
      `make app`), and the in-app log was nearly empty: `--print` implies
      `--quiet`, so the app passes `--no-quiet`.
- [ ] Inline Vimeo password prompt; pass it via a private config file, not argv.
- [x] Manage yt-dlp: download the standalone build into Application Support,
      verify checksums, offer updates. (2026-12-26: `ToolUpdater`, yt-dlp's
      folder build and deno; the build includes curl_cffi 0.17.)
- [ ] "Use my own yt-dlp" setting: `Tools.customDirectory` exists but has no
      UI.
- [x] Bundle ffmpeg: hap-cutter's build-ffmpeg.sh plus LAME for mp3 (and
      dav1d, HTTPS). `scripts/build-ffmpeg.sh`.
- [x] build-app.sh / signing / .dmg from hap-cutter. `make release`.
- [x] App icon: `design/AppIcon.svg`, `make icon` renders `assets/AppIcon.png`.
- [x] Vimeo with the bundled yt-dlp's curl_cffi 0.17 works (QA 2026-12-26).
      `install.sh` still pins `<0.16` for pip installs of the CLI; worth
      checking whether 0.17 works there too.
- [ ] `make try-update` runs a copy of VDL.app with the same bundle ID, so it
      shares the real app's settings, including the last update check. Give
      it its own defaults domain if that gets confusing.
- [x] **App updates with Sparkle, the way HAP Cutter does it** (built
      2026-12-26: RELEASING.md, `make try-sparkle`; the feed goes live with
      the public repo). Originally: (decided 2026-12-25; later, after the
      signed build). VDL and HAP Cutter are one
      suite, so copy its setup: ../hap-cutter's `Package.swift` (Sparkle
      2.10.1), `Sources/HapCutter/Updater.swift`, the Sparkle parts of
      `scripts/build-app.sh` and `scripts/publish-release.sh`, and
      `RELEASING.md`'s "Reusing this setup in another app": its own EdDSA key
      (`generate_keys --account vdl`), the appcast in `docs/` on GitHub Pages.
      Pages and anonymous release downloads need a public repo (HAP Cutter's
      is); vdl's stays private until the pre-release audit in
      `plans/distribution.md` (D5) passes. See D7 there.
- [ ] Combine per-stream progress (video then audio) into one bar; needs the
      format sizes from `-J`.
- [ ] Cancelling terminates yt-dlp but not an ffmpeg child it started
      (merging); kill the process group.

## Bugs found reading the original script

- [x] **Transcript cleanup touches unrelated files.** It converts *every*
      `.srt`/`.vtt` in the output dir modified in the last 10 minutes,
      including ones that weren't from this run. (Fixed: each URL's subtitles
      are written to a staging dir inside the output dir, converted there, then
      moved into place.)
- [x] **Retries on any failure, not only 403s.** A bad URL or a full disk is
      retried five times. Only move to the next player client when the error
      is an HTTP 403 (or a known client-specific failure). (Fixed: see
      `CLIENT_ERRORS`; add patterns there as new client-specific errors show
      up.)
- [x] **Batch retries are all-or-nothing.** With several URLs, one failure
      re-runs the whole batch under the next client, and YouTube detection
      checks `$*` across all URLs. Loop per URL instead. (Fixed alongside
      `-b/--batch FILE`.)
- [ ] **Password visible in `ps`.** `-w PASSWORD` lands in argv. Also accept
      `VDL_PASSWORD` from the environment.

## Nice to have

- [ ] `.m4r` ringtone export (`-r`): mp3/m4a under 40 s, ffmpeg to AAC in .m4r.
- [ ] Shell completions (zsh/bash).
- [ ] A small project skill in `.claude/skills/` that points Claude Code at
      `bin/vdl`, so Claude can keep using it in this repo.
