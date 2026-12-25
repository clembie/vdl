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

setup; STUB_FAIL=99 STUB_ERR="ERROR: [youtube] abc123: Video unavailable" "$VDL" "$YT" >/dev/null 2>&1; rc=$?
check "non-403 error is not retried"            [ "$rc" -eq 1 -a "$(calls)" -eq 1 ]

setup; STUB_FAIL=1 STUB_ERR="ERROR: [youtube] abc123: Requested format is not available" "$VDL" -e "$YT" >/dev/null 2>&1; rc=$?
check "missing format tries the next client"    [ "$rc" -eq 0 -a "$(calls)" -eq 2 ]

setup; STUB_FAIL=1 "$VDL" "$YT" 2>"$T/stderr" >/dev/null
check "yt-dlp's error is still shown"           grep -q "HTTP Error 403" "$T/stderr"

AGE="ERROR: [youtube] abc123: Sign in to confirm your age. Use --cookies-from-browser or --cookies for the authentication."
setup; STUB_FAIL=1 STUB_ERR="$AGE" "$VDL" "$YT" "https://vimeo.com/2" >/dev/null 2>"$T/stderr"; rc=$?
check "age gate is not retried"                 [ "$rc" -eq 1 -a "$(calls)" -eq 2 ]
check "  ...says it needs a login"              grep -q "needs a login.*retry with -c BROWSER" "$T/stderr"
check "  ...and is flagged in the summary"      grep -qF "$YT  # needs login" "$T/stderr"

setup; STUB_FAIL=1 STUB_ERR="$AGE" "$VDL" -c brave "$YT" >/dev/null 2>"$T/stderr"
check "age gate with -c asks if browser is signed in" grep -q "even with cookies from brave" "$T/stderr"

setup; "$VDL" -t "$YT" >/dev/null 2>&1
check "-t requests only en,en-orig subtitles"   has 'en,en-orig'
check "-t skips the media download"             has '--skip-download'

setup; mkdir -p "$VDL_OUT"; printf '1\n00:00:00,000 --> 00:00:01,000\nold\n' > "$VDL_OUT/old.srt"
STUB_SUBS=1 "$VDL" -t "$YT" >/dev/null 2>&1; rc=$?
check "-t writes .srt and .txt into the out dir" [ "$rc" -eq 0 -a -f "$VDL_OUT/Title [id1].en.srt" -a -f "$VDL_OUT/Title [id1].en.txt" ]
check "-t transcript is cleaned and deduped"    [ "$(cat "$VDL_OUT/Title [id1].en.txt")" = "hello world" ]
check "-t leaves earlier subtitle files alone"  [ ! -e "$VDL_OUT/old.txt" ]
check "-t removes its staging dir"              [ -z "$(find "$VDL_OUT" -name '.vdl-tmp.*')" ]

setup; STUB_SUBS=1 STUB_FAIL=1 STUB_ERR="ERROR: gone" "$VDL" -t "$VM" "https://vimeo.com/2" >/dev/null 2>&1
check "-t batch converts only URLs that worked" [ ! -e "$VDL_OUT/Title [id1].en.txt" -a -f "$VDL_OUT/Title [id2].en.txt" ]

setup; "$VDL" "$YT" >/dev/null 2>&1
check "video embeds subs without keeping a file" bash -c "! grep -qx -- --write-subs '$STUB_LOG'"

setup; "$VDL" -s "$YT" >/dev/null 2>&1
check "-s keeps the subtitles as .srt"         [ "$(grep -A2 -x -- --write-subs "$STUB_LOG" | tr '\n' ' ')" = "--write-subs --convert-subs srt " ]
check "-s still embeds them"                    has '--embed-subs'

setup; "$VDL" -a -s "$YT" >/dev/null 2>&1
check "-s has no effect with -a"                bash -c "! grep -qx -- --write-subs '$STUB_LOG'"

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

# Batch files. Built with printf so the CRLF line and the missing final
# newline are really in the file.
setup
printf '%s\n' \
  '# a header comment' \
  '' \
  'https://vimeo.com/111' \
  '   # indented comment' \
  '#https://vimeo.com/222' \
  '  https://vimeo.com/333   # trailing comment' \
  'https://vimeo.com/444#t=30s' > "$T/list.txt"
printf 'https://vimeo.com/555\r\n\t\nhttps://vimeo.com/666' >> "$T/list.txt"
"$VDL" -b "$T/list.txt" >/dev/null 2>&1; rc=$?
check "-b downloads each listed URL"            [ "$rc" -eq 0 -a "$(calls)" -eq 5 ]
check "-b skips commented-out URLs"             bash -c "! grep -q 222 '$STUB_LOG'"
check "-b strips trailing comments and spaces"  has 'https://vimeo.com/333'
check "-b keeps # inside a URL fragment"        has 'https://vimeo.com/444#t=30s'
check "-b strips CRLF line endings"             has 'https://vimeo.com/555'
check "-b reads a last line with no newline"    has 'https://vimeo.com/666'

