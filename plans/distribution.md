# Distributing the Mac app

Written 2026-12-16. Goal: a signed, notarized VDL.app that the people who need
it can download and run on a clean Mac, with nothing else to install. It will
never be on the App Store, so it ships as a Developer ID download, the way
`../hap-cutter` does.

## Where things stand

Update this section whenever work moves.

- **Not started.** Waiting on Phase 0 of
  [`formats-subtitles-ffmpeg.md`](formats-subtitles-ffmpeg.md) (QA of the
  details and .srt build, the log file, the clearer details line, commit) and on
  the open questions below.
- **Already in place:**
  - a valid "Developer ID Application" certificate in this Mac's keychain
    (checked 2026-12-16);
  - HAP Cutter's `scripts/build-app.sh` and `scripts/publish-release.sh` to
    adapt.
- **Not in place:**
  - a git remote for vdl;
  - a LICENSE file;
  - a notarytool keychain profile for vdl (HAP Cutter's `hapcutter` profile
    may be reusable, since a profile holds Apple ID credentials, not anything
    app-specific).

## Context

Today the app runs only from the repo (`make app`). It calls whatever yt-dlp
and ffmpeg it finds in `~/.local/bin` or Homebrew (`Tools.swift`). On a
recipient's Mac neither exists, so the app must carry its own tools.

**Three tools, not two.**

| Tool | Why it's needed | How |
|---|---|---|
| ffmpeg + ffprobe | Merging video and audio, embedding subtitles, MP3, later conversion | Already planned: Phase 2 of `formats-subtitles-ffmpeg.md` (LGPL build from HAP Cutter's script, plus dav1d and LAME) |
| yt-dlp | Downloading | yt-dlp's standalone macOS build, plus in-app updates |
| A JavaScript runtime | YouTube now serves JavaScript challenges; yt-dlp solves them with an external runtime. The 2026-10-31 run's log shows "Solving JS challenges using deno". Without one, YouTube downloads fail or lose formats | Bundle deno (or another runtime yt-dlp supports) and pass it with `--js-runtimes deno:PATH` |

**yt-dlp has to update faster than the app.** It breaks whenever YouTube
changes, often within weeks. An app release can't keep pace, so the app needs
its own yt-dlp updater (already on the TODO list as "Manage yt-dlp"). The
bundled copy is the fallback for first launch and offline use.

## Plan

### D1. Bundle the tools

- `Tools` looks in `Contents/Helpers` first, then the updated yt-dlp in
  Application Support, then Homebrew (for `make app`).
- `Contents/Helpers`: `ffmpeg`, `ffprobe`, `yt-dlp`, `deno`. Each is signed
  separately with the hardened runtime before the app is signed.
- The app always passes `--ffmpeg-location` (already does) and
  `--js-runtimes deno:<bundled path>`. Add both to
  `YtDlpArguments.appOnlyFlags`.
- The Tools row shows each tool's version and where it came from (bundled or
  updated).

### D2. Keep yt-dlp current

- On launch (at most daily), check yt-dlp's latest GitHub release.
- Download `yt-dlp_macos` into `~/Library/Application Support/VDL/bin/` and
  verify it against the release's `SHA2-256SUMS` (published and signed by
  yt-dlp).
- Swap it in only between downloads.
- **Update yt-dlp** button in the Tools row, and a setting to turn automatic
  updates off.
- If a downloaded update fails a quick check (`--version`), keep the previous
  copy.

### D3. Build, sign, notarize

`scripts/build-app.sh` adapted from HAP Cutter's:

- Info.plist: bundle id (e.g. a reverse-DNS id of your choosing), version from
  `VDL_VERSION`, build number from the commit count, `LSMinimumSystemVersion`
  14.0, app icon.
- Plain build: ad-hoc signed, for this machine.
- `--release`:
  - Developer ID signing with the hardened runtime and secure timestamp;
    helpers are signed first, each with only the entitlements it needs (see
    the spikes below);
  - notarize the app and staple the ticket;
  - build a `.dmg`, then sign, notarize and staple that too;
  - check the result with `spctl`.
