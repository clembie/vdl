#!/usr/bin/env bash
# install.sh — install vdl's dependencies (yt-dlp, ffmpeg, optional curl_cffi)
# and put bin/vdl on your PATH. Works on macOS and Linux.
#
#   ./install.sh                 # everything, links vdl into ~/.local/bin
#   ./install.sh --no-vimeo      # skip curl_cffi (only needed for Vimeo)
#   ./install.sh --prefix=/usr/local/bin
#   ./install.sh --reinstall     # reinstall yt-dlp even if present
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PREFIX="${PREFIX:-$HOME/.local/bin}"
WITH_VIMEO=1
REINSTALL=0
# yt-dlp rejects curl_cffi 0.16+ ("Only curl_cffi versions ... through 0.15.x").
CURL_CFFI='curl_cffi>=0.15,<0.16'

for a in "$@"; do
  case "$a" in
    --no-vimeo)  WITH_VIMEO=0 ;;
    --reinstall) REINSTALL=1 ;;
    --prefix=*)  PREFIX="${a#*=}" ;;
    -h|--help)   sed -n '2,9p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "install.sh: unknown option $a" >&2; exit 2 ;;
  esac
done

need() { command -v "$1" >/dev/null 2>&1; }
say()  { printf '\033[1m==>\033[0m %s\n' "$*"; }

# --- ffmpeg -----------------------------------------------------------------
if need ffmpeg; then
  say "ffmpeg found"
elif need brew; then
  say "installing ffmpeg (brew)"; brew install ffmpeg
elif need apt-get; then
  say "installing ffmpeg (apt)"; sudo apt-get install -y ffmpeg
elif need dnf; then
  say "installing ffmpeg (dnf)"; sudo dnf install -y ffmpeg
else
  echo "install.sh: please install ffmpeg yourself, then re-run" >&2; exit 1
fi

# --- yt-dlp (+ curl_cffi for Vimeo impersonation) ---------------------------
# Preference: uv > pipx > brew. uv/pipx give yt-dlp its own venv, so curl_cffi
# can be pinned without digging through Homebrew's Cellar.
if need yt-dlp && [[ $REINSTALL -eq 0 ]]; then
  say "yt-dlp found ($(yt-dlp --version)) — use --reinstall to replace it"
elif need uv; then
  say "installing yt-dlp (uv tool)"
  if [[ $WITH_VIMEO -eq 1 ]]; then
    uv tool install --force yt-dlp --with "$CURL_CFFI"
  else
    uv tool install --force yt-dlp
  fi
elif need pipx; then
  say "installing yt-dlp (pipx)"
  pipx install --force yt-dlp
  [[ $WITH_VIMEO -eq 1 ]] && pipx inject yt-dlp "$CURL_CFFI"
elif need brew; then
  say "installing yt-dlp (brew)"
  brew install yt-dlp
  [[ $WITH_VIMEO -eq 1 ]] && "$(brew --prefix yt-dlp)/libexec/bin/python" -m pip install "$CURL_CFFI"
else
  echo "install.sh: need one of uv, pipx or brew to install yt-dlp" >&2; exit 1
fi

# --- link vdl onto PATH -----------------------------------------------------
mkdir -p "$PREFIX"
chmod +x "$HERE/bin/vdl"
ln -sf "$HERE/bin/vdl" "$PREFIX/vdl"
say "linked $PREFIX/vdl -> $HERE/bin/vdl"
case ":$PATH:" in
  *":$PREFIX:"*) ;;
  *) echo "    note: $PREFIX is not on your PATH; add it to your shell profile." ;;
esac

# --- verify -----------------------------------------------------------------
say "versions"
echo "    yt-dlp $(yt-dlp --version 2>/dev/null || echo MISSING)"
echo "    $(ffmpeg -version 2>/dev/null | head -1 || echo 'ffmpeg MISSING')"
if [[ $WITH_VIMEO -eq 1 ]]; then
  # Captured first: under pipefail, grep -q exiting early can SIGPIPE yt-dlp
  # and fail the check even when it matched.
  targets="$(yt-dlp --list-impersonate-targets 2>/dev/null || true)"
  if grep -qi 'chrome' <<<"$targets" && ! grep -qi 'unavailable' <<<"$targets"; then
    echo "    impersonation: ok (Vimeo will work with -c BROWSER or -w PASSWORD)"
  else
    echo "    impersonation: unavailable — Vimeo downloads may fail. See README."
  fi
fi
