.PHONY: install hooks test test-sh test-swift lint try app ffmpeg tools bundle release try-update try-sparkle icon

SHELL := /bin/bash
SANDBOX := sandbox

install: hooks
	./install.sh

# Use the repo's git hooks (.githooks/commit-msg strips AI attribution lines).
# Per clone, so install and test both set it.
hooks:
	@git config core.hooksPath .githooks

# Both suites. The Swift one includes parity tests that run bin/vdl too.
test: hooks test-sh test-swift

test-sh:
	./tests/run.sh

test-swift:
	swift test

lint:
	shellcheck bin/vdl install.sh tests/run.sh tests/stub/yt-dlp tests/stub/deno scripts/*.sh

# VDL.app with its tools inside (plans/distribution.md). ffmpeg is built from
# source once (several minutes); tools fetches the pinned yt-dlp and deno.
ffmpeg:
	./scripts/build-ffmpeg.sh

tools:
	./scripts/fetch-tools.sh

# assets/AppIcon.png (used by build-app.sh) from design/AppIcon.svg. Needs
# Homebrew's cairo and uv.
icon:
	DYLD_FALLBACK_LIBRARY_PATH=/opt/homebrew/lib uv run -q --with cairosvg python -I -c \
	  "import cairosvg; cairosvg.svg2png(url='design/AppIcon.svg', write_to='assets/AppIcon.png', output_width=1024, output_height=1024)"

# build/VDL.app, ad-hoc signed, for this Mac.
bundle:
	./scripts/build-app.sh

# Signed with Developer ID, notarized and stapled: build/VDL <version>.zip and .dmg.
release:
	./scripts/build-app.sh --release

# Watch VDL.app update itself with Sparkle, from a local feed on 127.0.0.1 and
# a throwaway signing key (scripts/try-sparkle.sh). Run make bundle first.
try-sparkle:
	./scripts/try-sparkle.sh

# Watch VDL.app update its tools for real, without touching the real copies:
# a copy of build/VDL.app that claims older yt-dlp and deno, run against
# sandbox/update-test. Use Check Now if the daily check has already run.
UPDATE_TEST := $(SANDBOX)/update-test
try-update:
	@test -d build/VDL.app || { echo "no build/VDL.app: run make bundle (or make release) first"; exit 1; }
	rm -rf $(UPDATE_TEST) && mkdir -p $(UPDATE_TEST)/support $(UPDATE_TEST)/logs
	ditto build/VDL.app $(UPDATE_TEST)/VDL.app
	echo '{"yt-dlp": "2026.10.26", "deno": "2.9.9", "ffmpeg": "9.0.2"}' > $(UPDATE_TEST)/VDL.app/Contents/Resources/tool-versions.json
	codesign --force --sign - $(UPDATE_TEST)/VDL.app
	VDL_SUPPORT_DIR="$(CURDIR)/$(UPDATE_TEST)/support" VDL_QUEUE_FILE="$(CURDIR)/$(UPDATE_TEST)/queue.json" \
	  VDL_LOG_DIR="$(CURDIR)/$(UPDATE_TEST)/logs" $(UPDATE_TEST)/VDL.app/Contents/MacOS/VDL

# The Mac app, built and run from the repo (real yt-dlp, real network). Each
# download's log goes to sandbox/logs, not ~/Library/Logs/VDL.
app:
	@mkdir -p $(SANDBOX)/logs
	VDL_LOG_DIR="$(CURDIR)/$(SANDBOX)/logs" swift run VDLApp

# Manual, real-network runs against sandbox/links.txt (gitignored). Downloads
# land in sandbox/downloads; the full output is saved to sandbox/logs.
# Pass extra vdl flags with ARGS, e.g.  make try ARGS="-e -q 1080"
try: $(SANDBOX)/links.txt
	@mkdir -p $(SANDBOX)/logs $(SANDBOX)/downloads
	@set -o pipefail; \
	log=$(SANDBOX)/logs/$$(date +%Y%m%d-%H%M%S).log; \
	echo "logging to $$log"; \
	{ echo "# vdl $(ARGS) -b $(SANDBOX)/links.txt  ($$(date))"; \
	  echo "# yt-dlp $$(yt-dlp --version 2>/dev/null || echo 'not found')"; } > "$$log"; \
	./bin/vdl -o $(SANDBOX)/downloads $(ARGS) -b $(SANDBOX)/links.txt 2>&1 | tee -a "$$log"

$(SANDBOX)/links.txt:
	@mkdir -p $(SANDBOX)
	@printf '%s\n' \
	  '# One URL per line. Lines starting with # are skipped;' \
	  '# "URL  # note" is a trailing comment. Run with: make try' \
	  '' \
	  '# https://www.youtube.com/watch?v=jNQXAC9IVRw' > $@
	@echo "created $@ -- add links, then run make try"
