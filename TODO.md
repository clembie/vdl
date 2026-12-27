# Backlog

Larger planned work lives in `plans/`. The current one is
`plans/distribution.md` (getting VDL.app to testers and making the repo
public); after it, `plans/formats-subtitles-ffmpeg.md` (subtitle languages
and output formats, shipped as the first Sparkle update). Manual test
checklists are in `qa/`.

## Going public (plans/distribution.md, D5, D6, D4)

Done 2026-12-27: the repo is public and 0.1.1 is out through the feed; a
0.1.0 copy (build 30) updated itself to it.

Before the repo goes public (the pre-release audit, D5):
- [x] Every bundled binary's licence and notice is in the app, with source
      offers where the licence asks. Sparkle's licence was missing (added
      2026-12-26). yt-dlp's macOS build includes mutagen 1.48.1
      (GPL-2.0-or-later) and certifi (MPL-2.0): `fetch-tools.sh` fetches their
      source and yt-dlp's, pinned, and `publish-release.sh` attaches them to
      each release with FFmpeg's and LAME's (decided 2026-12-26).
- [x] FFmpeg's build flags match the claims: no GPL or nonfree parts
      (`ffmpeg -L` says LGPL; `-buildconf` has no `--enable-gpl`/`nonfree`).
- [x] Git history (`main`, the only ref on GitHub): no tokens, keys, cookies,
      passwords (only "secret"/"pw" in tests), home paths or sandbox files;
      the email is in commit headers only, as in HAP Cutter's public history.
      A Vimeo ID of unknown origin, from the original skill's example, was
      replaced with the fake 987654321 throughout the history (2026-12-26,
      force-pushed; commit hashes in plans/ and qa/ updated).
- [x] README rewritten for outside readers: the app first (download, Getting
      started with logins), then the command-line tool. LICENSE (MIT),
      RELEASING.md and CHANGELOG.md checked.

Then:
- [x] Make the repo public; turn on GitHub Pages (`main`, `/docs`). Done
      2026-12-26; the feed (`docs/appcast.xml`, empty until the first release)
      is live at https://clembie.github.io/vdl/appcast.xml.
- [ ] First run for someone who isn't the developer (D6): say in the app,
      before the first Brave/Chrome/Edge cookie use, that macOS will ask for
      keychain access; Safari needs Full Disk Access (explain, with a button to
      the settings pane). The README's "Getting started" covers both
      (2026-12-26); Safari's Full Disk Access is untested.
- [x] First release with `publish-release.sh` (D4): 0.1.1, build 37
      (2026-12-27). A 0.1.0 copy updated itself to it through **Check for
      Updates…**. `main` had lost its upstream in the history rewrite, so the
      script's `git push` failed; fixed. The in-app first-run help above can
      follow in a later update.

The skill split its work between the script and Claude: `vdl` downloads, and
SKILL.md told Claude to check size first, verify the file with ffprobe, and
warn about AV1. As a standalone tool, those steps need to move into the script.

## Bring the skill's workflow into the script (CLI)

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
- [ ] Choice of subtitle language, and a way to turn embedding off. Phase 1 of
      `plans/formats-subtitles-ffmpeg.md`.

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
- [ ] A "Clear All" button. "Clear Finished" removes only done rows; failed,
      cancelled and waiting rows stay, with no way to clear them except one
      at a time (user, 2026-12-27). Add Clear All next to it (and in the
      menu, beside Clear Finished in `VDLApp.swift`), cancelling anything
      running; ask first if something is running or waiting.
      `DownloadQueue.clearFinished()` is the model to follow, with a test.
- [ ] Vimeo passwords in the app: no field yet, so -w has no equivalent. Ask
      inline when a link needs one, and pass it to yt-dlp in a private config
      file, not argv.
- [ ] Playlist links download only the one video (DownloadOptions.wholePlaylist
      is never set). The details already give `playlistCount` for a playlist
      link: ask "this video or all N?" and set wholePlaylist.
- [x] Metadata on add via `yt-dlp -J`: title, thumbnail, duration, available
      heights, subtitles, size estimate.
- [x] Size estimates are from the formats list, not yt-dlp's own selection;
      check them against real downloads. (QA 2026-12-25: within 1% on five
      downloads. `VideoInfo.pick` follows the selector's branches; the details
      line now says what height and codec the download gets.)
- [x] Log file per download in `~/Library/Logs/VDL/` (`sandbox/logs/` with
      `make app`), and the in-app log was nearly empty: `--print` implies
      `--quiet`, so the app passes `--no-quiet`.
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
- [ ] `install.sh` still pins `curl_cffi<0.16` for pip installs of the CLI;
      check whether 0.17 works there too, as it does in the app.
- [ ] `make try-update` runs a copy of VDL.app with the same bundle ID, so it
      shares the real app's settings, including the last update check. Give
      it its own defaults domain if that gets confusing.
- [x] App updates with Sparkle, the way HAP Cutter does it (2026-12-26, QA
      passed; RELEASING.md, `make try-sparkle`). The feed goes live with the
      public repo; see "Going public" above.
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