setup; printf '%s\n' "$VM" | "$VDL" -b - "https://vimeo.com/999" >/dev/null 2>&1
check "-b - reads stdin, mixes with args"       [ "$(calls)" -eq 2 ]
check "  ...batch URLs come first"              bash -c "head -n \$(grep -n -m1 '^----$' '$STUB_LOG' | cut -d: -f1) '$STUB_LOG' | grep -qxF '$VM'"

setup; printf '%s\n' "$VM" > "$T/a.txt"; printf '%s\n' "https://vimeo.com/2" > "$T/b.txt"
"$VDL" -b "$T/a.txt" --batch "$T/b.txt" >/dev/null 2>&1
check "-b is repeatable"                        [ "$(calls)" -eq 2 ]

setup; printf '# nothing\n\n' > "$T/empty.txt"; "$VDL" -b "$T/empty.txt" >/dev/null 2>"$T/stderr"; rc=$?
check "-b with no URLs exits 2"                 [ "$rc" -eq 2 -a "$(calls)" -eq 0 ]
check "  ...and says so instead of usage"       grep -q "no URLs in batch file" "$T/stderr"

setup; "$VDL" -b "$T/missing.txt" >/dev/null 2>&1; rc=$?
check "-b with a missing file exits 2"          [ "$rc" -eq 2 -a "$(calls)" -eq 0 ]

setup; printf '%s\n' "$VM" > "$T/list.txt"; "$VDL" -w secret -b "$T/list.txt" >/dev/null 2>&1
check "-w rewrites Vimeo URLs from a batch"     has 'https://player.vimeo.com/video/987654321'
check "  ...and still marks the original line"  grep -q "^# done .*: $VM\$" "$T/list.txt"

# Finished URLs are commented out in the batch file; failures stay live.
D="# done $(date +%Y-%m-%d): "
setup; printf '%s\n' '# keep me' "https://vimeo.com/1" "  https://vimeo.com/2  # note" "https://vimeo.com/3" > "$T/list.txt"
chmod 640 "$T/list.txt"
STUB_FAIL=1 STUB_ERR="ERROR: gone" "$VDL" -b "$T/list.txt" >/dev/null 2>&1
printf '%s\n' '# keep me' "https://vimeo.com/1" "$D  https://vimeo.com/2  # note" "${D}https://vimeo.com/3" > "$T/want.txt"
check "-b comments out finished URLs only"      cmp -s "$T/list.txt" "$T/want.txt"
# shellcheck disable=SC2012  # ls, not stat: stat's flags differ on BSD and GNU
check "  ...keeping the file's permissions"     [ "$(ls -l "$T/list.txt" | cut -c1-10)" = "-rw-r-----" ]
: > "$STUB_LOG"; rm -f "$STUB_LOG.count"
"$VDL" -b "$T/list.txt" >/dev/null 2>&1
check "  ...so a re-run retries only what's left" [ "$(calls)" -eq 1 ]
check "  ...which is the one that failed"       has "https://vimeo.com/1"

setup; printf '%s\n' "$VM" > "$T/list.txt"; cp "$T/list.txt" "$T/want.txt"
"$VDL" --no-mark -b "$T/list.txt" >/dev/null 2>&1
check "--no-mark leaves the batch file alone"   cmp -s "$T/list.txt" "$T/want.txt"

setup; printf '%s\n' "$VM" | "$VDL" -b - >/dev/null 2>&1; rc=$?
check "-b - (stdin) has nothing to mark"        [ "$rc" -eq 0 ]

# One yt-dlp call per URL, so retries and failures stay per URL.
setup; STUB_FAIL=2 "$VDL" "$YT" "https://youtu.be/def456" >/dev/null 2>&1; rc=$?
check "batch retries only the failing URL"      [ "$rc" -eq 0 -a "$(calls)" -eq 4 ]
check "  ...each call gets a single URL"        [ "$(grep -c '^https://' "$STUB_LOG")" -eq 4 ]

setup; STUB_FAIL=1 "$VDL" "$VM" "https://vimeo.com/2" >"$T/stdout" 2>"$T/stderr"; rc=$?
check "a failed URL doesn't stop the batch"     [ "$rc" -eq 1 -a "$(calls)" -eq 2 ]
check "  ...and is listed in the summary"       grep -q "1 of 2 downloads failed" "$T/stderr"
check "  ...with progress headers"              grep -qF "[2/2] https://vimeo.com/2" "$T/stdout"

echo
echo "$pass passed, $fail failed"
[[ $fail -eq 0 ]]
