# Desktops for niri: macOS-Spaces-style isolated groups of workspace lanes, shipped as a
# first-party Noctalia plugin (plugin/ beside this file).
#
# Desktops are RUNTIME state, marked by "desk:<label>" anchor workspaces and held in the
# plugin's settings so a Noctalia restart loses nothing. They last one niri session, like
# the workspaces they group: a session opens with one desktop. Never declare an anchor in
# config.kdl: a declared workspace resurrects on every config reload, which makes removing
# a desktop impossible.
#
# Hard isolation needs a second output, because niri's overview and workspace binds are
# strictly per-output. The vkms module supplies a virtual connector (Virtual-1) that
# config.kdl parks outside the reachable layout; inactive desktops' lanes live there, so
# the real monitor only ever shows the active desktop.
#
# plugin/ is an out-of-store symlink (README.md §6.3), so QML edits go live on the next
# Noctalia restart. A login oneshot jq-merges the plugin ON in plugins.json.
#
# Gated to niri; merges into homeManager.niri (plugin) and nixos.desktop (vkms).
#
# The plugin id is `sc-`-prefixed: ids are a flat global namespace shared with
# Noctalia's registry, and an unprefixed one lets an upstream plugin of the same id
# claim it and offer an "update" that replaces this one. See privacy-indicator.nix.
{
  flake.modules.nixos.desktop =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    {
      # The parking display for hidden desktops. Loads AFTER niri is serving, not at
      # boot: vkms can only connect once niri's primary renderer exists. The DRM minor
      # is not the reason, whatever an earlier version of this comment claimed. vkms
      # takes card0 even on a healthy boot (simpledrm holds minor 0 early and frees it
      # when the real drivers bind), so what matters is only whether vkms is present
      # while niri picks its renderer. config.kdl pins that pick to the AMD iGPU by PCI
      # path, because NVIDIA's EGL shares no buffer format with vkms's linear-only
      # planes (NoSupportedRendererFormat).
      #
      # That pin may well make this whole gate redundant: a pinned renderer should not
      # care that vkms already exists. Untested, and testing it means booting with vkms
      # in boot.kernelModules, so the payoff is deleting a unit and the downside is an
      # unrecoverable session. Left alone deliberately.
      #
      # The gate is niri answering IPC with a real connector; modprobe to Virtual-1
      # connected measures ~20ms.
      #
      # A failed bring-up is unrecoverable in-session: niri holds the card's fd open
      # (refcount pins the module, rmmod impossible) and `niri msg output Virtual-1
      # off`/`on` does not re-run the renderer pick, so only a niri restart retries.
      # The plugin runs soft meanwhile: all lanes visible, switching just scrolls.
      config = lib.mkIf (config.my.desktop.environment == "niri") {
        # The overview Tab grab (plugin/Main.qml) holds exclusive keyboard focus for
        # exactly the overview's lifetime, and stock niri draws the entire layout
        # inactive whenever a layer surface has keyboard focus — so the focused
        # window's ring rendered in the inactive grey for the whole overview.
        # Source-only patch, same shape as srgb-clamp/: layer-shell focus keeps the
        # layout active while the overview is open, mirroring niri's own
        # KeyboardFocus::Overview arm (rationale there: no confusion, and here the
        # layer surface is an invisible 1x1 overlay). Applies at the next
        # switch + niri session restart.
        nixpkgs.overlays = [
          (final: prev: {
            niri = prev.niri.overrideAttrs (old: {
              patches = (old.patches or [ ]) ++ [ ./niri-overview-ring.patch ];
            });
          })
        ];

        systemd.services.vkms-late = {
          description = "Attach the desktops parking output once niri is serving";
          wantedBy = [ "graphical.target" ];
          after = [ "graphical.target" ];
          path = [
            pkgs.kmod
            pkgs.jq
            pkgs.niri
            pkgs.util-linux
            pkgs.coreutils
          ];
          serviceConfig = {
            # Not a oneshot, deliberately. The gate below blocks until someone logs in,
            # and systemd re-prints a pending job's progress line to /dev/console, which
            # is VT1, which is where tuigreet draws: "A start job is running for ..."
            # landed on the login box on any login slower than ~25s. Type=simple counts
            # the unit started at exec, so no job ever pends and the greeter stays clean.
            #
            # That also makes waiting free, which is why the gate below can afford a
            # 30min deadline. No start timeout: the gate carries its own deadline and
            # every command inside it is bounded.
            Type = "simple";
            RemainAfterExit = true;
          };
          script = ''
            # Ready = niri answers IPC and reports a real connector. Skipping Virtual-*
            # mirrors the srgb clamp's output query. A stale socket from a previous niri
            # fails the probe rather than passing it, which pgrep could not distinguish.
            #
            # Probed as the socket's owner rather than straight from root: the socket
            # carries no write bit for others, so a root connect would ride on
            # CAP_DAC_OVERRIDE alone, and a silently failing gate here costs the session
            # its parking output. Groups are left as-is because clearing them needs
            # CAP_SETGID for no benefit; a read-only IPC call reads no group-owned path.
            #
            # Bounded with timeout: a stale socket fails fast (nothing listening, so
            # connect is refused), but a live-and-wedged niri accepts the connection and
            # may never answer, and this call is otherwise a blocking read with no clock
            # on it. A killed probe reads as "not ready" and the loop tries again.
            probe() {
              NIRI_SOCKET="$2" timeout 2 setpriv --reuid="$1" \
                niri msg --json outputs 2>/dev/null \
                | jq -e 'keys[] | select(startswith("Virtual") | not)' >/dev/null 2>&1
            }
            ready() {
              for s in /run/user/*/niri.wayland-*.sock; do
                [ -S "$s" ] || continue
                # Guarded: the job script runs under -e, so a socket that vanishes
                # between the test and the stat would kill the whole gate on a failed
                # assignment. Cheap insurance now that the gate can sit for 30min.
                u="$(stat -c %u "$s")" || continue
                # Real logins only (login.defs UID_MIN). A graphical greeter running
                # niri would otherwise satisfy the gate from the greeter's own session
                # and load vkms against that instance instead of yours. Inert while the
                # greeter is tuigreet on a TTY, but the old pgrep had the same hole.
                [ "$u" -ge 1000 ] || continue
                if probe "$u" "$s"; then
                  return 0
                fi
              done
              return 1
            }
            # Deadline off the clock, not an iteration count: probes are bounded but not
            # instant, so counting sleeps would drift. 30min covers booting the machine
            # and wandering off, which used to be the bad case.
            #
            # Expiry does NOT load the module. The old fallback loaded it at 150s on the
            # theory that a later niri might pick it up, but that is precisely the
            # pre-niri load this unit exists to avoid, so it turned a common walk-away
            # boot into the one configuration the header warns about. Never loading
            # costs a soft-mode session, which the plugin degrades to cleanly and says
            # so; loading blind risks niri renderer-picking against it.
            deadline=$(( $(date +%s) + 1800 ))
            while ! ready; do
              if [ "$(date +%s)" -ge "$deadline" ]; then
                echo "no niri answered within 30min: parking output not loaded, desktops run in soft mode"
                exit 0
              fi
              sleep 0.25
            done
            modprobe vkms
            # Observability only. No retry is possible once niri has opened the card
            # (see comment above), so just say plainly which way the boot went.
            for _ in $(seq 1 40); do
              for f in /sys/class/drm/card*-Virtual-1/enabled; do
                if [ -e "$f" ] && [ "$(cat "$f")" = "enabled" ]; then
                  echo "vkms parking output up: $f"
                  exit 0
                fi
              done
              sleep 0.25
            done
            echo "vkms parking output born dead: Virtual-1 never enabled; desktops run in soft mode this session"
          '';
        };
      };
    };

  flake.modules.homeManager.niri =
    {
      osConfig,
      config,
      pkgs,
      lib,
      ...
    }:
    let
      onNiri = (osConfig.my.desktop.environment or "gnome") == "niri";

      enableDesktops = pkgs.writeShellApplication {
        name = "noctalia-enable-niri-desktops";
        runtimeInputs = [
          pkgs.jq
          pkgs.coreutils
        ];
        text = ''
          plugins="$HOME/.config/noctalia/plugins.json"
          settings="$HOME/.config/noctalia/settings.json"

          # 1. Enable the plugin in plugins.json. Merge-only: preserve everything else,
          # and retry because Noctalia creates the file on first run.
          for _ in $(seq 1 30); do
            if [ -f "$plugins" ]; then
              if [ "$(jq -r '.states["sc-niri-desktops"].enabled // false' "$plugins" 2>/dev/null)" != "true" ]; then
                tmp="$(mktemp "$plugins.XXXXXX")"
                if jq '.states["sc-niri-desktops"] = ((.states["sc-niri-desktops"] // {}) + {enabled: true})' "$plugins" > "$tmp" 2>/dev/null; then
                  mv "$tmp" "$plugins"
                else
                  rm -f "$tmp"
                fi
              fi
              break
            fi
            sleep 1
          done

          # 2. Disable the launcher's built-in global window rows in plain searches:
          # the plugin's desktop-scoped provider replaces them (handleSearch), and the
          # built-in ones would duplicate results and leak hidden-desktop windows into
          # every search. The global list stays reachable via ">win".
          for _ in $(seq 1 30); do
            if [ -f "$settings" ]; then
              if [ "$(jq -r '.appLauncher.enableWindowsSearch // false' "$settings" 2>/dev/null)" = "false" ]; then
                break
              fi
              tmp="$(mktemp "$settings.XXXXXX")"
              if jq '.appLauncher.enableWindowsSearch = false' "$settings" > "$tmp" 2>/dev/null; then
                mv "$tmp" "$settings"
                break
              fi
              rm -f "$tmp"
            fi
            sleep 1
          done

          # 3. Pin the desktop-name bar widget to left[0], the far-left start of the
          # bar, just ahead of the Workspace pills that follow it. Same idempotent
          # merge shape as the cheatsheet placement (noctalia-keybind-cheatsheet.nix).
          for _ in $(seq 1 30); do
            if [ -f "$settings" ]; then
              if jq -e '
                    def me: .id == "plugin:sc-niri-desktops";
                    (.bar.widgets.left[0].id == "plugin:sc-niri-desktops")
                    and ([.bar.widgets.center[]?, .bar.widgets.right[]?] | any(me) | not)
                    and ([.bar.widgets.left[]?] | map(select(me)) | length == 1)
                  ' "$settings" >/dev/null 2>&1; then
                exit 0
              fi
              tmp="$(mktemp "$settings.XXXXXX")"
              if jq '
                    def me: .id == "plugin:sc-niri-desktops";
                    ([.bar.widgets.left[]?, .bar.widgets.center[]?, .bar.widgets.right[]?]
                       | map(select(me)) | .[0]) as $found
                    | ($found // {"id": "plugin:sc-niri-desktops"}) as $w
                    | .bar.widgets.left   = ([$w] + ((.bar.widgets.left   // []) | map(select(me | not))))
                    | .bar.widgets.center = ((.bar.widgets.center // []) | map(select(me | not)))
                    | .bar.widgets.right  = ((.bar.widgets.right  // []) | map(select(me | not)))
                  ' "$settings" > "$tmp" 2>/dev/null; then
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
        # Drop-in plugin, symlinked to the working tree so plugin edits are live on the
        # next Noctalia restart (out-of-store, README.md §6.3). Linked per FILE, not as a
        # directory: Noctalia persists plugin state to <pluginDir>/settings.json, so the
        # directory itself must stay a real writable dir (a dir symlink made that write
        # fail silently and the plugin lost activeDesktop/membership on every restart).
        xdg.configFile."noctalia/plugins/sc-niri-desktops/manifest.json".source =
          config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/nixos/modules/features/desktop/niri/niri-desktops/plugin/manifest.json";
        xdg.configFile."noctalia/plugins/sc-niri-desktops/Main.qml".source =
          config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/nixos/modules/features/desktop/niri/niri-desktops/plugin/Main.qml";
        xdg.configFile."noctalia/plugins/sc-niri-desktops/BarWidget.qml".source =
          config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/nixos/modules/features/desktop/niri/niri-desktops/plugin/BarWidget.qml";
        xdg.configFile."noctalia/plugins/sc-niri-desktops/DesktopWindowsProvider.qml".source =
          config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/nixos/modules/features/desktop/niri/niri-desktops/plugin/DesktopWindowsProvider.qml";

        # Login oneshot bound to noctalia-shell (same shape as noctalia-cheatsheet in
        # noctalia-keybind-cheatsheet.nix): runs once the shell is up, re-runs on restart.
        systemd.user.services.noctalia-niri-desktops = {
          Unit = {
            Description = "Enable the Noctalia niri-desktops plugin (niri session)";
            PartOf = [ "noctalia-shell.service" ];
            After = [ "noctalia-shell.service" ];
            Requires = [ "noctalia-shell.service" ];
          };
          Install.WantedBy = [ "noctalia-shell.service" ];
          Service = {
            Type = "oneshot";
            RemainAfterExit = true;
            ExecStart = "${enableDesktops}/bin/noctalia-enable-niri-desktops";
          };
        };
      };
    };
}
