#!/usr/bin/env bash
# Offline tests for bin/vdl. A stub yt-dlp records the arguments vdl builds,
# so these check flag composition and retry logic without touching the network.
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
VDL="$ROOT/bin/vdl"
pass=0; fail=0

setup() {
  T="$(mktemp -d)"
  export STUB_LOG="$T/calls.log" VDL_OUT="$T/out" STUB_FAIL=0
  export PATH="$ROOT/tests/stub:$PATH"
}
calls() { grep -c '^----$' "$STUB_LOG" 2>/dev/null || echo 0; }
ok()    { pass=$((pass+1)); printf '  ok    %s\n' "$1"; }
bad()   { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; [[ -f "${STUB_LOG:-}" ]] && sed 's/^/        /' "$STUB_LOG"; }
has()   { grep -qxF -- "$1" "$STUB_LOG"; }
check() { local name="$1"; shift; if "$@"; then ok "$name"; else bad "$name"; fi; }

YT="https://www.youtube.com/watch?v=abc123"
VM="https://vimeo.com/987654321"

echo "vdl tests"

setup; "$VDL" "$YT" >/dev/null 2>&1
check "default video format is bv*+ba/b"      has 'bv*+ba/b'
check "default merges to mp4"                 has 'mp4'
check "first YouTube client is default,mweb"  has 'youtube:player_client=default,mweb'

setup; "$VDL" -e -q 1080 "$YT" >/dev/null 2>&1
check "-e -q 1080 composes h264 + height cap" \
  has 'bv*[vcodec^=avc1][height<=1080]+ba[acodec^=mp4a]/bv*[vcodec^=avc1][height<=1080]+ba/b[vcodec^=avc1][height<=1080]/bv*[height<=1080]+ba/b[height<=1080]'

setup; STUB_FAIL=2 "$VDL" "$YT" >/dev/null 2>&1; rc=$?
check "YouTube 403 retries until a client works" [ "$rc" -eq 0 -a "$(calls)" -eq 3 ]
check "third attempt uses tv_simply"            has 'youtube:player_client=tv_simply'

setup; STUB_FAIL=99 "$VDL" "$YT" >/dev/null 2>&1; rc=$?
check "all five clients failing exits 1"        [ "$rc" -eq 1 -a "$(calls)" -eq 5 ]

setup; "$VDL" "$VM" >/dev/null 2>&1
check "non-YouTube: one call, no client args"   [ "$(calls)" -eq 1 ]
check "non-YouTube: no extractor-args"          bash -c "! grep -qx -- --extractor-args '$STUB_LOG'"

setup; "$VDL" -w secret "$VM" >/dev/null 2>&1
check "-w rewrites Vimeo to player endpoint"    has 'https://player.vimeo.com/video/987654321'
check "-w passes the password"                  has 'secret'

setup; "$VDL" -t "$YT" >/dev/null 2>&1
check "-t requests only en,en-orig subtitles"   has 'en,en-orig'
check "-t skips the media download"             has '--skip-download'

setup; "$VDL" -a "$YT" >/dev/null 2>&1
check "-a extracts mp3"                         has 'mp3'

setup; "$VDL" -c chrome "$YT" >/dev/null 2>&1
check "-c passes browser cookies"               has '--cookies-from-browser'

setup; "$VDL" -o "$T/elsewhere" "$YT" >/dev/null 2>&1
check "-o sets the output directory"            grep -q -- "$T/elsewhere/" "$STUB_LOG"

setup; "$VDL" --bogus "$YT" >/dev/null 2>&1; rc=$?
check "unknown option exits 2"                  [ "$rc" -eq 2 ]

setup; "$VDL" >/dev/null 2>&1; rc=$?
check "no URL exits 2"                          [ "$rc" -eq 2 ]

echo
echo "$pass passed, $fail failed"
[[ $fail -eq 0 ]]
