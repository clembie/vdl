# VDL

Download video, audio, or transcripts from YouTube, Vimeo, and ~1800 other
sites, with a Mac app or a command-line tool. Both are built on
[yt-dlp](https://github.com/yt-dlp/yt-dlp), with fixes for the failures that
come up constantly: YouTube's 403s, Vimeo passwords, codecs that editing apps
won't open, subtitle rate limits.

## Mac app

Download **VDL-<version>.dmg** from
[Releases](https://github.com/clembie/vdl/releases), open it and drag VDL onto
Applications. It needs an Apple Silicon Mac with macOS 14 or later. It's signed
and notarized by Apple, and yt-dlp, deno and ffmpeg are built in, so there's
nothing else to install. VDL keeps yt-dlp and deno up to date, and updates
itself (**VDL → Check for Updates…**).

### Getting started

1. Copy a link and press ⌘V in VDL's window (or drop links on it). Its details
   appear, and downloads start one at a time, into your Downloads folder.
2. Choose what you want at the bottom before adding links: **Video**, **Audio**
   or **Transcript**, the quality, and **Editing-friendly** for H.264 files that
   open in Resolve, Premiere and QuickTime.
3. A video that's private, age-gated or members-only shows **Needs a login**.
   Sign in to the site in your browser, then click **Retry with…** to use that
   browser's logins.
   - **Chrome, Brave and Edge:** the first time, macOS asks whether to allow
     access to the browser's "Safe Storage" in your keychain. The dialog may
     name `security` rather than VDL. Click **Always Allow**.
   - **Safari:** VDL needs Full Disk Access to read Safari's cookies: System
     Settings → Privacy & Security → Full Disk Access, add VDL.
   - **Firefox** needs neither.
4. If something fails, right-click its row and choose **Show Log File**.

### What it does

- **Adding links:** press ⌘V anywhere outside the link field, type or paste into
  the field and press Return, drop links or `.webloc` files on the window, or
  open a links file with ⌘O. Pasted text can be a links file (with `#`
  comments), a list, or prose; every link in it is picked up.
- **Details** appear as soon as a link is added (`yt-dlp -J`, two at a time):
  thumbnail, title, channel, length, the highest resolution on offer, what the
  download will get when that's less ("up to 2160p · 1080p in H.264"), whether
  there are English subtitles, and an approximate size for the chosen quality.
  Editing-friendly on a video with no H.264 at all says which codec it gets.
  A waiting link's quality menu lists only the sizes that video has.
- **Settings** at the bottom (Video/Audio/Transcript, quality, editing-friendly,
  .srt subtitles, logins, folder) apply to links added next. A link that hasn't
  started yet can be changed from its row.
- **Downloads** run one at a time, in order. An age-gated or private video shows
  "Needs a login" with a **Retry with…** button for your browser's logins.
  Right-click a row to copy its link, error or yt-dlp log, or to show its log
  file. Each download's full yt-dlp output, starting with the exact command,
  is saved in `~/Library/Logs/VDL/`; logs older than 30 days are deleted.
- The list is saved in `~/Library/Application Support/VDL/queue.json`. Quitting
  mid-download picks up where it left off on the next launch.
- **Tools:** VDL.app carries its own yt-dlp, deno (for YouTube's JavaScript
  challenges) and ffmpeg, and keeps yt-dlp and deno current: once a day, between
  downloads, from each project's official releases (yt-dlp's checked against
  its published checksums, deno's against Deno's signature). The Tools row in
  settings shows what's in use, with **Check Now** and **Use Built-in
  Versions**.

## Command-line tool

`bin/vdl` is a single bash script; the app follows the same rules.

### Install

```bash
./install.sh              # macOS or Linux; uses uv, pipx or Homebrew
./install.sh --no-vimeo   # skip curl_cffi if you only need YouTube
```

This installs ffmpeg and yt-dlp if missing and links `vdl` into `~/.local/bin`
(change with `--prefix=DIR`).
### Usage

```bash
vdl URL                  # best-quality mp4 -> ~/Downloads
vdl -e URL               # h264/aac, imports into Resolve/Premiere/QuickTime
vdl -q 1080 URL          # cap height
vdl -a URL               # mp3
vdl -s URL               # also keep the English subtitles as .srt next to the mp4
vdl -t URL               # transcript: .srt + cleaned .txt
vdl -i URL               # title/duration/formats, downloads nothing
vdl -o DIR URL           # output directory (default ~/Downloads, or $VDL_OUT)
vdl -w PASSWORD URL      # password-protected video (Vimeo)
vdl -c chrome URL        # borrow your browser's login cookies
vdl -p PLAYLIST_URL      # whole playlist
vdl -b links.txt         # batch: one URL per line ("-" reads stdin)
```

Flags compose: `vdl -e -q 1080 -o ~/Movies URL`.

Videos always get the uploader's English subtitles embedded in the mp4 (a
track you can switch on in QuickTime or VLC). `-s` also keeps them as a
separate `.srt`, which is what editors import. Neither includes YouTube's
automatic captions; `-t` does, for a transcript without the video.

