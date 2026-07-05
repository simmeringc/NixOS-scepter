# OpenWhispr: open-source Wispr Flow alternative for voice dictation. Replaces the earlier
# Handy app (the removed ai/handy.nix). Nix-native: the upstream flake (inputs.openwhispr,
# github:OpenWhispr/openwhispr) ships its own NixOS module, so the system layer just imports it
# and turns it on for the graphical role. The user layer autostarts it, always-on.
#
# What the upstream module (nix/module.nix in that repo) does: installs the app (a prebuilt
# AppImage, Electron 41, with the Whisper / NVIDIA Parakeet models bundled, so transcription
# runs locally on the GPU), enables hardware.uinput and programs.ydotool, and adds the listed
# users to the uinput + ydotool groups. Text injection is ydotool through /dev/uinput, which is
# compositor-agnostic and works under niri.
#
# Two niri-specific pieces this file adds on top:
#
#   1. Wayland launch. The Electron app defaults to the X11 ozone backend, and niri runs no
#      XWayland, so a bare launch dies with "Missing X server or $DISPLAY". --ozone-platform=auto
#      still picked x11 in testing; --ozone-platform=wayland forces it to a native Wayland client.
#
#   2. Push-to-talk. OpenWhispr has its OWN native Linux key listener (it reads /dev/input
#      directly over evdev), so PTT does not go through a niri keybind. A niri keybind could not
#      do it anyway: niri fires binds on press only and cannot bind a bare modifier, so
#      hold-to-talk on Left Ctrl is impossible as a compositor bind. The listener just needs read
#      access to the input devices, so the user joins the "input" group. Pick the PTT key
#      (Left Ctrl) and push-to-talk mode in OpenWhispr's own settings; that config is Electron
#      app-managed state, kept in the app rather than in Nix (README.md §6.3), the same as
#      Noctalia's settings.
#
# Gated on the graphical role: rides with the workstation profile, off on a headless host.
# See modules/features/profiles/profiles.nix.
{
  # ---- System layer: the app, its injection stack, and input access for its key listener ----
  flake.modules.nixos.openwhispr =
    {
      config,
      lib,
      inputs,
      ...
    }:
    {
      # inputs reaches this NixOS module through mkHost's specialArgs (modules/hosts/mkHost.nix).
      # The import is unconditional (imports cannot be gated on config), but the upstream module
      # keeps all of its config behind programs.openwhispr.enable, which we only flip below.
      imports = [ inputs.openwhispr.nixosModules.default ];

      config = lib.mkIf config.my.roles.graphical {
        programs.openwhispr.enable = true;
        programs.openwhispr.users = [ "simmeringc" ]; # uinput + ydotool group access

        # Expose pkgs.openwhispr (same derivation the module installs) so the Home Manager
        # autostart service below can reference the binary by store path.
        nixpkgs.overlays = [ inputs.openwhispr.overlays.default ];

        # OpenWhispr's push-to-talk reads the keyboard directly over evdev (/dev/input/event*,
        # group input), so grant the user read access. NOTE: input-group membership lets any of
        # the user's processes read all key events (a keylogging surface). That is the price of a
        # global hold-to-talk key: on Wayland no compositor keybind can hold-to-talk on a bare
        # modifier, so the app has to read the device itself.
        users.users.simmeringc.extraGroups = [ "input" ];
      };
    };

  # ---- User layer: keep OpenWhispr running so PTT is always available ----
  flake.modules.homeManager.openwhispr =
    {
      osConfig,
      lib,
      pkgs,
      ...
    }:
    {
      config = lib.mkIf (osConfig.my.roles.graphical or false) {
        systemd.user.services.openwhispr = {
          Unit = {
            Description = "OpenWhispr voice dictation (always-on)";
            PartOf = [ "graphical-session.target" ];
            After = [ "graphical-session.target" ];
          };
          Install.WantedBy = [ "graphical-session.target" ];
          Service = {
            # Force the Electron app onto Wayland (see header, concern 1). on-failure (not always)
            # so a deliberate quit stays quit; closing to tray keeps it up.
            ExecStart = "${pkgs.openwhispr}/bin/openwhispr --ozone-platform=wayland --enable-features=UseOzonePlatform";
            Restart = "on-failure";
            RestartSec = 3;
          };
        };
      };
    };
}
