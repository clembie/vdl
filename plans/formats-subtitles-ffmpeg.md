# Output formats, subtitle languages and a bundled ffmpeg

Written 2026-11-17. Covers what comes after the Mac app's first version: making
downloads drop into any editing workflow (codec, audio and container choices,
conversion after download), subtitles in any language, and shipping ffmpeg
inside the app.

## Where things stand

Update this section whenever a phase moves.

- **Committed:** CLI batch downloads (`377deba`), the Swift core with parity
  tests (`ea34536`), the SwiftUI app with its saved queue (`443b8e3`), and
  Phase 0's code (`5cab7e4`, 2026-12-25): video details on add, the `.srt`
  option, the log bug fix (`--no-quiet`), a log file per download, and the
  clearer details line. `make test` passes (59 bash, 49 Swift tests).
- **QA, 2026-12-25:** [`qa/details-and-srt.html`](../qa/details-and-srt.html)
  steps 1–7 done, all pass; step 8 (optional subtitle data) not done. Its one
  bug, the near-empty log, is fixed in `5cab7e4`.
- **Phase 0 is done (2026-12-26).** [`qa/log-and-details.html`](../qa/log-and-details.html)
  passed in full, including the optional `~/Library/Logs/VDL/` check. See
  "QA findings (2026-12-26)".
- **Next (decided 2026-12-26):** distribution before Phases 1 and 3. See
  [`distribution.md`](distribution.md). Phase 2 (bundled ffmpeg) is part of
  that work. Phases 1 and 3 follow as the first update to the released app,
  which also tests that Sparkle updates arrive.
- **Phase 2 built (2026-12-26),** awaiting QA in
  [`qa/app-bundle-and-updates.html`](../qa/app-bundle-and-updates.html):
  `scripts/build-ffmpeg.sh` (`63adccc`) and ffmpeg in VDL.app (`c88d0a3`).
  The Tools row shows "AV1: hardware" or "AV1: software (dav1d)". The parts
  about a custom ffmpeg without AV1 (switching conversions to VP9, disabling
  conversion on AV1-only rows) wait for Phase 3, since there are no
  conversions yet.

## QA findings (2026-12-26)

From `qa/log-and-details.html`, with yt-dlp 2026.12.12. Every check passed.

- Details lines as designed: "up to 2160p · 1080p in H.264" (Flying Car,
  Editing-friendly), nothing extra for a 1080p video, and "720p in H.264" /
  "720p" under a cap.
- Log files: one per run, named by start time and video ID, header in local
  time, last line the outcome (saved, needs a login, cancelled). A retry got
  its own file. Copy Log held yt-dlp's full output, with every attempt in one
  list (the file has one run each). Outside `make app` they went to
  `~/Library/Logs/VDL/`.
- The logs paid off straight away: two early Flying Car runs came out AV1 4K,
  and the `-f 'bv*+ba/b'` line showed Editing-friendly was off at that point,
  not a bug.
- The row's options menu was hard to find: with nothing else downloading, a
  link starts at once and the menu never appears. In `TODO.md`.
- The SABR warning is still there on mweb; downloads still work.

## QA findings (2026-12-25)

From `qa/details-and-srt.html` steps 1–7, with yt-dlp 2026.12.12.

- **Bug: the app's log is nearly empty.** Copy Log showed only warnings and
  errors: no extraction lines, no "Downloading subtitles", no merge. The cause
  is `--print after_move:…`, which yt-dlp treats as implying `--quiet`. Checked
  offline with a local file: adding `--no-quiet` restores the normal output and
  the `[vdl-file]` line still prints. Fix in `YtDlpArguments.appArguments`.
  `--no-quiet` takes no value, so `appOnlyFlags` (and the parity tests'
  `normalized`) need to tell valueless flags apart. Must be fixed before the
  log file is worth having.
- **Details line wording** (step 1a): "TED · 19:18 · up to 1080p · English
  subtitles · ~128.1 MB" for a 1080p talk. Transcript mode showed "automatic
  captions" and no size (3a), as designed.
- **Queue behaviour** (steps 2, 4, 5):
  - links waited their turn;
  - the age-gated video stopped at "Needs a login", and Retry with Brave
    downloaded it;
  - the quality menu listed real heights with sizes;
  - quitting mid-download resumed on relaunch.

