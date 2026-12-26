#!/bin/sh
# Downloads the yt-dlp and deno releases that VDL.app bundles, checks them,
# and prepares them for signing. Output in build/tools:
#   yt-dlp/   yt-dlp's macOS folder build (launcher + _internal)
#   deno      deno, still signed by Deno
#   licenses/ their licence files
#
# The app keeps both current on its own (VDLCore's ToolUpdater); these are
# the versions a fresh install starts with. To bump one, change its version
# and checksum below: yt-dlp's are in the release's SHA2-256SUMS (signed by
# yt-dlp; check with gpg), deno's in deno-aarch64-apple-darwin.zip.sha256sum.
#
# Why the folder build, not the single-file yt-dlp_macos: the single file
# unpacks itself on every run, and macOS checks the unpacked libraries each
# time: 8.5 s per start, against 0.2 s (plans/distribution.md, spike 1).
set -eu
cd "$(dirname "$0")/.."

YTDLP_VERSION=2026.12.12
YTDLP_SHA256=29148ce37b511c90c7df1972b0c42746b20eef22dfc307224a1364ca3b5e1991
DENO_VERSION=2.9.10
DENO_SHA256=ca251cc3a3e5372d6e3e45fe897f618b85b810996d23397d5c07c2581e7d0b85
DENO_TEAM=2H4KBF436B

WORK="$PWD/build/tools"
DL="$WORK/download"
YTDLP_ZIP="$DL/yt-dlp_macos-$YTDLP_VERSION.zip"
DENO_ZIP="$DL/deno-$DENO_VERSION-aarch64-apple-darwin.zip"

fetch() {  # url file sha256
    [ -f "$2" ] || curl -fL -o "$2" "$1"
    echo "$3  $2" | shasum -a 256 -c
}
mkdir -p "$DL"
fetch "https://github.com/yt-dlp/yt-dlp/releases/download/$YTDLP_VERSION/yt-dlp_macos.zip" "$YTDLP_ZIP" "$YTDLP_SHA256"
fetch "https://github.com/denoland/deno/releases/download/v$DENO_VERSION/deno-aarch64-apple-darwin.zip" \
    "$DENO_ZIP" "$DENO_SHA256"

rm -rf "$WORK/yt-dlp" "$WORK/deno" "$WORK/licenses" "$WORK/unpack"
mkdir -p "$WORK/yt-dlp" "$WORK/unpack" "$WORK/licenses"

# --- yt-dlp
ditto -x -k "$YTDLP_ZIP" "$WORK/yt-dlp"
# The zip stores Python.framework flattened: three identical copies of the
# Python library and no symlinks, which codesign rejects as an ambiguous
# bundle. Rebuild the standard layout (Versions/Current -> <version>, with
# Python and Resources linked at the top) so it signs as a framework.
FW="$WORK/yt-dlp/_internal/Python.framework"
PYVER=""
for v in "$FW"/Versions/*; do
    [ "$(basename "$v")" = Current ] || PYVER="$(basename "$v")"
done
cmp "$FW/Python" "$FW/Versions/$PYVER/Python"
cmp "$FW/Versions/Current/Python" "$FW/Versions/$PYVER/Python"
rm -rf "$FW/Python" "$FW/Resources" "$FW/Versions/Current"
ln -s "$PYVER" "$FW/Versions/Current"
ln -s Versions/Current/Python "$FW/Python"
ln -s Versions/Current/Resources "$FW/Resources"
[ "$("$WORK/yt-dlp/yt-dlp_macos" --version)" = "$YTDLP_VERSION" ]
cp "$WORK/yt-dlp/_internal/THIRD_PARTY_LICENSES.txt" "$WORK/licenses/yt-dlp-THIRD_PARTY_LICENSES.txt"
curl -fsSL -o "$WORK/licenses/yt-dlp-LICENSE.txt" \
    "https://raw.githubusercontent.com/yt-dlp/yt-dlp/$YTDLP_VERSION/LICENSE"

# --- deno: left as Deno signed it (Developer ID, hardened runtime, its own
# JIT entitlements), so VDL never needs those entitlements itself.
ditto -x -k "$DENO_ZIP" "$WORK/unpack"
mv "$WORK/unpack/deno" "$WORK/deno"
codesign --verify --strict "$WORK/deno"
codesign -dv "$WORK/deno" 2>&1 | grep -qx "TeamIdentifier=$DENO_TEAM"
"$WORK/deno" --version | head -1 | grep -q "^deno $DENO_VERSION "
curl -fsSL -o "$WORK/licenses/deno-LICENSE.md" \
    "https://raw.githubusercontent.com/denoland/deno/v$DENO_VERSION/LICENSE.md"
rm -rf "$WORK/unpack"

printf '{"yt-dlp": "%s", "deno": "%s"}\n' "$YTDLP_VERSION" "$DENO_VERSION" > "$WORK/versions.json"
echo "Fetched yt-dlp $YTDLP_VERSION and deno $DENO_VERSION into $WORK"
