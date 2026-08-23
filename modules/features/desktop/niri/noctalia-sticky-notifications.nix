# A notification tier that does not go away on its own: matched notifications stay on
# screen until they are dismissed by hand.
#
# Noctalia can already do this and has no way to ask for it. NotificationService's
# calculateDuration() returns -1 ("never expire") when the SENDER passes expireTimeout 0,
# and updateAllProgress() skips any card whose duration is -1, so the popup simply stays.
# That is entirely the sender's call: `notify-send -t 0` is sticky, everything else gets
# lowUrgencyDuration/normalUrgencyDuration/criticalUrgencyDuration (3/8/15s here). Even
# CRITICAL expires, which is the surprise -- freedesktop says critical must persist, and
# Noctalia gives it 15 seconds. So a message you must actually act on is sticky only if
# the program that sent it thought to ask, and most do not.
#
# This patch adds the missing dial: a list of patterns, owned by the repo rather than by
# each sender, that forces duration -1 on match. It is the receiving end of the rule in
# subsystems/notifications/: the notification area is where a message can be seen late and
# dismissed deliberately, and this is how a message earns the right to wait there.
#
# THE MATCH RUNS BEFORE THE EXPIRE-TIMEOUT BRANCH, deliberately. A pattern here is an
# explicit statement that this notification outranks its sender's opinion of how long it
# matters, so it has to beat the sender's own -t rather than lose to it.
#
# THE SECOND PATCH IS WHAT MAKES "UNTIL DISMISSED" TRUE, and without it the first one is a
# lie under load. Popups are capped at maxPopups (5); a new card inserts at index 0 and the
# overflow loop drops index count-1. A sticky card never expires, so it is always the oldest
# card present, so it was always the one thrown away: five later notifications silently
# deleted the one notification that was meant to wait. The patched loop walks past sticky
# cards to find the oldest expiring one, and evicts that instead. When every card is sticky
# there is nothing it may evict, so the list is allowed to grow past maxPopups. That is the
# right way to be wrong here: a pile of cards you have to clear is recoverable, a reminder
# deleted before you saw it is not. Sticky cards therefore need a visible dismiss control,
# which is why noctalia-notifications.nix pins the default (440px) density rather than
# compact.
#
# Pattern syntax is Noctalia's own, from NotificationRulesService.evaluate(): `/regex/`,
# `*glob*`, or a plain case-insensitive substring, tested against "appName summary body".
# Keeping the syntax identical means a pattern worked out in Noctalia's rules editor means
# the same thing here. The GLOB BRANCH IS IMPLEMENTED DIFFERENTLY (indexOf over the runs
# between the stars, rather than upstream's build-a-regex) for one reason: upstream's
# version needs a regex-metacharacter escape whose backslashes and ${ would have to
# survive a Nix string and a bash substitution to reach the QML intact. Same semantics,
# nothing fragile in the path. The regex and substring branches are upstream's, unchanged.
#
# WHY substituteInPlace RATHER THAN A .patch FILE, same reasoning as noctalia-smart-paste.nix:
# the pattern list is generated from Nix, which a static patch cannot carry. --replace-fail
# is the important half -- if a version bump renames or reshapes calculateDuration the build
# fails loudly instead of quietly dropping the tier and leaving every alert to expire in 8
# seconds, which is a failure you would not notice until you missed something. Written
# against noctalia-shell 4.7.7.
#
# Enabled with an empty pattern list this is a no-op: the loop has nothing to test.
#
# Gated behind an option and flipped by the host, the convention this repo uses for every
# patch. Rollback: drop the host flip and rebuild, which restores stock expiry for
# everything.
{
  flake.modules.nixos.desktop =
    { config, lib, ... }:
    let
      cfg = config.my.desktop.niri.stickyNotifications;
    in
    {
      options.my.desktop.niri.stickyNotifications = {
        enable = lib.mkEnableOption "a notification tier that stays on screen until dismissed by hand, chosen by pattern rather than left to each sender (patches noctalia-shell)";

        patterns = lib.mkOption {
          type = lib.types.listOf lib.types.str;
          default = [ ];
          example = [
            "Thunderbird"
            "/backup .*failed/"
            "*disk*"
          ];
          # Tested against the three fields joined as "appName summary body", so a bare
          # app name catches everything that app sends. Narrow it with a summary word
          # when only some of an app's messages deserve to wait.
          description = ''
            Patterns that force a notification to stay until dismissed. Each is a
            `/regex/`, a `*glob*`, or a plain case-insensitive substring, matched
            against the notification's app name, summary and body joined with spaces.
            An empty list leaves every notification on its normal per-urgency expiry.
          '';
        };
      };

      config = lib.mkIf cfg.enable {
        nixpkgs.overlays = [
          (_final: prev: {
            noctalia-shell = prev.noctalia-shell.overrideAttrs (old: {
              postPatch = (old.postPatch or "") + ''
                substituteInPlace Services/System/NotificationService.qml \
                  --replace-fail 'const last = popupModel.get(popupModel.count - 1);' ${lib.escapeShellArg ''
                    // Evict the oldest card that is ALLOWED to leave; never a sticky one.
                    let overflowIdx = popupModel.count - 1;
                                         while (overflowIdx >= 0 && popupState[popupModel.get(overflowIdx).id]?.metadata?.duration === -1)
                                           overflowIdx--;
                                         if (overflowIdx < 0)
                                           break;
                                         const last = popupModel.get(overflowIdx);''} \
                  --replace-fail 'popupModel.remove(popupModel.count - 1);' 'popupModel.remove(overflowIdx);' \
                  --replace-fail 'function calculateDuration(data) {' ${lib.escapeShellArg ''
                    readonly property var stickyPatterns: ${builtins.toJSON cfg.patterns}

                      function isStickyNotification(data) {
                        const haystack = [data.appName || "", data.summary || "", data.body || ""].join(" ");
                        for (let i = 0; i < root.stickyPatterns.length; i++) {
                          const pattern = (root.stickyPatterns[i] || "").trim();
                          if (pattern === "")
                            continue;
                          if (pattern.length >= 3 && pattern.startsWith("/") && pattern.endsWith("/")) {
                            try {
                              if (new RegExp(pattern.slice(1, -1)).test(haystack))
                                return true;
                            } catch (e) {
                              Logger.w("NotificationService", "Invalid sticky regex:", pattern, e);
                            }
                          } else if (pattern.includes("*")) {
                            // Each literal run between the stars, in order, left to right.
                            const parts = pattern.toLowerCase().split("*");
                            const hay = haystack.toLowerCase();
                            let at = 0;
                            let ok = true;
                            for (let p = 0; p < parts.length; p++) {
                              if (parts[p] === "")
                                continue;
                              const found = hay.indexOf(parts[p], at);
                              if (found < 0) {
                                ok = false;
                                break;
                              }
                              at = found + parts[p].length;
                            }
                            if (ok)
                              return true;
                          } else if (haystack.toLowerCase().includes(pattern.toLowerCase())) {
                            return true;
                          }
                        }
                        return false;
                      }

                      function calculateDuration(data) {
                        // Ahead of the expireTimeout branch: a listed pattern outranks
                        // whatever -t the sender chose.
                        if (root.isStickyNotification(data))
                          return -1;
                  ''}
              '';
            });
          })
        ];
      };
    };
}
