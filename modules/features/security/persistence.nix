# Persistence monitoring (endpoint security plan Part 1, Layer 4 / Phase 4): the
# Objective-See BlockBlock + KnockKnock ports, one concern with two faces (§6.2).
# homeManager, because the surfaces and the alerts are user-level.
#
#   Instant alerts (BlockBlock): systemd.user.path units watch the user persistence
#     surfaces and fire a desktop notification the moment anything writes there. Silent
#     in normal life; loud on the day something installs itself.
#
#   On-demand report (KnockKnock): a `persistence-report` command that dumps every
#     user persistence surface split into DECLARED (a symlink into /nix/store or the
#     ~/nixos working tree, i.e. put there by this flake) and UNDECLARED (a real file
#     nobody declared). The undeclared column should always be empty; anything in it is
#     drift or an intruder. That split is the Nix home-field advantage: macOS KnockKnock
#     has no master list to diff against, and we do.
#
# The privacy dot (OverSight port) is the third Layer 4 item; it is a Noctalia QML bar
# widget that needs a live shell to build and verify, so it is NOT in this pass. See the
# plan's Layer 4 and the host comment.
{
  # Option declaration lives at the NixOS level so the host can flip it and the
  # homeManager module below can read it via osConfig. Persistence monitoring itself is
  # entirely user-level, so there is no system config here beyond the option.
  flake.modules.nixos.persistence =
    { lib, ... }:
    {
      options.my.security.persistence.enable =
        lib.mkEnableOption "user persistence monitoring (instant alerts + persistence-report CLI)";
    };

  flake.modules.homeManager.persistence =
    {
      osConfig,
      config,
      pkgs,
      lib,
      ...
    }:
    let
      enabled = (osConfig.my.security.persistence.enable or false) && (osConfig.my.roles.cli or true);

      # User persistence surfaces to watch live. specifier uses the systemd %h home
      # specifier; label is the human path shown in the notification.
      watches = {
        autostart = {
          specifier = "%h/.config/autostart";
          label = "~/.config/autostart";
        };
        user-units = {
          specifier = "%h/.config/systemd/user";
          label = "~/.config/systemd/user";
        };
        zshrc = {
          specifier = "%h/.zshrc";
          label = "~/.zshrc";
        };
        bashrc = {
          specifier = "%h/.bashrc";
          label = "~/.bashrc";
        };
        npmrc = {
          specifier = "%h/.npmrc";
          label = "~/.npmrc";
        };
      };

      mkPath = _name: w: {
        Unit.Description = "Watch ${w.label} for persistence changes";
        Path.PathModified = w.specifier;
        Install.WantedBy = [ "default.target" ];
      };

      mkNotify = _name: w: {
        Unit.Description = "Alert on persistence change in ${w.label}";
        Service = {
          Type = "oneshot";
          ExecStart = "${pkgs.libnotify}/bin/notify-send -u critical 'Persistence change' 'Change detected in ${w.label}'";
        };
      };

      # KnockKnock port: enumerate surfaces, split declared vs undeclared.
      persistenceReport = pkgs.writeShellApplication {
        name = "persistence-report";
        runtimeInputs = [
          pkgs.coreutils
          pkgs.systemd
        ];
        text = ''
          store="/nix/store"
          repo="$HOME/nixos"

          # Classify a path: a symlink resolving into the store or the repo working tree
          # is DECLARED (this flake put it there); a real file is UNDECLARED.
          classify() {
            local f="$1"
            if [ -L "$f" ]; then
              local tgt
              tgt="$(readlink -f "$f" 2>/dev/null || true)"
              case "$tgt" in
                "$store"/*|"$repo"/*) echo declared ;;
                *) echo undeclared ;;
              esac
            elif [ -e "$f" ]; then
              echo undeclared
            else
              return 1
            fi
          }

          declared=()
          undeclared=()
          scan_dir() {
            local d="$1"
            [ -d "$d" ] || return 0
            local f verdict
            for f in "$d"/* "$d"/.*; do
              [ -e "$f" ] || [ -L "$f" ] || continue
              case "$(basename "$f")" in .|..) continue ;; esac
              verdict="$(classify "$f")" || continue
              if [ "$verdict" = declared ]; then declared+=("$f"); else undeclared+=("$f"); fi
            done
          }

          for d in \
            "$HOME/.config/autostart" \
            "$HOME/.config/systemd/user" \
            "$HOME/.local/bin"; do
            scan_dir "$d"
          done
          for f in "$HOME/.zshrc" "$HOME/.bashrc" "$HOME/.profile" "$HOME/.npmrc"; do
            v="$(classify "$f")" || continue
            if [ "$v" = declared ]; then declared+=("$f"); else undeclared+=("$f"); fi
          done

          echo "== persistence report =="
          echo
          echo "DECLARED (symlink into store or ~/nixos, expected): ''${#declared[@]}"
          printf '  %s\n' "''${declared[@]}"
          echo
          echo "UNDECLARED (real files nobody declared, should be EMPTY): ''${#undeclared[@]}"
          if [ ''${#undeclared[@]} -gt 0 ]; then
            printf '  !! %s\n' "''${undeclared[@]}"
          fi
          echo
          echo "== enabled systemd user units =="
          systemctl --user list-unit-files --state=enabled --no-pager 2>/dev/null || true
        '';
      };
    in
    {
      config = lib.mkIf enabled {
        systemd.user.paths = lib.mapAttrs' (n: w: lib.nameValuePair "persist-${n}" (mkPath n w)) watches;
        systemd.user.services = lib.mapAttrs' (
          n: w: lib.nameValuePair "persist-${n}" (mkNotify n w)
        ) watches;
        home.packages = [ persistenceReport ];
      };
    };
}
