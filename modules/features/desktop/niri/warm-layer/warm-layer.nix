# The warm layer: the evening white this workspace actually runs at, held on the output
# gamma ramps above the calibrated base. Derivation and every measured constant live in
# subsystems/color-management/2026-08-21_lived-white-match.md; this module is that
# document's rebuild list - package the holder, ship the toggle - made real.
#
# THREE LAYERS TOUCH THE GLASS AND THEY ARE NOT THE SAME THING:
#
#   panel        DDC VCP 0x10/0x12, resident in the monitor  -> device-manager
#   warm layer   wlr gamma ramps, one client at a time       -> THIS MODULE
#   calibration  DEGAMMA -> CTM -> GAMMA in the patched niri -> srgb-clamp/
#
# The calibration is what makes color CORRECT and is not a preference. The warm layer is
# the preference, and it is the only one of the three that had no control surface until
# now: it lived in a hand-typed systemd-run against a binary in a scratch directory.
#
# TWO ENGINES, ONE HOLDER. zwlr_gamma_control_v1 admits exactly one client per output, so
# gamma-hold and wlsunset can never both run:
#
#   gamma-hold   per-channel multipliers R/G/B. Two axes, so it can hold a white that is
#                both warm and untinted. Meter-exact against the MacBook's lived white
#                (True Tone + f.lux) at 0.9854 / 0.6762 / 0.4046. Solved on glass
#                2026-08-26 for the Mac's white AND its luminance at once -- three
#                multipliers against x, y and cd/m2, which is exactly determined. Lands
#                41.77 cd/m2 at 0.4554,0.4109 against the Mac's 41.80 at 0.4557,0.4108.
#                Red is NO LONGER at unity: hitting an exact luminance between two OSD
#                notches means trimming from the notch above, and that costs red its pin.
#   wlsunset     one temperature dial, driven by Noctalia's night light
#                (noctalia-nightlight.nix). One axis, so its best match still misses y by
#                +0.0072 - a green tint, visible in a side-by-side of whites. Kept as the
#                fallback engine because it is what every other machine understands.
#
# THE STATE FILE IS THE SEAM. ~/.config/niri/warm-layer: the FIRST line names the
# engine and its default:
#
#   off            no warm layer; the calibrated base alone
#   night-light    wlsunset, at the temperature this module declares
#   <r> <g> <b>    gamma-hold with those multipliers
#   (missing)      the measured default below - same "missing means the good state" rule
#                  the srgb-clamp mode file uses
#
# Lines after the first are PER-OUTPUT overrides, `<output> <r> <g> <b>` (e.g.
# `HDMI-A-2 1.0 1.0 1.0` to leave the TV unwarmed). They apply only under the
# gamma-hold engine, are preserved across engine switches, and a malformed one is
# dropped with a warning rather than taking the login down.
#
# A connector named in `outputDefaults` below has a DECLARED resting state: when the
# state file carries no override line for it, it holds the declared multipliers
# instead of following the global default. A runtime override always wins, so the
# per-output dial still works on these outputs; "follow the dial" returns them to
# the declared state, not to the global warmth.
#
# device-manager writes it and switches engines; the two login units below read it and
# reproduce whatever it says. So a relogin no longer resets the white, which is what
# the lived-white doc had to warn about.
#
# The meter (Calibrite Display Pro HL) is going back. The defaults here cannot be
# re-measured on this hardware - change them by dead reckoning along the ladders in the
# results doc, never by picking round numbers.
{
  flake.modules.nixos.warm-layer =
    { lib, ... }:
    {
      options.my.desktop.niri.warmLayer = {
        enable = lib.mkEnableOption "the warm layer (gamma-hold ramps, with Noctalia's wlsunset night light as the fallback engine)";

        # Strings, not floats: these are measured constants and their trailing digits are
        # meaningful. Nix would render 0.6762 as 0.676200, which reads like precision
        # nobody measured.
        red = lib.mkOption {
          type = lib.types.str;
          default = "0.9854";
          description = "Red multiplier held on the encoded ramp. Below unity since 2026-08-26: it is the headroom that lets the layer trim OSD 21 down onto the Mac's exact luminance.";
        };

        green = lib.mkOption {
          type = lib.types.str;
          default = "0.6762";
          description = "Green multiplier. Solved on glass 2026-08-26 for the Mac's white and luminance together; the measured anchors are tabulated in the lived-white doc.";
        };

        blue = lib.mkOption {
          type = lib.types.str;
          default = "0.4046";
          description = "Blue multiplier. Solved on glass 2026-08-26 for the Mac's white and luminance together; the measured anchors are tabulated in the lived-white doc.";
        };

        nightTemp = lib.mkOption {
          type = lib.types.str;
          default = "3144";
          description = ''
            wlsunset INPUT temperature for the fallback engine, in Kelvin. Nominal, not
            panel output: 3144 in measures ~2760 K out on this calibrated base. The
            closest one axis gets to the lived white.
          '';
        };

        outputDefaults = lib.mkOption {
          type = lib.types.attrsOf (
            lib.types.strMatching "[0-9]+(\\.[0-9]+)? [0-9]+(\\.[0-9]+)? [0-9]+(\\.[0-9]+)?"
          );
          default = { };
          example = {
            "HDMI-A-2" = "1.0 1.0 1.0";
          };
          description = ''
            Declared per-output resting multipliers, `"<r> <g> <b>"` by connector name.
            A connector listed here holds these values whenever the state file has no
            override line for it, instead of following the global default above. Runtime
            overrides (device-manager warmth-* --output) always win; "follow the dial"
            returns the connector here.
          '';
        };
      };
    };

  flake.modules.homeManager.warm-layer =
    {
      osConfig,
      lib,
      pkgs,
      ...
    }:
    let
      # `or` defaults for the standalone Home Manager path, like the other niri modules.
      cfg = osConfig.my.desktop.niri.warmLayer or { };
      enabled = cfg.enable or false;

      # Declared per-output defaults, rendered as state-file-shaped lines so the hold
      # script pushes them through the same validator as runtime override lines.
      declaredDefaults = lib.concatStringsSep "\n" (
        lib.mapAttrsToList (n: v: "${n} ${v}") (cfg.outputDefaults or { })
      );

      # gamma-hold: a zwlr_gamma_control_manager_v1 client that holds per-channel
      # multipliers on every output and reverts them by exiting. Written for the
      # calibration work and packaged here so it stops living in a scratch directory.
      # The protocol XML is wlroots', not wayland-protocols'; wayland-scanner turns it
      # into the header the source includes plus the glue that defines the interface
      # symbols, so both invocations are required.
      gammaHold = pkgs.stdenv.mkDerivation {
        pname = "gamma-hold";
        version = "1.0.0";

        dontUnpack = true;

        nativeBuildInputs = [
          pkgs.pkg-config
          pkgs.wayland-scanner
        ];
        buildInputs = [ pkgs.wayland ];

        buildPhase = ''
          runHook preBuild
          xml=${pkgs.wlr-protocols}/share/wlr-protocols/unstable/wlr-gamma-control-unstable-v1.xml
          wayland-scanner client-header "$xml" wlr-gamma-control-unstable-v1-client-protocol.h
          wayland-scanner private-code  "$xml" wlr-gamma-control-unstable-v1-protocol.c
          # -I. so the source's quoted include finds the header generated here rather
          # than beside the .c, which lives read-only in the store.
          $CC -O2 -Wall -Wextra -o gamma-hold \
            ${./gamma-hold.c} wlr-gamma-control-unstable-v1-protocol.c \
            -I. $(pkg-config --cflags --libs wayland-client)
          runHook postBuild
        '';

        installPhase = ''
          runHook preInstall
          install -Dm755 gamma-hold "$out/bin/gamma-hold"
          runHook postInstall
        '';

        meta = {
          description = "Hold per-channel gamma multipliers on every Wayland output";
          mainProgram = "gamma-hold";
          platforms = lib.platforms.linux;
        };
      };

      # Read the state file, decide whether this engine holds anything, and exec into
      # gamma-hold if it does. Runs at login and again on every `systemctl --user restart
      # gamma-hold`, which is how device-manager applies a new value.
      #
      # Validation is not decoration. This file survives relogins, so a state file of
      # zeros would hold a black screen through every future login with no way back that
      # does not involve a text editor in a TTY. Anything that does not parse as three
      # multipliers in [0.05, 1.0] loses to the measured default.
      holdScript = pkgs.writeShellApplication {
        name = "warm-layer-hold";
        runtimeInputs = [
          gammaHold
          pkgs.coreutils
          pkgs.gawk
        ];
        text = ''
          fallback="${cfg.red or "0.9854"} ${cfg.green or "0.6762"} ${cfg.blue or "0.4046"}"
          state="''${XDG_CONFIG_HOME:-$HOME/.config}/niri/warm-layer"

          want="$fallback"
          [ -r "$state" ] && want="$(head -n1 "$state" | tr -d '\r')"

          # Match the ENGINE WORD, not the whole line: `night-light 3300` carries its
          # kelvin (device-manager writes that form so a runtime temperature survives
          # relogin), and a whole-line match would fall through to the multiplier
          # parse, hold the default ramps, and fight the wlsunset that the night-light
          # sync is simultaneously starting.
          case "$want" in
            off | "off "* | night-light | "night-light "*)
              echo "warm-layer: engine is ''${want%% *}; gamma-hold holds nothing" >&2
              exit 0
              ;;
          esac

          parsed="$(awk -v s="$want" 'BEGIN {
            n = split(s, a, /[ \t]+/)
            if (n != 3) exit 1
            for (i = 1; i <= 3; i++) {
              if (a[i] !~ /^[0-9]+(\.[0-9]+)?$/) exit 1
              if (a[i] + 0 > 1.0) a[i] = 1.0
              if (a[i] + 0 < 0.05) exit 1
            }
            printf "%s %s %s", a[1], a[2], a[3]
          }')" || parsed=""

          if [ -z "$parsed" ]; then
            echo "warm-layer: $state does not name three multipliers in [0.05, 1.0]; holding the measured default instead" >&2
            parsed="$fallback"
          fi

          # One validator for every override-shaped line, state-file and declared
          # alike: `<output> <r> <g> <b>`, multipliers in [0.05, 1.0], rendered as
          # the NAME:r:g:b argument gamma-hold takes.
          validate_ovr() {
            awk -v s="$1" 'BEGIN {
              n = split(s, a, /[ \t]+/)
              if (n != 4) exit 1
              if (a[1] !~ /^[A-Za-z0-9-]+$/) exit 1
              for (i = 2; i <= 4; i++) {
                if (a[i] !~ /^[0-9]+(\.[0-9]+)?$/) exit 1
                if (a[i] + 0 > 1.0) a[i] = 1.0
                if (a[i] + 0 < 0.05) exit 1
              }
              printf "%s:%s:%s:%s", a[1], a[2], a[3], a[4]
            }'
          }

          # Per-output override lines (2+): validated like the default, one bad line is
          # dropped rather than fatal - an override must never cost the whole layer.
          args=()
          if [ -r "$state" ]; then
            while IFS= read -r line; do
              [ -n "$line" ] || continue
              ovr="$(validate_ovr "$line")" ||
                { echo "warm-layer: ignoring bad override line: $line" >&2; continue; }
              args+=("$ovr")
            done < <(tail -n +2 "$state" | tr -d '\r')
          fi

          # Declared resting states (outputDefaults): applied only to connectors the
          # state file does not already override - the runtime dial always wins.
          while IFS= read -r line; do
            [ -n "$line" ] || continue
            for a in "''${args[@]}"; do
              case "$a" in "''${line%% *}":*) continue 2 ;; esac
            done
            ovr="$(validate_ovr "$line")" ||
              { echo "warm-layer: ignoring bad declared default: $line" >&2; continue; }
            args+=("$ovr")
          done <<<"${declaredDefaults}"

          read -r r g b <<<"$parsed"
          exec gamma-hold "$r" "$g" "$b" "''${args[@]}"
        '';
      };
    in
    {
      config = lib.mkIf enabled {
        # On PATH as well as in the unit: the operator A/B tests a white by running two
        # of these by hand, and a tool only in runtimeInputs resolves for the script and
        # for nobody else, which the quickshell style guide records as a trap paid for twice.
        home.packages = [ gammaHold ];

        # graphical-session.target, not noctalia-shell: this needs the Wayland socket and
        # nothing else. Same binding as the scanout revive oneshot next door.
        #
        # gamma-hold exits non-zero when no output accepts ramps, which is what "started
        # a beat before the compositor" looks like, so it retries - but bounded, per the
        # style guide's rule on retries. Ten tries in a minute is a slow session; the
        # eleventh would be a broken one, and a broken one should stay stopped and
        # visible in the app rather than respawn forever.
        systemd.user.services.gamma-hold = {
          Unit = {
            Description = "Hold the measured warm-white gamma ramps (gamma-hold, niri session)";
            PartOf = [ "graphical-session.target" ];
            # graphical-session.target is reached by EVERY desktop, not just this one, so a
            # unit wanted by it starts under any of them. niri is the only desktop installed
            # as of 2026-08-27, which makes this defensive rather than load-bearing today --
            # it stopped being load-bearing when Plasma was removed, and it earned its place
            # while Plasma was here: the whole niri stack came up over Plasma's panel.
            # Kept because the failure it prevents is silent and the cost is one line.
            ConditionEnvironment = "XDG_CURRENT_DESKTOP=niri";
            # Belt and braces, because the condition alone is not sound: it reads the
            # systemd USER MANAGER environment, and that manager outlives the session. If a
            # different desktop fails to overwrite XDG_CURRENT_DESKTOP the stale "niri" is
            # still there and the condition passes. Requisite checks live state instead --
            # it fails the unit when niri.service is not ALREADY active and, unlike
            # Requires, never starts it. niri.service is Before=graphical-session.target, so
            # it is always active by the time these run in a real niri session.
            Requisite = [ "niri.service" ];
            After = [ "graphical-session.target" ];
            StartLimitIntervalSec = 60;
            StartLimitBurst = 10;
          };
          Install.WantedBy = [ "graphical-session.target" ];
          Service = {
            Type = "simple";
            ExecStart = "${holdScript}/bin/warm-layer-hold";
            Restart = "on-failure";
            RestartSec = 3;
          };
        };
      };
    };
}
