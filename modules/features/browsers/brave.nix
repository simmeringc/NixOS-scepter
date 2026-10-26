# Brave, added as a second browser 2026-08-23 and THE ONLY browser since 2026-08-25, when
# Chrome was uninstalled and browsers/chrome.nix deleted. It holds the web MIME types
# (desktop/mime.nix) and Mod+Shift+Return (desktop/niri/config.kdl). Cross-layer in one
# file: the user-level half installs it, the system-level half writes the policies.
#
# Brave also runs the --app windows: Fastmail (comms/fastmail.nix) and the WebHID vendor
# pages (input/web-configurators.nix), both moved off Chrome 2026-08-25. Those windows are
# matched by an app-id that contains the browser's own name --
# brave-app.fastmail.com__-Default -- so a browser change is a string change in three files;
# fastmail.nix carries the note. Nothing here needs Chrome, which is gone.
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
# Gated on the graphical role, both halves. Picked up with no registration: hosts consume
# every name under flake.modules.<class> (flake/dendritic.nix).
{
  flake.modules.homeManager.brave =
    {
      osConfig,
      pkgs,
      lib,
      ...
    }:
    {
      config = lib.mkIf osConfig.my.roles.graphical {
        programs.brave.enable = true;

        # ONE --enable-features switch, carrying the nixpkgs wrapper's flags as well as ours.
        #
        # This is not stylistic. Chromium keeps command line switches in a map rather than
        # merging them, so the last --enable-features on the line wins outright and silently
        # discards every earlier one. The nixpkgs brave wrapper emits
        # --enable-features=AcceleratedVideoDecodeLinuxGL,AcceleratedVideoEncoder
        # UNCONDITIONALLY, before "$@", so a second switch here would turn hardware video
        # decode off -- on a machine whose largest single group of tabs is YouTube, which is
        # precisely backwards. Ours land last and so win: --add-flags on the outer wrapper
        # passes them through the inner one's "$@", after its own.
        #
        # Consequence to remember: if nixpkgs ever changes the wrapper's feature list, this
        # line goes stale and drops whatever was added. Re-read
        # `${pkgs.brave}/bin/brave` after a nixpkgs bump. Same if NIXOS_OZONE_WL is ever
        # set, since the wrapper then appends WaylandWindowDecorations to its own list.
        #
        # LinuxLowMemoryMonitor subscribes Brave to the org.freedesktop.LowMemoryMonitor
        # signal published by base/low-memory-monitor, which is the only thing on desktop
        # Linux that can tell a Chromium it is short of memory. critical_level/100 maps that
        # daemon's "low" rung (published at 15% MemAvailable) onto Brave's CRITICAL, because
        # the stock threshold is 255 -- an OOM-is-imminent reading that arrives long after
        # earlyoom would have killed the browser.
        #
        # MEASURED 2026-08-25 under a real 105-tab session, which is the first time this had
        # ever been under load: the daemon fired, Brave shed 5 GiB with renderer count flat
        # (a cache purge, not tab discarding), and PSI some-avg10 went 14.6 -> 0.0 at
        # unchanged availability. Nothing was killed. See
        # `subsystems/browsers/2026-08-25_brave-memory-measured.md`.
        #
        # InfiniteTabsFreezing WAS here and was REMOVED the same day, having been measured
        # inert: with num_protected_tabs=5 it should have left ~120 of 127 renderers silent,
        # and left two. No 60-second thaw cadence appeared in the burst-gap distribution
        # either. The flag was verifiably on the command line, so it was being requested and
        # doing nothing. Do not re-add it without re-measuring.
        #
        # Brave is the one light thing on a dark desktop. THIS IS HALF THE ANSWER; the
        # other half is profile state and is not declarable here. Both are needed, and
        # neither shows any effect without the other, which is what made this confusing.
        #
        #   here            GTK_THEME=Adwaita:light, per process. Governs the light/dark
        #                   the WEB CONTENT sees, i.e. prefers-color-scheme.
        #   in the profile  extensions.theme.system_theme = 1, "Use GTK" rather than
        #                   "Classic" in brave://settings/appearance. Governs the BROWSER
        #                   UI -- tab strip, toolbar, bookmarks bar. On Classic (0, and the
        #                   value this profile held) the UI deliberately ignores GTK
        #                   entirely, so the wrapper moved the page and left the toolbar
        #                   dark. Set once by hand on 2026-08-27, like every other profile
        #                   setting this file documents rather than declares.
        #
        # What does NOT work, so nobody spends the morning on it again: Brave's own
        # "Brave colors" dropdown. Its pref (brave.dark_mode in Local State) was written
        # directly to each of its values with the browser closed, and the browser came up
        # dark on both. Chromium's browser.theme.color_scheme is likewise inert here. Every
        # one of these was checked by screenshotting the toolbar, because the obvious probe
        # -- what prefers-color-scheme a page reports -- answers for the content and says
        # nothing about the UI, and reading the wrong one costs hours.
        #
        # Per process is the whole point. desktop/gtk.nix declares the session's Catppuccin
        # Mocha base and gtk-application-prefer-dark-theme, and that stays: the desktop is
        # dark and only Brave is not. Adwaita:light rather than a light Catppuccin because
        # gtk.nix builds the Mocha flavour alone and nothing packages a Latte here, and
        # because Adwaita ships with GTK and so cannot be uninstalled out from under this.
        #
        # symlinkJoin rather than overrideAttrs: this repacks a 318 MB prebuilt, and
        # touching its derivation would cost the binary-cache hit for the whole thing on
        # every nixpkgs bump. Symlinks and a second wrapper cost nothing.
        #
        # The flags below moved here from programs.brave.commandLineArgs and had to. Home
        # Manager applies that option as `cfg.package.override { commandLineArgs = ...; }`,
        # and a symlinkJoin carries no `override`, so setting both is an eval error rather
        # than a merge. The wrapper owns them now; the option must stay unset.
        #
        # The name has to parse to "brave". Home Manager derives the profile directory and
        # the native-messaging-host paths from `pname or parseDrvName name`, and a name it
        # does not recognise falls back by luck rather than by design. "brave-${version}"
        # parses to exactly "brave", which is what BraveSoftware/Brave-Browser depends on.
        programs.brave.package = pkgs.symlinkJoin {
          name = "brave-${pkgs.brave.version}";
          paths = [ pkgs.brave ];
          nativeBuildInputs = [ pkgs.makeWrapper ];
          postBuild = ''
            wrapProgram $out/bin/brave \
              --set GTK_THEME Adwaita:light \
              --add-flags "${
                "--enable-features="
                + builtins.concatStringsSep "," [
                  "AcceleratedVideoDecodeLinuxGL" # from the nixpkgs wrapper, must be repeated
                  "AcceleratedVideoEncoder" # from the nixpkgs wrapper, must be repeated
                  "LinuxLowMemoryMonitor:critical_level/100"
                ]
              }"

            # Wrapping the binary is not enough on its own, and this is the half that a
            # wrapper quietly gets wrong. Both desktop entries name the UNWRAPPED binary by
            # absolute store path, not `brave` off PATH, so every launch that goes through
            # a .desktop file -- the app grid, and the web MIME types this browser holds in
            # desktop/mime.nix, which is how a link from another app opens -- would step
            # around the wrapper and come up dark. Only a terminal launch and the niri
            # keybind, which resolve `brave` through PATH, would have been light.
            #
            # symlinkJoin leaves these as symlinks into the original package, so they have
            # to be materialised before they can be edited. Repoint every reference at the
            # wrapper, which covers Exec on all four actions and TryExec with it.
            for f in $out/share/applications/*.desktop; do
              src=$(readlink -f "$f")
              rm "$f"
              sed "s|${pkgs.brave}/bin/brave|$out/bin/brave|g" "$src" > "$f"
            done
          '';
        };

        # EXTENSIONS ARE NOT MANAGED HERE, and that is the settled answer rather than a
        # gap. Three mechanisms were tried on 2026-08-25 and every one of them cost
        # something; the record in subsystems/browsers/2026-08-25_brave-settings.md has the
        # detail, and the short version is:
        #
        #   ExtensionInstallForcelist / ExtensionSettings  a policy OWNS what it installs.
        #     Removing the policy uninstalls the extension, even one installed by hand
        #     first, which emptied Default/Extensions here. Neither installing mode leaves
        #     a Remove button or drops the "Installed by your administrator" label.
        #   programs.brave.extensions                      writes the profile's External
        #     Extensions directory, which Brave never reads: that provider is gated on
        #     CHROMIUM_BRANDING and Brave is a branded build. Accepted, plausible, inert.
        #   a postInstall into the package's own extensions/ dir  the one path that Brave
        #     does scan on Linux, but it costs the binary-cache hit for a 318 MB package
        #     and was never observed installing anything.
        #
        # The profile handles this instead, and it is the right layer: Brave Sync carries
        # `extensions` and `extension_settings` as sync types, so the browser already
        # replicates them. Nix adding a fourth mechanism on top would be a second source of
        # truth for state the browser is already keeping.
      };
    };

  # System: the policies. Brave reads /etc/brave/policies rather than Chrome's
  # /etc/opt/chrome/policies (both paths are in the binary; it also reads
  # /etc/chromium/policies). Otherwise the mechanism is identical, including that Home
  # Manager cannot write these, which is why this half is NixOS-level.
  #
  # TWO subdirectories, and everything here is in the second one:
  #
  #   managed/      the setting is forced. The brave://settings control greys out, grows a
  #                 briefcase icon and says the browser is managed. Nothing in the profile
  #                 can move it.
  #   recommended/  the setting is a default. Brave applies it to a profile that has no
  #                 value of its own, and the control stays live and changeable.
  #
  # NOTHING ON THIS MACHINE BELONGS IN managed/, and the reasoning is worth keeping because
  # this file used it for three days and it was wrong. Enterprise policy exists so an
  # administrator can constrain someone else's browser. Here the administrator and the user
  # are one person, so a forced setting has nobody on the other side of it: the only person
  # it can ever stop is the person who wrote it, at the moment they want to change their
  # mind. That is not a safety property, it is a locked door with the key inside. Memory
  # Saver was pinned this way and the result was a greyed radio group in brave://settings
  # that could not be touched without a rebuild.
  #
  # So the rule for this file: declare the DEFAULT, never the CONSTRAINT. Nix decides where
  # a fresh profile starts; the person driving decides where it goes from there.
  #
  # The catch that comes with recommended/, and it is the one that surprises: a
  # recommendation does NOT overwrite a value the profile already holds. Sending an
  # existing profile somewhere new is a one-time click in brave://settings; the file here
  # is what decides where a FRESH profile lands.
  #
  # Second catch, and it is the one that decides what this file can contain at all: NOT
  # EVERY POLICY ACCEPTS THE RECOMMENDED LEVEL. A policy is marked can_be_recommended or it
  # is not, and one that is not is IGNORED when it appears here -- not applied as mandatory,
  # not warned about, just dropped. So "declare it as a default" is unavailable for a large
  # part of the policy list, and the choice for those is only ever lock-it or leave-it.
  #
  # Left, every time. That decision is recorded in
  # `subsystems/browsers/2026-08-25_brave-settings.md`, which also carries the checklist of
  # what to click by hand on a fresh profile, since that list is now longer than this file.
  #
  # Verified against Chromium's and Brave's policy_definitions sources on 2026-08-25 rather
  # than against the documentation, which does not publish the flag. Every Brave-specific
  # policy -- the whole BraveSoftware group, without exception -- is mandatory-only, which
  # is why nothing named Brave* is declared here despite plenty of them being useful.
  #
  # Recommendable, and so usable here:  PasswordManagerEnabled, AutofillAddressEnabled,
  #   AutofillCreditCardEnabled, DownloadDirectory, RestoreOnStartup, SearchSuggestEnabled,
  #   MetricsReportingEnabled.
  # Mandatory-only, and so deliberately absent:  HighEfficiencyModeEnabled,
  #   MemorySaverModeSavings, PromptForDownloadLocation, PasswordLeakDetectionEnabled,
  #   PaymentMethodQueryEnabled, BraveP3AEnabled, BraveStatsPingEnabled,
  #   BraveWebDiscoveryEnabled, DefaultBraveAdblockSetting,
  #   DefaultBraveFingerprintingV2Setting, DefaultBraveHttpsUpgradeSetting,
  #   BraveGlobalPrivacyControlEnabled.
  #
  # When adding an entry, check the flag first and then confirm at brave://policy, which
  # lists every policy with its level and flags the ignored ones.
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
  # video and document PiP are compiled into this build, which is why the extension that
  # used to sit over it was dropped -- see the extension list in the user half above.
  #
  # Brave Sync is the same class and worse: the 24-word chain code is generated per chain
  # and stored OSCrypt-encrypted in the profile, and there is no policy for it at all.
  # BraveSyncUrl only points the browser at a different sync server. Joining a chain is
  # manual, permanently; the code belongs in Bitwarden.
  flake.modules.nixos.brave =
    { config, lib, ... }:
    let
      ingest = config.my.security.manager.ingest;
    in
    {
      config = lib.mkIf config.my.roles.graphical {
        # Extensions are NOT here. They install as ordinary extensions from the user half
        # above, through Chromium's External Extensions directory, so that every one of
        # them can be disabled and removed like any other. The ExtensionSettings policy
        # this file used until 2026-08-25 could not offer that: its gentler mode,
        # normal_installed, still hides the Remove button and still labels the row
        # "Installed by your administrator". See the user half for the full reasoning.

        # The two telemetry channels that can be defaulted rather than forced.
        #
        # MetricsReportingEnabled is the inherited Chromium crash-and-usage channel; Brave
        # points it at its own endpoint rather than Google's.
        #
        # SearchSuggestEnabled is "Improve search suggestions", which is the address bar
        # and so the highest-volume channel of the set: with it on, what you type goes to
        # the default search engine before you press enter, so every partial query is
        # transmitted, not one report per session. Off, suggestions come from local
        # history only.
        #
        # Brave's OWN telemetry is not here and cannot be: BraveP3AEnabled,
        # BraveStatsPingEnabled and BraveWebDiscoveryEnabled are all mandatory-only, so
        # declaring them would either grey their toggles or, at this level, do nothing at
        # all. P3A is the one that matters -- "Privacy-Preserving Product Analytics", ON
        # by default, and the profile had accumulated some forty p3a_* counters across new
        # tabs, Leo, News and ad blocking before anyone looked. Privacy-preserving
        # describes the aggregation, not the absence of a transmission.
        #
        # All three are off in the live profile and stay off; they are simply set by hand,
        # and the subsystem record carries them so a fresh profile can be put back.
        environment.etc."brave/policies/recommended/telemetry.json".text = builtins.toJSON {
          MetricsReportingEnabled = false;
          SearchSuggestEnabled = false;
        };

        # Brave's own password, address and payment managers, off. Bitwarden is the single
        # place credentials live on this machine; a second store that fills the same forms
        # is a second place a secret can end up and a second thing to keep in sync.
        #
        # recommended/, not managed/. Turning off Brave's manager does nothing to the
        # Bitwarden extension either way -- it fills through its own content script and
        # never reads these prefs -- so the only thing managed/ would buy is preventing
        # the one person here from re-enabling a password store on purpose.
        #
        # PasswordManagerEnabled kills the save-password prompt and the built-in store.
        # AutofillAddressEnabled and AutofillCreditCardEnabled are "Save and fill
        # addresses" and "Save and fill payment methods"; the second also covers the "Save
        # security codes" CVC toggle underneath it.
        #
        # Two neighbours on those same pages are mandatory-only and so are set by hand
        # instead: PasswordLeakDetectionEnabled, the breach check, which is moot with no
        # stored passwords but is still a network call made on your behalf; and
        # PaymentMethodQueryEnabled, "Allow sites to check if you have payment methods
        # saved", which is a fingerprinting surface rather than a convenience -- it
        # answers a question the site asks about you before you have chosen to pay.
        #
        # All five were already off in the profile. The three here are declared so a fresh
        # profile does not start with Brave's managers on, which is the default.
        environment.etc."brave/policies/recommended/autofill.json".text = builtins.toJSON {
          PasswordManagerEnabled = false;
          AutofillAddressEnabled = false;
          AutofillCreditCardEnabled = false;
        };

        # Preferences, in recommended/ so every one of these stays clickable. See the
        # header for what that channel does and for the one-time-click caveat on a profile
        # that already holds a value.
        environment.etc."brave/policies/recommended/defaults.json".text = builtins.toJSON {
          # Downloads land in the ingest staging tree (security-manager/ingest-scan.nix),
          # outside $HOME, so no thumbnailer, indexer, sync client or backup sees a file
          # before it is scanned with security-manager-ingest-sandbox and copied out by
          # hand. ~/inbox, the target until 2026-10-25, is the fallback when the ingest
          # toolchain is off, because Brave cannot create a directory under /var/lib.
          #
          # The fallback is spelled out because Brave's policy path variables cannot build
          # it. DownloadDirectory does expand ${user_name}, ${machine_name}, ${documents}
          # and ${profile}, but the binary carries no ${home} and no ${users}, and an
          # unrecognised variable is not an error -- it is taken literally, so a guess
          # creates a directory named after the guess. A literal path matches what
          # base/nh.nix and base/nixos-manager.nix already do for the same reason.
          DownloadDirectory =
            if ingest.enable && config.my.security.manager.updates.enable then
              "${ingest.stateDir}/downloads"
            else
              "${config.my.user.home}/inbox";

          # PromptForDownloadLocation, the "ask where to save each file" dialog, would
          # belong right here and cannot: it is mandatory-only. Off in the profile, and in
          # the subsystem record with the rest of the by-hand list.

          # 5 = open the New Tab page. The other values are 1, restore the last session,
          # and 4, open the RestoreOnStartupURLs list.
          #
          # The live profile holds 1 and a recommendation does not overwrite an existing
          # value, so this one needs the radio button clicked once to take effect now.
          RestoreOnStartup = 5;
        };

        # MEMORY SAVER IS NOT DECLARED, and it is the most surprising absence here given
        # that measuring memory is why Brave was installed. HighEfficiencyModeEnabled and
        # MemorySaverModeSavings are both mandatory-only, so the only two things this file
        # could do are force it -- which greyed the entire Memory section of
        # brave://settings, on/off switch and all three savings radios, briefcase icons
        # and no way to try Balanced for an afternoon -- or nothing.
        #
        # Nothing, deliberately, 2026-08-25. This is the one setting whose right value is
        # an open question on this machine, so of everything here it is the worst possible
        # candidate for freezing behind a rebuild.
        #
        # It is therefore set by hand and the subsystem record carries the value. Nothing
        # else holds it: performance_tuning was {} in the profile while the policy was
        # doing the work, so this went from forced-on to genuinely unset the moment the
        # policy left, rather than falling back to a stored preference.
        #
        # Two levers to remember if it is ever revisited. TabDiscardingExceptions takes
        # URLBlocklist patterns and exempts one site, which beats lowering the savings
        # level for every tab -- but it is mandatory-only too. TotalMemoryLimitMb, which
        # discards on crossing a byte ceiling, is the lever this would rather use and does
        # not exist on Linux at all: Windows and Mac only.
      };
    };
}
