#!/bin/sh
# Builds a self-contained LGPL ffmpeg + ffprobe for bundling into VDL.app.
# Output: build/ffmpeg/bin/{ffmpeg,ffprobe}, plus licence files in build/ffmpeg/licenses.
#
# Adapted from ../hap-cutter/scripts/build-ffmpeg.sh (same ffmpeg version), with:
# - dav1d (BSD), for AV1 decoding in software: ffmpeg's own av1 decoder needs
#   a hardware decoder, which M1 and M2 Macs don't have.
# - LAME (LGPL), for MP3: yt-dlp's audio mode converts to MP3 with it.
# - Network and HTTPS (macOS's Secure Transport): yt-dlp hands some streams
#   (live and unusual HLS) to ffmpeg to download.
# - No Snappy (HAP Cutter needs it for HAP; VDL doesn't).
# - All of ffmpeg's built-in decoders, encoders and muxers, VideoToolbox
#   (hardware H.264/HEVC encoding, ProRes), no GPL or non-free parts, and
#   nothing linked beyond macOS itself.
#
# Needs: Xcode Command Line Tools, pkg-config, and meson + ninja for dav1d. If
# meson or ninja isn't installed, they're installed with uv (or pip) into a
# virtual environment under build/ffmpeg/tools. Nothing from Homebrew is linked in.
set -eu
cd "$(dirname "$0")/.."

FFMPEG_VERSION=9.0.2
# Matches Homebrew's ffmpeg formula for this version (and HAP Cutter's script).
FFMPEG_SHA256=8c3850283eb25fa026482078a04051e0be17347b09ef81a0849bec15a96e002e
DAV1D_VERSION=1.5.5
# Matches Homebrew's dav1d formula for this version.
DAV1D_SHA256=afc5378daba30eafd11d7b4f0ec863270d7b175f38393a2e1e0ff76f3a45c8b9
LAME_VERSION=4.1
# Matches Homebrew's lame formula for this version.
LAME_SHA256=9e429838b6f7d222c1c8b13aba22adf51a3dbb5e85ef835a1a9dc3d17967bb11
MACOS_MIN=14.0

WORK="$PWD/build/ffmpeg"
DL="$WORK/download"
FFMPEG_TARBALL="$DL/ffmpeg-$FFMPEG_VERSION.tar.xz"
DAV1D_TARBALL="$DL/dav1d-$DAV1D_VERSION.tar.bz2"
LAME_TARBALL="$DL/lame-$LAME_VERSION.tar.gz"
SRC="$WORK/src"
DEPS="$WORK/deps"
OUT="$WORK/bin"
JOBS="$(sysctl -n hw.ncpu)"
FLAGS="-arch arm64 -mmacosx-version-min=$MACOS_MIN"

fetch() {  # url file sha256
    [ -f "$2" ] || curl -fL -o "$2" "$1"
    echo "$3  $2" | shasum -a 256 -c
}
mkdir -p "$DL" "$SRC"
fetch "https://ffmpeg.org/releases/ffmpeg-$FFMPEG_VERSION.tar.xz" "$FFMPEG_TARBALL" "$FFMPEG_SHA256"
fetch "https://code.videolan.org/videolan/dav1d/-/archive/$DAV1D_VERSION/dav1d-$DAV1D_VERSION.tar.bz2" \
    "$DAV1D_TARBALL" "$DAV1D_SHA256"
fetch "https://downloads.sourceforge.net/project/lame/lame/$LAME_VERSION/lame-$LAME_VERSION.tar.gz" \
    "$LAME_TARBALL" "$LAME_SHA256"

rm -rf "$SRC" "$DEPS"
mkdir -p "$SRC" "$DEPS"
tar -xf "$FFMPEG_TARBALL" -C "$SRC"
tar -xf "$DAV1D_TARBALL" -C "$SRC"
tar -xf "$LAME_TARBALL" -C "$SRC"

# --- meson and ninja, for dav1d
if ! command -v meson >/dev/null || ! command -v ninja >/dev/null; then
    TOOLS="$WORK/tools"
    if [ ! -x "$TOOLS/bin/meson" ] || [ ! -x "$TOOLS/bin/ninja" ]; then
        if command -v uv >/dev/null; then
            uv venv -q "$TOOLS" && uv pip install -q --python "$TOOLS/bin/python" meson ninja
        else
            python3 -m venv "$TOOLS" && "$TOOLS/bin/pip" install -q meson ninja
        fi
    fi
    PATH="$TOOLS/bin:$PATH"
fi

