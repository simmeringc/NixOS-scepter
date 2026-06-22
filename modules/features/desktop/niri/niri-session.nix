# niri user session, via Home Manager. The niri counterpart of kde/plasma-config.nix and
# gnome/gnome-dconf.nix: the per-user pieces of the niri desktop. Gated on the niri desktop,
# so it is inert under gnome/plasma. The osConfig read uses an `or` default for the standalone
# Home Manager path (README.md §5.4, §6), same reason as the other session modules.
#
# Three concerns, all specific to running niri:
#   1. Noctalia, the session shell (bar, launcher, notifications, wallpaper, lock, OSD). Its own
#      settings are TOML the app rewrites live (GUI-managed, hot-reloaded), so they are left
#      app-managed (README.md §6.3); only the package is declared here. niri spawns it at
#      startup (see config.kdl).
#   2. The niri config (config.kdl), linked as an OUT-OF-STORE symlink straight to the repo
#      working-tree file so niri's hot-reload picks up edits with no rebuild (README.md §6.3,
#      mirroring ai/claude/claude-code.nix). Validate edits with `niri validate`.
#   3. A graphical polkit agent. programs.niri enables only the polkit framework, not an agent,
#      so privileged prompts (NetworkManager, removable-media mounts) would have nowhere to
#      appear. Run polkit-gnome as a user service bound to the graphical session.
{
  flake.modules.homeManager.niri =
    {
      config,
      osConfig,
      lib,
      pkgs,
      ...
    }:
    let
      onNiri = (osConfig.my.desktop.environment or "gnome") == "niri";
    in
    {
      config = lib.mkIf onNiri {
        # Session shell. The terminal (ghostty) and wpctl (pipewire) come from their own
        # modules; noctalia-shell is the niri-specific addition.
        home.packages = [ pkgs.noctalia-shell ];

        # Live-edited working-tree config; niri hot-reloads it. Assumes this repo is at ~/nixos.
        xdg.configFile."niri/config.kdl".source =
          config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/nixos/modules/features/desktop/niri/config.kdl";

        # Graphical polkit authentication agent (see header, concern 3).
        systemd.user.services.polkit-gnome-authentication-agent-1 = {
          Unit = {
            Description = "polkit-gnome authentication agent";
            PartOf = [ "graphical-session.target" ];
            After = [ "graphical-session.target" ];
          };
          Install.WantedBy = [ "graphical-session.target" ];
          Service = {
            ExecStart = "${pkgs.polkit_gnome}/libexec/polkit-gnome-authentication-agent-1";
            Restart = "on-failure";
          };
        };
      };
    };
}
