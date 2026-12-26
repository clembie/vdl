#!/bin/sh
# Downloads the yt-dlp and deno releases that VDL.app bundles, checks them,
# and prepares them for signing. Output in build/tools:
#   yt-dlp/   yt-dlp's macOS folder build (launcher + _internal)
#   deno      deno, still signed by Deno
#   licenses/ their licence files
#   source/   source of the copyleft parts of yt-dlp's build, which
#             publish-release.sh attaches to each release (as it does FFmpeg's
#             and LAME's): yt-dlp itself, mutagen (GPL-2.0-or-later) and
#             certifi (MPL-2.0). The rest of the build is permissively licensed
#             (THIRD_PARTY_LICENSES.txt; its GPL and LGPL entries are for other
#             platforms: macOS Python uses the system's libedit, not Readline).
#
# The app keeps both current on its own (VDLCore's ToolUpdater); these are
# the versions a fresh install starts with. To bump one, change its version
# and checksum below: yt-dlp's are in the release's SHA2-256SUMS (signed by
# yt-dlp; check with gpg), deno's in deno-aarch64-apple-darwin.zip.sha256sum.
# A new yt-dlp can bundle other mutagen and certifi versions: the check after
# unpacking says so; their checksums are on PyPI.
#
# Why the folder build, not the single-file yt-dlp_macos: the single file
# unpacks itself on every run, and macOS checks the unpacked libraries each
# time: 8.5 s per start, against 0.2 s (plans/distribution.md, spike 1).
set -eu
cd "$(dirname "$0")/.."

YTDLP_VERSION=2026.12.12
YTDLP_SHA256=29148ce37b511c90c7df1972b0c42746b20eef22dfc307224a1364ca3b5e1991
YTDLP_SRC_SHA256=8376e3b29d340851a8e17fe1d061dc78c9e9ff137f0e3bc21581105039acec25
MUTAGEN_VERSION=1.48.1
MUTAGEN_SHA256=8f95637ab9f6f305cec6bd1294e197debe207998e3e068596563c74f86b0a173
CERTIFI_VERSION=2026.11.20
CERTIFI_SHA256=af1cb240a8133f105aa52684a3a3258339d7f2fd0bd4e2812698ff5cf5588c4e
DENO_VERSION=2.9.10
DENO_SHA256=ca251cc3a3e5372d6e3e45fe897f618b85b810996d23397d5c07c2581e7d0b85
DENO_TEAM=2H4KBF436B

WORK="$PWD/build/tools"
DL="$WORK/download"
SRC="$WORK/source"
YTDLP_ZIP="$DL/yt-dlp_macos-$YTDLP_VERSION.zip"
DENO_ZIP="$DL/deno-$DENO_VERSION-aarch64-apple-darwin.zip"

fetch() {  # url file sha256
    [ -f "$2" ] || curl -fL -o "$2" "$1"
    echo "$3  $2" | shasum -a 256 -c
}
mkdir -p "$DL" "$SRC"
fetch "https://github.com/yt-dlp/yt-dlp/releases/download/$YTDLP_VERSION/yt-dlp_macos.zip" "$YTDLP_ZIP" "$YTDLP_SHA256"
fetch "https://github.com/yt-dlp/yt-dlp/releases/download/$YTDLP_VERSION/yt-dlp.tar.gz" \
    "$SRC/yt-dlp-$YTDLP_VERSION.tar.gz" "$YTDLP_SRC_SHA256"
fetch "https://files.pythonhosted.org/packages/source/m/mutagen/mutagen-$MUTAGEN_VERSION.tar.gz" \
    "$SRC/mutagen-$MUTAGEN_VERSION.tar.gz" "$MUTAGEN_SHA256"
fetch "https://files.pythonhosted.org/packages/source/c/certifi/certifi-$CERTIFI_VERSION.tar.gz" \
    "$SRC/certifi-$CERTIFI_VERSION.tar.gz" "$CERTIFI_SHA256"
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
# The source in $SRC must match what this build bundles.
LIBS="$("$WORK/yt-dlp/yt-dlp_macos" -v --ignore-config --simulate about:blank 2>&1 | grep 'Optional libraries' || true)"
for lib in "mutagen-$MUTAGEN_VERSION" "certifi-$CERTIFI_VERSION"; do
    case "$LIBS" in
        *"$lib,"*|*"$lib") ;;
        *) echo "error: yt-dlp $YTDLP_VERSION doesn't bundle $lib; update the pins. It says: $LIBS" >&2; exit 1 ;;
    esac
done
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
