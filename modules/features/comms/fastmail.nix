# Fastmail, as a Chrome app window: the web app with no tabs and no address bar, in the
# launcher next to real applications. Same mechanism as the peripheral pages in
# input/web-configurators.nix, kept separate because that module is about WebHID
# configurators and carries the hidraw machinery to match; this is a mailbox.
#
# Chosen over pkgs.fastmail-desktop, which is Fastmail's own Electron build and was
# working here on 1.6.0. The problem is not the app, it is the supply: Fastmail's CDN
# serves only the current release and 404s every older one, and being unfree the package
# is not cached by Hydra. So each Fastmail release breaks the fetch, and a broken fetch
# fails the whole system build -- every rebuild on this machine blocked on an unrelated
# vendor's release cadence until someone re-pins a hash. A URL cannot rot that way.
#
# What the native app had over this: it registered as a mailto: handler, and it shipped
# the Fastmail icon. Thunderbird already owns mailto here, and no installed icon theme
# has a Fastmail icon, so the entry uses the generic mail one. Notifications and offline
# are the web app's service worker either way, so they are unchanged.
#
# Why Fastmail and not another Thunderbird account: the mailbox is alias-heavy, and
# picking a send-from address is the one thing the native client does better than
# Thunderbird identities.
#
# Gated on the graphical role; reads it via osConfig, the same way browsers/chrome.nix
# gates the browser this entry invokes. See profiles/profiles.nix.
{
  flake.modules.homeManager.fastmail =
    { osConfig, lib, ... }:
    {
      config = lib.mkIf osConfig.my.roles.graphical {
        xdg.desktopEntries.fastmail = {
          name = "Fastmail";
          comment = "Fastmail web app in its own window";
          # --app strips the browser chrome. --class is kept for XWayland's WM_CLASS and
          # for nothing else: it does NOT name the window on Wayland, whatever it looks
          # like it should do. See StartupWMClass below.
          exec = "google-chrome-stable --app=https://app.fastmail.com --class=fastmail";
          icon = "internet-mail";
          categories = [
            "Network"
            "Email"
          ];
          # Ties the window back to this entry, so the bar shows the launcher's icon and
          # name rather than treating it as an unrecognised Chrome window.
          #
          # This is the app_id Chrome actually reports, not the --class above: a Chrome
          # --app window on Wayland is named after the web-shortcut desktop file Chrome
          # would generate for the URL, "chrome-" + host + "__" + "-" + profile dir.
          # Measured on the live window (2026-08-23), whose argv carried --class=fastmail
          # and whose app_id was this. It is deterministic from the URL and the profile,
          # so it is as stable as the name --class was supposed to pin. The niri keybind
          # (desktop/niri/config.kdl) matches the same string to focus the window instead
          # of opening a second one; change both together.
          settings.StartupWMClass = "chrome-app.fastmail.com__-Default";
        };
      };
    };
}
