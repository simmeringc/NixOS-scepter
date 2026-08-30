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
      config,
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

      # The two pane dials for the 3pane grid override below (see the package
      # comment). Each is a CSS grid track cap, clamp(min, proportion, max), so the
      # pane tracks the window between fixed bounds. The reading pane has no dial:
      # it is the flexible track and takes whatever is left.
      folderPaneWidth = "clamp(14rem, 16%, 19rem)";
      messageListWidth = "clamp(24rem, 30%, 38rem)";

      # Layout Thunderbird keeps in the profile's xulstore.json instead of in prefs,
      # which is why programs.thunderbird.settings cannot reach any of it and why a
      # reinstall used to mean redoing it by hand: the unified toolbar's per-space
      # item list, and the calendar's Find Events (unifinder) pane. Declared here as
      # element id -> attribute -> value under the main window document, and
      # re-asserted at every start by the cfg below, so a fresh profile lands on this
      # layout. The trade-off is that in-app changes to these exact keys revert on the
      # next start; change them here instead. Every other key in xulstore.json (window
      # geometry, tree column widths, pane heights) is untouched and still persists.
      #
      # Values are the literal attribute strings Thunderbird itself would store.
      # "-moz-missing\n" is its sentinel for "attribute absent" (see XULStore.sys.mjs
      # and the MailMigrator calls using the same literal); since XUL booleans are
      # absent-means-off, hidden = absent is how a pane is declared visible.
      attributeAbsent = "-moz-missing\n";
      xulstore = {
        # Unified toolbar, calendar space only: the Find Events toggle and a search
        # bar, centred between two spacers. Spaces absent from this JSON keep their
        # stock toolbar, so mail is left alone.
        unifiedToolbar.state = builtins.toJSON {
          calendar = [
            "spacer"
            "search-bar"
            "unifinder"
            "spacer"
          ];
        };

        # Find Events pane showing, with its splitter. The View menu item and the
        # toolbar button both mirror the pane through one command, and the toggle
        # writes all four of these together, so all four are declared together.
        "bottom-events-box".hidden = attributeAbsent;
        "calendar-view-splitter".hidden = attributeAbsent;
        "calendar_show_unifinder_command".checked = "";
        "calShowUnifinder".checked = "";

        # The range dropdown left of the search box. Stock is P7D, which is why a
        # search for anything beyond a week out comes back empty; "all" is +-100 years
        # (Thunderbird bounds it deliberately, for recurring-event performance).
        "event-filter-menulist".value = "all";
      };

      # The above, flattened into the calls the cfg makes. builtins.toJSON emits a
      # correctly escaped JS string literal, which matters for the \n in the sentinel.
      xulstoreCalls = lib.concatStrings (
        lib.mapAttrsToList (
          id: attrs:
          lib.concatStrings (
            lib.mapAttrsToList (
              attr: value:
              "                        xulSet(${builtins.toJSON id}, ${builtins.toJSON attr}, ${builtins.toJSON value});\n"
            ) attrs
          )
        ) xulstore
      );
    in
    {
      config = lib.mkIf osConfig.my.roles.graphical {
        # Through the application door (security/confinement/). The package is the
        # CUSTOMIZED build programs.thunderbird configures below (read back from its
        # option), never stock pkgs.thunderbird: wrapping stock would silently strip
        # the baked-in autoconfig. The unwrapped copy programs.thunderbird installs
        # for itself loses the launch path to the door's higher-priority entry.
        # No keyring grant on purpose: Gecko keeps mail passwords inside the profile
        # (logins.json + key4.db), which homeRw already covers -- the playbook
        # predicted the keyring would be needed; testing says otherwise.
        my.apps.thunderbird = {
          package = config.programs.thunderbird.package;
          homeRw = [ ".thunderbird" ];
          gpu = true;
          # Gecko single-instance remoting claims a bus name; without owning it a
          # second launch cannot find the first. Exact name AND the wildcard: the
          # proxy's glob grants children of the prefix, not the prefix itself.
          dbusOwn = [
            "org.mozilla.thunderbird"
            "org.mozilla.thunderbird.*"
          ];
          env.MOZ_ENABLE_WAYLAND = "1";
        };

        programs.thunderbird = {
          enable = true;

          # Three-pane proportions, attempt four: same injection, inverted policy.
          # Attempt three's own log proved the mechanism works: the sheets
          # registered and the computed variables on <body> came back as the
          # injected clamp() expressions. What was wrong was the policy. about3Pane
          # lays <body> out as a CSS grid in which the message list is the 1fr
          # track, so capping the folder and reading panes sent the entire surplus
          # to the list: full screen on the LG gave it ~1900px (the "tremendous"
          # middle column) while a narrow niri column squeezed it to ~500px. The
          # two panes the variables named held their clamps exactly; the leftover
          # pane was the one that swung.
          #
          # So the sheet now re-plumbs the vertical-layout grid template itself:
          # the folder pane and the message list are the capped dials (values in
          # the let above), and the reading pane is the flexible track that
          # absorbs the window, which is how mail clients normally behave:
          #   folder pane   (account tray)   14rem <= 16% <= 19rem
          #   message list  (inbox column)   24rem <= 30% <= 38rem
          #   reading pane: the remainder.
          # Splitter drags still write pixels to the XUL store, but this sheet
          # outranks what PaneLayout restores from it, so every start lands on
          # these values: static by design, and dragging a splitter does nothing.
          #
          # Two guards keep stock behavior reachable. Hiding a pane (View >
          # Layout, F8 for the reading pane) works by setting that pane's inline
          # variable to 0px, which an unconditional !important would override
          # into a blank strip, so each rule skips itself via :has() while its
          # pane carries .collapsed-by-splitter. And Account Central swaps in its
          # own grid template, so the re-plumbed template excludes
          # body.account-central.
          #
          # Mechanics unchanged: extraAutoConfig turns off the AutoConfig sandbox,
          # and extraPrefs appends startup JS to the wrapper's mozilla.cfg that
          # registers the rule through nsIStyleSheetService as both an agent sheet
          # and a user sheet; in the cascade their !important outranks the inline
          # widths PaneLayout restores. The sandbox being off only exposes this
          # cfg file, which Nix owns and ships read-only in the store. The cfg
          # logs to thunderbird-pane-autoconfig.log in the system temp dir:
          # registration at startup, then the 3pane's URI and computed grid
          # columns once the mail window is up. That gridCols line (five tracks:
          # folder, splitter, list, splitter, reading) is the ground truth for
          # whether the dials applied. Errors surface in the Error Console
          # (Ctrl+Shift+J), not silently.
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
                                "body:not(:has(#folderPane.collapsed-by-splitter)) {" +
                                " --folderPaneSplitter-width: ${folderPaneWidth} !important;" +
                                " }" +
                                " body.layout-vertical:not(.account-central):not(:has(#messagePane.collapsed-by-splitter)) {" +
                                " grid-template:" +
                                " 'folders folderPaneSplitter threads messagePaneSplitter message' auto" +
                                " / minmax(auto, var(--folderPaneSplitter-width)) min-content" +
                                " minmax(auto, ${messageListWidth}) min-content" +
                                " minmax(auto, 1fr) !important;" +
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
                                            + " gridCols=" + cs.getPropertyValue("grid-template-columns")
                                            + " bodyWidth=" + doc.body.clientWidth);
                                        } catch (e) { paneLog("diag error: " + e); }
                                      }, 4000);
                                    } catch (e) { paneLog("observe error: " + e); }
                                  }
                                }, "mail-startup-done", false);
                            } catch (e) {
                              try { Components.utils.reportError(e); } catch (e2) {}
                            }

                            // Second, independent block: assert the xulstore entries declared in the
                            // let above. This runs on final-ui-startup rather than mail-startup-done
                            // because most of these are XUL persisted attributes, which the main
                            // window applies once while its document is built; by mail-startup-done
                            // that has already happened and a write would only take effect next
                            // start. final-ui-startup is the last topic before the window is opened
                            // and the profile is fully up, so nsIXULStore resolves its file. It
                            // reuses paneLog from the block above rather than opening the log twice,
                            // and degrades to silence if that block threw before defining it.
                            try {
                              var xulCc = Components.classes;
                              var xulCi = Components.interfaces;
                              var xulLog = typeof paneLog === "function" ? paneLog : function () {};
                              xulCc["@mozilla.org/observer-service;1"]
                                .getService(xulCi.nsIObserverService)
                                .addObserver({
                                  observe: function () {
                                    try {
                                      var xulDoc = "chrome://messenger/content/messenger.xhtml";
                                      var xulStore = xulCc["@mozilla.org/xul/xulstore;1"]
                                        .getService(xulCi.nsIXULStore);
                                      var xulWrote = [];
                                      // hasValue as well as getValue: an absent key also reads back
                                      // as "", which is a value we legitimately declare.
                                      var xulSet = function (id, attr, value) {
                                        if (xulStore.hasValue(xulDoc, id, attr)
                                            && xulStore.getValue(xulDoc, id, attr) === value) {
                                          return;
                                        }
                                        xulStore.setValue(xulDoc, id, attr, value);
                                        xulWrote.push(id + "@" + attr);
                                      };
              ${xulstoreCalls}                        xulLog("xulstore: "
                                        + (xulWrote.length ? "wrote " + xulWrote.join(", ") : "already declared"));
                                    } catch (e) { xulLog("xulstore error: " + e); }
                                  }
                                }, "final-ui-startup", false);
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

            # Calendar reminders as real desktop notifications, which is the whole point
            # of this pref and is not the same thing as an ALARM.
            #
            # A calendar alarm (the per-event "remind me 15 minutes before" kind) has
            # exactly one destination in Thunderbird: CalAlarmMonitor.onAlarm() opens
            # chrome://calendar/content/calendar-alarm-dialog.xhtml and nothing else. No
            # pref sends it to org.freedesktop.Notifications, and calendar.alarms.show
            # does not redirect that window, it deletes the reminder. So an alarm can
            # never reach the notification area on its own.
            #
            # This pref drives a SEPARATE path that can. CalAlarmService fires
            # onNotification on this schedule for every event in every subscribed
            # calendar, and CalAlarmMonitor.onNotification() sends it through
            # nsIAlertsService, which on this machine is Noctalia. One entry, 15 minutes
            # before the start; the format is a comma-separated list of ISO durations,
            # each optionally prefixed END: to hang off the end time instead.
            #
            # It fires for EVERY event, not only ones carrying an alarm, which is the
            # trade: blanket coverage instead of per-event timings. The desktop then
            # holds these on screen until they are dismissed by hand
            # (desktop/niri/noctalia-sticky-notifications.nix matches on "Thunderbird").
            "calendar.notifications.times" = "-PT15M";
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
