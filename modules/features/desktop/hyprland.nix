# Hyprland (Wayland compositor). Active when my.desktop.environment = "hyprland".
#
# Cross-layer feature: the system half enables the compositor and a login manager; the
# user half (compositor config plus bar, launcher, notifications, lock, screenshots,
# media keys) is set through home-manager.users.simmeringc from inside this gated block,
# so the whole desktop toggles on the one option. package/portalPackage are null so the
# user config reuses the system programs.hyprland build (no second, mismatched Hyprland).
#
# GPU note: NVIDIA driver/modesetting lives in hardware/nvidia.nix, not here, so this
# desktop stays GPU-agnostic. The one NVIDIA touch here is no_hardware_cursors (avoids
# the invisible-cursor bug; harmless on other GPUs).
{
  flake.modules.nixos.desktop =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    {
      config = lib.mkIf (config.my.desktop.environment == "hyprland") {
        programs.hyprland.enable = true;
        services.displayManager.gdm.enable = true; # login manager; lists the Hyprland session

        home-manager.users.simmeringc = {
          wayland.windowManager.hyprland = {
            enable = true;
            # Home Manager's stateVersion-26.05 default flips configType to "lua",
            # which writes a hyprland.lua Hyprland cannot use with the hyprlang-style
            # settings below ($mod, bind, ...) and leaves no hyprland.conf, so the
            # session fails to start. Pin the classic hyprlang format that writes
            # hyprland.conf. (Revisit only if these settings are ported to Lua.)
            configType = "hyprlang";
            package = null; # reuse the system programs.hyprland package
            portalPackage = null; # reuse the system xdg-desktop-portal-hyprland
            settings = {
              "$mod" = "SUPER";
              "$terminal" = "ghostty";
              "$menu" = "wofi --show drun";
              monitor = ",preferred,auto,auto";
              input.kb_layout = "us";
              cursor.no_hardware_cursors = true; # NVIDIA: avoid invisible cursor

              # Dual-GPU: render on the RTX 5080 (PCI 01:00.0, where the monitor is),
              # not the idle AMD iGPU (10:00.0). Without this, Hyprland's backend can
              # pick the empty iGPU and show a black screen. Paths are stable by-PCI.
              env = [
                "AQ_DRM_DEVICES,/dev/dri/by-path/pci-0000:01:00.0-card:/dev/dri/by-path/pci-0000:10:00.0-card"
              ];

              exec-once = [
                "waybar"
                "mako"
                "${pkgs.hyprpolkitagent}/libexec/hyprpolkitagent" # GUI privilege prompts
              ];

              bind = [
                "$mod, Return, exec, $terminal"
                "$mod, Q, killactive"
                "$mod, M, exit"
                "$mod, D, exec, $menu"
                "$mod, L, exec, hyprlock"
                "$mod, V, togglefloating"
                "$mod, F, fullscreen"
                "$mod, left, movefocus, l"
                "$mod, right, movefocus, r"
                "$mod, up, movefocus, u"
                "$mod, down, movefocus, d"
                "$mod, 1, workspace, 1"
                "$mod, 2, workspace, 2"
                "$mod, 3, workspace, 3"
                "$mod, 4, workspace, 4"
                "$mod, 5, workspace, 5"
                "$mod SHIFT, 1, movetoworkspace, 1"
                "$mod SHIFT, 2, movetoworkspace, 2"
                "$mod SHIFT, 3, movetoworkspace, 3"
                "$mod SHIFT, 4, movetoworkspace, 4"
                "$mod SHIFT, 5, movetoworkspace, 5"
                # Screenshots (region to clipboard, full screen to clipboard).
                ", Print, exec, grim -g \"$(slurp)\" - | wl-copy"
                "SHIFT, Print, exec, grim - | wl-copy"
              ];

              bindm = [
                "$mod, mouse:272, movewindow"
                "$mod, mouse:273, resizewindow"
              ];

              # Repeatable volume/brightness keys (e = repeat, l = works while locked).
              bindel = [
                ", XF86AudioRaiseVolume, exec, wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%+"
                ", XF86AudioLowerVolume, exec, wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%-"
                ", XF86MonBrightnessUp, exec, brightnessctl set 5%+"
                ", XF86MonBrightnessDown, exec, brightnessctl set 5%-"
              ];

              bindl = [
                ", XF86AudioMute, exec, wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle"
                ", XF86AudioMicMute, exec, wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle"
              ];
            };
          };

          home.packages = with pkgs; [
            waybar # status bar (exec-once)
            wofi # application launcher ($menu)
            mako # notification daemon (exec-once)
            hyprlock # screen locker ($mod+L)
            grim # screenshot capture
            slurp # region selection for screenshots
            wl-clipboard # wl-copy/wl-paste (used by screenshot binds)
            brightnessctl # backlight control (media keys)
            hyprpolkitagent # polkit authentication agent
          ];
        };
      };
    };
}
