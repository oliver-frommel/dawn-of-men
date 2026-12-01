SHELL := /bin/sh

GODOT ?= $(shell \
	if [ -n "$$GODOT_BIN" ]; then echo "$$GODOT_BIN"; \
	elif command -v godot4 >/dev/null 2>&1; then command -v godot4; \
	elif command -v godot >/dev/null 2>&1; then command -v godot; \
	elif [ -x /Applications/Godot.app/Contents/MacOS/Godot ]; then echo /Applications/Godot.app/Contents/MacOS/Godot; \
	elif [ -x "$$HOME/Applications/Godot.app/Contents/MacOS/Godot" ]; then echo "$$HOME/Applications/Godot.app/Contents/MacOS/Godot"; \
	else echo godot; fi)

UNAME_S := $(shell uname -s)
ifeq ($(UNAME_S),Darwin)
	TEMPLATES_BASE := $(HOME)/Library/Application Support/Godot/export_templates
else
	XDG_DATA_HOME ?= $(HOME)/.local/share
	TEMPLATES_BASE := $(XDG_DATA_HOME)/godot/export_templates
endif

WEB_PRESET := Web
WEB_DIR := build/web
WEB_OUT := $(WEB_DIR)/index.html

.PHONY: help run test web web-debug web-templates serve-web clean

help:
	@printf '%s\n' \
		'Targets:' \
		'  make run            Run the game natively with Godot 4' \
		'  make test           Run headless navigation and gameplay tests' \
		'  make web-templates  Download & install Godot Web export templates' \
		'  make web            Export release Web build to $(WEB_OUT)' \
		'  make web-debug      Export debug Web build to $(WEB_OUT)' \
		'  make serve-web      Build (if needed) and serve $(WEB_DIR) with COOP/COEP headers' \
		'  make clean          Remove build/ directory'

run:
	./run

test:
	"$(GODOT)" --headless --path . --script tests/navigation.gd
	"$(GODOT)" --headless --path . --script tests/gameplay.gd

web-templates:
	@set -eu; \
	ver_full="$$("$(GODOT)" --version | sed 's/\.official.*//')"; \
	ver_tag="$$(printf '%s' "$$ver_full" | sed 's/\.\([^.]*\)$$/-\1/')"; \
	dest="$(TEMPLATES_BASE)/$$ver_full"; \
	if [ -f "$$dest/web_release.zip" ]; then \
		echo "Export templates already installed at $$dest"; \
		exit 0; \
	fi; \
	archive="Godot_v$${ver_tag}_export_templates.tpz"; \
	url="https://github.com/godotengine/godot-builds/releases/download/$${ver_tag}/$${archive}"; \
	tmp="$$(mktemp -d)"; \
	trap 'rm -rf "$$tmp"' EXIT; \
	echo "Downloading $$url ..."; \
	curl --fail --location --retry 2 "$$url" -o "$$tmp/templates.tpz"; \
	unzip -q "$$tmp/templates.tpz" -d "$$tmp/unzipped"; \
	mkdir -p "$$dest"; \
	cp -R "$$tmp/unzipped/templates/." "$$dest/"; \
	echo "Installed export templates to $$dest"

web:
	@set -eu; \
	ver_full="$$("$(GODOT)" --version | sed 's/\.official.*//')"; \
	dest="$(TEMPLATES_BASE)/$$ver_full"; \
	if [ ! -f "$$dest/web_release.zip" ]; then \
		echo "Missing Godot export templates for $$ver_full in $$dest" >&2; \
		echo "Run 'make web-templates' first (or install them in the Godot Editor)." >&2; \
		exit 1; \
	fi; \
	mkdir -p "$(WEB_DIR)"; \
	"$(GODOT)" --headless --path . --export-release "$(WEB_PRESET)" "$(WEB_OUT)"

web-debug:
	@set -eu; \
	ver_full="$$("$(GODOT)" --version | sed 's/\.official.*//')"; \
	dest="$(TEMPLATES_BASE)/$$ver_full"; \
	if [ ! -f "$$dest/web_debug.zip" ]; then \
		echo "Missing Godot export templates for $$ver_full in $$dest" >&2; \
		echo "Run 'make web-templates' first (or install them in the Godot Editor)." >&2; \
		exit 1; \
	fi; \
	mkdir -p "$(WEB_DIR)"; \
	"$(GODOT)" --headless --path . --export-debug "$(WEB_PRESET)" "$(WEB_OUT)"

serve-web:
	@if [ ! -f "$(WEB_OUT)" ]; then $(MAKE) web; fi
	./run-web.command

clean:
	rm -rf build
