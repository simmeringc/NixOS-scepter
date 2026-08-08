# macOS-style keyboard everywhere, via xremap (application-aware). This is the "for true
# everywhere-including-terminal behavior, an app-aware tool (xremap) is still the answer" path that
# desktop/input-remapper.nix and desktop/caps-hyper.nix point to. Enable per host with
# my.desktop.macKeys.enable.
#
# One daemon, three jobs:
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
#
# Why it REPLACES keyd rather than running beside it: app-awareness needs the focused window's
# app-id, which xremap reads over niri's IPC (NIRI_SOCKET) via the niri feature compiled into
# pkgs.xremap.niri; keyd has no window awareness and cannot do this. Two evdev grabbers fight over
# the keyboard (caps-hyper.nix flags exactly this), so xremap takes over the Caps->Hyper job too,
# and my.desktop.capsHyper must be off wherever macKeys is on (asserted below). `exact_match` makes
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
      cfg = config.my.desktop.macKeys;

      # xremap built with the niri feature (app-id detection over NIRI_SOCKET). nixpkgs' default
      # xremap is the wlroots variant, whose foreign-toplevel focus detection is unreliable on
      # niri; the niri variant queries niri's own IPC, which reports com.mitchellh.ghostty exactly.
      xremapPkg = pkgs.xremap.niri;

      # xremap config (YAML). Generated from this attrset so the mapping lives here, in git.
      configFile = (pkgs.formats.yaml { }).generate "xremap-mac-keys.yml" {
        # Job 1: Caps -> Hyper. Held CapsLock asserts all four modifiers at once.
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
        ];
        # Job 2: Super copy/paste/cut/select-all/undo, everywhere EXCEPT ghostty. exact_match keeps
        # these from also matching the same letter under extra modifiers (e.g. niri's Mod+Ctrl+C).
        keymap = [
          {
            name = "mac-cmd-edit-keys";
            exact_match = true;
            application.not = [ "com.mitchellh.ghostty" ];
            remap = {
              "Super-c" = "Ctrl-c"; # copy
              "Super-v" = "Ctrl-v"; # paste
              "Super-Shift-v" = "Ctrl-Shift-v"; # paste-special / paste-and-match-style
              "Super-x" = "Ctrl-x"; # cut
              "Super-a" = "Ctrl-a"; # select all
              "Super-z" = "Ctrl-z"; # undo
              "Super-Shift-z" = "Ctrl-Shift-z"; # redo
            };
          }
          # Job 3: Mac-style arrow navigation (see header). No app filter: the targets are
          # the universal Linux nav keys. exact_match keeps Alt-Left from also swallowing
          # Alt-Shift-Left and keeps Hyper+arrow (all four modifiers) out of these rules.
          {
            name = "mac-nav-keys";
            exact_match = true;
            remap = {
              "Alt-Left" = "Ctrl-Left"; # word left  (macOS Option+Left)
              "Alt-Right" = "Ctrl-Right"; # word right (macOS Option+Right)
              "Alt-Shift-Left" = "Home"; # start of line
              "Alt-Shift-Right" = "End"; # end of line
            };
          }
        ];
      };
    in
    {
      options.my.desktop.macKeys.enable = lib.mkEnableOption (
        "macOS-style Super copy/paste everywhere plus Caps->Hyper, via app-aware xremap "
        + "(replaces the keyd-based my.desktop.capsHyper)"
      );

      config = lib.mkIf cfg.enable {
        # Both this and capsHyper grab the keyboard at the evdev layer; running both makes two
        # daemons fight over the same devices. macKeys already provides Caps->Hyper, so capsHyper
        # must be off on any host that enables macKeys.
        assertions = [
          {
            assertion = !config.my.desktop.capsHyper.enable;
            message =
              "my.desktop.macKeys and my.desktop.capsHyper both grab the keyboard (xremap vs keyd); "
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
