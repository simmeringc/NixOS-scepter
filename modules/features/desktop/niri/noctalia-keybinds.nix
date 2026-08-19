# Pin Noctalia's UI navigation keybinds (general.keybinds in settings.json), adding the
# Alt-held variants of the nav keys. Every launcher-style surface routes key events
# through Keybinds.checkKey (Commons/Keybinds.qml), which composes the event as a
# modifier-prefixed string ("Alt+Down") and matches it against these arrays - so with
# only the bare defaults, holding Alt makes every nav key dead. That is exactly the
# state the Alt+Tab window switcher lives in: the chord menu is open, Alt is still
# down, and arrows/Enter did nothing until released (and releasing commits the cycle,
# so there was NO way to arrow through a chord session). The Alt variants make
# arrow-through, Enter and Escape work mid-hold.
#
# Alt+Left/Right are absent on purpose: xremap (input/mac-keys.nix) rewrites them to
# word-navigation before any surface sees them, and the launcher list only uses
# Left/Right in grid view anyway.
#
# Same reproducible path as the clock/dock/night-light: a jq MERGE into Noctalia's
# app-managed settings.json, atomically, after the shell is up. Noctalia watches the
# file and applies the change live. The whole keybinds object is declared rather than
# half-pinned, so a stray UI edit anywhere in it is reverted at the next login.
{
  flake.modules.homeManager.niri =
    {
      osConfig,
      lib,
      pkgs,
      ...
    }:
    let
      onNiri = (osConfig.my.desktop.environment or "gnome") == "niri";

      keybinds = {
        keyUp = [
          "Up"
          "Alt+Up"
        ];
        keyDown = [
          "Down"
          "Alt+Down"
        ];
        keyLeft = [ "Left" ];
        keyRight = [ "Right" ];
        keyEnter = [
          "Return"
          "Enter"
          "Alt+Return"
          "Alt+Enter"
        ];
        keyEscape = [
          "Esc"
          "Alt+Esc"
        ];
        keyRemove = [ "Del" ];
      };

      setNoctaliaKeybinds = pkgs.writeShellApplication {
        name = "noctalia-set-keybinds";
        runtimeInputs = [
          pkgs.jq
          pkgs.coreutils
        ];
        text = ''
          settings="$HOME/.config/noctalia/settings.json"
          kb='${builtins.toJSON keybinds}'
          for _ in $(seq 1 30); do
            if [ -f "$settings" ]; then
              if [ "$(jq --argjson kb "$kb" -r '.general.keybinds == $kb' "$settings" 2>/dev/null)" = "true" ]; then
                exit 0
              fi
              tmp="$(mktemp "$settings.XXXXXX")"
              if jq --argjson kb "$kb" '.general.keybinds = $kb' "$settings" > "$tmp" 2>/dev/null; then
                mv "$tmp" "$settings"
                exit 0
              fi
              rm -f "$tmp"
            fi
            sleep 1
          done
          exit 0
        '';
      };
    in
    {
      config = lib.mkIf onNiri {
        systemd.user.services.noctalia-keybinds = {
          Unit = {
            Description = "Set Noctalia UI navigation keybinds (niri session)";
            PartOf = [ "noctalia-shell.service" ];
            After = [ "noctalia-shell.service" ];
            Requires = [ "noctalia-shell.service" ];
          };
          Install.WantedBy = [ "noctalia-shell.service" ];
          Service = {
            Type = "oneshot";
            RemainAfterExit = true;
            ExecStart = "${setNoctaliaKeybinds}/bin/noctalia-set-keybinds";
          };
        };
      };
    };
}
