.PHONY: install test lint

install:
	./install.sh

test:
	./tests/run.sh

lint:
	shellcheck bin/vdl install.sh tests/run.sh tests/stub/yt-dlp
