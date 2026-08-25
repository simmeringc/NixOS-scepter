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

  # System: the policies. Brave reads /etc/brave/policies rather than Chrome's
  # /etc/opt/chrome/policies (both paths are in the binary; it also reads
  # /etc/chromium/policies). Otherwise the mechanism is identical, including that Home
  # Manager cannot write these, which is why this half is NixOS-level.
  #
  # TWO subdirectories, and the choice between them is the whole design of this half:
  #
  #   managed/      the setting is forced. The brave://settings control greys out and says
  #                 the browser is managed. Nothing in the profile can move it.
  #   recommended/  the setting is a default. Brave applies it to a profile that has no
  #                 value of its own, and the control stays live and changeable.
  #
  # `recommended` is the right channel for anything that is a preference rather than a
  # constraint, because a greyed control is a dead control. The catch, and it is the one
  # that surprises: a recommendation does NOT overwrite a value the profile already holds.
  # Sending an existing profile somewhere new is a one-time click in brave://settings; the
  # file here is what decides where a FRESH profile lands.
  #
  # What is deliberately NOT here, so nobody searches for a policy that does not exist.
  # Brave 1.93.129 has no policy for any of these, checked against the binary's own string
  # table rather than against the documentation:
  #
  #   - The new tab page's appearance: background image, sponsored-image ads, clock, top
  #     sites, cards, the Brave News layout. All brave.new_tab_page.show_* prefs. The two
  #     NTP policies that DO exist are NewTabPageLocation, which replaces the page with a
  #     URL outright, and NTPCustomBackgroundEnabled.
  #   - Containers, the colour-coded tab isolation: brave.containers.{enabled,list}, so
  #     both the feature and the names given to each container are profile state.
  #   - Shields aggressiveness, fingerprint blocking level, HTTPS upgrade strictness.
  #   - Every toggle under Accessibility: focus highlight, caret browsing, swipe-between-
  #     pages and the copy confirmation are settings.a11y.* prefs. Chromium's
  #     CaretBrowsingEnabled and OverscrollHistoryNavigationEnabled policies are not in
  #     this build; the only accessibility policies present are
  #     AccessibilityImageLabelsEnabled and LiveCaptionEnabled.
  #
  # Those live in Default/Preferences, which Brave rewrites on every shutdown, so
  # declaring them would be a value that loses a race rather than a setting. They are set
  # once by hand and they persist; only a wiped profile loses them.
  #
  # Picture-in-picture is a third case, neither declared nor undeclarable: it is native to
  # Chromium and has no policy because it is a capability rather than a setting. Both
  # video and document PiP are compiled into this build. The Picture-in-Picture extension
  # in the list below came over from Chrome and adds a toolbar button and a hotkey on top
  # of that; it is not what provides the feature.
  #
  # Brave Sync is the same class and worse: the 24-word chain code is generated per chain
  # and stored OSCrypt-encrypted in the profile, and there is no policy for it at all.
  # BraveSyncUrl only points the browser at a different sync server. Joining a chain is
  # manual, permanently; the code belongs in Bitwarden.
  flake.modules.nixos.brave =
    { config, lib, ... }:
    {
      config = lib.mkIf config.my.roles.graphical {
        # Every extension, in one policy, at two different strengths.
        #
        # ExtensionSettings rather than ExtensionInstallForcelist, which is what this file
        # used while Bitwarden was the only entry. The forcelist has exactly one strength:
        # installed and unremovable. ExtensionSettings keys each id to its own
        # installation_mode, so the password manager can be pinned while the five
        # conveniences stay ordinary extensions the browser can disable.
        #
        #   force_installed   auto-installs, cannot be disabled or removed.
        #   normal_installed  auto-installs, behaves like a hand-installed extension
        #                     afterwards. A deliberate uninstall sticks: Chromium records
        #                     it and does not reinstall on the next launch.
        #
        # All six are Chrome Web Store ids and all six install from that store: Brave
        # carries the Chromium extension stack unchanged. All six are already present in
        # the live profile, installed by hand on 2026-08-25 when Brave took over as the
        # daily browser; this file is what puts them back on a machine that has no profile
        # yet, and is not expected to change anything today.
        environment.etc."brave/policies/managed/extensions.json".text = builtins.toJSON {
          ExtensionSettings =
            let
              webStore = "https://clients2.google.com/service/update2/crx";
              pinned = id: {
                name = id;
                value = {
                  installation_mode = "force_installed";
                  update_url = webStore;
                };
              };
              installed = id: {
                name = id;
                value = {
                  installation_mode = "normal_installed";
                  update_url = webStore;
                };
              };
            in
            builtins.listToAttrs [
              # Pinned: the password manager is security infrastructure and must not be
              # able to drift off, the same reason it was the first thing this file did.
              (pinned "nngceckbapebfimnlniiiahkandclblb") # Bitwarden Password Manager

              # Installed but yours to switch off.
              (installed "fcoeoabgfenejglbffodgkkbkcdhcgfn") # Claude
              (installed "kbfnbcaeplbcioakkpcpgfkobkghlhen") # Grammarly
              (installed "ponfpcnoihfmfllpaingbgckeeldkhle") # Enhancer for YouTube
              (installed "fkkcefhhadenobhjnngfdahhlodolkjg") # Goodreads ratings for Amazon
              (installed "hkgfoiooedgoejojocmhlaklaeopbecg") # Picture-in-Picture (by Google)
            ];
        };

        # Telemetry off, and nothing else. Every Brave feature stays on by choice --
        # Rewards, Wallet, VPN, Leo, News, Talk, Tor -- so the policies that would remove
        # them (BraveRewardsDisabled, BraveWalletDisabled, BraveVPNDisabled,
        # BraveAIChatEnabled, BraveNewsDisabled, BraveTalkDisabled, TorDisabled) are all
        # absent on purpose. This file is about what leaves the machine, not about which
        # parts of the browser exist.
        #
        # managed/ rather than recommended/ because a telemetry channel that can drift
        # back on is not off. These three grey out their brave://settings toggles, which
        # is the intended outcome.
        #
        # BraveP3AEnabled is Brave's own analytics -- "Privacy-Preserving Product
        # Analytics", on by default, and the profile had accumulated some forty p3a_*
        # counters across new tabs, Leo, News and ad blocking before this was written.
        # Privacy-preserving describes the aggregation, not the absence of a transmission.
        #
        # BraveStatsPingEnabled is the separate daily usage ping that counts the install
        # as active. MetricsReportingEnabled is the inherited Chromium crash-and-usage
        # channel; Brave points it at its own endpoint rather than Google's, and it is off
        # by default here, but it is stated so the default is not what is holding it.
        #
        # The last two are the address bar, which is the highest-volume channel of the set
        # because it sees a request per keystroke rather than per session.
        #
        # SearchSuggestEnabled=false is "Improve search suggestions": with it on, what you
        # type in the address bar goes to the default search engine before you press
        # enter, so every partial query is transmitted. Off, suggestions come only from
        # local history. Already off in the profile; declared so it stays that way and so
        # a fresh profile does not start with it on.
        #
        # BraveWebDiscoveryEnabled=false is Web Discovery Project, which contributes
        # search and browsing data back to Brave Search. Off by default and off in the
        # profile, stated for the same reason.
        environment.etc."brave/policies/managed/telemetry.json".text = builtins.toJSON {
          BraveP3AEnabled = false;
          BraveStatsPingEnabled = false;
          MetricsReportingEnabled = false;
          SearchSuggestEnabled = false;
          BraveWebDiscoveryEnabled = false;
        };

        # Brave's own password, address and payment managers, off. Bitwarden is the single
        # place credentials live on this machine, and it is force-installed a few lines up;
        # a second store that fills the same forms is a second place a secret can end up
        # and a second thing to keep in sync.
        #
        # managed/ rather than recommended/ for the same reason the extension is pinned:
        # the point is that these cannot come back, so a greyed control is the outcome
        # rather than a cost. Turning off Brave's manager does nothing to the Bitwarden
        # extension, which fills forms through its own content script and never touches
        # these prefs.
        #
        # PasswordManagerEnabled kills the save-password prompt and the built-in store.
        # PasswordLeakDetectionEnabled is the breach check, which is moot with no stored
        # passwords but is stated because it is a network call made on your behalf.
        #
        # AutofillAddressEnabled and AutofillCreditCardEnabled are "Save and fill
        # addresses" and "Save and fill payment methods"; the second also covers the
        # "Save security codes" CVC toggle underneath it. PaymentMethodQueryEnabled is the
        # third one on that page, "Allow sites to check if you have payment methods
        # saved", which is a fingerprinting surface rather than a convenience: it answers
        # a question the site asks about you before you have chosen to pay for anything.
        #
        # All five were already off in the profile. Declared so they stay off and so a
        # fresh profile does not start with Brave's managers on, which is the default.
        environment.etc."brave/policies/managed/autofill.json".text = builtins.toJSON {
          PasswordManagerEnabled = false;
          PasswordLeakDetectionEnabled = false;
          AutofillAddressEnabled = false;
          AutofillCreditCardEnabled = false;
          PaymentMethodQueryEnabled = false;
        };

        # Preferences, in recommended/ so every one of these stays clickable. See the
        # header for what that channel does and for the one-time-click caveat on a profile
        # that already holds a value.
        environment.etc."brave/policies/recommended/defaults.json".text = builtins.toJSON {
          # Downloads land in ~/inbox, which is where things that still need sorting go on
          # this machine; ~/Downloads is left to whatever else writes there.
          #
          # The path is spelled out because Brave's policy path variables cannot build it.
          # DownloadDirectory does expand ${user_name}, ${machine_name}, ${documents} and
          # ${profile}, but the binary carries no ${home} and no ${users}, and an
          # unrecognised variable is not an error -- it is taken literally, so a guess
          # creates a directory named after the guess. A literal path matches what
          # base/nh.nix and base/nixos-manager.nix already do for the same reason.
          DownloadDirectory = "/home/simmeringc/inbox";

          # No "where should this go?" dialog. Already the live behaviour; stated so a
          # fresh profile inherits it rather than re-deriving it.
          PromptForDownloadLocation = false;

          # 5 = open the New Tab page. The other values are 1, restore the last session,
          # and 4, open the RestoreOnStartupURLs list.
          #
          # The live profile holds 1 and a recommendation does not overwrite an existing
          # value, so this one needs the radio button clicked once to take effect now.
          RestoreOnStartup = 5;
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
