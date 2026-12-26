#!/bin/sh
# Tries a Sparkle update of VDL end to end, without GitHub (make try-sparkle).
#
# Takes build/VDL.app (make bundle) twice: an "installed" copy, and an update
# that claims a higher version. The update is zipped and signed with a
# throwaway key (sandbox/sparkle-test/test-key.*, never the real "vdl" key), a
# local appcast points at it, and a web server on 127.0.0.1 serves both. Then
# the installed copy runs with VDL_FEED_URL pointing at that appcast; choose
# VDL > Check for Updates…
#
# Both copies get their own bundle ID (local.vdl.sparkle-test), so Sparkle's
# settings stay apart from the real app's, the test key as their public key,
# and permission to load http://127.0.0.1 (NSAllowsLocalNetworking).
# VDL_SPARKLE_AUTO=1 tries it without clicking: Sparkle checks at launch,
# downloads the update in the background and installs it when VDL quits.
# After installing, Sparkle relaunches the update without this script's
# environment: it then uses the real queue, so quit it once you've looked.
set -eu
cd "$(dirname "$0")/.."

SRC="build/VDL.app"
DIR="sandbox/sparkle-test"
PORT="${VDL_SPARKLE_PORT:-8765}"
BUNDLE_ID="local.vdl.sparkle-test"
SPARKLE_BIN=".build/artifacts/sparkle/Sparkle/bin"
PLISTBUDDY=/usr/libexec/PlistBuddy

if [ ! -d "$SRC/Contents/Frameworks/Sparkle.framework" ]; then
    echo "error: no Sparkle in $SRC; run make bundle first." >&2
    exit 1
fi
rm -rf "$DIR/VDL.app" "$DIR/new" "$DIR/feed"
mkdir -p "$DIR/new" "$DIR/feed" "$DIR/support" "$DIR/logs"

# A throwaway Ed25519 key in Sparkle's format: base64 of the 32-byte seed, and
# of the public key.
KEY="$DIR/test-key"
if [ ! -f "$KEY.private" ]; then
    uv run -q --with cryptography python -I -c '
import base64, sys
from cryptography.hazmat.primitives import serialization as s
from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey
k = Ed25519PrivateKey.generate()
raw = (s.Encoding.Raw, s.PublicFormat.Raw)
seed = k.private_bytes(s.Encoding.Raw, s.PrivateFormat.Raw, s.NoEncryption())
open(sys.argv[1] + ".private", "w").write(base64.b64encode(seed).decode())
open(sys.argv[1] + ".public", "w").write(base64.b64encode(k.public_key().public_bytes(*raw)).decode())
' "$KEY"
fi

VERSION="$($PLISTBUDDY -c 'Print CFBundleShortVersionString' "$SRC/Contents/Info.plist")"
BUILD="$($PLISTBUDDY -c 'Print CFBundleVersion' "$SRC/Contents/Info.plist")"
NEW_VERSION="$VERSION-update-test"
NEW_BUILD=$((BUILD + 1))

# prepare <app> <version> <build>
prepare() {
    ditto "$SRC" "$1"
    plist="$1/Contents/Info.plist"
    $PLISTBUDDY -c "Set CFBundleIdentifier $BUNDLE_ID" \
        -c "Set CFBundleShortVersionString $2" \
        -c "Set CFBundleVersion $3" \
        -c "Set SUPublicEDKey $(cat "$KEY.public")" \
        -c "Add NSAppTransportSecurity dict" \
        -c "Add NSAppTransportSecurity:NSAllowsLocalNetworking bool true" "$plist"
    codesign --force --sign - "$1" 2>/dev/null
}
prepare "$DIR/VDL.app" "$VERSION" "$BUILD"
prepare "$DIR/new/VDL.app" "$NEW_VERSION" "$NEW_BUILD"

ZIP="$DIR/feed/VDL-update.zip"
ditto -c -k --keepParent "$DIR/new/VDL.app" "$ZIP"
SIGNATURE="$("$SPARKLE_BIN/sign_update" --ed-key-file "$KEY.private" "$ZIP")"
cat > "$DIR/feed/appcast.xml" <<EOF
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>VDL (update test)</title>
    <item>
      <title>Version $NEW_VERSION</title>
      <pubDate>$(LC_ALL=C date -u '+%a, %d %b %Y %H:%M:%S +0000')</pubDate>
      <sparkle:version>$NEW_BUILD</sparkle:version>
      <sparkle:shortVersionString>$NEW_VERSION</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>14.0</sparkle:minimumSystemVersion>
      <description><![CDATA[<p>A test update made by <code>make try-sparkle</code>.</p>]]></description>
      <enclosure url="http://127.0.0.1:$PORT/VDL-update.zip" $SIGNATURE type="application/octet-stream"/>
    </item>
  </channel>
</rss>
EOF

# Fresh Sparkle state for the test copy, and no tool updates: the relaunched
# copy would otherwise write them into the real Application Support folder.
defaults delete "$BUNDLE_ID" >/dev/null 2>&1 || true
defaults write "$BUNDLE_ID" toolsAutoUpdate -bool false
if [ "${VDL_SPARKLE_AUTO:-0}" = 1 ]; then
    defaults write "$BUNDLE_ID" SUHasLaunchedBefore -bool true
    defaults write "$BUNDLE_ID" SUEnableAutomaticChecks -bool true
    defaults write "$BUNDLE_ID" SUAutomaticallyUpdate -bool true
    defaults write "$BUNDLE_ID" SULastCheckTime -date "2020-01-01 00:00:00 +0000"
fi

python3 -m http.server "$PORT" --bind 127.0.0.1 --directory "$DIR/feed" > "$DIR/logs/feed-server.log" 2>&1 &
SERVER=$!
trap 'kill $SERVER 2>/dev/null || true' EXIT INT TERM

echo "Running VDL $VERSION ($BUILD) from $DIR. Choose VDL > Check for Updates…;"
echo "it should offer $NEW_VERSION ($NEW_BUILD). Feed requests: $DIR/logs/feed-server.log"
VDL_FEED_URL="http://127.0.0.1:$PORT/appcast.xml" \
VDL_SUPPORT_DIR="$PWD/$DIR/support" \
VDL_QUEUE_FILE="$PWD/$DIR/queue.json" \
VDL_LOG_DIR="$PWD/$DIR/logs" \
    "$DIR/VDL.app/Contents/MacOS/VDL"
