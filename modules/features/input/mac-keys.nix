# macOS-style keyboard everywhere, via xremap (application-aware). This is the "for true
# everywhere-including-terminal behavior, an app-aware tool (xremap) is still the answer" path that
# input/input-remapper.nix and input/caps-hyper.nix point to. Enable per host with
# my.input.macKeys.enable.
#
# One daemon, five jobs:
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
#   5. Mac reopen-closed: Super+Shift+T -> Ctrl+Shift+T (reopen the last closed TAB) and
#      Super+Shift+N -> Ctrl+Shift+N (reopen the last closed WINDOW). Two chords because a
#      browser keeps two separate undo stacks, and the tab chord will never bring a closed
#      window back. That distinction is the whole reason this job exists: on 2026-08-17 a
#      19-tab window was closed and Super+Shift+T did nothing, because nothing mapped it and
#      it would have been the wrong chord even if something had. Same ghostty exemption as
#      job 2, since a terminal's Ctrl+Shift+T opens a new tab rather than reopening one.
#      NOT the desktop-level reopen (a whole closed window, any app), which lives on
#      Hyper+T in niri as of 2026-08-18: exact_match on this job is what lets that chord
#      through, since Hyper adds Ctrl+Alt to Super+Shift. Different chord, different
#      subsystem, same letter; do not merge them.
#   6. Grave -> F13, the dictation key (2026-08-18). voxtype's push-to-talk is a HOLD read
#      straight off evdev, and its listener only READS /dev/input: it never grabs, so
#      whatever key starts dictation also types. That is the whole constraint. On LEFTCTRL
#      (where it lived until now) it was invisible, at the price of every Ctrl shortcut
#      being a micro-recording; on a bare backtick a two-second hold would autorepeat
#      backticks into the focused window before the transcription pasted after them. So the
#      key gets turned into one that types nothing: a modmap rewrites the physical backtick
#      to F13, which no app and no niri bind claims, and voxtype listens for F13 instead
#      (ai/voxtype/config.toml). modmap and NOT keymap: a keymap remap fires press+release
#      on the press edge, which cannot express a hold, while modmap passes both edges
#      through untouched.
#
#      Deliberately a plain 1:1 remap rather than xremap's held/alone form: `alone` waits
#      out a timeout before emitting the tap, and dictation has to start the instant the key
#      goes down. The cost is that backtick stops being a character everywhere, which is
#      accepted here because it is never typed. TILDE is NOT accepted collateral and is
#      rescued by the keymap rule below, since Shift+Grave would otherwise arrive as
#      Shift+F13 and `~/` would quietly stop working.
#
#      Two carve-outs. Games (^steam_app_) keep a real backtick, because it is the console
#      key in most engines, and dictation is not on this key there anyway: fullscreen-focus
#      swaps in the hotkey-less voxtype whenever a fullscreen app is focused
#      (desktop/niri/fullscreen-focus/). And niri's two Grave binds MOVED to the Tab family
#      instead of following the key to F13, because voxtype matches the keycode alone and
#      ignores modifiers: any chord left on this key would start a recording every time.
#      See desktop/niri/config.kdl.
#
# SYNTHETIC CTRL IS ALWAYS RIGHT CTRL. This mattered more when voxtype's hold-to-talk sat on
# KEY_LEFTCTRL and shared the event stream this daemon emits into: xremap grabs the physical
# keyboards exclusively, so voxtype can only hear xremap's virtual output and cannot filter
# synthetic Ctrl out by device. Dictation moved to F13 in job 6, so that collision is gone,
# but the rule stays: every rule here that synthesizes Ctrl emits Ctrl_R, and the Caps->Hyper
# modmap asserts RightCtrl. Apps and niri cannot tell the sides apart (xkb maps both to the
# Control modifier), so no shortcut behavior changes, and PTT can move back onto a Ctrl
# without re-deriving any of this. Do not put it on RIGHTCTRL: that one fires on every
# synthesized Cmd+C.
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
        # RightCtrl, not LeftCtrl, so holding Hyper never reads as voxtype's PTT (see header).
        modmap = [
          {
            name = "caps-lock-to-hyper";
            remap.CapsLock = [
              "RightCtrl"
              "LeftAlt"
              "LeftShift"
              "LeftMeta"
            ];
          }
          # Job 6: the physical backtick becomes voxtype's push-to-talk key (see header).
          # F13 is chosen because this keyboard has no such key and nothing else binds it,
          # so a hold is completely silent. The game exemption keeps the in-engine console
          # key; /.../ is xremap's regex form, unlike the exact strings the keymaps use.
          {
            name = "grave-to-dictation";
            application.not = [ "/^steam_app_/" ];
            remap.Grave = "F13";
          }
        ];
        # Job 2: Super copy/paste/cut/select-all/undo, everywhere EXCEPT ghostty. exact_match keeps
        # these from also matching the same letter under extra modifiers (e.g. niri's Mod+Ctrl+C).
        keymap = [
          {
            name = "mac-cmd-edit-keys";
            exact_match = true;
            application.not = [ "com.mitchellh.ghostty" ];
            # Ctrl_R throughout: synthetic Ctrl must be Right Ctrl (see header).
            remap = {
              "Super-c" = "Ctrl_R-c"; # copy
              "Super-v" = "Ctrl_R-v"; # paste
              "Super-Shift-v" = "Ctrl_R-Shift-v"; # paste-special / paste-and-match-style
              "Super-x" = "Ctrl_R-x"; # cut
              "Super-a" = "Ctrl_R-a"; # select all
              "Super-z" = "Ctrl_R-z"; # undo
              "Super-Shift-z" = "Ctrl_R-Shift-z"; # redo
            };
          }
          # Job 3: Mac-style arrow navigation (see header). No app filter: the targets are
          # the universal Linux nav keys. exact_match keeps Alt-Left from also swallowing
          # Alt-Shift-Left and keeps Hyper+arrow (all four modifiers) out of these rules.
          {
            name = "mac-nav-keys";
            exact_match = true;
            remap = {
              "Alt-Left" = "Ctrl_R-Left"; # word left  (macOS Option+Left)
              "Alt-Right" = "Ctrl_R-Right"; # word right (macOS Option+Right)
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
          # Job 5: Mac reopen-closed (see header). No application.only, because Ctrl+Shift+T
          # means the same thing in every app that has it (Firefox and Chrome reopen a tab,
          # Dolphin reopens a tab, Zed reopens a closed item); ghostty is the one place it
          # means something else, and job 2's exemption already names it. exact_match is what
          # keeps Super-Shift-n off Hyper+N, the new-lane bind in config.kdl, which is
          # Mod+Ctrl+Alt+Shift+N and shares this letter.
          {
            name = "mac-reopen-closed";
            exact_match = true;
            application.not = [ "com.mitchellh.ghostty" ];
            remap = {
              "Super-Shift-t" = "Ctrl_R-Shift-t"; # reopen last closed tab
              "Super-Shift-n" = "Ctrl_R-Shift-n"; # reopen last closed window
            };
          }
          # Job 6b: tilde back (see header). Job 6's modmap runs FIRST and rewrites the
          # physical key before any modifier is considered, Shift included, so Shift+Grave
          # would otherwise arrive as Shift+F13 and type nothing at all. This turns it back
          # into a real Shift+Grave, which goes straight to uinput without re-entering the
          # modmap. It also keeps dictation out of it: the F13 press is consumed here and
          # never reaches the virtual device, so typing ~ does not start a recording.
          {
            name = "tilde-restore";
            exact_match = true;
            remap = {
              "Shift-F13" = "Shift-Grave";
            };
          }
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
