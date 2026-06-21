#!/usr/bin/env bash
# Bootstrap this NixOS config on a machine.
#
# Usage:
#   bash nix_init.sh
#
# What it does:
#   1. Ensures $HOME/nixos is owned by the current user (no root-owned files).
#   2. Generates hardware-configuration.nix for this machine if missing
#      (hardware varies per machine, so this file is regenerated, not copied).
#   3. Runs `nixos-rebuild switch --flake ~/nixos#<hostname>` to activate.
#
# Idempotent — safe to re-run any time (e.g. after pulling new commits).
#
# First-time use on a NEW machine:
#   git clone <repo-url> ~/nixos && bash ~/nixos/nix_init.sh
#
# First-time use on THIS machine (migrating from /etc/nixos), one-off:
#   sudo mv /etc/nixos ~/nixos
#   sudo chown -R "$USER:users" ~/nixos
#   cp /tmp/configuration.nix.new ~/nixos/configuration.nix
#   bash ~/nixos/nix_init.sh

set -euo pipefail

REPO_DIR="${REPO_DIR:-$HOME/nixos}"
HOSTNAME="$(hostname)"

if [ ! -d "$REPO_DIR" ]; then
  echo "Error: $REPO_DIR does not exist. Clone the config repo there first." >&2
  exit 1
fi

# 1. Take ownership if needed.
if [ ! -w "$REPO_DIR" ] || [ "$(stat -c '%U' "$REPO_DIR")" != "$USER" ]; then
  echo "Taking ownership of $REPO_DIR..."
  sudo chown -R "$USER:users" "$REPO_DIR"
fi

# 2. Generate hardware-configuration.nix for this machine if missing.
if [ ! -f "$REPO_DIR/hardware-configuration.nix" ]; then
  echo "Generating hardware-configuration.nix for this machine..."
  sudo nixos-generate-config --show-hardware-config > "$REPO_DIR/hardware-configuration.nix"
fi

# 3. Build & activate.
echo "Activating: nixos-rebuild switch --flake $REPO_DIR#$HOSTNAME"
sudo nixos-rebuild switch --flake "$REPO_DIR#$HOSTNAME"

echo
echo "Done. Future upgrades:"
echo "  nix flake update --flake $REPO_DIR && sudo nixos-rebuild switch --flake $REPO_DIR#$HOSTNAME"
