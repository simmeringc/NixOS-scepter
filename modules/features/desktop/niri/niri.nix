# niri desktop (scrollable-tiling Wayland compositor). Active when my.desktop.environment =
# "niri". A selectable alternative to gnome/gnome.nix and kde/plasma.nix; the enum itself is
# declared in ../options.nix.
#
# programs.niri (nixpkgs) does the heavy lifting: it installs niri, registers the niri session
# for the display manager, and wires xdg portals (gnome + gtk, with screencast), gnome-keyring,
# the polkit framework, the swaylock PAM service, and dconf. It runs no XWayland server itself;
# X11-only apps (Steam) go through xwayland-satellite, installed by niri-xwayland.nix and
# spawned by niri on demand.
#
# This module owns just the system layer. The user session (the Noctalia shell, the wallpaper,
# the niri config, and a polkit auth agent, which programs.niri does not provide) lives in
# niri-session.nix.
#
# Login manager: greetd + tuigreet, not SDDM. niri is pure Wayland and pulls in no X server, so
# SDDM had to spin up a whole Xorg stack (an X server plus the NVIDIA X11 driver) just to paint
# its greeter, the stable path SDDM needs on this NVIDIA host. That greeter also disagreed with
# niri on connector names (it saw the monitor as DP-4, niri as DP-3). greetd needs none of that:
# tuigreet draws a small text login directly on a VT and launches niri-session on Wayland. It is
# lighter, Wayland-native, and a VT switch (Ctrl+Alt+F-key) stays a real escape hatch if a
# session ever breaks. The NVIDIA Wayland environment is handled centrally by hardware/nvidia.nix.
{
  flake.modules.nixos.desktop =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    {
      # Noctalia color scheme, declared here (not in the desktop-neutral options.nix) because
      # it is Noctalia-specific: only the niri session consumes it. niri-session.nix pushes this
      # into Noctalia over IPC on each login, so the repo wins over the GUI,
      # the same pattern as my.desktop.wallpaper. Most values are the predefined schemes that ship
      # in the noctalia-shell package (Assets/ColorScheme/); add one here if a release adds it.
      # Catppuccin-Blue and Gunmetal are custom schemes this repo ships (noctalia-colorschemes.nix):
      # Catppuccin-Blue is Mocha with a blue accent to match the GTK theme; Gunmetal is a
      # transparent-gunmetal theme with a goldenrod active lane and white inactive ones.
      options.my.desktop.niri.colorScheme = lib.mkOption {
        type = lib.types.enum [
          "Ayu"
          "Catppuccin"
          "Catppuccin-Blue"
          "Dracula"
          "Eldritch"
          "Gruvbox"
          "Gunmetal"
          "Kanagawa"
          "Noctalia-default"
          "Nord"
          "Rosepine"
          "Tokyo-Night"
        ];
        default = "Noctalia-default";
        description = "Noctalia color scheme, applied over IPC on each niri login. Predefined names ship in the package; Catppuccin-Blue and Gunmetal are shipped by this repo (noctalia-colorschemes.nix).";
      };

      # The parking output for hidden workspaces: an unused connector on the RTX 5080,
      # forced connected from the kernel cmdline (niri-desktops.nix) so the niri-desktops
      # plugin has a second output to park inactive workspaces' lanes on. Source of
      # truth for every nix-side consumer (kernelParams, sticky-windows, srgb-clamp).
      # Files that cannot read nix carry the literal name and a pointer here; keep them
      # in step when changing this: config.kdl (output block), niri-desktops plugin QML
      # (parkOutput), wslayout.sh (parked), the colorpicker capture patch.
      options.my.desktop.niri.parkingOutput = lib.mkOption {
        type = lib.types.str;
        default = "DP-1";
        description = "Connector name of the desktops parking output (a forced-connected, unattached connector on the render GPU).";
      };

      config = lib.mkIf (config.my.desktop.environment == "niri") {
        programs.niri.enable = true;

        # greetd with the tuigreet front-end. tuigreet runs on the console (no X, no Qt) and
        # launches niri-session, the systemd-managed session that programs.niri registers.
        # --time shows a clock; --remember keeps the last username.
        #
        # Two shapes, chosen by whether my.desktop.extraSessions is empty:
        #
        #   empty      --cmd niri-session. Only the niri session is installed (the
        #              gnome/plasma modules are gated off when niri is selected), so
        #              launching it directly is unambiguous and no picker is needed.
        #   non-empty  --sessions, a picker over the installed .desktop session files.
        #              --remember-session keeps the last choice, so picking niri once means
        #              a normal login stays one Enter. F2 cycles sessions in tuigreet.
        #
        # The path is services.displayManager.sessionData.desktops, the derivation NixOS
        # assembles from every sessionPackage. NOT the system profile and NOT tuigreet's
        # built-in FHS default, and this was got wrong once: the system profile happens to
        # carry niri.desktop (programs.niri puts it there) but NOT plasma.desktop, so a
        # picker aimed at it silently showed one session and the extra session was invisible.
        # Verify after any change to this line by listing that directory and counting the
        # .desktop files against extraSessions.
        services.greetd = {
          enable = true;
          # tuigreet is a TUI on VT1, which is also the console systemd and the kernel
          # write to, so boot output lands on top of the login box. This upstream flag
          # exists for exactly that: it resets and deallocates the VT before the greeter
          # draws. It only cleans what was printed BEFORE the greeter starts. Anything
          # printed after still scribbles (that class is handled per-unit, see the
          # Type=simple note in niri-desktops/niri-desktops.nix), and closing it fully
          # would mean moving the console off VT1 and losing visible boot output.
          useTextGreeter = true;
          settings.default_session = {
            command =
              let
                base = "${pkgs.tuigreet}/bin/tuigreet --time --remember";
              in
              if config.my.desktop.extraSessions == [ ] then
                "${base} --cmd niri-session"
              else
                "${base} --remember-session "
                + "--sessions ${config.services.displayManager.sessionData.desktops}/share/wayland-sessions";
            user = "greeter";
          };
        };
      };
    };
}
