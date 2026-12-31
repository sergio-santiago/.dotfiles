# ──────────────────────────────────────────────────────────────────────────────
#  Sergio's .dotfiles: common tasks
#  Run `make` (or `make help`) to see available targets.
# ──────────────────────────────────────────────────────────────────────────────

# Derived from this file's own location rather than from `pwd`, so the targets keep
# working under `make -f ~/.dotfiles/Makefile <target>` from another directory.
DOTFILES := $(patsubst %/,%,$(dir $(abspath $(lastword $(MAKEFILE_LIST)))))
SHELL    := /bin/bash

.DEFAULT_GOAL := help

.PHONY: help install brew link link-dry default-shell voice-setup doctor colors-check lint brew-maintenance test \
        private-init private-status private-push private-pull private-scan \
        memory-snapshot backup-check

help: ## Show this help
	@grep -E '^[a-zA-Z0-9_-]+:.*?## .*$$' $(MAKEFILE_LIST) \
		| awk 'BEGIN {FS = ":.*?## "}; {printf "  \033[1m%-16s\033[0m %s\n", $$1, $$2}'

install: brew link ## Full setup on a new machine: install packages + symlink configs
	@echo "✅ install complete. See post-install steps above"

brew: ## Install all packages/apps from the Brewfile
	@command -v brew >/dev/null 2>&1 \
		|| { echo "brew not found. Install Homebrew first: https://brew.sh"; exit 1; }
	@# Homebrew refuses formulae and casks from third-party taps until trusted. Trust
	@# the one item the Brewfile takes from each tap, not the whole tap
	brew tap marks-zyz/tap
	brew trust --formula marks-zyz/tap/nomicswitch
	brew tap syscl/tap
	brew trust --cask syscl/tap/nolive
	brew bundle --file "$(DOTFILES)/Brewfile"

link: ## Symlink configs into ~/.config, ~/.claude, ~/.ssh, ~/.local/bin (idempotent, backs up existing)
	@bash "$(DOTFILES)/scripts/install.sh"

link-dry: ## Show what `make link` would do, changing nothing
	@bash "$(DOTFILES)/scripts/install.sh" --dry-run

default-shell: ## Make Homebrew fish the default login shell
	@FISH="$$(command -v fish)"; \
	if [ -z "$$FISH" ]; then echo "fish not installed. Run 'make brew' first"; exit 1; fi; \
	grep -qxF "$$FISH" /etc/shells || (echo "$$FISH" | sudo tee -a /etc/shells >/dev/null); \
	chsh -s "$$FISH" && echo "Default shell set to $$FISH (restart your terminal)"

voice-setup: ## Install the models behind speak and transcribe (also on PATH)
	@bash "$(DOTFILES)/scripts/bin/voice-setup"

doctor: ## Verify tools, symlinks and environment are healthy
	@bash "$(DOTFILES)/scripts/doctor.sh"

brew-maintenance: ## Update, tidy up and review Homebrew (also on PATH, aliased to bm)
	@bash "$(DOTFILES)/scripts/bin/brew-maintenance"

test: ## Run the test suite
	@bash "$(DOTFILES)/scripts/tests/run.sh"

colors-check: ## Lint the linked_data_dark_rainbow palette for drift
	@bash "$(DOTFILES)/scripts/colors-check.sh"

lint: ## Run ShellCheck over every tracked bash script, and fish's parser over every fish file
	@bash "$(DOTFILES)/scripts/lint.sh"

# ── The private half ────────────────────────────────────────────────────────
# This repo is public, so the machine-private files live in a separate private one.
# private-init stops at a local repo on purpose: creating the remote publishes a
# host list, which is the one step here that cannot be taken back.
private-init: ## Create the local private repo for machine-private config (no remote)
	@bash "$(DOTFILES)/scripts/private-sync.sh" init

private-status: ## Show what differs between $HOME and the private repo
	@bash "$(DOTFILES)/scripts/private-sync.sh" status

private-scan: ## Screen the private files for credentials, changing nothing
	@bash "$(DOTFILES)/scripts/private-sync.sh" scan

private-push: ## Copy private config $HOME -> private repo, commit and push
	@bash "$(DOTFILES)/scripts/private-sync.sh" push

private-pull: ## Restore private config from the private repo into $HOME (backs up first)
	@bash "$(DOTFILES)/scripts/private-sync.sh" pull

# ── Backup check ────────────────────────────────────────────────────────────
# Is anything only on this disk? memory-snapshot, private-push, then backup-check.
memory-snapshot: ## Copy Claude Code memory of the listed repos into the private repo
	@bash "$(DOTFILES)/scripts/backup-check.sh" snapshot

backup-check: ## List what still lives only on this disk, not in any remote
	@bash "$(DOTFILES)/scripts/backup-check.sh" check

