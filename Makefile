.PHONY: help build test app cli icon bench clean

help:
	@echo "VideoCompactor Makefile targets:"
	@echo "  make build   - Build debug GUI app, CLI, and core library"
	@echo "  make test    - Run unit and real-video integration tests"
	@echo "  make app     - Build release VideoCompactor.app and CLI in dist/"
	@echo "  make cli     - Build release video-compactor CLI binary"
	@echo "  make icon    - Regenerate docs/assets/icon.png (512x512)"
	@echo "  make bench   - Run reproducible 1080p benchmark across all 3 profiles"
	@echo "  make clean   - Remove .build and dist directories"

build:
	swift build

test:
	swift test

app:
	./scripts/build_app.sh

cli:
	swift build -c release --product video-compactor

icon:
	swift scripts/generate_icon.swift /tmp/VideoCompactorTemp.icns --png docs/assets/icon.png
	rm -f /tmp/VideoCompactorTemp.icns

bench: app
	./scripts/benchmark.sh

clean:
	rm -rf .build dist
