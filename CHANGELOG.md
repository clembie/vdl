# Changelog

Each version's section becomes its GitHub release notes and the notes shown in
VDL's update window (see `scripts/publish-release.sh`). Lines starting with
"- " become a list; `**bold**` and `` `code` `` work.

## 0.1.0

- First release: paste links (or drop a links file) to download video, audio
  or transcripts from YouTube, Vimeo and most other video sites, one at a time,
  with the queue kept between launches.
- yt-dlp, deno and ffmpeg are built in, so nothing else needs installing.
  VDL keeps yt-dlp and deno up to date itself (Tools row: **Update
  automatically**, **Check Now**).
- VDL updates itself too: **VDL → Check for Updates…**, and a background check
  after asking once.
- Signed and notarized by Apple. Apple Silicon, macOS 14 or later.
