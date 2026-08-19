# Thunderbird mail and calendar client (user app): the FOSS consolidation point for
# mail and calendars. Account *structure* (addresses, servers, calendar URLs) is
# declared here via Home Manager's accounts.* namespace; OAuth tokens and all live
# state stay app-managed inside the Thunderbird profile (secrets
# never in Nix). A future Fastmail account is a second accounts.email.accounts
# entry with flavor = "fastmail.com". Stock look on purpose: a Catppuccin theme was
# tried and reverted (see git history for the policy force_installed pattern, which
# is the working way to declare add-ons here if ever wanted again).
# Gated on the graphical role (GUI app); reads it via osConfig. See profiles/profiles.nix.
{
  flake.modules.homeManager.thunderbird =
    { osConfig, lib, ... }:
    {
      config = lib.mkIf osConfig.my.roles.graphical {
        programs.thunderbird = {
          enable = true;
          # At least one profile must exist for account wiring. Accounts below leave
          # thunderbird.profiles empty, which means "every declared profile", i.e. this one.
          profiles.default.isDefault = true;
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

        # Google Workspace domain, i.e. Gmail under the hood: same preset applies.
        accounts.email.accounts.work = {
          address = "work@example.com";
          realName = "Conner Simmering";
          flavor = "gmail.com";
          thunderbird.enable = true;
        };

        accounts.email.accounts.alias1 = {
          address = "alias1@example.com";
          realName = "Conner Simmering";
          flavor = "gmail.com";
          thunderbird.enable = true;
        };

        # CU Boulder is Office365 via Thunderbird's native Exchange support, not IMAP:
        # the -ews flavor presets the EWS endpoint and OAuth2, matching how the account
        # was originally connected in-app (server type "ews").
        accounts.email.accounts.colorado = {
          address = "school@example.edu";
          realName = "Conner Simmering";
          flavor = "outlook.office365.com-ews";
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

        # The remaining Google calendars, one per mail login above. URLs are copied
        # verbatim from the in-app subscriptions these entries replaced (hence the %40
        # encoding). Each reuses the OAuth token its mail account already holds.
        accounts.calendar.accounts.work = {
          remote = {
            type = "caldav";
            url = "https://apidata.googleusercontent.com/caldav/v2/work%40example.com/events/";
            userName = "work@example.com";
          };
          thunderbird.enable = true;
        };

        accounts.calendar.accounts.alias1 = {
          remote = {
            type = "caldav";
            url = "https://apidata.googleusercontent.com/caldav/v2/alias1%40example.com/events/";
            userName = "alias1@example.com";
          };
          thunderbird.enable = true;
        };

        # Google's generated US-holidays calendar, subscribed under the work login: its
        # "Calendar ID" is an opaque ...@virtual token rather than an address.
        accounts.calendar.accounts.holidays-us = {
          remote = {
            type = "caldav";
            url = "https://apidata.googleusercontent.com/caldav/v2/cln2stbjc4hmgrrcd5i62ua0ctp6utbg5pr2sor1dhimsp31e8n6errfctm6abj3dtmg%40virtual/events/";
            userName = "work@example.com";
          };
          thunderbird.enable = true;
        };
      };
    };
}
