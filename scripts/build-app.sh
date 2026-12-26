#!/bin/sh
# Builds VDL.app into ./build, with yt-dlp, deno and ffmpeg inside.
#
#   ./scripts/build-app.sh             ad-hoc signed, for this machine
#   ./scripts/build-app.sh --install   also copy to /Applications
#   ./scripts/build-app.sh --release   Developer ID sign, notarize, staple; zip and .dmg
#
# Release settings (env vars):
#   VDL_SIGN_IDENTITY   codesign identity (default: "Developer ID Application")
#   VDL_NOTARY_PROFILE  notarytool keychain profile (default: hapcutter; a profile
#                       holds Apple ID credentials, nothing app-specific)
#   VDL_VERSION         CFBundleShortVersionString (default: contents of VERSION)
#
# Needs scripts/build-ffmpeg.sh to have run (required for --release). The
# yt-dlp and deno releases are fetched by scripts/fetch-tools.sh if needed.
#
# Layout (plans/distribution.md, D1 and the spike results):
#   Contents/MacOS/VDL
#   Contents/Frameworks/Sparkle.framework   app updates, without its XPC services
#   Contents/Helpers/ffmpeg, ffprobe   signed with our identity
#   Contents/Helpers/deno              left as Deno signed it
#   Contents/Resources/yt-dlp/         yt-dlp's folder build. It mixes code with
#                                      data files, which codesign refuses in
#                                      Helpers; every Mach-O in it is signed.
#   Contents/Resources/tool-versions.json, Licenses/
set -eu
cd "$(dirname "$0")/.."

INSTALL=0
RELEASE=0
for arg in "$@"; do
    case "$arg" in
        --install) INSTALL=1 ;;
        --release) RELEASE=1 ;;
        *) echo "unknown option: $arg" >&2; exit 2 ;;
    esac
done
VERSION="${VDL_VERSION:-$(cat VERSION)}"
BUILD_NUMBER="$(git rev-list --count HEAD 2>/dev/null || echo 1)"
IDENTITY="${VDL_SIGN_IDENTITY:-Developer ID Application}"
NOTARY_PROFILE="${VDL_NOTARY_PROFILE:-hapcutter}"
# Sparkle updates (RELEASING.md): the appcast, served by GitHub Pages from docs/,
# and the public half of the EdDSA key in the login keychain (account "vdl").
FEED_URL="https://clembie.github.io/vdl/appcast.xml"
SPARKLE_PUBLIC_KEY="ybGR1TuUZZXwAGubv5wMqTOU3r2LM6U/JX3qYXS2hkQ="

if [ "$RELEASE" = 1 ] && [ -n "$(git status --porcelain --untracked-files=no)" ]; then
    echo "error: uncommitted changes; a release must be built from a commit." >&2
    exit 1
fi

swift build -c release --product VDLApp
BIN="$(swift build -c release --show-bin-path)/VDLApp"
APP="build/VDL.app"
ZIP="build/VDL $VERSION.zip"
DMG="build/VDL $VERSION.dmg"
RES="$APP/Contents/Resources"
HELPERS="$APP/Contents/Helpers"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$RES/Licenses" "$HELPERS"
cp "$BIN" "$APP/Contents/MacOS/VDL"

# --- Sparkle. VDL isn't sandboxed, so Sparkle's XPC services aren't needed.
mkdir -p "$APP/Contents/Frameworks"
ditto "$(dirname "$BIN")/Sparkle.framework" "$APP/Contents/Frameworks/Sparkle.framework"
rm -rf "$APP/Contents/Frameworks/Sparkle.framework/Versions/B/XPCServices" \
       "$APP/Contents/Frameworks/Sparkle.framework/XPCServices"
install_name_tool -add_rpath @executable_path/../Frameworks "$APP/Contents/MacOS/VDL"
cp .build/artifacts/sparkle/Sparkle/LICENSE "$RES/Licenses/Sparkle-LICENSE.txt"

