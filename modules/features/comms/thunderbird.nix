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
    {
      osConfig,
      lib,
      pkgs,
      ...
    }:
    let
      # Every Fastmail calendar sits under the one me@example.com login and
      # differs only by the collection UUID in its DAV path, so they are generated
      # rather than spelled out seven times over. Fastmail wants an app password,
      # which Thunderbird prompts for once and keeps in the profile, not in Nix.
      fastmailCalendar =
        {
          collection,
          color,
          readOnly ? false,
        }:
        {
          remote = {
            type = "caldav";
            url = "https://caldav.fastmail.com/dav/calendars/user/me@example.com/${collection}/";
            userName = "me@example.com";
          };
          thunderbird = {
            enable = true;
            inherit color readOnly;
          };
        };

      # Folder-pane label for an account. Home Manager pins
      # accounts.email.accounts.<name>.name to the attribute name and derives the
      # account id from it as sha256(name), so renaming the attribute to relabel an
      # inbox would mint a whole new account: fresh OAuth, fresh mail directory, full
      # re-download. Writing the label pref directly reaches the same place in the UI
      # at none of that cost, which is why the attribute names below stay as slugs and
      # do not match what Thunderbird shows.
      folderName = label: id: { "mail.server.server_${id}.name" = label; };

      # Google's CardDAV path is identical for every login, so the address books are
      # generated the same way. Nothing sets carddav.vcard3 here even though the
      # profile grows one: CardDAVDirectory recognises the googleapis.com prefix on
      # first sync and writes that pref itself.
      googleContacts = address: {
        remote = {
          type = "carddav";
          url = "https://www.googleapis.com/carddav/v1/principals/${address}/lists/default/";
          userName = address;
        };
        thunderbird.enable = true;
      };
    in
    {
      config = lib.mkIf osConfig.my.roles.graphical {
        programs.thunderbird = {
          enable = true;

          # Three-pane proportions, attempt three, the one with receipts. about3Pane.css
          # sizes the window grid from --folderPaneSplitter-width and
          # --messagePaneSplitter-width, but nothing profile-side can reach that
          # document: userChrome.css and userContent.css were both tried and verified
          # dead against about:3pane, and the XUL store only holds pixels, which are
          # right at one window width and wrong at every other.
          #
          # So the override is injected at the platform layer instead. extraAutoConfig
          # adds a default pref that turns off the AutoConfig sandbox, and extraPrefs
          # appends startup JS to the wrapper's mozilla.cfg that registers the rule
          # through nsIStyleSheetService as both an agent sheet and a user sheet.
          # Agent sheets reach chrome documents, and in the cascade a UA-origin
          # !important outranks everything inline, including the widths PaneLayout
          # restores from the XUL store. The rule is deliberately unscoped: if
          # about:3pane reports its underlying chrome:// URL, a @-moz-document URL
          # filter never matches, and these custom properties are inert on every
          # other document, so scoping buys nothing. This is the CCK2-era
          # customization mechanism; the sandbox being off only exposes this cfg
          # file, which Nix owns and ships read-only in the store.
          #
          # The cfg also writes diagnostics to thunderbird-pane-autoconfig.log in
          # the system temp directory: whether the sheets registered at startup,
          # then the 3pane's document URI and the computed variable values once the
          # mail window is up. That file is the ground truth for whether this works.
          #
          # The two dials, both clamp(min, proportion, max) so they track the window
          # between those bounds; the message list takes the remainder, so at full
          # screen the surplus goes to the list, not the reading pane:
          #   folder pane  (account tray)  14rem <= 16% <= 19rem
          #   message pane (reading pane)  26rem <= 40% <= 52rem
          # Errors surface in the Error Console (Ctrl+Shift+J), not silently.
          package = pkgs.thunderbird.override {
            extraAutoConfig = ''
              pref("general.config.sandbox_enabled", false);
            '';
            extraPrefs = ''
              try {
                var paneCc = Components.classes;
                var paneCi = Components.interfaces;
                var paneLog = function (line) {
                  try {
                    var f = paneCc["@mozilla.org/file/directory_service;1"]
                      .getService(paneCi.nsIProperties).get("TmpD", paneCi.nsIFile);
                    f.append("thunderbird-pane-autoconfig.log");
                    var s = paneCc["@mozilla.org/network/file-output-stream;1"]
                      .createInstance(paneCi.nsIFileOutputStream);
                    s.init(f, 0x02 | 0x08 | 0x10, 384, 0);
                    var msg = line + "\n";
                    s.write(msg, msg.length);
                    s.close();
                  } catch (e) {}
                };
                var paneSss = paneCc["@mozilla.org/content/style-sheet-service;1"]
                  .getService(paneCi.nsIStyleSheetService);
                var paneIo = paneCc["@mozilla.org/network/io-service;1"]
                  .getService(paneCi.nsIIOService);
                var paneCss =
                  "body {" +
                  " --folderPaneSplitter-width: clamp(14rem, 16%, 19rem) !important;" +
                  " --messagePaneSplitter-width: clamp(26rem, 40%, 52rem) !important;" +
                  " }";
                var paneUri = paneIo.newURI(
                  "data:text/css;charset=utf-8," + encodeURIComponent(paneCss), null, null);
                paneSss.loadAndRegisterSheet(paneUri, paneSss.AGENT_SHEET);
                paneSss.loadAndRegisterSheet(paneUri, paneSss.USER_SHEET);
                paneLog("cfg ran: agent=" + paneSss.sheetRegistered(paneUri, paneSss.AGENT_SHEET)
                  + " user=" + paneSss.sheetRegistered(paneUri, paneSss.USER_SHEET));
                paneCc["@mozilla.org/observer-service;1"]
                  .getService(paneCi.nsIObserverService)
                  .addObserver({
                    observe: function () {
                      try {
                        var wm = paneCc["@mozilla.org/appshell/window-mediator;1"]
                          .getService(paneCi.nsIWindowMediator);
                        var win = wm.getMostRecentWindow("mail:3pane");
                        if (!win) { paneLog("diag: no mail:3pane window"); return; }
                        win.setTimeout(function () {
                          try {
                            var doc = win.document.getElementById("tabmail")
                              .currentTabInfo.chromeBrowser.contentDocument;
                            var cs = win.getComputedStyle(doc.body);
                            paneLog("diag: uri=" + doc.documentURI
                              + " class=" + doc.body.className
                              + " folderVar=" + cs.getPropertyValue("--folderPaneSplitter-width")
                              + " msgVar=" + cs.getPropertyValue("--messagePaneSplitter-width")
                              + " bodyWidth=" + doc.body.clientWidth);
                          } catch (e) { paneLog("diag error: " + e); }
                        }, 4000);
                      } catch (e) { paneLog("observe error: " + e); }
                    }
                  }, "mail-startup-done", false);
              } catch (e) {
                try { Components.utils.reportError(e); } catch (e2) {}
              }
            '';
          };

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
          thunderbird = {
            enable = true;
            settings = folderName "Gmail";
          };
        };

        # Google Workspace domain, i.e. Gmail under the hood: same preset applies.
        accounts.email.accounts.work = {
          address = "work@example.com";
          realName = "Conner Simmering";
          flavor = "gmail.com";
          thunderbird = {
            enable = true;
            settings = folderName "Work";
          };
        };

        # The remaining accounts send under the alias that matches the address
        # rather than under my own name.
        accounts.email.accounts.alias1 = {
          address = "alias1@example.com";
          realName = "Alias1";
          flavor = "gmail.com";
          thunderbird = {
            enable = true;
            settings = folderName "Alias1";
          };
        };

        accounts.email.accounts.alias2 = {
          address = "alias2@example.com";
          realName = "Alias Two";
          flavor = "gmail.com";
          thunderbird = {
            enable = true;
            settings = folderName "Spare";
          };
        };

        accounts.email.accounts.alias3 = {
          address = "alias3@example.com";
          realName = "Alias Three";
          flavor = "gmail.com";
          thunderbird = {
            enable = true;
            settings = folderName "Copy";
          };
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
            settings =
              id:
              folderName "iCloud" id
              // {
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
          thunderbird = {
            enable = true;
            settings = folderName "CU";
          };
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

        accounts.calendar.accounts.alias2 = {
          remote = {
            type = "caldav";
            url = "https://apidata.googleusercontent.com/caldav/v2/alias2%40example.com/events/";
            userName = "alias2@example.com";
          };
          thunderbird = {
            enable = true;
            color = "#9FE1E7";
          };
        };

        accounts.calendar.accounts.alias3 = {
          remote = {
            type = "caldav";
            url = "https://apidata.googleusercontent.com/caldav/v2/alias3%40example.com/events/";
            userName = "alias3@example.com";
          };
          thunderbird = {
            enable = true;
            color = "#9FE1E7";
          };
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

        # iCloud calendars. Apple hands out per-shard hostnames (p42-caldav here, and
        # a different shard for contacts below) tied to the numeric account id in the
        # path. Apple can move an account between shards, at which point these URLs
        # stop resolving and have to be re-read from a freshly connected profile.
        # The second calendar is named Reminders in iCloud with a trailing U+26A0
        # warning sign; that is dropped here, so this name deliberately differs from
        # what the server reports.
        accounts.calendar.accounts.icloud = {
          remote = {
            type = "caldav";
            url = "https://p42-caldav.icloud.com/0000000000/calendars/home/";
            userName = "icloud@example.com";
          };
          thunderbird = {
            enable = true;
            color = "#1BADF8";
          };
        };

        accounts.calendar.accounts.Reminders = {
          remote = {
            type = "caldav";
            url = "https://p42-caldav.icloud.com/0000000000/calendars/00000000-0000-0000-0000-000000000001/";
            userName = "icloud@example.com";
          };
          thunderbird = {
            enable = true;
            color = "#B14BC9";
          };
        };

        # Fastmail's calendars. Collection UUIDs and colors are copied from the in-app
        # subscriptions these replace; the attribute name is what shows in the calendar
        # list, so it carries the display name rather than a slug.
        accounts.calendar.accounts."Internal Events" = fastmailCalendar {
          collection = "00000000-0000-0000-0000-000000000002";
          color = "#FFCC00";
        };

        accounts.calendar.accounts."Internal Recurring" = fastmailCalendar {
          collection = "00000000-0000-0000-0000-000000000003";
          color = "#f57c00";
        };

        accounts.calendar.accounts."External Events" = fastmailCalendar {
          collection = "00000000-0000-0000-0000-000000000004";
          color = "#02c1fe";
        };

        accounts.calendar.accounts."External Recurring" = fastmailCalendar {
          collection = "00000000-0000-0000-0000-000000000005";
          color = "#0088FF";
        };

        accounts.calendar.accounts."Studio Calendar" = fastmailCalendar {
          collection = "00000000-0000-0000-0000-000000000006";
          color = "#5a7a89";
        };

        accounts.calendar.accounts."US Holidays" = fastmailCalendar {
          collection = "00000000-0000-0000-0000-000000000007";
          color = "#cc73e1";
          readOnly = true;
        };

        # Fastmail's default task collection. Its DAV display name arrives as the
        # literal string DEFAULT_TASK_CALENDAR_NAME, an upstream l10n leak, so it is
        # given a real name here.
        accounts.calendar.accounts."Tasks" = fastmailCalendar {
          collection = "00000000-0000-0000-0000-000000000008";
          color = "#007AFF";
        };

        # Address books. Every one of these arrived in-app named either "Address Book"
        # or "card", which is useless once there are seven of them, so each is named
        # for the account it belongs to instead. Thunderbird keeps a carddav.token
        # beside each entry; that is live sync state rather than configuration and is
        # deliberately not declared.
        accounts.contact.basePath = ".contacts"; # required by accounts.contact; only used for local (non-Thunderbird) storage
        accounts.contact.accounts.gmail = googleContacts "personal@example.com";
        accounts.contact.accounts.work = googleContacts "work@example.com";
        accounts.contact.accounts.alias1 = googleContacts "alias1@example.com";
        accounts.contact.accounts.alias2 = googleContacts "alias2@example.com";
        accounts.contact.accounts.alias3 = googleContacts "alias3@example.com";

        accounts.contact.accounts.fastmail = {
          remote = {
            type = "carddav";
            url = "https://carddav.fastmail.com/dav/addressbooks/user/me@example.com/Default/";
            userName = "me@example.com";
          };
          thunderbird.enable = true;
        };

        # Same per-shard hostname caveat as the iCloud calendars above, on a different
        # shard: contacts answer on p127 where the calendars answer on p42.
        accounts.contact.accounts.icloud = {
          remote = {
            type = "carddav";
            url = "https://p127-contacts.icloud.com/0000000000/carddavhome/card/";
            userName = "icloud@example.com";
          };
          thunderbird.enable = true;
        };
      };
    };
}
