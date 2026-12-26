# Releasing VDL

How releases of VDL.app are built, signed, notarized and published, and how
installed copies get updates. This is for the maintainer. It follows
`../hap-cutter/RELEASING.md`, and the two apps share a Developer ID and a
notarization profile, but VDL has its own update-signing key.

## How it fits together

| Piece | What it does |
|---|---|
| `VERSION` | The version number, e.g. `0.1.0`. The build number is the git commit count, so every build gets a higher one. Sparkle compares build numbers. |
| `CHANGELOG.md` | One `## <version>` section per release. It becomes the GitHub release notes and the notes in the in-app update window. |
| `scripts/build-app.sh --release` (`make release`) | Builds the app with yt-dlp, deno, ffmpeg and Sparkle inside, signs it with your Developer ID, has Apple notarize it, and packs `build/VDL <version>.dmg` and `.zip`. |
| `scripts/publish-release.sh` | Creates the GitHub release with the .dmg, the .zip and the FFmpeg and LAME source, then updates the update feed. |
| `docs/appcast.xml` | The [Sparkle](https://sparkle-project.org) update feed. GitHub Pages serves it at `https://clembie.github.io/vdl/appcast.xml`, which is built into the app (`SUFeedURL`). |

Installed copies download updates as the .zip from GitHub Releases. Before
installing one, they check its EdDSA signature against the public key built
into the app (`SPARKLE_PUBLIC_KEY` in `scripts/build-app.sh`).

yt-dlp and deno are updated separately, by the app itself
(`Sources/VDLCore/ToolUpdater.swift`); a VDL release only changes the versions
it starts with. ffmpeg only changes with a VDL release.

**Sparkle downloads without logging in to GitHub,** so the feed and the
downloads only work once the repo is public. Builds handed out before then
check the feed, get nothing, and say nothing; they start updating once it
exists.

## One-time setup

You need these on the Mac you release from:

1. **A Developer ID Application certificate** in your login keychain (the one
   HAP Cutter uses).
2. **Notarization credentials** under the profile name `hapcutter`. A profile
   holds Apple ID credentials, nothing app-specific, so VDL reuses HAP
   Cutter's. To use another: `VDL_NOTARY_PROFILE=<name> make release`.
3. **The Sparkle update-signing key,** in the login keychain under the account
   `vdl`. It was created on 2026-12-26 with `generate_keys --account vdl`.
   **Back it up** (see [The update-signing key](#the-update-signing-key)).
4. **Tools:**
   - the GitHub CLI (`gh auth login`);
   - a built ffmpeg (`make ffmpeg`, once);
   - Sparkle's tools: `swift package resolve` fetches them into
     `.build/artifacts/sparkle/Sparkle/bin/`.
5. **GitHub Pages,** once the repo is public: Settings → Pages → Deploy from a
   branch → `main`, `/docs`.

## Making a release

1. Set the new version in `VERSION`.
2. Add a `## <version>` section to the top of `CHANGELOG.md`.
3. Commit and push.
4. `make release`. About 10 minutes, mostly waiting for Apple to notarize
   the app and then the .dmg.
5. Run `./scripts/publish-release.sh` in your own terminal. Its last step uses
   `git push`, and the first time it signs an update macOS asks for access to
   the `vdl` key: choose **Always Allow**.

The publish script refuses to go on unless:
- the .dmg is notarized and stapled;
- the built app's version matches `VERSION`;
- there are no uncommitted changes to tracked files;
- the commit is on GitHub;
- the .zip can be downloaded without logging in, checked before the feed
  points at it.

### Publishing as a draft first

```sh
./scripts/publish-release.sh --draft     # creates a draft release; the feed is left alone
# check it on GitHub, then click "Publish release"
./scripts/publish-release.sh --appcast   # now point the update feed at it
```

### Checking a release

- Download the .dmg from the release page, install the app and open it.
  Expect only the "downloaded from the internet" prompt.
- In an older installed version, choose **VDL → Check for Updates…**. It
  should offer the new version.

## Trying an update locally

`make bundle && make try-sparkle` runs a copy of the app against a feed on
127.0.0.1 that offers a copy of itself with a higher version, signed with a
throwaway key (`scripts/try-sparkle.sh`). Choose **VDL → Check for Updates…**
and install it; VDL's About window then shows `<version>-update-test`.
`VDL_SPARKLE_AUTO=1 make try-sparkle` does it without clicking: the update
downloads in the background and installs when you quit.

## The update-signing key

Every update is signed with the private key in your keychain (account `vdl`).
Installed copies only accept updates signed with that key.

**If the key is lost, existing installs can't be updated any more.** Their
users would have to download a new version by hand. Keep a backup somewhere
safe, such as a password manager:

```sh
# Export (then store the file safely and delete it)
.build/artifacts/sparkle/Sparkle/bin/generate_keys --account vdl -x vdl-sparkle-key.txt

# Import on another Mac
.build/artifacts/sparkle/Sparkle/bin/generate_keys --account vdl -f vdl-sparkle-key.txt
```

Never commit the exported file.
