# Steam, via the programs.steam NixOS module (a programs.* module beats a bare package). This is
# nixos class, not Home Manager, because Steam genuinely needs the system layer: the
# module enables 32-bit graphics (hardware.graphics.enable32Bit, which nvidia.nix's
# driver picks up for 32-bit Vulkan/GL), installs gamepad udev rules, and runs the
# client in an FHS env so its self-updating runtime works on NixOS.
#
# The Steam client itself is X11-only; on niri it runs through xwayland-satellite
# (desktop/niri/niri-xwayland.nix). Games launched from it are mostly Windows titles
# run through Proton (Valve's Wine-based compat layer); Proton-GE below is the
# community build with extra codecs and fresher fixes, selectable per game in
# Steam under Properties > Compatibility.
{
  flake.modules.nixos.steam =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    {
      # Host-facing toggle, not role-derived: not every graphical workstation is a
      # gaming machine, so hosts opt in explicitly (like my.hardware.* and my.services.*).
      options.my.gaming.steam.enable = lib.mkEnableOption "Steam with Proton-GE";

      config = lib.mkIf config.my.gaming.steam.enable {
        programs.steam = {
          enable = true;

          # Steam's "processing Vulkan shaders" step runs fossilize_replay, which rate-limits
          # itself by SIGSTOPping most of its worker processes. A large Unreal pipeline cache
          # then precompiles on about one core while the other fifteen sit idle, and because
          # that step blocks the launch dialog it can hold a game shut for an hour. The
          # limiter is there to keep the desktop smooth during background precompiles, so
          # uncapping trades some responsiveness while one runs. The workers stay nice 19 and
          # ionice idle regardless, which covers most of that.
          package = pkgs.steam.override { extraEnv.FOSSILIZE_DISABLE_RATE_LIMITER = 1; };

          # Proton-GE: GloriousEggroll's Proton fork (extra media codecs, upstream Wine
          # fixes ahead of Valve's releases). Shows up in Steam's compat-tool dropdown;
          # Valve's own Proton versions remain the default until picked per game.
          extraCompatPackages = [ pkgs.proton-ge-bin ];

          # Winetricks wrapper for Proton prefixes: per-game fixes like missing DLLs or
          # fonts ("protontricks <appid> <verb>"). Small and standard; saves a manual
          # install the first time a game needs it.
          protontricks.enable = true;

          # Firewall stays closed: remotePlay.openFirewall and
          # localNetworkGameTransfers.openFirewall exist as knobs when those are wanted.
        };
      };
    };
}
