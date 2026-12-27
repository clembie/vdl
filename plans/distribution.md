# Distributing the Mac app

Written 2026-12-16. Goal: a signed, notarized VDL.app that the people who need
it can download and run on a clean Mac, with nothing else to install. It will
never be on the App Store, so it ships as a Developer ID download, the way
`../hap-cutter` does.

## Where things stand

Update this section whenever work moves.

- **Decided 2026-12-16:** how each tool gets updated (see Decisions). yt-dlp
  and deno update themselves; ffmpeg updates only with the app; the app
  updates through Sparkle. (yt-dlp amended 2026-12-26, see below.)
- **Decided 2026-12-26:** the repo stays private until a pre-release audit
  passes (D5), the HAP Cutter way: it went public only once Sparkle worked and
  its licences, bundled software included, were squared away. Sparkle's feed
  and downloads need the public repo, so auto-update is switched on only after
  that.
- **Decided 2026-12-25:** VDL and HAP Cutter are one suite of tools. VDL's
  Sparkle setup copies HAP Cutter's, which has shipped since this plan was
  written (see D7). It's a later task, listed in `TODO.md`.
- **Decided 2026-12-26:** the open questions (see "Answered questions"):
  three testers but a public repo, Apple Silicon only, first release as
  proposed with Sparkle, MIT. First builds go out when the repo goes public,
  and the following feature update tests Sparkle.
- **Spikes 1–3 done (2026-12-26),** see "Spike results". A throwaway app
  holding yt-dlp and deno was notarized (Accepted, no issues) and ran both,
  including updated copies. Spike 4 is answered by HAP Cutter; spike 5 waits
  for a vanilla QA Tester account the user will create.
- **Decided 2026-12-26: yt-dlp's folder build, updated by the app.** The
  single-file build would add 8.5 s to every yt-dlp run (about 17 s per link);
  the folder build can't run `yt-dlp -U`, so the app downloads new versions
  and checks their SHA-256 itself (D2). deno keeps `deno upgrade`.
