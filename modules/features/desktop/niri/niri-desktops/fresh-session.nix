# One workspace, one lane, at every niri start.
#
# The niri-desktops plugin (niri-desktops.nix, plugin/Main.qml) records which workspaces
# and lanes exist and rebuilds that shape, empty, when niri starts fresh
# (subsystems/recovery/2026-08-18_desktop-scaffold-restore.md). By request that shape is
# not wanted: a session starts with the single workspace the plugin bootstraps when it has
# nothing recorded, holding niri's one spare lane. So this oneshot empties the record just
# before the shell starts, and the plugin's own "nothing recorded" path does the rest.
#
# Only when niri itself is fresh. The plugin's own test is reused: a `desk:*` workspace
# anywhere means the session is running and a shell restart is in progress, and the lanes
# it holds must stay. The file is merged, not replaced: monitor names and the like survive.
# Absent file, absent niri socket, or an unparseable answer all mean do nothing; the plugin
# then behaves as it always did.
#
# Declared in the NixOS class and set by the host, like sessionRecovery
# (workspace-layout/workspace-layout.nix), so the switch is one readable line in
# modules/hosts/nixos-scepter.nix. Gated on the niri desktop; the osConfig reads use an `or`
# default for the standalone Home Manager path.
{
  flake.modules.nixos.desktop =
    { lib, ... }:
    {
      options.my.desktop.niri.freshSession.enable = lib.mkEnableOption ''
        one workspace with one lane at every niri start, instead of the last session's
        workspaces and lanes rebuilt empty
      '';
    };

  flake.modules.homeManager.niri =
    {
      osConfig,
      lib,
      pkgs,
      ...
    }:
    let
      onNiri = (osConfig.my.desktop.environment or "gnome") == "niri";
      freshOn = osConfig.my.desktop.niri.freshSession.enable or false;

      resetDesktops = pkgs.writeShellApplication {
        name = "niri-desktops-fresh-session";
        runtimeInputs = [
          pkgs.jq
          pkgs.coreutils
          pkgs.niri
        ];
        text = ''
          state="$HOME/.config/noctalia/plugins/sc-niri-desktops/settings.json"
          [ -f "$state" ] || exit 0

          # Running session: any desk:* workspace name. Leave it alone.
          if niri msg --json workspaces 2>/dev/null \
               | jq -e 'any(.[]; (.name // "") | startswith("desk:"))' >/dev/null 2>&1; then
            exit 0
          fi

          tmp="$(mktemp "$state.XXXXXX")"
          if jq '
                .dynamicDesktops = []
                | .laneOrder = {}
                | .scaffold = {}
                | .lastFocused = {}
                | .foreignMembers = {}
                | .displayNames = {}
                | .activeDesktop = "1"
              ' "$state" > "$tmp" 2>/dev/null; then
            mv "$tmp" "$state"
          else
            rm -f "$tmp"
          fi
          exit 0
        '';
      };
    in
    {
      config = lib.mkIf (onNiri && freshOn) {
        systemd.user.services.niri-desktops-fresh-session = {
          Unit = {
            Description = "Start niri with one workspace and one lane (niri session)";
            PartOf = [ "noctalia-shell.service" ];
            Before = [ "noctalia-shell.service" ];
          };
          Install.WantedBy = [ "noctalia-shell.service" ];
          Service = {
            Type = "oneshot";
            RemainAfterExit = true;
            ExecStart = "${resetDesktops}/bin/niri-desktops-fresh-session";
          };
        };
      };
    };
}
