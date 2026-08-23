# Firefox (user-level, via Home Manager). Moved off the system-level NixOS
# programs.firefox so the browser and its profile config live in the user environment
# alongside the other apps. Gated on the graphical role (GUI app); reads it via osConfig.
# See profiles/profiles.nix.
#
# Bitwarden is used as the browser extension (not a desktop app; see the password-manager
# decision and passwords/keepassxc.nix). It is installed declaratively through Firefox's
# enterprise policy engine (policies.ExtensionSettings), which fetches the signed .xpi from
# addons.mozilla.org at activation. This avoids pulling in the NUR firefox-addons input just
# for one extension; the trade-off is the extension is not pinned in the Nix store (it
# auto-updates from AMO like a normally-installed add-on). force_installed keeps it present
# and unremovable from the Firefox UI, which is the declarative intent (switch to
# normal_installed to allow toggling it off).
#
# The prefs below ride the same policy engine rather than a declared profile: Firefox's
# Preferences policy accepts any pref under a fixed prefix allowlist, and both "media." and
# "browser." are on it (allowedPrefixes in browser/omni.ja, checked against 153.0.3).
# Declaring programs.firefox.profiles just to set a couple of prefs would put this module in
# charge of profiles.ini and the whole profile directory, which is a much larger claim than a
# default is worth. See subsystems/window-management/2026-08-17_media-pip-across-workspaces.md.
{
  flake.modules.homeManager.firefox =
    { osConfig, lib, ... }:
    {
      config = lib.mkIf osConfig.my.roles.graphical {
        programs.firefox = {
          enable = true;

          # Bitwarden password manager. The key is Bitwarden's Firefox add-on UUID.
          policies.ExtensionSettings."{446900e4-71c2-419f-a6a7-df9c091e268b}" = {
            install_url = "https://addons.mozilla.org/firefox/downloads/latest/bitwarden-password-manager/latest.xpi";
            installation_mode = "force_installed";
          };

          # Picture-in-picture opens ITSELF when you switch away from a tab playing video,
          # which is the macOS behaviour and the only PiP default Firefox 153 ships wrong for
          # it (false; keyboard-controls, display-text-tracks, auto-close and the urlbar
          # button are all already true, so setting them here would be noise).
          #
          # Status "default" and not "locked": this sets what the pref starts as and leaves
          # about:config and the PiP UI free to change it. A locked pref is for policy, and
          # this is a preference.
          #
          # niri does the other half. config.kdl floats the resulting window and
          # desktop/niri/sticky-windows/ keeps it on the lane you are looking at.
          policies.Preferences."media.videocontrols.picture-in-picture.enable-when-switching-tabs.enabled" = {
            Value = true;
            Status = "default";
          };

          # Drop the least-recently-used tab when the system is short on memory, instead
          # of holding every tab's renderer forever. Clicking a dropped tab reloads it,
          # keeping scroll position and form state; a few web apps reset instead, which
          # is the whole cost of this.
          #
          # Firefox ships this true on Windows and macOS and false on Linux (checked
          # against 153.0.3: the preprocessed greprefs for this build carry
          # browser.tabs.unloadOnLowMemory = false). That difference is why the same
          # tab count behaves so much better on a Mac, and it is the single reason this
          # machine's Firefox held 25 live content processes at 4.6 GB.
          #
          # It works here: the Linux implementation drives unloading off PSI
          # (nsIAvailableMemoryWatcherTestingLinux / setPSIPathForTesting in libxul),
          # reading the same /proc/pressure/memory this kernel already exposes. A tab
          # must also be idle for browser.tabs.min_inactive_duration_before_unload,
          # which is 10 minutes and left at its default: shorter would start dropping
          # tabs that are still part of what you are actively doing.
          #
          # Default, not locked, for the same reason as the prefs above.
          policies.Preferences."browser.tabs.unloadOnLowMemory" = {
            Value = true;
            Status = "default";
          };

          # TradingView's web alerts may post desktop notifications without asking again.
          #
          # Firefox's transport was never the problem: its nixpkgs wrapper carries
          # libnotify, so alerts.useSystemBackend (true on Linux by default) reaches
          # Noctalia the moment a site is allowed to speak. What was missing was consent.
          # permissions.sqlite held no desktop-notification row for any origin at all --
          # not an Allow, not a Block -- so the browser had simply never been granted the
          # permission and had never delivered a single notification.
          #
          # Allow, not BlockNewRequests: this pre-seeds one origin and leaves every other
          # site on the normal prompt, which is the behaviour worth keeping. The origin is
          # the scheme-and-host form the permission manager stores, and www is part of it
          # (https://tradingview.com would be a different origin and would not match the
          # chart tabs, which all load under www).
          #
          # Only the web app is covered here. The desktop app is a separate delivery path
          # with its own fault; see trading/tradingview.nix.
          policies.Permissions.Notifications.Allow = [ "https://www.tradingview.com" ];

          # Downloads land in ~/inbox, the same tray yt-dlp writes to (media/yt-dlp.nix),
          # instead of ~/Downloads. ${home} is expanded by the policy engine, not by Nix.
          #
          # Both halves are needed. DefaultDownloadDirectory only seeds browser.download.dir,
          # and Firefox reads that pref only when browser.download.folderList is 2 ("custom");
          # it ships as 1, meaning the XDG downloads directory
          # (DownloadIntegration.getPreferredDownloadsDirectory, checked against 153.0.3).
          #
          # Defaults, not the DownloadDirectory policy: that one locks the path and greys out
          # the picker in Settings. Same default-vs-locked reasoning as the pref above.
          policies.DefaultDownloadDirectory = "\${home}/inbox";
          policies.Preferences."browser.download.folderList" = {
            Value = 2;
            Status = "default";
          };
        };
      };
    };
}
