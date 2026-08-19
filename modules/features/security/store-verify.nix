# Store and dotfile integrity (endpoint security plan Part 1, Layer 2 / Phase 1).
# Two complementary tripwires, cross-layer (a NixOS half and a Home Manager half):
#
#   nixos: a weekly `nix-store --verify --check-contents` timer. It re-hashes every
#     /nix/store path against the Nix database and reports any whose contents no longer
#     match. This is why AIDE/Tripwire are pointless here: the store IS the integrity
#     database for the whole OS. We use --check-contents (pure content hashing), NOT
#     `nix store verify` signature/trust checking, because everything built locally is
#     unsigned and would show as "untrusted" forever, drowning the real signal. Honest
#     limit: it catches corruption/drift, not a root attacker who also rewrites the DB;
#     /boot integrity is Secure Boot's job (Layer 6), not this timer's.
#
#   homeManager: a weekly symlink-drift check. Home-Manager-managed dotfiles are
#     symlinks (into the store, or out-of-store into ~/nixos). The commonest Linux
#     user-persistence trick is replacing a shell rc with a regular file carrying an
#     implant, so "did a managed dotfile stop being a symlink?" is a cheap, high-signal
#     check. It complements Phase 4's persistence report (which hunts NEW autostart
#     entries); this one guards EXISTING managed files.
{
  flake.modules.nixos.store-verify =
    { config, lib, ... }:
    let
      cfg = config.my.security.storeVerify;
    in
    {
      options.my.security.storeVerify.enable =
        lib.mkEnableOption "weekly nix store content-integrity verification + dotfile symlink-drift check";

      config = lib.mkIf cfg.enable {
        systemd.services.nix-store-verify = {
          description = "Verify /nix/store contents against recorded hashes (tamper/corruption tripwire)";
          # A non-zero exit (a modified path) leaves the unit `failed`, which is the
          # alarm: `systemctl status nix-store-verify` after any suspicious event.
          serviceConfig = {
            Type = "oneshot";
            ExecStart = "${config.nix.package}/bin/nix-store --verify --check-contents";
            # Lowest priority: this is a big sequential read of the whole store; never
            # let it compete with foreground work.
            Nice = 19;
            IOSchedulingClass = "idle";
          };
        };

        systemd.timers.nix-store-verify = {
          description = "Weekly nix store content-integrity verification";
          wantedBy = [ "timers.target" ];
          timerConfig = {
            OnCalendar = "weekly";
            Persistent = true; # catch up a run missed while powered off
            RandomizedDelaySec = "1h";
          };
        };
      };
    };

  flake.modules.homeManager.store-verify =
    {
      osConfig,
      config,
      pkgs,
      lib,
      ...
    }:
    let
      # Only meaningful with a graphical session for the notification. Reads the system
      # toggle with the standard `or false` polarity: every security
      # feature is opt-in on the standalone path, this one included. (It briefly
      # defaulted on there; superseded for consistency, flip it explicitly if a
      # non-NixOS machine wants the drift check.) my.roles needs no `or`: the stub
      # always carries it.
      enabled = (osConfig.my.security.storeVerify.enable or false) && osConfig.my.roles.graphical;

      driftCheck = pkgs.writeShellApplication {
        name = "dotfile-drift-check";
        runtimeInputs = [
          pkgs.libnotify
          pkgs.coreutils
        ];
        text = ''
          # Home-Manager-managed dotfiles that MUST stay symlinks. A managed file that
          # became a regular file is either an accidental clobber or an implant. Extend
          # this list as more authored dotfiles land; keep only files HM actually manages
          # as symlinks (e.g. NOT ~/.gitconfig, which is unmanaged here).
          managed=(
            "$HOME/.zshrc"
            "$HOME/.claude/CLAUDE.md"
            "$HOME/.config/niri/config.kdl"
            "$HOME/.config/git/config"
          )
          drifted=()
          for f in "''${managed[@]}"; do
            # Exists, but is not a symlink => drift.
            if [ -e "$f" ] && [ ! -L "$f" ]; then
              drifted+=("$f")
            fi
          done
          if [ ''${#drifted[@]} -gt 0 ]; then
            notify-send -u critical "Dotfile integrity" \
              "Managed dotfile(s) are no longer symlinks: ''${drifted[*]}"
            printf 'DRIFT: %s\n' "''${drifted[@]}" >&2
            exit 1
          fi
          echo "dotfile-drift-check: all managed dotfiles are intact symlinks"
        '';
      };
    in
    {
      config = lib.mkIf enabled {
        systemd.user.services.dotfile-drift-check = {
          Unit.Description = "Check Home-Manager-managed dotfiles are still symlinks";
          Service = {
            Type = "oneshot";
            ExecStart = lib.getExe driftCheck;
          };
        };
        systemd.user.timers.dotfile-drift-check = {
          Unit.Description = "Weekly dotfile symlink-drift check";
          Timer = {
            OnCalendar = "weekly";
            Persistent = true;
            RandomizedDelaySec = "1h";
          };
          Install.WantedBy = [ "timers.target" ];
        };
      };
    };
}
