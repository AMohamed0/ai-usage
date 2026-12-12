SHELL := /bin/sh
SWIFT_FLAGS ?=
.PHONY: help build test lint install uninstall preview run
.NOTPARALLEL:

help:
	@echo 'make build | test | lint | preview | install | run | uninstall'

build:
	swift build $(SWIFT_FLAGS) -c release --product AIUsage
	sh scripts/package.sh

test: build
	swift test $(SWIFT_FLAGS)
	python3 Tests/install.py
	python3 Tests/version.py

lint:
	sh -n scripts/package.sh
	sh -n scripts/release.sh
	sh -n scripts/notarize.sh
	@if command -v shellcheck >/dev/null; then shellcheck scripts/*.sh; fi
	@if command -v actionlint >/dev/null; then actionlint; fi
	plutil -lint Resources/Info.plist
	python3 -c 'import ast, pathlib; [ast.parse(p.read_text()) for p in map(pathlib.Path, ["scripts/install.py", "scripts/version.py", "Tests/install.py", "Tests/version.py"])]'
	swift build $(SWIFT_FLAGS) -Xswiftc -warnings-as-errors
	git diff --check
	git diff --cached --check
	git diff --check "$$(git hash-object -t tree /dev/null)" HEAD

preview:
	swift build $(SWIFT_FLAGS) --product AIUsage
	.build/debug/AIUsage --preview .build/panel
	.build/debug/AIUsage --preview-states .build/states

install: build
	python3 scripts/install.py install

run: install
	open "$(HOME)/Applications/AI Usage.app"

uninstall:
	python3 scripts/install.py uninstall
