# This clone builds only the isolated LockLab experiment.
export DEVELOPER_DIR := /Library/Developer/CommandLineTools
LAB := $(HOME)/Library/Developer/GYANLiveLockLab
APP := $(HOME)/Applications/GYAN Live LockLab.app

.PHONY: all build test run release install bundle provider diagnose
all: bundle
build:
	swift build -c release
LockLab/out/Dusk.mov: LockLab/scripts/Dusk.swift
	mkdir -p LockLab/out
	swift LockLab/scripts/Dusk.swift "$@.partial.mov"
	mv "$@.partial.mov" "$@"
provider: LockLab/out/Dusk.mov
	bash LockLab/scripts/build-wallpaper-extension.sh
bundle: build provider
	bash LockLab/scripts/package.sh
install release: bundle
run: bundle
	open "$(APP)"
test: LockLab/out/Dusk.mov
	swift test --scratch-path "$(LAB)/tests"
diagnose: LockLab/out/Dusk.mov
	bash LockLab/scripts/build-wallpaper-extension.sh --diagnostic-entry
	"$(LAB)/LockLabDiagnostics.bundle/Contents/MacOS/LockLabProvider" --runtime-probe
	"$(LAB)/LockLabDiagnostics.bundle/Contents/MacOS/LockLabProvider" --isolated-video-probe --demo
