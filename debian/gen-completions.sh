#!/bin/sh
# Generate ty's shell completions into a package root.
#
# Usage: gen-completions.sh <ty-binary> <package-root>
#
# Used by build_debian.sh (Docker path) and debian/rules (source path), so the
# two packages ship identical completions. "ty generate-shell-completion" is a
# hidden clap subcommand; upstream ships no completion files.
set -eu

BIN=$1
ROOT=$2

BASH_DIR="$ROOT/usr/share/bash-completion/completions"
ZSH_DIR="$ROOT/usr/share/zsh/vendor-completions"
FISH_DIR="$ROOT/usr/share/fish/vendor_completions.d"
mkdir -p "$BASH_DIR" "$ZSH_DIR" "$FISH_DIR"

# Write to files, never to a pipe that may close early: clap panics on EPIPE.
"$BIN" generate-shell-completion bash > "$BASH_DIR/ty"
"$BIN" generate-shell-completion zsh > "$ZSH_DIR/_ty"
"$BIN" generate-shell-completion fish > "$FISH_DIR/ty.fish"

# Fail loudly if the output format changes or a shell goes missing.
grep -q 'complete .* ty$' "$BASH_DIR/ty"
grep -q '^#compdef ty$' "$ZSH_DIR/_ty"
grep -q '^complete -c ty ' "$FISH_DIR/ty.fish"

chmod 644 "$BASH_DIR/ty" "$ZSH_DIR/_ty" "$FISH_DIR/ty.fish"
