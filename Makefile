SHELL := /bin/sh
SWIFT_FLAGS ?=
PREVIEW_DIR ?= .build
.PHONY: help build test lint install uninstall preview run
.NOTPARALLEL:

help:
	@echo 'make build | test | lint | preview | install | run | uninstall'

build:
	swift build $(SWIFT_FLAGS) -c release --product Clearance
	sh scripts/package.sh

test: build
	swift test $(SWIFT_FLAGS)
	python3 -I Tests/install.py
	python3 -I Tests/version.py

lint:
	sh -n scripts/install.sh
	sh -n scripts/package.sh
	sh -n scripts/release.sh
	sh -n scripts/notarize.sh
	@if command -v shellcheck >/dev/null; then shellcheck scripts/*.sh; fi
	@if command -v actionlint >/dev/null; then actionlint; fi
	plutil -lint Resources/Info.plist
	python3 -c 'import ast, pathlib; [ast.parse(p.read_text()) for p in map(pathlib.Path, ["scripts/install.py", "scripts/version.py", "Tests/install.py", "Tests/version.py", "Tests/security.py"])]'
	python3 -I Tests/security.py --self-test
	swift build $(SWIFT_FLAGS) -Xswiftc -warnings-as-errors
	git diff --check
	git diff --cached --check
	git diff --check "$$(git hash-object -t tree /dev/null)" HEAD

preview:
	swift build $(SWIFT_FLAGS) --product Clearance
	mkdir -p "$(PREVIEW_DIR)"
	.build/debug/Clearance --preview "$(PREVIEW_DIR)/panel"
	.build/debug/Clearance --preview-states "$(PREVIEW_DIR)/states"
	swiftc -warnings-as-errors -framework AppKit Tests/preview.swift -o .build/check-preview
	.build/check-preview "$(PREVIEW_DIR)"

install: build
	python3 scripts/install.py install

run: install
	open "$(HOME)/Applications/Clearance.app"

uninstall:
	python3 scripts/install.py uninstall
