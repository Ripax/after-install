SHELL := /bin/bash
.SHELLFLAGS := -eu -o pipefail -c
.DEFAULT_GOAL := all

REPO_DIR := $(abspath $(dir $(lastword $(MAKEFILE_LIST))))
HOME_DIR ?= $(HOME)
DEPENDENCIES = curl git gnome-shell-extension-manager conky-all kitty xbindkeys pcoip-client
DRY_RUN ?= 0

.PHONY: all install install_files install_dependencies dry-run help

all: install_files

install: install_files

install_files:
	@set -euo pipefail; \
	dry_run="$(DRY_RUN)"; \
	if [[ "$$dry_run" != 0 && "$$dry_run" != 1 ]]; then \
		echo "DRY_RUN must be 0 or 1" >&2; exit 2; \
	fi; \
	ensure_directory() { \
		if [[ "$$dry_run" == 1 ]]; then \
			if [[ -d "$$1" ]]; then echo "Would keep directory $$1"; \
			else echo "Would create directory $$1"; fi; \
		else \
			mkdir -p "$$1"; \
		fi; \
	}; \
	install_file() { \
		source="$$1"; destination="$$2"; \
		if [[ ! -f "$$source" ]]; then \
			echo "Missing source file: $$source" >&2; return 1; \
		fi; \
		ensure_directory "$$(dirname "$$destination")"; \
		if [[ -e "$$destination" || -L "$$destination" ]]; then \
			backup="$${destination}.backup.$$(date +%Y%m%d-%H%M%S)"; \
			while [[ -e "$$backup" || -L "$$backup" ]]; do backup="$${backup}.1"; done; \
			if [[ "$$dry_run" == 1 ]]; then \
				echo "Would back up $$destination to $$backup"; \
			else \
				mv -- "$$destination" "$$backup"; \
				echo "Backed up $$destination to $$backup"; \
			fi; \
		fi; \
		if [[ "$$dry_run" == 1 ]]; then \
			echo "Would install $$source -> $$destination"; \
		else \
			cp -a -- "$$source" "$$destination"; \
			echo "Installed $$destination"; \
		fi; \
	}; \
	install_tree() { \
		source_dir="$$1"; destination_dir="$$2"; \
		ensure_directory "$$destination_dir"; \
		while IFS= read -r -d '' source; do \
			relative="$${source#"$$source_dir"/}"; \
			install_file "$$source" "$$destination_dir/$$relative"; \
		done < <(find "$$source_dir" -type f -print0); \
	}; \
	ensure_directory "$(HOME_DIR)/MyWorks/bash"; \
	ensure_directory "$(HOME_DIR)/tools/bin"; \
	ensure_directory "$(HOME_DIR)/tools/ohmyposh/themes"; \
	ensure_directory "$(HOME_DIR)/software"; \
	ensure_directory "$(HOME_DIR)/.config"; \
	ensure_directory "$(HOME_DIR)/MyWorks/python"; \
	install_tree "$(REPO_DIR)/.config" "$(HOME_DIR)/.config"; \
	install_tree "$(REPO_DIR)/tools/bash" "$(HOME_DIR)/MyWorks/bash"; \
	if [[ -d "$(REPO_DIR)/MyWorks/bash" ]]; then install_tree "$(REPO_DIR)/MyWorks/bash" "$(HOME_DIR)/MyWorks/bash"; fi; \
	if [[ -d "$(REPO_DIR)/tools/python" ]]; then \
		install_tree "$(REPO_DIR)/tools/python" "$(HOME_DIR)/MyWorks/python"; \
	fi; \
	if [[ -d "$(REPO_DIR)/MyWorks/python" ]]; then \
		install_tree "$(REPO_DIR)/MyWorks/python" "$(HOME_DIR)/MyWorks/python"; \
	fi; \
	install_file "$(REPO_DIR)/tools/ohmyposh/oh-my-posh" "$(HOME_DIR)/tools/bin/oh-my-posh"; \
	install_file "$(REPO_DIR)/tools/ohmyposh/themes/htmldigger.json" "$(HOME_DIR)/tools/ohmyposh/themes/htmldigger.json"; \
	install_file "$(REPO_DIR)/.bashrc" "$(HOME_DIR)/.bashrc"; \
	install_file "$(REPO_DIR)/.bashrc.local" "$(HOME_DIR)/.bashrc.local"; \
	install_file "$(REPO_DIR)/.bash_profile" "$(HOME_DIR)/.bash_profile"; \
	install_file "$(REPO_DIR)/.bash_logout" "$(HOME_DIR)/.bash_logout"; \
	install_file "$(REPO_DIR)/.gtkrc-2.0" "$(HOME_DIR)/.gtkrc-2.0"; \
	install_file "$(REPO_DIR)/.gitconfig" "$(HOME_DIR)/.gitconfig"

# Package installation is intentionally opt-in; `make` only deploys files.
dry-run:
	@$(MAKE) --no-print-directory DRY_RUN=1 install_files

install_dependencies:
	@set -euo pipefail; \
	dry_run="$(DRY_RUN)"; \
	if [[ "$$dry_run" != 0 && "$$dry_run" != 1 ]]; then echo "DRY_RUN must be 0 or 1" >&2; exit 2; fi; \
	for dep in $(DEPENDENCIES); do \
		if ! dpkg-query -W -f='$${Status}' "$$dep" 2>/dev/null | grep -q 'install ok installed'; then \
			if [[ "$$dry_run" == 1 ]]; then echo "Would run: sudo apt install -y $$dep"; \
			else sudo apt install -y "$$dep"; fi; \
		else \
			echo "$$dep is already installed."; \
		fi; \
	done

help:
	@echo "make                 Install Bash, desktop dotfiles, and Oh My Posh files"
	@echo "make install         Same as make"
	@echo "make dry-run         Preview directory, backup, and file install actions"
	@echo "make DRY_RUN=1      Same preview mode for any supported target"
	@echo "make install_dependencies  Install the optional Debian/Ubuntu packages"
	@echo "make DRY_RUN=1 install_dependencies  Preview package install commands"
	@echo "make help            Show this help"
