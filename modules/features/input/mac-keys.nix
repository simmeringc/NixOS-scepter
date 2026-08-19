# macOS-style keyboard everywhere, via xremap (application-aware). This is the "for true
# everywhere-including-terminal behavior, an app-aware tool (xremap) is still the answer" path that
# input/input-remapper.nix and input/caps-hyper.nix point to. Enable per host with
# my.input.macKeys.enable.
#
# One daemon, six jobs (job 5 is retired; see below):
#   1. Caps Lock -> Hyper (Ctrl+Alt+Shift+Super): the same Karabiner "Hyper key" caps-hyper.nix
#      builds with keyd. Global (no app filter), so the Hyper+1..5 screenshot binds in
#      desktop/niri/config.kdl keep firing from every app. modmap remaps CapsLock to the four
#      modifiers held-while-held; tapped alone it emits them briefly, a harmless no-op (never a
#      real Caps Lock toggle), exactly like the keyd layer it replaces.
#   2. Super (Cmd) copy/paste/cut/select-all/undo EVERYWHERE: Super+C/V/Shift+V/X/A/Z(+Shift) ->
#      Ctrl+... so a browser or file manager copies with Super+C like macOS does. GHOSTTY IS
#      EXEMPTED by app-id (com.mitchellh.ghostty): in a terminal Ctrl+C is SIGINT and Ctrl+Z is
#      suspend, so a blind Super->Ctrl would be actively harmful there; ghostty instead binds
#      Super+C/V/Shift+V natively (dev/shell/ghostty.nix). niri frees Mod+C/V/Shift+V so the
#      compositor never swallows them first (desktop/niri/config.kdl).
#   3. Mac-style arrow navigation: Alt+Left/Right -> Ctrl+Left/Right (skip words, macOS
#      Option+arrow) and Alt+Shift+Left/Right -> Home/End (line start/end). macOS uses
#      Cmd+arrow for line jumps, but Super+Left/Right is niri's column focus, so the line
#      jumps sit on Alt+Shift instead. Global including ghostty: Ctrl+arrow and Home/End are
#      the standard Linux nav chords shells and TUIs already understand. Trade-offs: browser
#      back/forward loses the Alt+Left/Right shortcut, and Alt+Shift+arrow no longer extends
#      a selection word-wise.
#   4. Mac browser back/forward: Super+[ / Super+] -> Alt+Left / Alt+Right (Cmd+[ / Cmd+] on
#      macOS), scoped by app-id to browsers only. Because xremap runs before the compositor,
#      this shadows niri's Mod+BracketLeft/Right consume-or-expel while a browser is focused;
#      to consume/expel a browser window, focus its neighbor and use the opposite direction.
#      Everywhere else the brackets still reach niri untouched.
#   5. (dropped 2026-08-18, after one day) Mac reopen-closed: Super+Shift+T/N ->
#      Ctrl+Shift+T/N, the browser tab/window undo chords. Removed so the browser undo is
#      simply the native Ctrl+Shift+T/N pressed directly, and so Super+Shift+T reaches
#      niri again - it now carries the desktop-level reopen (config.kdl Mod+Shift+T,
#      wslayout undo), which this rewrite would otherwise swallow in every app but ghostty.
#      The number stays so job 6's name keeps meaning job 6.
#   6. Escape as a SECOND dictation trigger, alongside Right Ctrl. voxtype's config takes
#      exactly one key, so a second trigger cannot live there; this is a dual-role modmap
#      instead. Pressing Escape asserts RightCtrl at once - the key voxtype already waits on
#      - so a HOLD dictates with no delay and the app sees no Escape at all while you talk.
#      Release quickly with nothing pressed in between and xremap emits the real Esc.
#
#      Its cost is one micro-recording per TAPPED Escape: the assert happens before anything
#      can know it was a tap, so a few milliseconds of audio get transcribed to nothing. That
#      flashes the OSD and briefly ducks other audio. It is the same harmless blip LEFTCTRL
#      used to produce on every Ctrl shortcut, except Escape is pressed far less often.
#
#      An earlier version of this job (2026-08-18, replaced the same day) rewrote Escape to
#      F13 outright and moved a real Escape onto Hyper+Escape. That taxed every bare Escape -
#      Noctalia popups, leaving fullscreen video, niri's overview, every TUI - to buy a
#      trigger key. A backtick version (Grave -> F13) was tried and reverted before it, for
#      the same reason plus the in-game console key. Dual-role keeps the key.
#
# SYNTHETIC CTRL IS ALWAYS LEFT CTRL, AND THAT IS WHAT KEEPS RIGHT CTRL FREE FOR DICTATION.
# voxtype's hold-to-talk listens for KEY_RIGHTCTRL (ai/voxtype/config.toml) on the very event
# stream this daemon emits into: xremap grabs the physical keyboards exclusively, so voxtype
# can only hear xremap's virtual output and cannot filter synthetic Ctrl out by device. So
# every rule here that synthesizes Ctrl emits Ctrl_L, and the Caps->Hyper modmap asserts
# LeftCtrl, leaving a physical RIGHT Ctrl press as the only thing on the machine that can
# start dictation. Apps and niri cannot tell the sides apart (xkb maps both to the Control
# modifier), so no shortcut behaviour changes from the choice.
#
# THE SIDES ARE LOAD-BEARING. Flip either one and dictation fires on every Cmd+C (or on every
# Hyper chord, which is worse: Hyper is held). This ran the other way round - synthetic
# Ctrl_R, PTT on LEFTCTRL - until 2026-08-18, and the reason for the swap is that Ctrl became
# the hand that presses browser shortcuts, so the old arrangement recorded constantly. A
# physical Left Ctrl is now an ordinary Ctrl that records nothing.
#
# Why it REPLACES keyd rather than running beside it: app-awareness needs the focused window's
# app-id, which xremap reads over niri's IPC (NIRI_SOCKET) via the niri feature compiled into
# pkgs.xremap.niri; keyd has no window awareness and cannot do this. Two evdev grabbers fight over
# the keyboard (caps-hyper.nix flags exactly this), so xremap takes over the Caps->Hyper job too,
# and my.input.capsHyper must be off wherever macKeys is on (asserted below). `exact_match` makes
# each Super+<key> rule fire ONLY on that exact chord, so niri's relocated Mod+Ctrl+C /
# Mod+Ctrl+Space still pass through to the compositor untouched (a Super+C rule would otherwise also
# match Super+Ctrl+C).
#
# Runs as a systemd USER service, not system (keyd is system): it needs the per-session NIRI_SOCKET
# + Wayland env, and the user already has /dev/input + /dev/uinput access through the input/uinput
# groups that ai/voxtype/voxtype.nix grants (the same access pkgs.dotool uses). Bound to
# graphical-session.target so it starts with niri, inherits that env, and restarts on failure.
{
  flake.modules.nixos.mac-keys =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.my.input.macKeys;

      # xremap built with the niri feature (app-id detection over NIRI_SOCKET). nixpkgs' default
      # xremap is the wlroots variant, whose foreign-toplevel focus detection is unreliable on
      # niri; the niri variant queries niri's own IPC, which reports com.mitchellh.ghostty exactly.
      xremapPkg = pkgs.xremap.niri;

      # xremap config (YAML). Generated from this attrset so the mapping lives here, in git.
      configFile = (pkgs.formats.yaml { }).generate "xremap-mac-keys.yml" {
        # Job 1: Caps -> Hyper. Held CapsLock asserts all four modifiers at once.
        # LeftCtrl, not RightCtrl, so holding Hyper never reads as voxtype's PTT (see header).
        modmap = [
          {
            name = "caps-lock-to-hyper";
            remap.CapsLock = [
              "LeftCtrl"
              "LeftAlt"
              "LeftShift"
              "LeftMeta"
            ];
          }
          # Job 6: Escape as a SECOND dictation trigger, without taking Escape away.
          # Dual-role via held/alone: pressing it asserts RightCtrl immediately, which is
          # exactly what voxtype's listener waits for (ai/voxtype/config.toml), so a hold
          # dictates with no delay and the app never sees an Escape while you talk. Release
          # it quickly with nothing pressed in between and xremap emits the real Esc instead.
          #
          # held is RightCtrl and not F13 on purpose: voxtype takes ONE key, so routing this
          # into the key it already listens for is what lets Escape and Right Ctrl both work.
          #
          # The cost, and it is the reason this is not simply free: a TAPPED Escape still
          # asserts RightCtrl for those few milliseconds, so it starts a recording that
          # transcribes to nothing. Harmless, but it flashes the OSD and briefly ducks other
          # audio on every Escape tap. Games are exempt so Escape stays purely Escape there,
          # where taps are constant and Right Ctrl is the trigger anyway.
          {
            name = "escape-hold-to-dictate";
            application.not = [ "/^steam_app_/" ];
            remap.Esc = {
              held = [ "RightCtrl" ];
              alone = [ "Esc" ];
              alone_timeout_millis = 200;
            };
          }
        ];
        # Job 2: Super copy/paste/cut/select-all/undo, everywhere EXCEPT ghostty. exact_match keeps
        # these from also matching the same letter under extra modifiers (e.g. niri's Mod+Ctrl+C).
        keymap = [
          {
            name = "mac-cmd-edit-keys";
            exact_match = true;
            application.not = [ "com.mitchellh.ghostty" ];
            # Ctrl_L throughout: synthetic Ctrl must be LEFT Ctrl (see header).
            remap = {
              "Super-c" = "Ctrl_L-c"; # copy
              "Super-v" = "Ctrl_L-v"; # paste
              "Super-Shift-v" = "Ctrl_L-Shift-v"; # paste-special / paste-and-match-style
              "Super-x" = "Ctrl_L-x"; # cut
              "Super-a" = "Ctrl_L-a"; # select all
              "Super-z" = "Ctrl_L-z"; # undo
              "Super-Shift-z" = "Ctrl_L-Shift-z"; # redo
            };
          }
          # Job 3: Mac-style arrow navigation (see header). No app filter: the targets are
          # the universal Linux nav keys. exact_match keeps Alt-Left from also swallowing
          # Alt-Shift-Left and keeps Hyper+arrow (all four modifiers) out of these rules.
          {
            name = "mac-nav-keys";
            exact_match = true;
            remap = {
              "Alt-Left" = "Ctrl_L-Left"; # word left  (macOS Option+Left)
              "Alt-Right" = "Ctrl_L-Right"; # word right (macOS Option+Right)
              "Alt-Shift-Left" = "Home"; # start of line
              "Alt-Shift-Right" = "End"; # end of line
            };
          }
          # Job 4: Mac browser back/forward (see header). application.only keeps the brackets
          # niri's consume-or-expel everywhere else. The synthesized Alt+arrow goes straight to
          # uinput without re-entering the keymap, so the Alt-Left nav rule above cannot
          # re-translate it. Verify app-ids with `niri msg windows` if a browser stops matching.
          {
            name = "mac-browser-back-forward";
            exact_match = true;
            application.only = [
              "firefox"
              "google-chrome"
            ];
            remap = {
              "Super-leftbrace" = "Alt-Left"; # back    (macOS Cmd+[)
              "Super-rightbrace" = "Alt-Right"; # forward (macOS Cmd+])
            };
          }
          # Job 5 (mac-reopen-closed) lived here until 2026-08-18: see the header for why
          # it went and where its chords ended up. Job 6 (escape-to-dictation, and the
          # real-escape chord that went with it) lived here for part of the same day; the
          # header says why it is gone and why nothing replaced it.
        ];
      };
    in
    {
      options.my.input.macKeys.enable = lib.mkEnableOption (
        "macOS-style Super copy/paste everywhere plus Caps->Hyper, via app-aware xremap "
        + "(replaces the keyd-based my.input.capsHyper)"
      );

      config = lib.mkIf cfg.enable {
        # Both this and capsHyper grab the keyboard at the evdev layer; running both makes two
        # daemons fight over the same devices. macKeys already provides Caps->Hyper, so capsHyper
        # must be off on any host that enables macKeys.
        assertions = [
          {
            assertion = !config.my.input.capsHyper.enable;
            message =
              "my.input.macKeys and my.input.capsHyper both grab the keyboard (xremap vs keyd); "
              + "enable only one. macKeys already provides Caps->Hyper, so drop capsHyper.";
          }
        ];

        systemd.user.services.xremap = {
          description = "xremap: macOS Super copy/paste + Caps->Hyper (app-aware)";
          # Start with the graphical session so NIRI_SOCKET / WAYLAND_DISPLAY are in the env and
          # app-id detection works; restart on failure and log to the journal.
          partOf = [ "graphical-session.target" ];
          after = [ "graphical-session.target" ];
          wantedBy = [ "graphical-session.target" ];
          serviceConfig = {
            # --watch=device picks up hot-plugged keyboards (external boards) without a restart.
            ExecStart = "${xremapPkg}/bin/xremap --watch=device ${configFile}";
            Restart = "on-failure";
            RestartSec = 1;
          };
        };
      };
    };
}