#### Batch files

```
# Lines starting with # are skipped, as are blank lines.
https://www.youtube.com/watch?v=tr3XijNMx7Y
https://vimeo.com/123456789   # trailing comments need a space before the #
# https://youtu.be/xyz        <- commented out
https://vimeo.com/123456789#t=30s
```

A `#` with no whitespace before it is part of the URL, so fragments survive.
`-b` is repeatable and mixes with URLs on the command line. Each URL is
downloaded separately: one failure doesn't stop the batch, and vdl prints the
failed URLs at the end and exits 1.

As each URL finishes, vdl comments it out in the batch file
(`# done 2026-10-31: URL`), so the file always shows what's left and re-running
it retries only the failures. `--no-mark` leaves the file alone. Age-gated,
private and members-only videos are flagged `needs login`; retry those with
`-c BROWSER`, e.g. `vdl -c brave -b links.txt`.
### What it handles for you

- **YouTube 403s:** retries across five player clients before giving up. If
  all fail, the video is login-gated; use `-c chrome`.
- **Codecs:** YouTube's "best" is often AV1 + Opus, which video editors
  refuse. Use `-e` for anything headed into an edit.
- **Vimeo passwords:** `-w` rewrites `vimeo.com/ID` to the player endpoint,
  which is the only form where the password works.
- **Vimeo without a password** needs a login: `-c chrome` (or safari, firefox,
  brave) while signed in.
- **Transcripts:** asks only for `en,en-orig`, since a wildcard pulls dozens
  of auto-translations and trips YouTube's rate limit.
### When it breaks

Sites change, and yt-dlp catches up. Upgrade first:

```bash
uv tool upgrade yt-dlp        # or: pipx upgrade yt-dlp / brew upgrade yt-dlp
```

If Vimeo stops working after an upgrade, check
`yt-dlp --list-impersonate-targets` lists Chrome/Safari as available; if not,
reinstall with `./install.sh --reinstall`.
## Development

```bash
make test   # offline; a stub yt-dlp records the arguments vdl builds
make lint   # shellcheck
```

`make test` also runs `swift test` for `Sources/VDLCore`, the Mac app's Swift
port of the script's logic. Its parity tests run `bin/vdl` and the Swift code
against the same stub and check they build identical yt-dlp commands.
`make app` runs the app from the repo, using the yt-dlp and ffmpeg in
`~/.local/bin` or Homebrew; its logs go to `sandbox/logs/`.

See `TODO.md` for the backlog.
## Building VDL.app

```sh
make ffmpeg    # once: LGPL ffmpeg with dav1d and LAME, built from source
make bundle    # build/VDL.app, ad-hoc signed, for this Mac
make release   # Developer ID signed and notarized: build/VDL <version>.zip and .dmg
```

`make bundle` fetches the pinned yt-dlp and deno releases (`scripts/fetch-tools.sh`).
Apple Silicon only. Publishing a release and the Sparkle update feed: see
[RELEASING.md](RELEASING.md).
## Trying it from the repo

`make try` runs `bin/vdl` (no install needed) on `sandbox/links.txt`, which it
creates on first run. Downloads go to `sandbox/downloads/` and each run's full
output is saved in `sandbox/logs/`. `sandbox/` is gitignored. Pass flags with
`ARGS`: `make try ARGS="-e -q 1080"`, `make try ARGS=-t`. Finished links get
commented out, so after a partial run `make try ARGS="-c brave"` picks up the
rest.
## Licence

MIT. See `LICENSE`.
