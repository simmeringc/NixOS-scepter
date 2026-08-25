# Brave, added as a second browser 2026-08-23 and the daily one since 2026-08-25: it holds
# the web MIME types (desktop/mime.nix) and Mod+Shift+Return (desktop/niri/config.kdl). Same
# cross-layer shape as chrome.nix: the user-level half installs it, the system-level half
# writes the managed policies.
#
# Brave also runs the --app windows: Fastmail (comms/fastmail.nix) and the WebHID vendor
# pages (input/web-configurators.nix), both moved off Chrome 2026-08-25. Those windows are
# matched by an app-id that contains the browser's own name --
# brave-app.fastmail.com__-Default -- so a browser change is a string change in three files;
# fastmail.nix carries the note. Chrome is still installed and nothing here needs it to be.
#
# Why a second browser at all, having removed one that morning: Chrome's memory behaviour.
# `subsystems/browsers/2026-08-23_chrome-memory-management.md` records that Chrome cannot
# reclaim tab memory on Linux on demand -- five separate mechanisms compiled out, an idle
# timer whose two-hour floor is a compile-time switch. Brave is being measured against that.
#
# What Brave will NOT fix, so nobody re-runs that search: Brave 1.93.129 is Chromium
# 151.0.7922.71 against Chrome's 151.0.7922.75. Same engine build, so every one of those
# findings applies here unchanged. Brave's plausible advantage is not reclaiming more, it is
# allocating less -- Shields keep ad and tracker payloads from being loaded at all, and the
# per-tab cost is where the memory on this machine actually sits (median renderer 126 MiB
# across ~130 tabs). That is the thing to measure, and it is measured by comparing the same
# tab set in both.
#
# Gated on the graphical role, both halves, like chrome.nix. Picked up with no registration:
# hosts consume every name under flake.modules.<class> (flake/dendritic.nix).
{
  flake.modules.homeManager.brave =
    { osConfig, lib, ... }:
    {
      config = lib.mkIf osConfig.my.roles.graphical {
        programs.brave.enable = true;

        # ONE --enable-features switch, carrying the wrapper's flags as well as ours.
        #
        # This is not stylistic. Chromium keeps command line switches in a map rather than
        # merging them, so the last --enable-features on the line wins outright and silently
        # discards every earlier one. The nixpkgs brave wrapper emits
        # --enable-features=AcceleratedVideoDecodeLinuxGL,AcceleratedVideoEncoder
        # UNCONDITIONALLY, before "$@", so a second switch here would turn hardware video
        # decode off -- on a machine whose largest single group of tabs is YouTube, which is
        # precisely backwards. Chrome's wrapper only emits its own switch behind
        # NIXOS_OZONE_WL, which is why chrome.nix can get away with a lone switch and this
        # cannot.
        #
        # Consequence to remember: if nixpkgs ever changes the wrapper's feature list, this
        # line goes stale and drops whatever was added. Re-read
        # `${pkgs.brave}/bin/brave` after a nixpkgs bump. Same if NIXOS_OZONE_WL is ever
        # set, since the wrapper then appends WaylandWindowDecorations to its own list.
        #
        # InfiniteTabsFreezing and LinuxLowMemoryMonitor are ported from chrome.nix so the
        # two browsers are compared on equal settings rather than on different ones; see
        # that file for what each does and why critical_level is moved to 100.
        programs.brave.commandLineArgs = [
          (
            "--enable-features="
            + builtins.concatStringsSep "," [
              "AcceleratedVideoDecodeLinuxGL" # from the nixpkgs wrapper, must be repeated
              "AcceleratedVideoEncoder" # from the nixpkgs wrapper, must be repeated
              "InfiniteTabsFreezing"
              "LinuxLowMemoryMonitor:critical_level/100"
            ]
          )
        ];
      };
    };

  # System: the managed policies. Brave reads /etc/brave/policies/managed rather than
  # Chrome's /etc/opt/chrome/policies/managed (both paths are in the binary; it also reads
  # /etc/chromium/policies). Otherwise the mechanism is identical, including that Home
  # Manager cannot write these, which is why this half is NixOS-level.
  flake.modules.nixos.brave =
    { config, lib, ... }:
    {
      config = lib.mkIf config.my.roles.graphical {
        # Same extension and the same Chrome Web Store id: Brave carries the Chromium
        # extension stack and installs from that store.
        environment.etc."brave/policies/managed/bitwarden.json".text = builtins.toJSON {
          ExtensionInstallForcelist = [
            "nngceckbapebfimnlniiiahkandclblb;https://clients2.google.com/service/update2/crx"
          ];
        };

        # Memory Saver pinned on at maximum savings, matching chrome.nix so the comparison
        # is between browsers rather than between settings. Two hours is the floor and it is
        # compiled in, here as much as there.
        environment.etc."brave/policies/managed/memory-saver.json".text = builtins.toJSON {
          HighEfficiencyModeEnabled = true;
          MemorySaverModeSavings = 2;
        };
      };
    };
}
