# Google Chrome (official, proprietary) + the Bitwarden extension. NOT the default browser
# since 2026-08-25: Brave took the web MIME types and Mod+Shift+Return (browsers/brave.nix).
# Chrome stays for what is still wired to it by app-id -- the Fastmail --app window
# (comms/fastmail.nix) and the WebHID vendor pages (input/web-configurators.nix) -- and for
# the Claude Code browser extension, which is installed in this profile and not in Brave's.
# Cross-layer feature in one file: the user-level half installs the browser; the system-level
# half writes the managed policies that force-install the extension and pin Memory Saver on.
#
# Why the split: Google Chrome on Linux loads extensions only from a system-managed
# enterprise policy directory (/etc/opt/chrome/policies/managed), which Home Manager cannot
# write. Its programs.google-chrome.extensions option even asserts against being set on
# Linux for exactly this reason. So the package goes in at the user level and the extension
# goes in as a NixOS managed-policy file.
#
# Why Chrome and not Firefox: WebHID decided it. Firefox does not implement the API and has
# no plan to, and the hardware here is configured through it -- the NuPhy keyboard's
# configurator at nuphy.io is the case that forced a second browser to exist at all. Running
# two browsers to cover one API meant two profiles, two extension stores and two sets of
# defaults for one person's browsing, so Firefox was removed 2026-08-23 and Chrome took the
# whole job. See subsystems/browsers/2026-08-23_chrome-only.md.
#
# That argument does not keep Chrome here now. Brave is Chromium and implements WebHID too,
# so no web API needs this package. What holds Chrome in place is the app-id strings other
# modules match on and the browser extension in this profile; both are portable to Brave,
# neither has been ported. Until they are, removing Chrome breaks the Fastmail keybind, the
# configurator windows and the browser extension.
#
# Unfree license, permitted by nixpkgs.config.allowUnfree (base/nix.nix).
#
# The default-browser half is not here. Chrome claims the web types through its own desktop
# entry, and which claimant wins is a MIME question rather than a package one, so the pin
# lives with the other pins in desktop/mime.nix -- where it now names Brave.
#
# Gated on the graphical role, both halves: HM reads osConfig.my.roles.graphical, NixOS
# reads config.my.roles.graphical. See profiles/profiles.nix.
{
  # User: the browser itself. Prefer the programs.* module over a bare package;
  # it provides the package and writes Chrome's config. extensions is intentionally
  # not set here (unusable on Linux, see header); the extension comes from the policy below.
  flake.modules.homeManager.chrome =
    { osConfig, lib, ... }:
    {
      config = lib.mkIf osConfig.my.roles.graphical {
        programs.google-chrome.enable = true;

        # Freeze every tab outside the few most recently used, which is the only lever here
        # that acts on a tab count rather than on a clock. The Memory Saver policy in the
        # NixOS half discards on a two hour idle timer, and two hours is a long time to
        # carry a hundred-odd live renderers when the machine has 30 GiB.
        #
        # Freezing suspends a tab's JavaScript and background work and purges what it can;
        # unlike a discard it keeps the renderer, so it returns less memory per tab but
        # costs no reload when the tab comes back. Audible tabs and active calls are exempt,
        # silent audio is not. num_protected_tabs tunes how many stay live if the default
        # proves too tight.
        #
        # A command line switch rather than a policy because Chrome exposes no policy for
        # this: it is chrome://flags/#infinite-tabs-freezing, which is per-profile state and
        # so not declarative. Experimental, and an unrecognised feature name is ignored in
        # silence rather than refused, so confirm it took at chrome://version.
        #
        # Setting NIXOS_OZONE_WL breaks this. The nixpkgs wrapper emits its own
        # --enable-features=WaylandWindowDecorations when that variable and WAYLAND_DISPLAY
        # are both set, and Chrome keeps switches in a map rather than merging them, so the
        # last --enable-features on the line wins outright. This one is last, so it would
        # silently drop the Wayland features. The variable is unset here and the branch does
        # not fire; if it is ever turned on, the two lists have to be merged into one switch.
        #
        # LinuxLowMemoryMonitor is the other half of base/low-memory-monitor, which
        # publishes the org.freedesktop.LowMemoryMonitor signal this subscribes to. Without
        # it Chrome has no way to learn the machine is short of memory on Linux and its
        # pressure discarder, which is enabled by default, never runs.
        #
        # critical_level/100 is the policy choice. The daemon speaks the published
        # freedesktop levels (50 medium, 100 low, 255 critical) and Chrome compares them
        # against its own two thresholds, of which the stock critical is 255 -- an
        # OOM-is-imminent reading that arrives far too late to be useful, and well after
        # earlyoom would have killed the browser outright. Moving it to 100 makes the
        # daemon's "low" rung critical to Chrome, which matters because Chrome only
        # discards tabs on critical and does nothing but trim caches on moderate.
        programs.google-chrome.commandLineArgs = [
          "--enable-features=InfiniteTabsFreezing,LinuxLowMemoryMonitor:critical_level/100"
        ];
      };
    };

  # System: force-install the Bitwarden extension via a Chrome managed policy. Chrome reads
  # /etc/opt/chrome/policies/managed/*.json on Linux; ExtensionInstallForcelist auto-installs
  # and pins each "<id>;<update-url>". nngceckbapebfimnlniiiahkandclblb = Bitwarden Password
  # Manager (the official Chrome Web Store extension).
  flake.modules.nixos.chrome =
    { config, lib, ... }:
    {
      config = lib.mkIf config.my.roles.graphical {
        environment.etc."opt/chrome/policies/managed/bitwarden.json".text = builtins.toJSON {
          ExtensionInstallForcelist = [
            "nngceckbapebfimnlniiiahkandclblb;https://clients2.google.com/service/update2/crx"
          ];
        };

        # Memory Saver, forced on and at its most aggressive. Same managed-policy channel as
        # the extension above, its own file because it is its own concern.
        #
        # Why a policy and not the chrome://settings/performance toggle: that toggle is profile
        # state, so it is not declarative and does not survive a profile reset. Both keys apply
        # without a browser restart.
        #
        # HighEfficiencyModeEnabled turns Memory Saver on. MemorySaverModeSavings only takes
        # effect once it is on: 2 = maximum savings, the shortest idle time before a background
        # tab is discarded. A discarded tab keeps its place in the tab strip and reloads when
        # clicked. Set to maximum because this machine runs hundreds of tabs against 30 GiB of
        # RAM, where Chrome at its default is the largest consumer on the system by a wide
        # margin and discards essentially nothing.
        #
        # The cost is reload latency and re-fetch traffic on return, and any unsaved state in a
        # discarded tab is lost. When one site must never be discarded, add it to
        # TabDiscardingExceptions here (URLBlocklist pattern format) rather than lowering the
        # savings level for every tab.
        #
        # Both keys grey out their chrome://settings/performance controls as managed. That is
        # intended for the on/off -- Memory Saver must not be able to drift back off -- and it
        # means the savings level is changed here and nowhere else.
        #
        # TotalMemoryLimitMb, which discards on crossing a byte ceiling, is the lever this
        # would rather use and is deliberately absent: Windows and Mac only.
        environment.etc."opt/chrome/policies/managed/memory-saver.json".text = builtins.toJSON {
          HighEfficiencyModeEnabled = true;
          MemorySaverModeSavings = 2;
        };
      };
    };
}
