#!/usr/bin/env bash
# Bootstrap this NixOS config on a machine.
#
# Usage:
#   bash nix_init.sh
#
# What it does:
#   1. Ensures $HOME/nixos is owned by the current user (no root-owned files).
#   2. Generates hardware/<hostname>.nix for this machine if missing (hardware varies per
#      machine, so this file is regenerated, not copied) and git-adds it so the flake sees
#      it. Per-host hardware scans live under hardware/, outside modules/, so import-tree
#      ignores them (they are raw NixOS modules, not flake-parts modules).
#   3. Runs `nixos-rebuild switch --flake ~/nixos#<hostname>` to activate.
#
# Idempotent — safe to re-run any time (e.g. after pulling new commits).
#
# First-time use on a NEW machine:
#   git clone <repo-url> ~/nixos && bash ~/nixos/nix_init.sh
#
# Adding a new host: copy modules/hosts/_template.nix.example to
# modules/hosts/<hostname>.nix, edit it, then run this script on that machine.

set -euo pipefail

REPO_DIR="${REPO_DIR:-$HOME/nixos}"
HOSTNAME="$(hostname)"
HW_FILE="$REPO_DIR/hardware/$HOSTNAME.nix"

if [ ! -d "$REPO_DIR" ]; then
  echo "Error: $REPO_DIR does not exist. Clone the config repo there first." >&2
  exit 1
fi

# 1. Take ownership if needed.
if [ ! -w "$REPO_DIR" ] || [ "$(stat -c '%U' "$REPO_DIR")" != "$USER" ]; then
  echo "Taking ownership of $REPO_DIR..."
  sudo chown -R "$USER:users" "$REPO_DIR"
fi

# 2. Generate this machine's hardware scan if missing, and git-add it (the flake only
#    sees tracked files, so an untracked scan would be invisible to the rebuild).
if [ ! -f "$HW_FILE" ]; then
  echo "Generating hardware scan: hardware/$HOSTNAME.nix ..."
  mkdir -p "$REPO_DIR/hardware"
  sudo nixos-generate-config --show-hardware-config > "$HW_FILE"
  git -C "$REPO_DIR" add "$HW_FILE" 2>/dev/null || true
fi

# 3. Build & activate.
echo "Activating: nixos-rebuild switch --flake $REPO_DIR#$HOSTNAME"
sudo nixos-rebuild switch --flake "$REPO_DIR#$HOSTNAME"

echo
echo "Done. Future upgrades:"
echo "  nix flake update --flake $REPO_DIR && sudo nixos-rebuild switch --flake $REPO_DIR#$HOSTNAME"
