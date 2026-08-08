# Thunderbird mail and calendar client (user app): the FOSS consolidation point for
# mail and calendars. Account *structure* (addresses, servers, calendar URLs) is
# declared here via Home Manager's accounts.* namespace; OAuth tokens and all live
# state stay app-managed inside the Thunderbird profile (README.md §6.3: secrets
# never in Nix). A future Fastmail account is a second accounts.email.accounts
# entry with flavor = "fastmail.com". The look is themed to match the desktop:
# Catppuccin Mocha-blue, pinned below and activated via declared prefs.
# Gated on the graphical role (GUI app); reads it via osConfig. See profiles/profiles.nix.
{
  flake.modules.homeManager.thunderbird =
    {
      osConfig,
      lib,
      pkgs,
      ...
    }:
    let
      # Catppuccin Mocha (blue accent) theme, matching the desktop-wide palette
      # (noctalia Catppuccin-Blue scheme, gtk.nix theme). The project ships prebuilt
      # theme .xpi files in-repo (no releases, not on addons.thunderbird.net), so we
      # pin one by commit. The install filename must be the add-on ID from the xpi's
      # manifest.json, and the share/mozilla path is the layout the HM module's
      # profile-extensions wiring symlinks into the profile.
      catppuccinAddonId = "{f6d05f0c-39a8-5c4d-96dd-4852202a8244}";
      catppuccinMochaBlue =
        pkgs.runCommand "thunderbird-catppuccin-mocha-blue"
          {
            src = pkgs.fetchurl {
              url = "https://raw.githubusercontent.com/catppuccin/thunderbird/0289f3bd9566f9666682f66a3355155c0d0563fc/themes/mocha/mocha-blue.xpi";
              hash = "sha256-ApuqSR6GWY1guajM+laozGNBVMq9BWlcKz16hbeFoLU=";
            };
          }
          ''
            install -Dm644 "$src" \
              "$out/share/mozilla/extensions/{ec8030f7-c20a-464f-9b0e-13a3a9e97384}/${catppuccinAddonId}.xpi"
          '';
    in
    {
      config = lib.mkIf osConfig.my.roles.graphical {
        programs.thunderbird = {
          enable = true;
          # At least one profile must exist for account wiring. Accounts below leave
          # thunderbird.profiles empty, which means "every declared profile", i.e. this one.
          profiles.default = {
            isDefault = true;
            extensions = [ catppuccinMochaBlue ];
            settings = {
              # Auto-enable declaratively installed add-ons (otherwise each needs a
              # manual enable on first start; this is the HM-documented companion pref).
              "extensions.autoDisableScopes" = 0;
              # Pin the active theme to Catppuccin. Written to user.js, so it reasserts
              # on every start: switching themes in-app lasts only until restart, which
              # makes the repo the source of truth for the look (drop this line to
              # hand theme choice back to the app).
              "extensions.activeThemeID" = catppuccinAddonId;
            };
          };
        };

        accounts.email.accounts.gmail = {
          primary = true;
          address = "personal@example.com";
          realName = "Conner Simmering";
          # The gmail flavor presets the IMAP/SMTP hosts, and the HM Thunderbird module
          # then defaults both to OAuth2 (authMethod 10) plus Gmail label/trash handling.
          # The browser consent flow runs in-app on first sync; the token lands in the
          # profile, not in Nix.
          flavor = "gmail.com";
          thunderbird.enable = true;
        };

        # Google Calendar as CalDAV: Thunderbird has no native google_calendar type
        # (the HM module asserts against it and points at this URL form). For the
        # primary calendar the "Calendar ID" in the URL is the address itself.
        # Thunderbird runs the Google OAuth flow on the first refresh.
        accounts.calendar.basePath = ".calendar"; # required by accounts.calendar; only used for local (non-Thunderbird) calendar storage
        accounts.calendar.accounts.gmail = {
          primary = true;
          remote = {
            type = "caldav";
            url = "https://apidata.googleusercontent.com/caldav/v2/personal@example.com/events/";
            userName = "personal@example.com";
          };
          thunderbird.enable = true;
        };
      };
    };
}
