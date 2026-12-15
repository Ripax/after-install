SHELL := /bin/bash
.SHELLFLAGS := -eu -o pipefail -c
.DEFAULT_GOAL := all

REPO_DIR := $(abspath $(dir $(lastword $(MAKEFILE_LIST))))
HOME_DIR ?= $(HOME)
DEPENDENCIES = curl git gnome-shell-extension-manager conky-all kitty xbindkeys pcoip-client
DRY_RUN ?= 0

.PHONY: all install install_files install_dependencies dry-run restore help

export BTRFS_TOP BOOT_MOUNT BACKUP_SET DRY_RUN

all: install_files

install: install_files

install_files:
	@bash "$(REPO_DIR)/tools/install-files.sh" "$(REPO_DIR)" "$(HOME_DIR)" "$(DRY_RUN)"

# Package installation is intentionally opt-in; `make` only deploys files.
dry-run:
	@$(MAKE) --no-print-directory DRY_RUN=1 install_files

restore:
	@/bin/bash "$(REPO_DIR)/tools/system-restore.sh" "$${BTRFS_TOP:-}" "$${BOOT_MOUNT:-}" "$${BACKUP_SET:-}" "$${DRY_RUN:-0}"

install_dependencies:
	@set -euo pipefail; \
	dry_run="$(DRY_RUN)"; \
	if [[ "$$dry_run" != 0 && "$$dry_run" != 1 ]]; then echo "DRY_RUN must be 0 or 1" >&2; exit 2; fi; \
	backup_done=0; \
	for dep in $(DEPENDENCIES); do \
		if ! dpkg-query -W -f='$${Status}' "$$dep" 2>/dev/null | grep -q 'install ok installed'; then \
			if [[ "$$dry_run" == 1 ]]; then echo "Would run: sudo apt install -y $$dep"; \
			else \
				if [[ "$$backup_done" == 0 ]]; then \
					if [[ ! -t 0 ]]; then echo 'A terminal is required for the privileged pre-install backup.' >&2; exit 1; fi; \
					backup_dir=$${BACKUP_DIR:-/var/lib/after-install-backups}; \
					printf 'Preparing a local backup at %s: this modifies the system and may prompt for your sudo password. Snapshots are not an independent backup.\n' "$$backup_dir" >&2; \
					sudo -- /bin/bash "$(REPO_DIR)/tools/system-backup.sh" "$$backup_dir" "$(HOME_DIR)"; \
					backup_done=1; \
				fi; \
				sudo apt install -y "$$dep"; \
			fi; \
		else \
			echo "$$dep is already installed."; \
		fi; \
	done

help:
	@echo "make                 Install Bash, desktop dotfiles, and Oh My Posh files"
	@echo "make install         Same as make"
	@echo "                     Requires an interactive sudo backup (BACKUP_DIR optional)"
	@echo "make dry-run         Preview directory, backup, and file install actions"
	@echo "make DRY_RUN=1      Same preview mode for any supported target"
	@echo "make install_dependencies  Install the optional Debian/Ubuntu packages"
	@echo "                     Requires an interactive sudo backup if needed"
	@echo "make DRY_RUN=1 install_dependencies  Preview package install commands"
	@echo "make restore         Offline recovery only; requires BTRFS_TOP, BOOT_MOUNT and BACKUP_SET"
	@echo "make help            Show this help"