- **Files are as expected.**
  - Editing-friendly gave H.264 + AAC; best gave AV1 or VP9 + Opus.
  - Subtitles were embedded, and the `.srt` was saved, wherever uploaded
    English subtitles exist.
  - The CLI (`make try ARGS="-e -s"`) produced the same codecs as the app, and
    a byte-identical `.srt`.
- **Size estimates are within 1%** on every row that had one (128, 142, 247,
  971 and 2,219 MB). The "best" row of the 1080p TED talk (VP9) had no
  estimate: YouTube gave no size for that format. Worth checking whether the
  row then shows no size, or a misleading one.
- **The quiet drop to 1080p happened as predicted.** "Why Your Flying Car Will
  Be Electric" offers 2160p; Editing-friendly downloaded 1080p H.264. Exactly
  what Phase 0's clearer details line is for.
- **No `.srt` for that talk is correct.** It has no uploaded subtitles, only
  automatic captions (157 languages). This is a real case for Phase 1's
  ".srt falls back to automatic captions".
- **Giornata nera at 288p is correct.** That upload's only heights are 288 and
  132.
- **The extra `bin_data` track** in TED downloads is the chapter list that
  `--embed-metadata` writes. Harmless, but check during Phase 3 editor tests
  that no editor shows it as a stray track.
- **4K test videos are HDR10:** 10-bit, PQ transfer (smpte2084), BT.2020, 59.94
  fps. This affects Phase 3 (see "HDR sources" there).
- **YouTube warning:** "Some mweb client https formats have been skipped… SABR-only
  streaming experiment". Downloads still worked. If YouTube widens SABR,
  formats may disappear until yt-dlp catches up: one more reason for the
  in-app yt-dlp updater (`distribution.md`, D2).

## Context

`vdl` is a bash wrapper over yt-dlp (`bin/vdl`) plus a SwiftUI app (`VDLApp`) on
a Swift port of the same rules (`VDLCore`). The two must build identical yt-dlp
commands; `ParityTests` enforce it.

The app's users are assumed to understand video codecs. Today the only codec
control is **Editing-friendly**, which asks yt-dlp for H.264 + AAC. Three
problems came up while testing:

1. **Editing-friendly quietly lowers the resolution.** YouTube offers H.264 only
   up to 1080p; 1440p and 4K are VP9 or AV1 only. With Quality "Best" and
   Editing-friendly on, a 4K video downloads at 1080p. The row's details line
   says "up to 2160p", which is what the video offers, not what you'll get.
2. **No conversion.** If you want the best resolution and an editable file,
   nothing converts AV1/VP9 + Opus after download. Editors that want ProRes or
   DNxHR have no path at all.
3. **English only, and not all of it.** Subtitles are requested as
   `--sub-langs en,en-orig`. yt-dlp matches each entry against the whole
   language code, so tracks uploaded as `en-US` or `en-GB` are never downloaded.
   Transcript mode on a video with only automatic captions writes identical
   `.en` and `.en-orig` files. No other language can be chosen.

Also found:

- The CLI defaults to best quality (no `-e`); the app defaults to
  Editing-friendly on. The same link can come out differently depending on
  which one you use.
- The app keeps yt-dlp's output only in memory (Copy Log on a row); there is no
  log file.

## Decisions

Made by the user unless marked **proposed**.

- **Every editing workflow.** Output presets include H.264, ProRes, DNxHR and
  DNxHD, with audio chosen separately: WAV (PCM), MP3 or AAC.
- **Convert after download** when the downloaded codec doesn't match the chosen
  format, using ffmpeg bundled in the app the way `../hap-cutter` bundles it.
- **Subtitles and transcripts in languages other than English.**
- **H.265 output: proposed, include it.** Not editing-friendly, but it suits a
  home library (Apple TV, Plex): hardware-encoded, 10-bit keeps HDR. It is one
  more preset, so the cost is small. Converting AV1/VP9 to H.265 saves little
  space; the reason to pick it is device compatibility, and its help text should
  say so.
