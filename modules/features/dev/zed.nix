# Zed editor (user app), wired through programs.zed-editor so its config is declarative.
#
# mutableUserSettings stays at its default (true): Home Manager deep-merges the
# userSettings below into ~/.config/zed/settings.json at activation but leaves the file
# writable, so Zed can still persist in-app changes on top of our declared defaults.
# Set it to false for a fully locked, read-only settings.json.
#
# userSettings below were synced from the in-app GUI (~/.config/zed/settings.json) so the
# preferences are reproducible. To capture future GUI tweaks, copy the new keys from that
# file into userSettings here. extensions/extraPackages carry the Nix language support
# (the "nix" extension plus the nixd language server on PATH); keymaps stays an empty scaffold.
#
# `zed` (below) is the command everything should call; `zeditor` is the raw binary it wraps.
# Zed is single-instance: `zeditor <file>` hands the path to the already-running process over
# Zed's own socket, and that process opens the file in whichever of its windows was most
# recently active. On a scrollable-tiling desktop that window is routinely on another
# workspace, so the file opens somewhere you cannot see it.
#
# niri cannot fix this, because niri is never told. Measured on 2026-08-16 with
# `niri msg event-stream` running across an open: the Zed window's title changed (the file
# did open) while is_urgent stayed false and no focus or workspace-activated event fired.
# Zed sends no xdg-activation request when the CLI feeds an existing instance, so there is no
# signal for the compositor to react to, and window rules like open-on-workspace only ever run
# for NEW windows. The fix has to be on the invoking side.
#
# Two more measurements shape the wrapper:
#   - `zeditor --new` opens a new window on the FOCUSED workspace, already focused. That is
#     the reliable primitive for "put a Zed here".
#   - A plain `zeditor` follows Zed's most-recently-active window, NOT a project match: with a
#     scratch window focused, `zeditor ~/nixos/flake.nix` landed in the scratch window and not
#     in the window that had ~/nixos open. And `niri msg action focus-window` is enough to
#     move that mark, because Zed updates it from the Wayland focus enter.
#
# So: reuse a Zed already on this workspace (focus it first, then let a plain open follow it),
# otherwise start a new window here. Each workspace grows at most one Zed and none of them
# ever move out from under you. The trade-off is that tabs live in per-workspace windows
# rather than one big window; that is the point, not a side effect. Off niri, or with no IPC
# socket, the wrapper degrades to a bare `zeditor` and changes nothing.
#
# One case this cannot reach, established by A/B with focus held constant: a file that is
# ALREADY open as a tab in some other window goes back to that window, whatever is focused.
# An open buffer outranks the most-recent-window rule (a project match does not: with a
# scratch window focused, ~/nixos/flake.nix still went to the scratch window, not to the one
# holding ~/nixos). Nothing outside Zed can see its buffer list, so nothing outside Zed can
# pre-empt this. It is also defensible on its own terms, one live buffer per file. When you
# want the second copy here anyway, `zed -n <file>` is the explicit override, since any
# leading-dash argument goes through untouched.
#
# Gated on the graphical role (GUI editor); reads it via osConfig. See profiles/profiles.nix.
{
  flake.modules.homeManager.zed =
    {
      osConfig,
      lib,
      pkgs,
      ...
    }:
    let
      # Named `zed` because the name is free: the package ships only `zeditor`, and the one
      # other common `zed` (the ZFS event daemon) is not on this host and lives in sbin
      # regardless. `zeditor` stays on PATH as the deliberate escape hatch.
      zedHere = pkgs.writeShellApplication {
        name = "zed";
        runtimeInputs = [
          pkgs.niri # niri msg: which workspace is focused, which windows sit on it
          pkgs.jq
          pkgs.coreutils
        ];
        # zeditor is called bare, not by store path, so this picks up the wrapper
        # programs.zed-editor builds (extensions + extraPackages on PATH) rather than the
        # unwrapped binary. runtimeInputs prepends to PATH, it does not replace it, so the
        # profile's zeditor still resolves. Same reliance as security-manager.nix has on `claude`.
        text = ''
          # An explicit flag means the caller has already said what they want (-n, -a, -e,
          # -w as $EDITOR). Don't second-guess it, and don't stack a second --new on top.
          for arg in "$@"; do
            case "$arg" in
              -*) exec zeditor "$@" ;;
            esac
          done

          # Not under niri, or no IPC socket: nothing to steer by. This is also the guard for
          # `command -v niri`, which would always succeed here (niri is in runtimeInputs).
          ws=$(niri msg -j workspaces 2>/dev/null \
                 | jq -r 'first(.[] | select(.is_focused) | .id) // empty' 2>/dev/null || true)
          if [ -z "$ws" ]; then
            exec zeditor "$@"
          fi

          # The most recently focused Zed on this workspace, if any. Sorting matters when a
          # workspace has picked up more than one over time.
          here=$(niri msg -j windows 2>/dev/null \
                   | jq -r --argjson ws "$ws" '
                       [ .[] | select(.app_id == "dev.zed.Zed" and .workspace_id == $ws) ]
                       | sort_by(.focus_timestamp.secs // 0, .focus_timestamp.nanos // 0)
                       | last | .id // empty' 2>/dev/null || true)

          if [ -z "$here" ]; then
            exec zeditor --new "$@"
          fi

          focused=$(niri msg -j windows 2>/dev/null \
                      | jq -r 'first(.[] | select(.is_focused) | .id) // empty' 2>/dev/null || true)
          if [ "$focused" != "$here" ]; then
            niri msg action focus-window --id "$here" >/dev/null 2>&1 || true

            # Wait for niri to report the focus applied, then wait again for Zed itself. The
            # poll only proves the compositor acted; the sleep covers Zed's event loop
            # processing the focus enter, which is what actually moves its "most recent"
            # mark. Undershooting is the one failure mode that puts the file back on the
            # wrong workspace, so the margin is deliberately fat (Zed reacts in ms).
            for _ in $(seq 1 40); do
              focused=$(niri msg -j windows 2>/dev/null \
                          | jq -r 'first(.[] | select(.is_focused) | .id) // empty' 2>/dev/null || true)
              if [ "$focused" = "$here" ]; then
                break
              fi
              sleep 0.025
            done
            sleep 0.25
          fi

          # Launcher click with no file: the Zed already here is now in front. Done.
          if [ "$#" -eq 0 ]; then
            exit 0
          fi

          exec zeditor "$@"
        '';
      };
    in
    {
      config = lib.mkIf osConfig.my.roles.graphical {
        home.packages = [ zedHere ];

        # Shadows the package's own entry from ~/.local/share/applications, which XDG ranks
        # above the profile's share/applications. Copied key for key from upstream's
        # dev.zed.Zed.desktop with one change, Exec/TryExec calling the wrapper, so nothing
        # else shifts. MimeType stays upstream's short list on purpose: mime.nix resolves the
        # real defaults through mimeapps.list and its comments describe THIS list.
        # The NewWorkspace action keeps calling zeditor directly: "open a new workspace" is
        # already an explicit --new, which lands on the current workspace anyway.
        xdg.desktopEntries."dev.zed.Zed" = {
          name = "Zed";
          genericName = "Text Editor";
          comment = "A high-performance, multiplayer code editor.";
          exec = "zed %U";
          icon = "zed";
          terminal = false;
          startupNotify = true;
          categories = [
            "Utility"
            "TextEditor"
            "Development"
            "IDE"
          ];
          mimeType = [
            "text/plain"
            "application/x-zerosize"
            "x-scheme-handler/zed"
          ];
          settings = {
            Keywords = "zed;";
            TryExec = "zed";
          };
          actions.NewWorkspace = {
            name = "Open a new workspace";
            exec = "zeditor --new %U";
          };
        };

        programs.zed-editor = {
          enable = true;
          package = pkgs.zed-editor;

          # Base settings, deep-merged into settings.json. Synced from the Zed GUI.
          userSettings = {
            ui_font_size = 16;
            buffer_font_size = 15;
            theme = {
              mode = "dark";
              light = "One Light";
              dark = "One Dark";
            };
            telemetry = {
              metrics = false;
              diagnostics = false;
              anthropic_retention = false;
            };
            # No AI in the editor, at all. Telemetry off is not the same thing: with a
            # Zed account signed in, edit prediction is on by default and sends the text
            # around the cursor to Zed's servers as you type, skipping only files that
            # match its built-in secret patterns. On 2026-09-02 a plain text file of
            # freshly rotated credentials was edited in Zed with that active, and the
            # rotation had to be done twice. Predictions, the agent panel and the
            # assistant all go with this one switch.
            disable_ai = true;
            session.trust_all_worktrees = true;

            # Use nixd (the repo's Nix LSP, README 8) for .nix files and disable the
            # extension's default nil, so it matches the language server used elsewhere.
            languages.Nix.language_servers = [
              "nixd"
              "!nil"
            ];
          };

          # Keybindings (keymap.json). Each entry is { context = "..."; bindings = { ... }; }.
          userKeymaps = [ ];

          # Editor extensions, auto-installed by Zed. "nix" gives .nix syntax + LSP wiring.
          extensions = [ "nix" ];

          # Tools placed on Zed's PATH: nixd is the language server the nix extension drives.
          extraPackages = [ pkgs.nixd ];
        };
      };
    };
}
