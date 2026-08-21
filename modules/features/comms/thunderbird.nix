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
          profiles.default = {
            isDefault = true;
            # Folder-pane order, named by the attribute names below (not addresses).
            # Local Folders is deliberately absent: unlisted entries land after these,
            # and naming it would hardcode Thunderbird's generated "account1" key.
            accountsOrder = [
              "gmail"
              "icloud"
              "work"
              "colorado"
              "alias1"
              "alias2"
              "alias3"
            ];
          };

          # New-mail notifications off, for every account and every profile. On Linux
          # these two prefs are the whole surface: MailNotificationManager gates the
          # desktop alert on show_alert and the sound on play_sound, and there is no
          # per-account toggle behind either. The show_badge and show_tray_icon_always
          # prefs sitting beside them are read only on Windows and animate_dock_icon
          # only on macOS, so setting them here would be dead weight.
          settings = {
            "mail.biff.show_alert" = false;
            "mail.biff.play_sound" = false;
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

        # Google Workspace domain, i.e. Gmail under the hood: same preset applies.
        accounts.email.accounts.work = {
          address = "work@example.com";
          realName = "Conner Simmering";
          flavor = "gmail.com";
          thunderbird.enable = true;
        };

        # The remaining accounts send under the alias that matches the address
        # rather than under my own name.
        accounts.email.accounts.alias1 = {
          address = "alias1@example.com";
          realName = "Alias1";
          flavor = "gmail.com";
          thunderbird.enable = true;
        };

        accounts.email.accounts.alias2 = {
          address = "alias2@example.com";
          realName = "Alias Two";
          flavor = "gmail.com";
          thunderbird.enable = true;
        };

        accounts.email.accounts.alias3 = {
          address = "alias3@example.com";
          realName = "Alias Three";
          flavor = "gmail.com";
          thunderbird.enable = true;
        };

        # iCloud has no HM flavor, so the servers are spelled out. The values match
        # what Thunderbird's own autoconfig produced when this account was added
        # in-app: IMAP over TLS on 993, SMTP over STARTTLS on 587 with a normal
        # password. iCloud requires an app-specific password, which Thunderbird
        # prompts for and stores in the profile.
        accounts.email.accounts.icloud = {
          address = "icloud@example.com";
          realName = "Conner Simmering";
          # iCloud's IMAP takes the bare Apple ID while its SMTP wants the full
          # address. Home Manager has one userName for both, so IMAP gets the option
          # and the SMTP username is corrected in thunderbird.settings below.
          userName = "personal";
          imap = {
            host = "imap.mail.me.com";
            port = 993;
          };
          smtp = {
            host = "smtp.mail.me.com";
            port = 587;
            tls.useStartTls = true;
          };
          thunderbird = {
            enable = true;
            settings = id: {
              "mail.smtpserver.smtp_${id}.username" = "icloud@example.com";
            };
          };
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