- **Built 2026-12-26: D1–D3 and a signed, notarized build.**
  - `scripts/build-ffmpeg.sh` (`491ccc9`): ffmpeg 9.0.2, LGPL, dav1d, LAME,
    HTTPS. Phase 2 of [`formats-subtitles-ffmpeg.md`](formats-subtitles-ffmpeg.md).
  - `scripts/fetch-tools.sh` and `scripts/build-app.sh` (`ac761dd`): VDL.app
    with yt-dlp 2026.12.12 (folder build, in `Contents/Resources`), deno 2.9.10
    (Deno's own signature) and ffmpeg/ffprobe (in `Contents/Helpers`), plus
    `Contents/Resources/Licenses` (Help › Licences).
  - `ToolLocator` and `ToolUpdater` in VDLCore: checksummed yt-dlp updates,
    `deno upgrade` with a team-ID check, both into Application Support with a
    `current` link and one previous version kept. The Tools row has "Update
    automatically" (daily), "Check Now" and "Use Built-in Versions". Tested
    offline against a fake release, and once for real (both tools updated in
    about 16 s).
  - `make release` produced `build/VDL 0.1.0.zip` and `build/VDL 0.1.0.dmg`
    (build 25), both notarized with the `hapcutter` profile and stapled.
- **QA passed 2026-12-26:**
  [`qa/app-bundle-and-updates.html`](../qa/app-bundle-and-updates.html), all
  18 checks on build 25 from the dmg, including YouTube, MP3, a transcript, a
  Vimeo login via Brave (the bundled curl_cffi 0.17 works), real yt-dlp and
  deno updates, and "Use Built-in Versions". No keychain dialog appeared for
  Brave's cookies; a tester whose keychain hasn't granted that yet probably
  will see one.
- **Spike 5, partly (2026-12-26):** the new `qatester` account on this Mac
  ran the app with no prompts and downloaded from YouTube. It isn't a clean
  Mac: the app was already in /Applications and the account uses the same
  Apple ID. Good enough for now (the user's call); the internal testers'
  Macs are the real test.
- **Decided 2026-12-26: the internal testers get the binary now,** before
  Sparkle and the audit, and "go from there". This changes the earlier plan
  (first builds only when the repo went public). Until D7, VDL can't update
  itself: testers install new builds by hand, and install the first
  Sparkle build by hand too. yt-dlp and deno do update in the app.
- **App icon (2026-12-26):** `design/AppIcon.svg` (HAP Cutter's squircle, grey
  and ink; "VDL" above a flat download arrow in the razor blade's pink),
  rendered to `assets/AppIcon.png` by `make icon`. The FFmpeg licence note now
  points to `ffmpeg -buildconf`, since testers can't see the private repo.
  Both go into the build handed to the testers (0.1.0, a later build number
  than QA's 25; nothing else changed).
- **Testers' build without Sparkle (2026-12-26):** 0.1.0 build 27, with the
  icon, notarized; kept as `build/keep/VDL 0.1.0 (27, no Sparkle).dmg`.
- **D7 built, QA passed (2026-12-26):**
  [`qa/sparkle-updates.html`](../qa/sparkle-updates.html), all 7 checks,
  including Install and Relaunch, the permission question, and an update
  arriving mid-download (Keep Downloading, then it installed on quit). HAP Cutter's setup:
  Sparkle 2.10.1, `Sources/VDLApp/Updater.swift` (plus `VDL_FEED_URL` for
  local tests), Check for Updates… in the VDL menu, `build-app.sh` embedding
  and signing the framework, `scripts/publish-release.sh`, `RELEASING.md`,
  `CHANGELOG.md`. Feed: `https://clembie.github.io/vdl/appcast.xml`. VDL's own
  key, `generate_keys --account vdl`, made 2026-12-26 (public half in
  `build-app.sh`); backed up by the user (2026-12-26). `make try-sparkle` tries an update
  from a local feed with a throwaway key; unattended, it installed build 28
  over 27, and a missing feed (404) showed nothing in a background check. A
  check the user starts by hand should show Sparkle's error until the feed
  exists (not tried).
- **Decided 2026-12-26: testers get a Sparkle build, not build 27,** so they
  install by hand once and update themselves from the day the repo goes
  public. Tell them a manual Check for Updates… shows an error until then.
  Build it (signed 0.1.0 with Sparkle, `make release`) after the Sparkle QA.
- **Testers' build made (2026-12-26):** 0.1.0 build 30, with Sparkle,
  notarized and stapled (app and dmg); kept as
  `build/keep/VDL 0.1.0 (30, Sparkle) - for testers.dmg`. It replaces build 27.
- **Audit started (2026-12-26),** see the "Going public" checklist in
  `TODO.md`: Sparkle's licence added to the app; FFmpeg flags and git history
  clean; README rewritten for outside readers. Decided with the user: the
  source of yt-dlp's GPL mutagen and MPL certifi is attached to each release
  like FFmpeg's; the Vimeo ID in the tests was rewritten out of the history
  (every commit hash changed on 2026-12-26).
- **0.1.1 released (2026-12-27), build 37:** the first release through
  `publish-release.sh`, with the feed live. The user's 0.1.0 copy in
  /Applications updated itself to it with **Check for Updates…**, so the
  whole path works. Left in this plan: D6, the in-app first-run help (see
  `TODO.md`), as a later update. Next: `plans/formats-subtitles-ffmpeg.md`.
- **Repo public, Pages on (2026-12-26).** The audit passed (see `TODO.md`).
  The feed is live, empty until the first release. The first release is
  0.1.1 (Sparkle's licence, the source offers, the new README), so testers'
  build 30 gets it as an update; the user runs `publish-release.sh`, since
  the first signing asks for keychain access.
- **Earlier next steps:** the user hands build 30 to the testers; then D5 (the pre-release audit), then the repo goes
  public with D6 and D4 (turn on GitHub Pages; `publish-release.sh`).
- **Already in place:**
  - a private GitHub repo, `clembie/vdl` (2026-12-25);
  - a valid "Developer ID Application" certificate in this Mac's keychain
    (checked 2026-12-16);
  - HAP Cutter's `scripts/build-app.sh` and `scripts/publish-release.sh` to
    adapt.
  - `LICENSE` (MIT, 2026-12-26).
  - The `hapcutter` notarytool profile works for VDL too (used for the spikes
    and the 0.1.0 build); `build-app.sh` takes `VDL_NOTARY_PROFILE` to change
    it.

## Context

Today the app runs only from the repo (`make app`). It calls whatever yt-dlp
and ffmpeg it finds in `~/.local/bin` or Homebrew (`Tools.swift`). On a
recipient's Mac neither exists, so the app must carry its own tools.

**Three tools, not two.**

| Tool | Why it's needed | How |
|---|---|---|
| ffmpeg + ffprobe | Merging video and audio, embedding subtitles, MP3, later conversion | Already planned: Phase 2 of `formats-subtitles-ffmpeg.md` (LGPL build from HAP Cutter's script, plus dav1d and LAME) |
| yt-dlp | Downloading | yt-dlp's standalone macOS folder build (`yt-dlp_macos.zip`), plus in-app updates |
| A JavaScript runtime | YouTube now serves JavaScript challenges; yt-dlp solves them with an external runtime. The 2026-10-31 run's log shows "Solving JS challenges using deno". Without one, YouTube downloads fail or lose formats | Bundle deno (or another runtime yt-dlp supports) and pass it with `--js-runtimes deno:PATH` |

**yt-dlp has to update faster than the app.** It breaks whenever YouTube
changes, often within weeks. An app release can't keep pace, so the app needs
its own yt-dlp updater (already on the TODO list as "Manage yt-dlp"). The
bundled copy is the fallback for first launch and offline use.

## Decisions

**How each piece gets updated** (decided 2026-12-16):

| Piece | Updated by | Why |
|---|---|---|
| yt-dlp | The app: it downloads yt-dlp's official folder build from its GitHub release and checks the SHA-256, the same check `yt-dlp -U` makes (amended 2026-12-26, was `yt-dlp -U`) | Breaks when sites change, often within weeks. Essential. The folder build starts in 0.2 s against the single file's 8.5 s, but can't update itself (spike 1). |
| deno | The app, using deno's own updater (`deno upgrade`) | Rarely needed, but a new yt-dlp may require a newer deno than the app shipped with, which would break YouTube until the next app release. Same mechanism as yt-dlp, so cheap insurance. |
| ffmpeg + ffprobe | App releases only | ffmpeg.org publishes no official Mac builds. Ours is a custom build (LGPL, dav1d, LAME), so updating it means building and publishing it ourselves, which is an app release anyway. Third-party builds differ in licence, codecs and signing, and some are Intel-only. Site changes don't affect ffmpeg, so nothing is urgent. |
| The app (and the ffmpeg in it) | Sparkle | Without an app updater, recipients drift onto old versions and old ffmpeg. In the first release (decided 2026-12-26, see "Answered questions"). |

Only each project's official release source is ever used: an updater that
downloads and runs code is a security risk.

## Plan

### D1. Bundle the tools

- `Contents/Helpers`: `ffmpeg`, `ffprobe`, `deno`. ffmpeg and ffprobe are
  signed with our identity and the hardened runtime before the app is signed.
  **deno keeps Deno's own Developer ID signature** (team `2H4KBF436B`, hardened,
  with its JIT entitlements): notarization accepts it, and `deno upgrade`
  produces a binary signed the same way.
- `Contents/Resources/yt-dlp/`: yt-dlp's folder build (`yt-dlp_macos.zip`).
  It mixes code with data files (certificates, Python modules), which codesign
  refuses in `Contents/Helpers`; in `Resources` they're sealed as resources.
  `build-app.sh` has to:
  - rebuild `_internal/Python.framework` as a real framework (the zip holds
    three identical copies of `Python` and no symlinks): keep
    `Versions/3.15`, symlink `Versions/Current`, `Python` and `Resources`;
  - sign every Mach-O file with our identity, the hardened runtime and a
    timestamp, then the framework as a bundle, then the app.
  No entitlements are needed, for the app or for yt-dlp.
- `Tools` order:
  - yt-dlp and deno: the updatable copies in Application Support (D2), then
    `Contents/Helpers`, then Homebrew (for `make app`);
  - ffmpeg and ffprobe: `Contents/Helpers`, then Homebrew.
- The app always passes `--ffmpeg-location` (already does) and
  `--js-runtimes deno:<path of the deno in use>`. Add both to
  `YtDlpArguments.appOnlyFlags`.
- The Tools row shows each tool's version and where it came from: bundled,
  updated or Homebrew.

### D2. Keep yt-dlp and deno current

- **First launch:** copy the bundled `yt-dlp` and `deno` into
  `~/Library/Application Support/VDL/bin/`. The copies inside the app can't be
  changed without breaking its signature.
- **Updating** (yt-dlp part decided 2026-12-26, replacing `yt-dlp -U`; see
  spike 1):
  - **yt-dlp:** the app updates the folder build itself. It reads the latest
    release from yt-dlp's GitHub, downloads `yt-dlp_macos.zip` and
    `SHA2-256SUMS`, checks the zip's SHA-256, which is the same check
    `yt-dlp -U` makes, unpacks it with `ditto` into a new versioned folder,
    runs `--version`, then switches to it, keeping the previous folder.
    Checking the GPG signature on
    `SHA2-256SUMS` as well would go beyond what yt-dlp's own updater does;
    optional.
  - **deno:** `deno upgrade` on its copy, then check that the result is still
    validly signed by Deno's team (`2H4KBF436B`) before using it.
  - When: on launch at most once a day, and from an **Update** button in the
    Tools row.
  - Only between downloads, never during one: queue new downloads behind a
    running update.
- **Rollback:** keep the previous copy of each. If the new one fails a quick
  check (`--version`), switch back and say so in the Tools row.
- **Controls:**
  - a setting to turn automatic updates off;
  - **Use bundled version** to reset a tool to the copy inside the app;
  - after an app update, replace a copy that's older than the newly bundled
    one.
- **Tests:** the update decisions (when to update, rollback, choosing which
  copy to use) live in `VDLCore` and run against stub tools, offline, like
  the rest of `make test`. So does the yt-dlp download: a stub release (a
  local JSON file, zip and checksum file read through `file://` URLs)
  covers a good update, a checksum mismatch, a broken zip and a new copy
  that fails `--version`.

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
unstapled `.dmg`. It uploads to GitHub Releases on `clembie/vdl` (answered question 2).

### D5. Licences and notices

- A LICENSE for vdl itself (HAP Cutter uses MIT).
- `Contents/Resources/Licenses/`:
  - FFmpeg (LGPL 2.1, with a source offer);
  - LAME (LGPL);
  - dav1d (BSD);
  - yt-dlp (Unlicense, plus the licences of what its standalone build
    contains);
  - deno (MIT);
  - zimg (WTFPL), if the HDR tone mapping proposed in
    `formats-subtitles-ffmpeg.md` goes in.
- An About or Licenses item in the Help menu.
- **Pre-release audit, before the repo goes public** (decided 2026-12-26):
  - every bundled binary's licence and notice is in the app, with source
    offers where the licence asks (LGPL ffmpeg and LAME);
  - the build flags match what's claimed (no GPL or nonfree ffmpeg parts);
  - the git history holds no secrets or personal data: test links, cookies,
    passwords, `sandbox/` contents, keychain or notary details;
  - README, LICENSE and RELEASING.md are written for outside readers.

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

### D7. App updates with Sparkle

Copy HAP Cutter's working setup (its `RELEASING.md`, "Reusing this setup in
another app"): Sparkle 2.10.1 from `Package.swift`, a small
`Sources/HapCutter/Updater.swift`, `build-app.sh` embedding
`Sparkle.framework` without its XPC services (not needed by an app that isn't
sandboxed) and signing it innermost first, and `publish-release.sh` signing the
zip with `sign_update` and writing `docs/appcast.xml` for GitHub Pages. VDL gets
its own key (`generate_keys --account vdl`): one key per app limits the damage
if one leaks.

- Sparkle (the standard Mac app updater) from its Swift package, embedded in
  `Contents/Frameworks` and signed by `build-app.sh` before the app.
- **Check for Updates…** in the app menu, plus Sparkle's automatic daily check.
- `publish-release.sh` also:
  - signs the release `.zip` with Sparkle's EdDSA key;
  - updates the appcast (the feed file Sparkle reads), hosted next to the
    downloads, in `docs/` on GitHub Pages (answered question 2).

  The private EdDSA key stays in this Mac's keychain, never in the repo.
- Release notes from the tag message appear in Sparkle's update window.
- **In the first release** (decided 2026-12-26). If v1 shipped without it, v1
  users would have no way to hear about updates. The update after v1 (subtitle
  languages and conversion) is the test that Sparkle works.

### Later

- **Command-line tool:** an "Install Command Line Tool" menu item that links
  `vdl` into `/usr/local/bin`, using the bundled tools. Only if recipients
  want the CLI.

## Spikes: verify before building

Each is a short, throwaway experiment. Results for 1–3 are in "Spike
results" below.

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
3. **Updated tools.** Using copies in Application Support launched by a
   notarized, hardened app:
   - `yt-dlp -U` and `deno upgrade` work on those copies (and on copies we've
     re-signed);
   - the binaries they download run. On Apple Silicon every binary must be at
     least ad-hoc signed; official yt-dlp and deno releases are believed to be,
     but that's unchecked;
   - check whether yt-dlp's updater verifies a signature on its checksums
     file, or only the checksums. If only the checksums, the app checks the
     signature itself before swapping the new copy in.
4. **Sparkle in a SwiftPM-built app.** Answered by HAP Cutter, which does
   exactly this (see D7). Still confirm a VDL update installs from a test
   appcast.
5. **Clean-Mac test.** A new macOS user account with no Homebrew on its PATH
   (or a VM), to run the notarized `.dmg` end to end. This is the real
   acceptance test. The user will create a "QA Tester" account, kept vanilla
   for this kind of testing (2026-12-26). Include the first-launch Gatekeeper
   dialog, which the spikes skipped, and a Vimeo download (see spike 1).

## Spike results (2026-12-26)

yt-dlp 2026.12.12 and deno 2.9.10 on macOS 26.7 (M3 Max). Downloads checked
against each project's published SHA-256 sums; yt-dlp's sums file also passed
its GPG signature check (yt-dlp's signing key). The test app,
`local.vdl.spike`, was notarized with the `hapcutter` profile: Accepted, no
issues, stapled; `spctl` says "Notarized Developer ID".

1. **yt-dlp's standalone build.** It comes two ways, both ad-hoc signed,
   universal, with **curl_cffi 0.17.0** and **yt_dlp_ejs 0.9.0** (YouTube's
   challenge scripts) built in.
   - `yt-dlp_macos`, a single file, unpacks itself on every run and takes
     **8.5 s to start, every time**: macOS checks the freshly unpacked
     libraries on each launch. It can update itself (`yt-dlp -U` worked).
   - `yt-dlp_macos.zip`, a folder, starts in **0.2 s** after its first run.
     It **can't update itself**: "Auto-update is not supported for unpackaged
     executables".
   - The folder build signs and notarizes with no entitlements, once
     `Python.framework` is rebuilt with symlinks and the folder lives in
     `Contents/Resources` (D1). Run from the app, it fetched YouTube details
     with the bundled deno solving the challenges.
   - Vimeo is untested with the bundled curl_cffi 0.17, while `install.sh`
     pins `<0.16` for Homebrew and pip installs. Check Vimeo during spike 5.
2. **deno.** It ships Developer ID signed by Deno (team `2H4KBF436B`) with the
   hardened runtime and its own entitlements (`allow-jit`,
   `allow-unsigned-executable-memory`, `disable-library-validation`, and
   others). Left unsigned by us, it passes notarization inside our app and
   runs. It's about 100 MB, and the test app was 79 MB zipped. Not
   re-signing it means VDL never carries JIT entitlements.
3. **Updated tools,** run by the notarized app:
   - copies in Application Support run; the first run of a new copy takes
     about 6 s while macOS checks it, then 0.2 s;
   - an unmodified, ad-hoc signed folder build (standing in for an update the
     app downloads) runs, and fetched YouTube details;
   - `deno upgrade` works and its result stays signed by Deno; it ran and
     solved YouTube's challenges;
   - files written by yt-dlp's or deno's own updater carry no quarantine
     flag, so Gatekeeper doesn't block them;
   - yt-dlp's updater checks only the SHA-256 from `SHA2-256SUMS`
     (`yt_dlp/update.py`), not the GPG signature.
   - **Consequence:** the folder build means the app updates yt-dlp itself.
     The single-file build would keep `yt-dlp -U`, but every details lookup
     and every download would start 8.5 s later. **Decided 2026-12-26: the
     folder build** (D2).

## Answered questions (2026-12-26)

1. **Who gets it?** Three core testers, told about it directly. The repo will
   be public by then, so others may find and use it: the first release has to
   work for strangers (D6, and the README in the audit). **Apple Silicon only**
   (arm64), like HAP Cutter.
2. **Where do downloads live?** In the public `clembie/vdl` repo, like HAP
   Cutter: the `.dmg` and `.zip` as GitHub Releases, the appcast in `docs/` on
   GitHub Pages. No builds go out while the repo is private.
3. **What goes in the first release?** As proposed: what exists now
   (downloads, details, .srt, queue, log files) with the bundled tools, the
   yt-dlp/deno updater and Sparkle. Subtitle languages and conversion come
   after, as updates.
4. **Licence:** MIT, like HAP Cutter. `LICENSE` added 2026-12-26.

**The first release is also Sparkle's test.** Testers install v1 by hand; the
next update (subtitle languages and conversion) has to reach them through
Sparkle. That's why those features wait for an update rather than going into
v1.

## Order

1. Phase 0 of `formats-subtitles-ffmpeg.md` (QA, log file, details line,
   commit).
2. Spikes 1–4.
3. The bundled ffmpeg (Phase 2 of `formats-subtitles-ffmpeg.md`; needed for
   distribution regardless of conversion).
4. D1, D2, D3: build the signed app with its tool updater.
5. D7 (Sparkle), then spike 5 on a clean Mac. (2026-12-26: the internal
   testers get the build from step 4 first; spike 5 was a same-Apple-ID
   account, see "Where things stand".)
6. D5 (including the pre-release audit), then make the repo public, then D6
   and D4: first release, with auto-update live. (D5 and D4 done 2026-12-27;
   D6 left.)
7. Back to subtitle languages and conversion, shipped as updates.