- Same environment variables as HAP Cutter: `VDL_SIGN_IDENTITY`,
  `VDL_NOTARY_PROFILE`, `VDL_VERSION`.

### D4. Publish

`scripts/publish-release.sh` adapted from HAP Cutter's: tags the commit and
uploads the `.dmg` and `.zip`, together with the source tarballs the LGPL
asks for (ffmpeg, LAME). It refuses to run with uncommitted changes or an
unstapled `.dmg`. Where it uploads depends on open question 2.

### D5. Licences and notices

- A LICENSE for vdl itself (HAP Cutter uses MIT).
- `Contents/Resources/Licenses/`:
  - FFmpeg (LGPL 2.1, with a source offer);
  - LAME (LGPL);
  - dav1d (BSD);
  - yt-dlp (Unlicense, plus the licences of what its standalone build
    contains);
  - deno (MIT).
- An About or Licenses item in the Help menu.

### D6. First run for someone who isn't you

- The Tools row reports everything bundled and working, or says exactly
  what's wrong.
- **Logins:**
  - Brave and Chrome cookies trigger a macOS keychain prompt ("VDL wants to
    use your confidential information stored in Brave Safe Storage"). The app
    should say so before the first try.
  - Safari cookies need Full Disk Access; explain that, with a button that
    opens the right System Settings pane.
- A short "Getting started" in the README and the release notes.

### Later

- **App updates:** Sparkle (signed appcasts) once there are enough
  recipients that "download the new .dmg" gets tedious.
- **Command-line tool:** an "Install Command Line Tool" menu item that links
  `vdl` into `/usr/local/bin`, using the bundled tools. Only if recipients
  want the CLI.

## Spikes: verify before building

Each is a short, throwaway experiment. Record the result here.

1. **yt-dlp's standalone macOS build.**
   - Does `yt-dlp_macos` keep working after being re-signed with our identity
     and the hardened runtime, and does it pass notarization? It's a PyInstaller
     binary that unpacks itself; it may need
     `com.apple.security.cs.allow-unsigned-executable-memory` or
     `disable-library-validation`.
   - Does it include curl_cffi, which Vimeo needs?
   - Does it include YouTube's challenge-solver scripts, so nothing is fetched
     at run time?
2. **deno under the hardened runtime.**
   - V8 compiles code at run time, so it probably needs
     `com.apple.security.cs.allow-jit`.
   - Size is about 100 MB. Compare with the other runtimes yt-dlp supports
     (node, bun, QuickJS): QuickJS is about 1 MB but slow.
3. **Downloaded yt-dlp updates.** Confirm a binary the app downloads itself
   (not quarantined) runs from Application Support when launched by a
   notarized, hardened app.
4. **Clean-Mac test.** A new macOS user account with no Homebrew on its PATH
   (or a VM), to run the notarized `.dmg` end to end. This is the real
   acceptance test.

## Open questions

1. **Who gets it?** Roughly how many people, and are any on Intel Macs?
   HAP Cutter's build is Apple Silicon only (arm64). A universal build doubles
   the ffmpeg work.
2. **Where do downloads live?** vdl has no git remote yet. Options:
   - GitHub releases: a private repo's releases are only visible to
     collaborators, so it's either a public repo or a separate public releases
     repo;
   - any web host or shared drive, with publish-release.sh uploading there
     instead.
3. **What goes in the first release?** Proposed: ship what exists now
   (downloads, details, .srt, queue) with the bundled tools, then add subtitle
   languages and conversion as updates. The bundled tools are the hard part,
   and recipients get value sooner. The alternative is waiting until the
   features recipients need are in.
4. **Licence:** MIT, like HAP Cutter?

## Order

1. Phase 0 of `formats-subtitles-ffmpeg.md` (QA, log file, details line,
   commit).
2. Spikes 1–3.
3. The bundled ffmpeg (Phase 2 of `formats-subtitles-ffmpeg.md`; needed for
   distribution regardless of conversion).
4. D1, D2, D3: build the signed app, then run spike 4 on a clean Mac.
5. D5, D6, D4: first release.
6. Back to subtitle languages and conversion, shipped as updates.