# --- dav1d: static, no tools or tests
cd "$SRC/dav1d-$DAV1D_VERSION"
meson setup build --prefix="$DEPS" --libdir=lib --buildtype=release \
    --default-library=static -Denable_tools=false -Denable_tests=false -Denable_examples=false \
    -Dc_args="$FLAGS" -Dc_link_args="$FLAGS"
ninja -C build install

# --- LAME: static library only (no frontend, no decoder)
cd "$SRC/lame-$LAME_VERSION"
CFLAGS="-O2 $FLAGS" LDFLAGS="$FLAGS" ./configure --prefix="$DEPS" \
    --disable-shared --enable-static --disable-frontend --disable-decoder --disable-dependency-tracking
make -j"$JOBS" install

# --- ffmpeg. PKG_CONFIG_LIBDIR (not _PATH) so only our deps are ever found.
cd "$SRC/ffmpeg-$FFMPEG_VERSION"
PKG_CONFIG_LIBDIR="$DEPS/lib/pkgconfig" ./configure \
    --cc=clang \
    --arch=arm64 \
    --enable-static --disable-shared \
    --disable-autodetect \
    --disable-programs --enable-ffmpeg --enable-ffprobe \
    --disable-doc \
    --enable-network --enable-securetransport \
    --enable-videotoolbox --enable-audiotoolbox \
    --enable-zlib --enable-bzlib --enable-iconv \
    --enable-libdav1d --enable-libmp3lame \
    --pkg-config-flags=--static \
    --extra-cflags="-I$DEPS/include -mmacosx-version-min=$MACOS_MIN" \
    --extra-ldflags="-L$DEPS/lib -mmacosx-version-min=$MACOS_MIN" \
    --extra-libs="-liconv"
make -j"$JOBS" ffmpeg ffprobe

rm -rf "$OUT" "$WORK/licenses"
mkdir -p "$OUT" "$WORK/licenses"
cp ffmpeg ffprobe "$OUT/"
strip "$OUT/ffmpeg" "$OUT/ffprobe"
cp COPYING.LGPLv2.1 "$WORK/licenses/FFmpeg-LGPL-2.1.txt"
cp "$SRC/dav1d-$DAV1D_VERSION/COPYING" "$WORK/licenses/dav1d-BSD-2-Clause.txt"
cp "$SRC/lame-$LAME_VERSION/COPYING" "$WORK/licenses/LAME-LGPL.txt"
cat > "$WORK/licenses/FFmpeg-README.txt" <<EOF
VDL bundles FFmpeg $FFMPEG_VERSION (https://ffmpeg.org) as the ffmpeg and ffprobe
programs, licensed under the GNU LGPL v2.1 or later and built without GPL or
non-free components. Source: https://ffmpeg.org/releases/ffmpeg-$FFMPEG_VERSION.tar.xz
The exact build configuration is printed by "ffmpeg -buildconf" (the ffmpeg in
VDL.app/Contents/Helpers), and is scripts/build-ffmpeg.sh in the VDL source.

FFmpeg is statically linked with:
- dav1d $DAV1D_VERSION (https://code.videolan.org/videolan/dav1d), BSD 2-Clause
  licence; see dav1d-BSD-2-Clause.txt.
- LAME $LAME_VERSION (https://lame.sourceforge.io), GNU LGPL; see LAME-LGPL.txt.
  Source: https://downloads.sourceforge.net/project/lame/lame/$LAME_VERSION/lame-$LAME_VERSION.tar.gz
EOF

# Must only link against macOS system libraries.
if otool -L "$OUT/ffmpeg" "$OUT/ffprobe" | grep -v ':$' | grep -v -E '/usr/lib/|/System/Library/'; then
    echo "error: ffmpeg links against non-system libraries (above)" >&2
    exit 1
fi
# And has what VDL relies on. (Captured first: grep -q exiting early could
# SIGPIPE ffmpeg.)
decoders="$("$OUT/ffmpeg" -hide_banner -decoders)"
encoders="$("$OUT/ffmpeg" -hide_banner -encoders)"
protocols="$("$OUT/ffmpeg" -hide_banner -protocols)"
for need in "decoder libdav1d:$decoders" "encoder libmp3lame:$encoders" "encoder mov_text:$encoders" \
            "encoder h264_videotoolbox:$encoders" "encoder prores_ks:$encoders" "encoder dnxhd:$encoders"; do
    label="${need%%:*}"; list="${need#*:}"
    printf '%s\n' "$list" | grep -qw "${label#* }" || { echo "error: no $label" >&2; exit 1; }
done
printf '%s\n' "$protocols" | grep -qx ' *https' || { echo "error: no https protocol" >&2; exit 1; }
echo "Built $OUT/ffmpeg and $OUT/ffprobe ($("$OUT/ffmpeg" -version | head -1))"
