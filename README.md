# vdl

Download video, audio, or transcripts from YouTube, Vimeo, and ~1800 other
sites. A thin wrapper over [yt-dlp](https://github.com/yt-dlp/yt-dlp) with fixes
for the failures that come up constantly.

## Install

```bash
./install.sh              # macOS or Linux; uses uv, pipx or Homebrew
./install.sh --no-vimeo   # skip curl_cffi if you only need YouTube
```

This installs ffmpeg and yt-dlp if missing and links `vdl` into `~/.local/bin`
(change with `--prefix=DIR`).

## Usage

```bash
vdl URL                  # best-quality mp4 -> ~/Downloads
vdl -e URL               # h264/aac, imports into Resolve/Premiere/QuickTime
vdl -q 1080 URL          # cap height
vdl -a URL               # mp3
vdl -t URL               # transcript: .srt + cleaned .txt
vdl -i URL               # title/duration/formats, downloads nothing
vdl -o DIR URL           # output directory (default ~/Downloads, or $VDL_OUT)
vdl -w PASSWORD URL      # password-protected video (Vimeo)
vdl -c chrome URL        # borrow your browser's login cookies
vdl -p PLAYLIST_URL      # whole playlist
```

Flags compose: `vdl -e -q 1080 -o ~/Movies URL`.

## What it handles for you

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

## When it breaks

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

See `TODO.md` for the backlog.