# --- yt-dlp and deno
[ -x build/tools/yt-dlp/yt-dlp_macos ] && [ -x build/tools/deno ] || ./scripts/fetch-tools.sh
ditto build/tools/yt-dlp "$RES/yt-dlp"
cp build/tools/deno "$HELPERS/deno"
cp build/tools/licenses/* "$RES/Licenses/"

# --- ffmpeg
FFMPEG_BIN="build/ffmpeg/bin"
FFMPEG_VERSION=""
if [ -x "$FFMPEG_BIN/ffmpeg" ] && [ -x "$FFMPEG_BIN/ffprobe" ]; then
    cp "$FFMPEG_BIN/ffmpeg" "$FFMPEG_BIN/ffprobe" "$HELPERS/"
    cp build/ffmpeg/licenses/* "$RES/Licenses/"
    FFMPEG_VERSION="$("$FFMPEG_BIN/ffmpeg" -version | head -1 | cut -d' ' -f3)"
elif [ "$RELEASE" = 1 ]; then
    echo "error: no bundled ffmpeg. Run scripts/build-ffmpeg.sh first." >&2
    exit 1
else
    echo "note: no bundled ffmpeg (run scripts/build-ffmpeg.sh); the app will fall back to Homebrew's."
fi

# What's bundled, for ToolLocator: an updated copy older than these is ignored.
sed "s/}$/, \"ffmpeg\": \"$FFMPEG_VERSION\"}/" build/tools/versions.json > "$RES/tool-versions.json"
cp LICENSE "$RES/Licenses/VDL-LICENSE.txt"
cat > "$RES/Licenses/README.txt" <<EOF
VDL $VERSION is MIT licensed (VDL-LICENSE.txt). It includes:

- yt-dlp, the Unlicense (yt-dlp-LICENSE.txt): its official macOS build,
  unchanged, which includes Python and the libraries listed in
  yt-dlp-THIRD_PARTY_LICENSES.txt. Among them are mutagen (GNU GPL v2 or
  later) and certifi (MPL 2.0); the file's other GPL and LGPL entries are for
  other platforms' builds. Their source, and yt-dlp's, is attached
  to each VDL release on GitHub (https://github.com/clembie/vdl/releases), and
  at https://github.com/yt-dlp/yt-dlp and https://pypi.org.
- deno, MIT (deno-LICENSE.md). https://deno.com
- Sparkle, for updating VDL: MIT, with the licences of the code it includes
  (Sparkle-LICENSE.txt). https://sparkle-project.org
- FFmpeg with dav1d and LAME, LGPL; see FFmpeg-README.txt for licences and
  source code.
EOF

# App icon, if there is one (assets/AppIcon.png, 1024x1024).
ICON_KEY=""
if [ -f assets/AppIcon.png ]; then
    ICONSET="build/AppIcon.iconset"
    rm -rf "$ICONSET"
    mkdir -p "$ICONSET"
    for size in 16 32 128 256 512; do
        sips -z $size $size assets/AppIcon.png --out "$ICONSET/icon_${size}x${size}.png" >/dev/null
        double=$((size * 2))
        sips -z $double $double assets/AppIcon.png --out "$ICONSET/icon_${size}x${size}@2x.png" >/dev/null
    done
    iconutil -c icns "$ICONSET" -o "$RES/AppIcon.icns"
    rm -rf "$ICONSET"
    ICON_KEY="<key>CFBundleIconFile</key><string>AppIcon</string>"
fi

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>VDL</string>
    <key>CFBundleDisplayName</key><string>VDL</string>
    <key>CFBundleIdentifier</key><string>local.vdl</string>
    <key>CFBundleExecutable</key><string>VDL</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>$VERSION</string>
    <key>CFBundleVersion</key><string>$BUILD_NUMBER</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>LSArchitecturePriority</key><array><string>arm64</string></array>
    <key>LSApplicationCategoryType</key><string>public.app-category.video</string>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSPrincipalClass</key><string>NSApplication</string>
    $ICON_KEY
    <key>SUFeedURL</key><string>$FEED_URL</string>
    <key>SUPublicEDKey</key><string>$SPARKLE_PUBLIC_KEY</string>
    <key>CFBundleDocumentTypes</key>
    <array>
        <dict>
            <key>CFBundleTypeName</key><string>Links file</string>
            <key>CFBundleTypeRole</key><string>Viewer</string>
            <key>LSHandlerRank</key><string>Alternate</string>
            <key>LSItemContentTypes</key>
            <array>
                <string>public.plain-text</string>
                <string>com.apple.web-internet-location</string>
            </array>
        </dict>
    </array>
</dict>
</plist>
PLIST

is_macho() { file -b "$1" | grep -q Mach-O; }

# Signs everything nested in the app, innermost first: yt-dlp's libraries,
# its Python.framework, its launcher, then ffmpeg and ffprobe, then Sparkle's
# helper tools and the framework itself. deno keeps Deno's signature.
# Arguments are passed to codesign.
sign_nested() {
    YT="$RES/yt-dlp"
    find "$YT/_internal" -type f ! -path '*/Python.framework/*' | while IFS= read -r f; do
        if is_macho "$f"; then codesign --force "$@" "$f"; fi
    done
    codesign --force "$@" "$YT/_internal/Python.framework"
    codesign --force "$@" "$YT/yt-dlp_macos"
    for tool in ffmpeg ffprobe; do
        [ -e "$HELPERS/$tool" ] && codesign --force "$@" "$HELPERS/$tool"
    done
    SPARKLE="$APP/Contents/Frameworks/Sparkle.framework"
    for code in "$SPARKLE/Versions/B/Autoupdate" "$SPARKLE/Versions/B/Updater.app" "$SPARKLE"; do
        codesign --force "$@" "$code"
    done
    return 0
}

if [ "$RELEASE" = 1 ]; then
    # Hardened runtime + secure timestamp are required for notarization.
    # No entitlements: neither VDL nor yt-dlp needs any (spike 1).
    echo "Signing…"
    sign_nested --options runtime --timestamp --sign "$IDENTITY"
    codesign --force --options runtime --timestamp --sign "$IDENTITY" "$APP"
    codesign --verify --strict --deep --verbose=2 "$APP"

    rm -f "$ZIP"
    ditto -c -k --keepParent "$APP" "$ZIP"
    echo "Submitting to Apple notary service (usually a few minutes)…"
    xcrun notarytool submit "$ZIP" --keychain-profile "$NOTARY_PROFILE" --wait
    xcrun stapler staple "$APP"

    # Re-zip so the download carries the stapled ticket (works offline on first launch).
    rm -f "$ZIP"
    ditto -c -k --keepParent "$APP" "$ZIP"
    spctl --assess --type execute --verbose=2 "$APP"
    echo "Built $ZIP (signed, notarized, stapled)"

    # Disk image: the app next to an Applications shortcut. The .dmg is signed and
    # notarized in its own right so it opens cleanly, even offline.
    STAGE="build/dmg"
    rm -rf "$STAGE" "$DMG"
    mkdir -p "$STAGE"
    ditto "$APP" "$STAGE/VDL.app"
    ln -s /Applications "$STAGE/Applications"
    hdiutil create -volname "VDL" -srcfolder "$STAGE" -fs APFS -format UDZO -ov "$DMG"
    rm -rf "$STAGE"
    codesign --force --timestamp --sign "$IDENTITY" "$DMG"
    echo "Submitting disk image to Apple notary service…"
    xcrun notarytool submit "$DMG" --keychain-profile "$NOTARY_PROFILE" --wait
    xcrun stapler staple "$DMG"
    spctl --assess --type open --context context:primary-signature --verbose=2 "$DMG"
    echo "Built $DMG (signed, notarized, stapled)"
else
    sign_nested --sign -
    codesign --force --sign - "$APP"
    echo "Built $APP"
fi

if [ "$INSTALL" = 1 ]; then
    rm -rf "/Applications/VDL.app"
    ditto "$APP" /Applications/VDL.app
    echo "Installed to /Applications/VDL.app"
fi
