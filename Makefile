.PHONY: install test test-sh test-swift lint try app

SHELL := /bin/bash
SANDBOX := sandbox

install:
	./install.sh

# Both suites. The Swift one includes parity tests that run bin/vdl too.
test: test-sh test-swift

test-sh:
	./tests/run.sh

test-swift:
	swift test

lint:
	shellcheck bin/vdl install.sh tests/run.sh tests/stub/yt-dlp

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
