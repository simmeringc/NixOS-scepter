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
#   3. Mac-style arrow navigation, on ALT for words and SUPER+ALT for lines:
#      Alt+Left/Right -> Ctrl+Left/Right (skip words, macOS Option+arrow) and
#      Alt+Shift+Left/Right -> Ctrl+Shift+Left/Right (extend the selection word-wise,
#      macOS Option+Shift+arrow). The LINE jumps sit one modifier up:
#      Super+Alt+Left/Right -> Home/End, and Super+Alt+Shift+Left/Right ->
#      Shift+Home/Shift+End to select to the line edge.
#
#      WHY SUPER+ALT FOR THE LINE JUMPS, not Ctrl+Alt. macOS puts them on Cmd+arrow, but
#      plain Super+Left/Right is niri's column focus (desktop/niri/config.kdl), so
#      Super+Alt+arrow is the nearest free chord to the macOS one. Ctrl+Alt was rejected
#      because Ctrl is the modifier APPLICATIONS reserve, and these rules are global with
#      no app filter: a Ctrl+Alt+arrow grab would shadow an app shortcut in every program
#      at once. Super+Alt+arrow is bound by nothing -- niri's Super+Alt family carries the
#      workspace switches, but on the digits and Page_Up/Page_Down, never the arrows.
#
#      Global including ghostty: Ctrl+arrow, Home/End and their Shift forms are the
#      standard Linux nav chords shells and TUIs already understand. Trade-off: browser
#      back/forward loses Alt+Left/Right, which job 4 puts back on Super+[ and Super+].
#
#      Plain Ctrl+Left/Right is deliberately NOT remapped and still skips words. That is
#      not a duplicate binding of ours: it is what GTK, Qt, readline and every browser
#      implement natively, and it is the very chord the Alt+arrow rule emits.
#
#      The matching DELETES sit on the line jumps' modifiers: Super+Alt+Backspace kills to
#      line start (macOS Cmd+Delete) and Super+Alt+Delete kills to line end. Alt+Backspace
#      is NOT remapped, because delete-word-back is already what readline, GTK and Qt do
#      with it natively; only the line-wise pair was missing, which is why word delete
#      worked and line delete silently did nothing.
#
#      Unlike the arrows, the deletes CANNOT be one global rule: no single chord means
#      "kill to line start" in both a shell and a GUI text field. So the rule splits by
#      app-id. Terminals get the readline chords Ctrl+U / Ctrl+K, which every shell and
#      TUI (Claude Code's prompt included) already implements. Everywhere else emits the
#      two-key sequence Shift+Home then Backspace (and Shift+End then Backspace): select
#      to the line edge, then delete the selection. That works in GTK, Qt, browsers and
#      Electron alike, and avoids sending a bare Ctrl+U to a browser, where it opens
#      view-source instead of editing text.
#   4. Mac browser back/forward: Super+[ / Super+] -> Alt+Left / Alt+Right (Cmd+[ / Cmd+] on
#      macOS), scoped by app-id to browsers only. Because xremap runs before the compositor,
#      this shadows niri's Mod+BracketLeft/Right consume-or-expel while a browser is focused;
#      to consume/expel a browser window, focus its neighbor and use the opposite direction.
#      Everywhere else the brackets still reach niri untouched.
#   5. (deliberately absent) Mac reopen-closed: Super+Shift+T/N -> Ctrl+Shift+T/N is
#      NOT rewritten. The browser undo is the native chord pressed directly, and
#      Super+Shift+T must reach niri, which carries the desktop-level reopen
#      (config.kdl Mod+Shift+T, wslayout undo); the rewrite would swallow it in every
#      app but ghostty.
#      The number stays so job 6's name keeps meaning job 6.
#   6. ONE dictation key, RIGHT CTRL, remapped to F13. voxtype's config takes exactly one
#      key; F13 is that key: absent from this keyboard, bound by nothing, and silent when
#      held. A plain 1:1 modmap, never held/alone - `alone` waits out a timeout to classify
#      the press, and dictation must start the instant the key goes down.
#
#      Right Ctrl is remapped globally, GAMES INCLUDED, which is what lets dictation work
#      inside a fullscreen game and is why the old Hyper+Space arrangement could go
#      (desktop/niri/fullscreen-focus/). It is no longer usable as a Ctrl modifier at all;
#      that is intended, since every shortcut Ctrl is a LEFT Ctrl.
#
#      A SECOND modmap trigger is a trap this file refuses; the dead candidates and
#      what each cost are in subsystems/keybinds/2026-08-18_keybind-stack.md. Grave is
#      the in-game console plus markdown and shell syntax; a bare Escape is everywhere
#      (Noctalia popups, fullscreen video, the overview, TUIs). The watcher triggers
#      need NO remap at all: ai/voxtype/ptt-watcher.py calls `voxtype record`, because
#      a modmap sees single keys, never chords, and a keymap rule taps rather than
#      holds. The rule that falls out of all of it:
#      a modmap trigger is only right when the key's native meaning has to DIE, as Right
#      Ctrl's did. A key anyone still needs stays normal and triggers via the watcher.
#
#
# SYNTHETIC CTRL IS ALWAYS LEFT CTRL. Job 6 turns the physical RIGHT Ctrl into F13, so the
# machine no longer has a right-hand Ctrl at all and every Ctrl these rules synthesize has
# to be the left one. Note what does NOT protect dictation any more: a modmap output never
# re-enters the modmap, so even a synthesized Ctrl_R would stay a Ctrl_R and could not
# become F13. The listener is safe because it waits on a key nothing synthesizes, not
# because of which Ctrl these rules emit.
#
# The polarity is load-bearing: synthetic Ctrl on the LEFT, push-to-talk on the physical
# RIGHT. Reversed, every synthetic browser shortcut presses the dictation key and records
# a take. Keep Ctrl_L: a physical Left Ctrl is an ordinary Ctrl that records nothing, and
# it is the only Ctrl left.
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
          # Job 6: the dictation key, funnelled into F13 (see header). voxtype's config
          # takes exactly one key; F13 is it: this keyboard does not have it, nothing
          # binds it, and holding it does nothing but record.
          #
          # A plain 1:1 remap, no held/alone: `alone` waits out a timeout to decide whether
          # a press was a tap, and dictation has to start the instant the key goes down.
          #
          # Remapped GLOBALLY, games included, so dictation works inside a fullscreen game
          # (which is what retired the old Hyper+Space arrangement). Right Ctrl stops being
          # usable as a Ctrl modifier, which is the point: it is a dedicated dictation key
          # now, and every shortcut Ctrl is a LEFT Ctrl. Escape fed F13 too for one day;
          # see the header for why it is a plain Escape again.
          {
            name = "right-ctrl-to-dictation";
            remap.RightCtrl = "F13";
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
          # the universal Linux nav keys. exact_match is what keeps the four pairs apart --
          # each rule fires on its exact modifier set, so Alt-Left never also swallows
          # Alt-Shift-Left, and Hyper+arrow (Ctrl+Alt+Shift+Super, all four) matches none of
          # them. Alt = words, Super+Alt = lines; Shift extends the selection either way.
          {
            name = "mac-nav-keys";
            exact_match = true;
            remap = {
              "Alt-Left" = "Ctrl_L-Left"; # word left  (macOS Option+Left)
              "Alt-Right" = "Ctrl_L-Right"; # word right (macOS Option+Right)
              "Alt-Shift-Left" = "Ctrl_L-Shift-Left"; # select word left  (Option+Shift+Left)
              "Alt-Shift-Right" = "Ctrl_L-Shift-Right"; # select word right (Option+Shift+Right)
              "Super-Alt-Left" = "Home"; # start of line (macOS Cmd+Left)
              "Super-Alt-Right" = "End"; # end of line   (macOS Cmd+Right)
              "Super-Alt-Shift-Left" = "Shift-Home"; # select to line start
              "Super-Alt-Shift-Right" = "Shift-End"; # select to line end
            };
          }
          # Job 3, delete half, terminal side (see header). Ctrl+U / Ctrl+K are readline's
          # unix-line-discard and kill-line: understood by every shell and TUI, and by
          # Claude Code's prompt. The GUI sequence below would misfire here, because
          # Shift+Home selects nothing in a terminal and the trailing Backspace would eat
          # exactly one character.
          {
            name = "mac-line-delete-terminal";
            exact_match = true;
            application.only = [ "com.mitchellh.ghostty" ];
            remap = {
              "Super-Alt-Backspace" = "Ctrl_L-u"; # kill to line start (macOS Cmd+Delete)
              "Super-Alt-Delete" = "Ctrl_L-k"; # kill to line end
            };
          }
          # Job 3, delete half, everywhere else (see header). Select to the line edge, then
          # delete the selection: two keys, no app-specific kill chord. Ctrl+U is deliberately
          # NOT used here because browsers read it as view-source.
          {
            name = "mac-line-delete";
            exact_match = true;
            application.not = [ "com.mitchellh.ghostty" ];
            remap = {
              "Super-Alt-Backspace" = [
                "Shift-Home"
                "Backspace"
              ];
              "Super-Alt-Delete" = [
                "Shift-End"
                "Backspace"
              ];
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
              "brave-browser"
              "google-chrome"
            ];
            remap = {
              "Super-leftbrace" = "Alt-Left"; # back    (macOS Cmd+[)
              "Super-rightbrace" = "Alt-Right"; # forward (macOS Cmd+])
            };
          }
          # No reopen-closed job here on purpose (header item 5), and no Escape rule:
          # Escape stays plain.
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
