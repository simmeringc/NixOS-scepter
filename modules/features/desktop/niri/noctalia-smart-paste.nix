# Clipboard auto-paste that lands in ANY field, terminals included.
#
# Noctalia's clipboard history can paste on Enter instead of only copying
# (appLauncher.autoPasteClipboard, turned on in niri-clipboard.nix). It does that by
# putting the entry on the clipboard and then synthesising a paste chord through wtype.
# The chord is hardcoded, and upstream picked the terminal one:
#
#   ClipboardService.qml  pasteFromClipboard()  ->  wtype -M ctrl -M shift v   (text)
#                                                   wtype -M ctrl -k v         (images)
#                         pasteText()           ->  wtype -M ctrl -M shift v
#
# Ctrl+Shift+V is the paste chord in Ghostty, every other terminal, and the browsers
# (where it is paste-as-plain-text). It is bound to NOTHING in a GTK entry or a Qt line
# edit: GtkText and QLineEdit bind paste to Ctrl+V and Shift+Insert only. So on stock
# Noctalia, Enter pastes into a shell and silently does nothing in Nautilus' rename box,
# pwvucontrol, KeePassXC, or any other native field.
#
# THIS IS THE SAME WALL voxtype HIT, and it is worth not relearning. ai/voxtype/config.toml
# picks paste_keys the same way for the same reason and records the same casualty: "Known
# miss: plain GTK/Qt text entries". It also rules out the two obvious single-chord answers.
# Ctrl+V is worse, not better — in a terminal it is readline's quoted-insert, so it pushes a
# literal control character into the line instead of pasting (which also kills the idea of
# sending both chords and letting one win). Shift+Insert looks universal and nearly is, but
# Ghostty does not bind it by default; the bind added in dev/shell/ghostty.nix is only picked
# up by NEW windows, which is exactly the kind of half-working that is worse than broken.
#
# No single keystroke pastes everywhere. That is the finding, and it is why this module
# stops looking for one.
#
# AND NO, SUPER+V IS NOT THE ANSWER, however much it looks like one. input/mac-keys.nix
# does make Super+V paste in every app, ghostty included, so the obvious thought is to send
# that one chord and let the existing rule sort it out. It cannot work, and the reason is
# structural rather than a detail: xremap builds that uniformity by reading PHYSICAL
# keyboards out of /dev/input and re-emitting through uinput, while wtype injects through
# the Wayland virtual-keyboard protocol, which never touches an evdev device. xremap is
# blind to anything wtype sends. Measured, not assumed: `wtype -M logo -k v` into a GTK
# entry pastes nothing at all. Super+V is real for FINGERS and does not exist for
# synthesised keys, so this module has to speak each app's native chord.
#
# THE IMAGE CASE IS ITS OWN BRANCH, which is why the helper takes --image. Ctrl+Shift+V is
# the terminal EMULATOR's paste; an image is the one payload it cannot do anything useful
# with, while the program running inside the terminal can. Ctrl+V is what reaches that
# program, because ghostty.nix moved ghostty's own paste to Super+V and left Ctrl+V unbound
# so it falls through, and Claude Code's image paste sits on Ctrl+V. Upstream splits the
# same way and the split is worth preserving: collapsing both branches onto one chord
# quietly breaks pasting a screenshot into Claude.
#
# The chord therefore has to be chosen at paste time, from the window being pasted into.
# niri already knows which that is, so the patch replaces the three hardcoded wtype calls
# with one helper that asks:
#
#   niri msg --json focused-window  ->  app_id  ->  terminal ? Ctrl+Shift+V : Ctrl+V
#
# Asking niri rather than reading real keyboard focus is deliberate and is what makes this
# reliable: the launcher is a layer-shell surface, so while it is open the compositor's
# keyboard focus is on the launcher while `focused-window` still reports the toplevel
# underneath, which is exactly the window the keystroke will reach once the launcher
# closes. With no focused window at all (pasting into another layer surface) the helper
# falls back to Ctrl+V.
#
# The app_id match is a glob list, the same shape and the same caveat as
# fullscreen-focus.nix: it is a heuristic over names, so check a new case against
# `niri msg --json windows` before adding it.
#
# WHY substituteInPlace RATHER THAN A .patch FILE, unlike the other noctalia patches here:
# the replacement is a store path, which a static patch cannot carry. --replace-fail is
# the important half — if a nixpkgs bump changes or drops those wtype strings the build
# fails loudly rather than quietly reverting to the hardcoded chord, which is the failure
# mode the Security Manager pipeline exists to catch before a switch. Written against
# noctalia-shell 4.7.7.
#
# The helper is only reachable through the patched QML, so it stays out of the user's
# PATH. wtype itself is installed by niri-clipboard.nix, because Noctalia's own
# ProgramCheckerService shells out to `command -v wtype` and greys out the auto-paste
# toggle in Settings when it is missing.
#
# Gated behind an option and flipped by the host, the convention this repo uses for every
# patch: a patch is the thing most likely to need turning off in a hurry. Rollback: drop
# the host flip and rebuild, which restores stock Ctrl+Shift+V-everywhere.
{
  flake.modules.nixos.desktop =
    { config, lib, ... }:
    {
      options.my.desktop.niri.smartPaste.enable =
        lib.mkEnableOption "choose the clipboard auto-paste chord from the focused window, so Enter pastes into terminals and native fields alike (patches noctalia-shell)";

      config = lib.mkIf config.my.desktop.niri.smartPaste.enable {
        nixpkgs.overlays = [
          (final: prev: {
            noctalia-shell =
              let
                smartPaste = final.writeShellApplication {
                  name = "noctalia-smart-paste";
                  runtimeInputs = [
                    final.niri # niri msg: which window is being pasted into
                    final.jq
                    final.wtype
                  ];
                  text = ''
                    # `focused-window` prints the JSON null literal when nothing is focused,
                    # so the type check is load-bearing: `.app_id` on null is a jq error.
                    app_id="$(niri msg --json focused-window 2>/dev/null \
                                | jq -r 'if type == "object" then (.app_id // "") else "" end' \
                                2>/dev/null || true)"

                    terminal=false
                    case "''${app_id,,}" in
                      *ghostty* | *alacritty* | *kitty* | *foot* | *wezterm* | *rio* \
                        | *konsole* | *terminal* | *termite* | *urxvt* | xterm | *tilix*)
                        terminal=true
                        ;;
                    esac

                    # Ctrl+Shift+V is the TERMINAL EMULATOR's own paste, and only a terminal
                    # pasting text wants it. An image pasted into a terminal does not: the
                    # emulator would paste it as text and produce nothing, while the
                    # program running inside is the thing that can actually take an image.
                    # Ctrl+V is what reaches that program, because ghostty.nix deliberately
                    # moved ghostty's paste to Super+V and left Ctrl+V unbound, so it falls
                    # through to the application. Claude Code's image paste is on Ctrl+V,
                    # which is the case this exists for. Everything outside a terminal takes
                    # Ctrl+V either way.
                    #
                    # Modifiers are released explicitly rather than left to wtype's exit, so
                    # a crash between the press and the release cannot strand ctrl or shift
                    # held down across the whole session.
                    if [ "$terminal" = true ] && [ "''${1:-}" != "--image" ]; then
                      wtype -M ctrl -M shift -k v -m shift -m ctrl
                    else
                      wtype -M ctrl -k v -m ctrl
                    fi
                  '';
                };
              in
              prev.noctalia-shell.overrideAttrs (old: {
                postPatch = (old.postPatch or "") + ''
                  substituteInPlace Services/Keyboard/ClipboardService.qml \
                    --replace-fail 'wtype -M ctrl -M shift v' '${smartPaste}/bin/noctalia-smart-paste' \
                    --replace-fail 'wtype -M ctrl -k v' '${smartPaste}/bin/noctalia-smart-paste --image'
                '';
              });
          })
        ];
      };
    };
}