- **AV1: proposed, solve it rather than disable it.** The user asked to disable
  conversion when the Mac has no AV1 hardware decoder and to offer a workaround
  such as a custom ffmpeg. The workaround can ship inside the app: build ffmpeg
  with dav1d (software AV1 decoder, BSD) and every Mac can convert AV1, just
  more slowly without hardware. Disabling only remains for a user-supplied
  ffmpeg without dav1d. Details in Phase 2.
- **Phasing is fine.** The user expects testing bandwidth, not implementation,
  to be the limit. Mostly true (see Testing below).

## Open questions

1. **CLI conversion.** Should `bin/vdl` get `--to` / `--audio` too? Proposed:
   yes. The presets are just ffmpeg arguments, and app-only conversion would
   break the rule that `bin/vdl` and `VDLCore` implement the same things.
2. **Keep the original after converting:** default off? Proposed: off. ProRes
   alone doubles the disk space needed.
3. **CLI default.** Make `-e` (H.264) the CLI default too, with a `--best` flag
   for AV1/VP9? Proposed: yes, so both tools behave the same. Becomes
   `--to h264` once Phase 3 lands.
4. **MXF for Avid.** DNxHR/DNxHD go into MOV, which Resolve and Premiere import.
   Does the workflow need MXF OP-Atom (Avid's native media)? Proposed: later,
   only if needed.

## Phases

| Phase | What | Mainly tested by |
|---|---|---|
| 0 | QA of the current build; app log file; clearer details line; commit | User: real downloads |
| 1 | Subtitle languages (fixes `en-US`, removes the duplicate files) | Offline tests; user on a few non-English videos |
| 2 | Bundled ffmpeg, launch-time AV1 and tool checks | Build checks, `make test-media` |
| 3 | Format and Audio menus, conversion, Convert to ▸, CLI `--to` / `--audio` | `make test-media`; user importing into editors |

Phase 1 comes before the ffmpeg work because it's smaller, fixes an existing
bug, and doesn't depend on the ffmpeg build. Later backlog items (playlist
prompt, Vimeo password field, managing yt-dlp, signed .app) stay in `TODO.md`.

### Phase 0: finish what's built

1. User runs [`qa/details-and-srt.html`](../qa/details-and-srt.html) and sends
   back the copied results.
2. **App log file.** Each download's full yt-dlp output goes to a file:
   `~/Library/Logs/VDL/` normally, `sandbox/logs/` when run with `make app`
   (via an environment variable the Makefile sets). Name files by date, time and
   video id so they line up with the queue.
3. **Clearer details line.** Say what will actually be downloaded, not only
   what's offered: "up to 2160p · 1080p in H.264" when Editing-friendly caps it.
4. Fix whatever QA turns up, then commit the details/.srt work, the log file
   and the details line.

Steps 1–4 done 2026-12-25 (`5cab7e4`), QA passed 2026-12-26. As built:

- The log file starts with the yt-dlp command as a shell line (any
  `--video-password` value shown as `'<hidden>'`) and ends with "— saved …",
  "— failed: …", "— needs a login: …" or "— cancelled". Progress lines aren't
  logged. A retry is a new file. Files older than 30 days are deleted at launch.
  The video ID comes from the details, or from the link (YouTube, Vimeo)
  because the first download starts before the details arrive.
- The details line comes from `VideoInfo.summary(for:)`, using
  `VideoInfo.pick(_:)`, which walks the format selector's branches in order. A
  second height appears only when the pick is below the best on offer.
  Editing-friendly with no H.264 at all warns "no H.264: gets AV1" (or VP9).
- QA: [`qa/log-and-details.html`](../qa/log-and-details.html), passed.

### Phase 1: subtitle languages

- **Setting:** a list of languages, English by default, plus an **Original
  language** choice (the language the video is spoken in, from the details).
  A waiting row can change it.
