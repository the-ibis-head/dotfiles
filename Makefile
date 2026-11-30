# macOS bootstrap — run `make` (or `make help`) to see available targets.

# Derive the project directory from the Makefile itself so `make -f` works from anywhere.
DOTFILES := $(patsubst %/,%,$(dir $(abspath $(lastword $(MAKEFILE_LIST)))))

SHELL := /bin/bash

ESC			:= $(shell printf '\033')
MAGENTA   	:= $(ESC)[35m
GREEN     	:= $(ESC)[32m
YELLOW		:= $(ESC)[33m
CYAN    	:= $(ESC)[36m
RED      	:= $(ESC)[31m
UNDERLINE 	:= $(ESC)[4m
BOLD      	:= $(ESC)[1m
RESET		:= $(ESC)[0m
PREFIX		:= ==>

# Keep the message in an argument (not the format string) so '%' is printed literally.
display_warn    = printf '%s\n' "$(YELLOW)$(PREFIX)$(RESET) $(1)"
display_info    = printf '%s\n' "$(CYAN)  →$(RESET) $(1)"
display_success = printf '%s\n' "$(GREEN)  ✓$(RESET) $(1)"
display_error   = printf '%s\n' "$(RED)$(PREFIX)$(RESET) $(1)"

# Sets $$brew_bin in the current shell, including right after a fresh install.
FIND_BREW = brew_bin="$$(command -v brew 2>/dev/null || true)"; \
	if [ -z "$$brew_bin" ]; then \
		for candidate in /opt/homebrew/bin/brew /usr/local/bin/brew; do \
			if [ -x "$$candidate" ]; then brew_bin="$$candidate"; break; fi; \
		done; \
	fi

# source/destination pairs, consumed two at a time by the config target.
CONFIG_LINKS := "$(DOTFILES)/git/config" "$(HOME)/.gitconfig" \
                "$(DOTFILES)/git/ignore" "$(HOME)/.gitignore" \
                "$(DOTFILES)/zsh/config" "$(HOME)/.zshrc" \
                "$(DOTFILES)/vscode/settings.json" "$(HOME)/Library/Application Support/Code/User/settings.json" \
                "$(DOTFILES)/vscode/keybindings.json" "$(HOME)/Library/Application Support/Code/User/keybindings.json"

.DEFAULT_GOAL := help

##@ General
.PHONY: help setup
help: ## Show this help screen
	@clear 2>/dev/null || true
	@printf "\n"
	@command -v figlet >/dev/null 2>&1 && figlet -f slant thothprocess || true
	@printf "\n$(BOLD)$(MAGENTA)  dotfiles$(RESET) — macOS Setup\n\n"
	@printf "  Usage: make $(GREEN)<target>$(RESET)\n\n"
	@printf "  $(UNDERLINE)$(BOLD)Targets$(RESET)\n\n"
	@awk 'BEGIN {FS = ":.*##"} \
		/^[a-zA-Z_\-]+:.*##/ { \
			printf "    $(GREEN)%-18s$(RESET) %s\n", $$1, $$2 \
		} \
		/^##@/ { \
			printf "\n$(BOLD)  %s$(RESET)\n", substr($$0, 5) \
		}' $(MAKEFILE_LIST)
	@printf "\n"

# Recursive makes keep the order even if the caller passed -j.
setup: ## Run the full bootstrap in order
	@$(call display_info,Running full macOS bootstrap...)
	@$(MAKE) -f "$(lastword $(MAKEFILE_LIST))" homebrew
	@$(MAKE) -f "$(lastword $(MAKEFILE_LIST))" pyenv
	@$(MAKE) -f "$(lastword $(MAKEFILE_LIST))" ohmyzsh
	@$(MAKE) -f "$(lastword $(MAKEFILE_LIST))" viteplus
	@$(MAKE) -f "$(lastword $(MAKEFILE_LIST))" config
	@$(MAKE) -f "$(lastword $(MAKEFILE_LIST))" defaults
	@$(MAKE) -f "$(lastword $(MAKEFILE_LIST))" duti
	@$(call display_success,Bootstrap complete)

##@ Setup
.PHONY: homebrew defaults duti config
homebrew: ## Install Homebrew and run brew bundle
	@$(call display_info,Checking for Homebrew…)
	@$(FIND_BREW); \
	if [ -n "$$brew_bin" ]; then \
		$(call display_success,Homebrew already installed at $$brew_bin); \
	else \
		$(call display_info,Installing Homebrew…); \
		/bin/bash -c "$$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)" || exit 1; \
		$(FIND_BREW); \
	fi; \
	if [ -z "$$brew_bin" ]; then \
		$(call display_error,Homebrew is unavailable on PATH after installation); \
		exit 1; \
	fi; \
	export PATH="$$(dirname "$$brew_bin"):$$PATH"; \
	$(call display_info,Running brew bundle…); \
	"$$brew_bin" bundle --file="$(DOTFILES)/homebrew/Brewfile" || exit 1; \
	$(call display_success,Homebrew bundle complete)

config: ## Link git, zsh and VS Code config into place
	@$(call display_info,Linking configuration files...)
	@links=( $(CONFIG_LINKS) ); \
	for ((i = 0; i < $${#links[@]}; i += 2)); do \
		src="$${links[i]}"; dst="$${links[i+1]}"; \
		mkdir -p "$$(dirname "$$dst")" || exit 1; \
		if [ -L "$$dst" ] && [ "$$(readlink "$$dst")" = "$$src" ]; then \
			$(call display_success,$$dst already linked); \
			continue; \
		fi; \
		if [ -e "$$dst" ] || [ -L "$$dst" ]; then \
			backup="$$dst.backup.$$(date +%Y%m%d%H%M%S)"; \
			mv "$$dst" "$$backup" || exit 1; \
			$(call display_warn,Backed up $$dst → $$backup); \
		fi; \
		ln -s "$$src" "$$dst" || exit 1; \
		$(call display_success,Linked $$dst → $$src); \
	done
	@$(call display_success,Configuration files linked)

defaults: ## Apply macOS defaults
	@$(call display_info,Applying macOS defaults...)
	@if [ ! -f "$(DOTFILES)/macos/defaults.txt" ]; then \
		$(call display_error,Missing $(DOTFILES)/macos/defaults.txt); \
		exit 1; \
	fi
	@grep -vE '^[[:space:]]*#|^[[:space:]]*$$' "$(DOTFILES)/macos/defaults.txt" | \
	while IFS= read -r cmd; do \
		case "$$cmd" in \
			defaults\ write*) ;; \
			*) $(call display_error,Skipping unsupported line: $$cmd); continue ;; \
		esac; \
		$(call display_info,$$cmd); \
		eval "$$cmd" || exit 1; \
	done || exit 1
	@$(call display_success,macOS defaults applied)
	@$(call display_info,Restarting affected services...)
	@killall Finder 2>/dev/null || true
	@killall Dock 2>/dev/null || true
	@killall SystemUIServer 2>/dev/null || true
	@$(call display_success,macOS services restarted)

duti: ## Apply duti file associations
	@$(call display_info,Applying file associations...)
	@if ! command -v duti >/dev/null 2>&1; then \
		$(call display_error,duti is not installed. Run 'make homebrew' first); \
		exit 1; \
	fi
	@if [ ! -f "$(DOTFILES)/duti/formats.txt" ]; then \
		$(call display_error,Missing $(DOTFILES)/duti/formats.txt); \
		exit 1; \
	fi
	@grep -vE '^[[:space:]]*#|^[[:space:]]*$$' "$(DOTFILES)/duti/formats.txt" | \
	while read -r bundle_id extension role extra; do \
		if [ -z "$$bundle_id" ] || [ -z "$$extension" ] || [ -z "$$role" ] || [ -n "$$extra" ]; then \
			$(call display_error,Skipping malformed line: $$bundle_id $$extension $$role); \
			continue; \
		fi; \
		$(call display_info,Setting $$extension → $$bundle_id ($$role)); \
		duti -s "$$bundle_id" "$$extension" "$$role" || exit 1; \
	done || exit 1
	@$(call display_success,File associations applied)

##@ Tools
.PHONY: viteplus pyenv ohmyzsh
viteplus: ## Install Vite+ (vite.plus)
	@$(call display_info,Checking for Vite+…)
	@if command -v vp >/dev/null 2>&1 || \
		[ -d "$(HOME)/.vite-plus" ] || \
		[ -x "$(HOME)/.local/share/vite-plus/bin/vp" ]; then \
		$(call display_success,Vite+ already installed); \
	else \
		$(call display_info,Installing Vite+…); \
		set -o pipefail; \
		curl -fsSL https://vite.plus | VP_NODE_MANAGER="$${VP_NODE_MANAGER:-no}" bash || exit 1; \
		$(call display_success,Vite+ installed — restart your shell to pick up vp); \
	fi

pyenv: ## Install Pyenv (pyenv.run)
	@$(call display_info,Checking for Pyenv…)
	@if [ -L "$(HOME)/.pyenv" ]; then \
		$(call display_warn,Removing existing Pyenv symlink at $(HOME)/.pyenv); \
		rm "$(HOME)/.pyenv"; \
	fi
	@if [ -d "$(HOME)/.pyenv" ]; then \
		$(call display_success,Pyenv already installed at $(HOME)/.pyenv); \
	else \
		$(call display_info,Installing Pyenv…); \
		set -o pipefail; \
		curl -fsSL https://pyenv.run | bash || exit 1; \
		$(call display_success,Pyenv installed); \
	fi

ohmyzsh: ## Install Oh My Zsh (install.ohmyz.sh)
	@$(call display_info,Checking for Oh My Zsh…)
	@if [ -L "$(HOME)/.oh-my-zsh" ]; then \
		$(call display_warn,Removing existing Oh My Zsh symlink at $(HOME)/.oh-my-zsh); \
		rm "$(HOME)/.oh-my-zsh"; \
	fi
	@if [ -d "$(HOME)/.oh-my-zsh" ]; then \
		$(call display_success,Oh My Zsh already installed at $(HOME)/.oh-my-zsh); \
	else \
		$(call display_info,Installing Oh My Zsh…); \
		set -o pipefail; \
		curl -fsSL https://install.ohmyz.sh/ | RUNZSH=no CHSH=no KEEP_ZSHRC=yes bash || exit 1; \
		$(call display_success,Oh My Zsh installed); \
	fi