- **Machine-translated captions** (YouTube's auto-translations) only download
  when the user opts in, and are labelled as machine-translated.
- **Exact track names.** Resolve the chosen languages against the video's
  actual track list and pass exact keys to `--sub-langs`, instead of patterns:
  - uploaded tracks in that language, any region (`en`, `en-US`, `en-GB`)
    first;
  - otherwise the original-language automatic captions (`xx-orig`) when the
    language matches;
  - otherwise auto-translated, only if opted in.

  This fixes `en-US`, stops `.en`/`.en-orig` duplicates, and keeps it to about
  one request per language. Never use a wildcard like `en.*`: with
  `--write-auto-subs` it pulls every auto-translation and trips YouTube's rate
  limit (HTTP 429).
- **CLI:** `--subs fr,orig` and `--auto-translated`. Needs one extra yt-dlp
  call per URL to read the track list; parse `--list-subs` output with awk
  (no jq: `bin/vdl` may depend only on yt-dlp and ffmpeg).
- **Outputs:**
  - Video: every chosen language embedded as a track; with ".srt" on, one
    `.srt` per language.
  - Transcript: `.srt` + `.txt` per language.
- **".srt" falls back to automatic captions** when a video has no uploaded
  subtitles in the chosen language (Blood and Black Lace has none, for
  example).
- **Tests:** track resolution as unit tests over recorded `--list-subs` /
  `-J` samples. Collect real samples first (QA check 8 asks for them).

### Phase 2: bundled ffmpeg and capability checks

`../hap-cutter/scripts/build-ffmpeg.sh` builds ffmpeg 9.0.2 from source, LGPL,
arm64, `--disable-autodetect`, linked only against macOS libraries, with
VideoToolbox. Its build already has the encoders Phase 3 needs: `prores_ks`,
`prores_videotoolbox`, `h264_videotoolbox`, `hevc_videotoolbox`, `dnxhd`,
`aac`, `pcm_s16le`/`pcm_s24le`. It decodes VP9 and Opus in software.

**AV1 is the gap.** ffmpeg's built-in `av1` decoder only works through a
hardware decoder. Tested 2026-11-17 on this M3 Max with HAP Cutter's ffmpeg on a
synthetic AV1 clip: without `-hwaccel videotoolbox` it fails ("Decode error rate
1 exceeds maximum"); with it, it converts to ProRes (90 of 90 frames). M3 and
later have AV1 hardware decoding; M1 and M2 don't.

Work:

- `scripts/build-ffmpeg.sh` adapted from HAP Cutter's: drop Snappy (HAP only),
  add **dav1d** (software AV1 decoding, BSD; needs meson and ninja to build)
  and **LAME** (MP3 encoding for Audio mode, LGPL). Still LGPL, still only
  system libraries; same `otool -L` check. Licence files into the app.
- `scripts/build-app.sh` adapted from HAP Cutter's: ffmpeg and ffprobe in
  `Contents/Helpers`, signed before the app. `Tools` looks there first, then
  Homebrew (already passed to yt-dlp via `--ffmpeg-location`).
- **Capability check at launch**, shown in the Tools row:
  - AV1 hardware decode: `VTIsHardwareDecodeSupported(kCMVideoCodecType_AV1)`.
  - AV1 software decode: `libdav1d` in `ffmpeg -decoders`.
  - Encoders present: ProRes, DNxHD, H.264/H.265 VideoToolbox, LAME.
  - Shown as e.g. "AV1: hardware", "AV1: software (dav1d)".
- **Only when an ffmpeg has neither AV1 decoder** (possible only with a custom
  ffmpeg the user points the app at):
  - the Tools row says why, with a button to switch back to the built-in
    ffmpeg (Homebrew's ffmpeg includes dav1d, so suggest that too);
  - conversions avoid AV1 by selecting VP9 or H.264 instead (YouTube almost
    always offers both);
  - an AV1-only video gets conversion disabled on its row with the reason;
    Original still works.

### Phase 3: output formats and conversion

**Format menu** (replaces the Editing-friendly checkbox):

| Group | Preset | Encoder (intended) | Container |
|---|---|---|---|
| | Original (no conversion) | none | as downloaded |
| MP4 | H.264 | `h264_videotoolbox`, constant quality | MP4 |
| MP4 | H.265 | `hevc_videotoolbox`, Main10 for 10-bit sources, `-tag:v hvc1` | MP4 |
| ProRes | Proxy, LT, 422, HQ | `prores_videotoolbox` where available, else `prores_ks` | MOV |
| DNxHR | LB, SQ, HQ, HQX (10-bit) | `dnxhd -profile:v dnxhr_*` | MOV |
| DNxHD | 1080p | `dnxhd` at the fixed bitrate for the source frame rate | MOV |

The LGPL build has no libx264, so H.264 is VideoToolbox only.

**Audio menu:** Automatic (AAC for MP4 presets, PCM for ProRes and DNx), AAC,
WAV (PCM, 24-bit), MP3.

- **Container rule:** MP4 when the video is H.264/H.265 and the audio is AAC
  or MP3; MOV otherwise. H.264 + WAV gives a MOV, since MP4 can't hold PCM.
- **No needless re-encoding:** audio already in the target codec is copied
  (`-c:a copy`), as is video.
- **Original:** the Audio menu is disabled (nothing is converted).
- **Audio mode:** gets the same three choices as real files: `.wav`, `.mp3`,
  `.m4a` (today it's always MP3).

**Rules:**

- **Quality never gets lowered by Format.** Quality is a height cap; Best is
  the tallest version in any codec. The download prefers the target codec at
  that height, and converts if it isn't available. With yt-dlp that's a sort
  rather than a filter, e.g. `-S res,vcodec:h264,acodec:aac`: resolution first,
  then codec. So MP4 · H.264 at 1080p downloads H.264 directly (fast, no
  quality loss); at Best on a 4K video it downloads AV1/VP9 and converts to 4K
  H.264.
- **ProRes and DNx always convert** (no site serves them) from the best
  source. They keep 10-bit and HDR where 8-bit H.264 would damage them.
- **Deciding whether to convert:** ffprobe the downloaded file and compare
  codecs with the preset.
- **HDR sources** (common: both 4K test videos in QA were HDR10). ProRes,
  DNxHR HQX and 10-bit H.265 can keep HDR, with its colour metadata carried
  over. 8-bit H.264 can't: without tone mapping to SDR the picture comes out
  washed out. Proposed: tone map to SDR for H.264 (and for 8-bit
  ProRes/DNxHR choices), and say so on the row ("HDR → SDR").
  Tone mapping in ffmpeg needs the `zscale` filter, so the Phase 2 build adds
  zimg (WTFPL licence, compatible with an LGPL build). Add HDR clips to
  `make test-media`.
- **Converting:** a second progress bar on the row ("Converting to ProRes
  422…") from ffmpeg `-progress pipe:1` against the duration. Cancelling stops
  ffmpeg and removes the partial file. Write to a temporary name, rename when
  done. Delete the original unless "Keep the original after converting" is on.
- **Convert to ▸** on finished rows (right-click): the same presets, for
  converting later or converting files downloaded as Original.
- **Details line before download** shows the plan and size, e.g.
  "2160p AV1 → ProRes 422 · ~41 GB". ProRes 422 at 1080p is about 1 GB per
  minute; an 88-minute film comes to roughly 95 GB.
- **CLI:** `--to h264|h265|prores-proxy|prores-lt|prores|prores-hq|dnxhr-lb|…`,
  `--audio aac|wav|mp3`, `--keep-original`. `-e` becomes shorthand for
  `--to h264`. Parity tests extend to the ffmpeg command lines via an ffmpeg
  stub.
- **Saved settings migrate:** Editing-friendly on becomes MP4 · H.264, off
  becomes Original.

**Out of scope:** free-form ffmpeg options in the UI; per-preset bitrate,
container or sample-rate controls. Presets are data, so adding one (ProRes 4444,
CineForm, AV1 output) is one entry.

## Testing

- **`make test`** (offline, stubs, runs on every change): argument building,
  preset → ffmpeg command, container rule, subtitle track resolution, queue
  behaviour, CLI/app parity.
- **`make test-media`** (new, offline, needs a real ffmpeg, slower so not part
  of `make test`): generate short H.264, VP9, AV1 (8- and 10-bit) and Opus/AAC
  clips with lavfi; run every Format × Audio combination; check each result
  with ffprobe (codec, profile, pixel format, container, audio codec, duration).
  It can also force "no AV1 hardware" to exercise the M1/M2 path on this
  machine.
- **Manual (user):**
  - importing each preset into Resolve, Premiere and Avid;
  - real sites: which formats YouTube actually offers, subtitle track names,
    rate limits;
  - ideally one run on an M1 or M2 Mac.

  Each phase gets a checklist in `qa/`.
