# The application door: my.apps.<name> declares a GUI app and installs it confined by
# default. Declaring an app here is how it gets installed; the declaration builds it
# wrapped (private filesystem view, filtered session bus, security-context Wayland
# socket, no devices unless granted), so "sandboxed from the get-go" is a property of
# the install path itself. Unwrapped installation is the exception a genre file must
# take deliberately by using home.packages directly.
#
# Cross-layer: the homeManager half is the engine (wrapping, per-app socket services);
# the nixos half feeds the confined-app registry that security-surface reports, so
# coverage moves automatically as apps are declared. Design, trial criteria for the
# nixpak engine underneath, and the eject rule:
# subsystems/security/containment/2026-08-28_sandboxing-posture-map.html.
#
# What a wrapped app gets, and does not get:
#   - Files: a private empty home (tmpfs), plus exactly the homeRw/homeRo grants.
#     The real home, and every jewel in it, is absent rather than forbidden.
#   - Wayland: a security-context socket from a per-app way-secure user service. niri
#     marks such clients restricted and withholds data-control (clipboard sniffing),
#     screencopy, and virtual input. The real sockets and the niri IPC socket are not
#     bound, and their env vars are cleared.
#   - Session bus: xdg-dbus-proxy, deny by default; portals, notifications and the
#     tray allowed, plus per-app dbusTalk/dbusOwn grants.
#   - Portals: the flatpak-info shim makes xdg-desktop-portal treat the app as
#     sandboxed, so file dialogs grant exactly the picked file (document portal).
#   - Devices: mic/speakers (audio) and GPU (gpu) are opt-in dials, off by default.
#   - Network: on by default (dial), observed by OpenSnitch either way.
#   - PATH: only the app and the commands declared under `cli` (helpers that run in
#     the same box). Everything else the package ships in bin/ is dropped, so a boxed
#     package exposes nothing unboxed.
#
# Tested, not trusted: a build-time check on the assembled profile fails the rebuild if
# any launch path for a declared app bypasses the box, and confinement-verify (a user
# unit at login and after every switch, also a command) starts each real box around a
# probe and reports what it sees inside to security-surface. See "the regression test"
# below.
{ inputs, ... }:
{
  flake.modules.homeManager.confinement =
    {
      osConfig,
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.my.apps;

      waySecure = pkgs.callPackage ./_way-secure-package.nix { };
      mkNixPak = inputs.nixpak.lib.nixpak {
        inherit (pkgs) lib;
        inherit pkgs;
      };

      # One socket per app, named for the declaration, created by a session service so
      # it exists before any launch. Lives in $XDG_RUNTIME_DIR beside the real one.
      socketName = name: "wayland-confined-${name}";

      # A box-private X server, prepended to the app's own entry point. The script
      # replaces the package's mainProgram via hiPrio symlinkJoin, so nixpak wraps OUR
      # entry (which starts satellite, waits for its socket in the box's private /tmp,
      # exports DISPLAY, and execs the real binary). addMetaAttrs keeps mainProgram
      # pointing at the shim so lib.getExe -- which the journaled launcher relies on --
      # resolves to it, not past it.
      withPrivateX11 =
        name: package:
        let
          mainProg = baseNameOf (lib.getExe package);
          shim = pkgs.writeShellScriptBin mainProg ''
            # satellite spawns an Xwayland process, found via PATH -- which inside the
            # box holds coreutils only, so without this line it dies instantly. Its
            # output goes to stderr ON PURPOSE: the first version muted it, and the
            # silent death cost a debugging round. Components the app depends on do
            # not get silenced.
            export PATH=${
              lib.makeBinPath [
                pkgs.xwayland
                pkgs.coreutils
              ]
            }:$PATH
            ${lib.getExe pkgs.xwayland-satellite} :9 >&2 &
            export DISPLAY=:9
            for _ in $(seq 100); do
              [ -S /tmp/.X11-unix/X9 ] && break
              sleep 0.05
            done
            if [ ! -S /tmp/.X11-unix/X9 ]; then
              echo "private X server FAILED to start; the app may crash" >&2
            fi
            exec "${lib.getExe package}" "$@"
          '';
        in
        lib.addMetaAttrs { mainProgram = mainProg; } (
          pkgs.symlinkJoin {
            name = "${name}-private-x11";
            paths = [
              (lib.hiPrio shim)
              package
            ];
          }
        );

      wrapApp =
        name: app:
        (mkNixPak {
          config =
            { sloth, ... }:
            {
              app.package = if app.x11 then withPrivateX11 name app.package else app.package;
              # Helper commands ride in the same box: nixpak wraps each one with the
              # identical sandbox, so `obsidian-cli` sees the same private world as
              # the Obsidian it talks to.
              app.extraEntrypoints = map (c: "/bin/${c}") app.cli;
              flatpak.appId = app.id;
              flatpak.desktopFile = app.desktopFile;

              # Deny-by-default bus with the grants every GUI app needs to feel native:
              # the portal family (file dialogs, opening links), notifications, and the
              # tray. Everything else is a per-app dial.
              dbus.policies = {
                "${app.id}" = "own";
                "org.freedesktop.portal.*" = "talk";
                "org.freedesktop.Notifications" = "talk";
                "org.kde.StatusNotifierWatcher" = "talk";
              }
              // lib.genAttrs app.dbusTalk (_: "talk")
              // lib.genAttrs app.dbusOwn (_: "own");

              # Log every filtered bus call, so a boxed app reaching for a name we did
              # not grant leaves a record instead of failing silently. Part of the
              # full-observability rule: containment must feed the log pipeline, never
              # blind it. --log rides in the proxy's own args (nixpak appends --filter
              # after these).
              dbus.args = lib.mkAfter [ "--log" ];

              gpu.enable = app.gpu;
              fonts.enable = true;
              locale.enable = true;

              # Local time inside the box. Default provider "host" binds the machine's
              # /etc/localtime, so the box always shows the same zone as the rest of the
              # system (America/Denver today, set once in base/locale.nix) instead of
              # the box's UTC default. Inheriting rather than hardcoding is the point:
              # change the machine's zone in one place and every box follows, which is
              # also what keeps it matching a phone set to the same location.
              timeZone.enable = true;

              # Give a networked app its internet through pasta, not the host network
              # namespace. Without this, network = true shares the host net namespace,
              # and Linux abstract-namespace sockets are scoped to that namespace, so
              # the app can reach XWayland's abstract socket and drive X11 (input
              # injection, screen scrape) against other X clients, straight through the
              # Wayland security context. pasta's default isolate mode puts the app in
              # its own net namespace with outbound-only connectivity, which closes
              # that hole as a side effect. Cost: no localhost/LAN reach from the box,
              # which none of these GUI apps need (all are outbound-only). Verified
              # live: with pasta the abstract X11 connect is refused.
              pasta.enable = app.network;

              bubblewrap = {
                inherit (app) network;
                sockets.pipewire = app.audio;
                sockets.pulse = app.audio;
                # No controlling terminal inside the box (blocks TIOCSTI keystroke
                # injection into the launching terminal), and no orphaned sandboxes.
                newSession = true;
                dieWithParent = true;

                # The private home is what's absent, not a mount: bwrap synthesizes
                # parent directories for bind targets in its root tmpfs, so $HOME
                # inside holds exactly the granted paths and session-scratch below.
                # Never tmpfs $HOME itself: nixpak orders binds before tmpfs mounts,
                # so a whole-home tmpfs silently masks every grant (found live: the
                # vault vanished from inside the box).
                #
                # Scratch an app may write and lose on exit: its cache. /tmp is NOT
                # here, deliberately -- see the bind below.
                tmpfs = [
                  (sloth.concat' sloth.homeDir "/.cache")
                ];

                bind.rw =
                  # The runtime dir is a per-APP directory too, bound over
                  # $XDG_RUNTIME_DIR so the doc, bus and socket binds below land
                  # inside it. Without this, each bwrap instance gets a fresh empty
                  # runtime dir, and anything the app creates there is invisible to
                  # everything else -- which is where obsidian-cli went blind: Obsidian
                  # listens on $XDG_RUNTIME_DIR/.obsidian-cli.sock, and a helper in a
                  # sibling box (or on the host) could not see it. One real directory
                  # per app, shared by the app and its own helpers, still hiding every
                  # other app's and the host's sockets. It is what a runtime dir is to
                  # an unboxed app: session-scoped and its own. First in the list, so
                  # the finer binds under it mount inside it.
                  [
                    [
                      (sloth.mkdir (sloth.concat' sloth.runtimeDir "/confined-run-${name}"))
                      sloth.runtimeDir
                    ]
                  ]
                  ++
                    # /tmp is a per-APP directory, stable across launches of the same
                    # app -- never a per-launch tmpfs. Chromium/Electron single-instance
                    # detection lives there: the profile's SingletonSocket symlink points
                    # into /tmp, and a fresh tmpfs per launch means no launch can ever
                    # see the previous one's socket, so every activation booted a whole
                    # NEW instance (found live: 9 Obsidian processes, 3 Discords in the
                    # tray, all sharing one profile). With a stable /tmp, launch #2
                    # reaches launch #1's socket, hands over its request, and exits --
                    # the normal open-a-window behavior. Per-app under the runtime dir:
                    # other apps still cannot see it, and logout cleans it.
                    [
                      [
                        (sloth.mkdir (sloth.concat' sloth.runtimeDir "/confined-tmp-${name}"))
                        "/tmp"
                      ]
                    ]
                  ++ map (p: sloth.concat' sloth.homeDir "/${p}") app.homeRw
                  # The document portal's FUSE mount: where portal-granted files
                  # materialize. Whole mount rather than the per-app subtree, because
                  # the subtree only exists after a first grant and a bind made at
                  # launch would miss it. Tighten to by-app when nixpak grows support.
                  ++ [ (sloth.concat' sloth.runtimeDir "/doc") ];

                bind.ro =
                  map (p: sloth.concat' sloth.homeDir "/${p}") app.homeRo
                  # The security-context socket is the only Wayland doorway in the box.
                  # ro is correct for sockets: connect() is exempt from read-only mount
                  # write blocking, which only guards regular files and directories.
                  ++ [ (sloth.concat' sloth.runtimeDir "/${socketName name}") ]
                  # Identity baseline: who uid 1000 is. A box without /etc/passwd has
                  # no answer to getpwuid(), and the failures are quiet and scattered:
                  # the one that cost a night is the X server's "allow the local user"
                  # rule, which must resolve the uid to a name and refuses every client
                  # when it cannot -- so Discord got a NULL display with a working X
                  # server two feet away, and segfaulted on its own unchecked deref.
                  # Read-only, and no secret: these files are world-readable on the
                  # host by design.
                  ++ [
                    "/etc/passwd"
                    "/etc/group"
                    "/etc/nsswitch.conf"
                    # The remaining machine facts apps commonly assume, added from the
                    # answer key rather than the next crash: Flatpak's runtime has
                    # provided both to every sandboxed app for a decade, which is as
                    # tested as "apps expect this" gets. machine-id is what D-Bus
                    # libraries read to identify the machine; os-release is what "you
                    # are running on <distro>" reporting reads. The baseline rule these
                    # all follow: world-readable FACTS about the machine are free,
                    # CAPABILITIES (files, devices, sockets) are per-app dials.
                    "/etc/machine-id"
                    "/etc/os-release"
                  ]
                  # The system trust store: the list of certificate authorities that
                  # lets an app confirm it is talking to the real server, not an
                  # impostor. Electron ships its own copy, so Obsidian does not need
                  # this, but ordinary tools and Thunderbird read the system file, and a
                  # box without it fails TLS confusingly. Bind the cacert bundle to the
                  # standard path (SSL_CERT_FILE below points anything that asks at it).
                  ++ [
                    [
                      "${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt"
                      "/etc/ssl/certs/ca-certificates.crt"
                    ]
                  ]
                  # CPU topology. Chromium reads it at startup (core count, cache sizes,
                  # cpufreq) and SEGFAULTS in the box without it -- Discord died at
                  # status 139 with crashpad logging "open .../cpu0/cpufreq/...: No such
                  # file". Read-only and not sensitive: it is the same information any
                  # process on the host can read, and withholding it buys nothing while
                  # breaking every Chromium-based app. Obsidian survived without it only
                  # because its build does not probe as far.
                  ++ [ "/sys/devices/system/cpu" ];

                # NVIDIA device nodes are not covered by nixpak's gpu module (it binds
                # /dev/dri and the driver userspace only); on this NVIDIA-primary host
                # GL/Vulkan need the control and memory-map devices too. -try binds, so
                # a host without them is unaffected.
                bind.dev =
                  # Camera nodes, only when granted. -try binds, so a machine with no
                  # camera attached is unaffected and the app simply finds none. Several
                  # nodes because a single camera commonly registers more than one
                  # (a capture node plus a metadata node).
                  lib.optionals app.camera [
                    "/dev/video0"
                    "/dev/video1"
                    "/dev/video2"
                    "/dev/media0"
                  ]
                  ++ lib.optionals (app.gpu && (osConfig.my.hardware.nvidia.enable or false)) [
                    "/dev/nvidia0"
                    "/dev/nvidiactl"
                    "/dev/nvidia-modeset"
                    "/dev/nvidia-uvm"
                    "/dev/nvidia-uvm-tools"
                  ];

                env = {
                  # Point the app at its restricted socket, and blind it to the real
                  # one, the X11 path, and the compositor IPC socket. The socket files
                  # are unreachable regardless (not bound); blanking the variables
                  # keeps a probing app from even knowing the doors exist. Empty
                  # string, not null: the nixpak launcher's argument evaluator panics
                  # on a JSON null, so null env values crash every launch.
                  # A usable PATH. Nothing sets one inside the box, and an app whose
                  # launcher shells out to ordinary tools then dies on "ln: command not
                  # found" -- which is how Discord failed, in its own stage-modules
                  # script, before it ever drew a window. The trap is already on record
                  # from the ingest sandbox ("PATH does not survive"); this is the
                  # general fix rather than a per-app workaround. coreutils only: the
                  # box should carry what a launcher script needs, not a shell
                  # environment.
                  PATH = "${pkgs.coreutils}/bin";

                  WAYLAND_DISPLAY = socketName name;
                  # DISPLAY is deliberately NOT here. It must be ABSENT inside the box,
                  # not blank: a blank value is the poisonous middle state. Native code
                  # gates its X11 path on the variable EXISTING (getenv != NULL), so
                  # DISPLAY="" passes the gate and then libX11 crashes parsing an empty
                  # display name -- Discord's discord_utils.node segfaulted exactly
                  # there (minidump: libX11 <- discord_utils, SEGV), killing its main
                  # renderer on a loop behind the splash. Pure-Wayland setups run these
                  # apps fine because their DISPLAY is unset. nixpak's env cannot unset
                  # (null panics its launcher), so the launcher below strips it from the
                  # unit environment instead, and nothing re-introduces it.
                  NIRI_SOCKET = "";
                  # Point TLS libraries at the bundle bound above, for tools that read
                  # the variable rather than probing the default path.
                  SSL_CERT_FILE = "/etc/ssl/certs/ca-certificates.crt";
                }
                // app.env;
              };
            };
        }).config.env;

      # Launch every boxed app as a transient systemd user service rather than as a
      # bare process, and the whole observability problem changes shape. A desktop
      # launch otherwise lands in a scope named for whatever spawned it
      # (app-niri-ghostty-4859.scope, if it came from a terminal), and the app's
      # stdout goes to that launcher rather than to journald -- which is why the
      # bus-call logging enabled earlier produced records nothing collected.
      #
      # As a service: output is journald's by default, tagged with a stable
      # SyslogIdentifier, so `journalctl --user -t confined-<name>` is the app's own
      # log. The cgroup becomes the box's identity too, so a pid found in an audit
      # record can be mapped back to the app that owns it -- the same attribution the
      # network stream gets, applied to the other two streams.
      #
      # No fixed unit name: Electron re-activates a running instance, and a fixed name
      # would collide on the second launch. systemd names each run-uN.service; the
      # identifier is what makes them all one app in the log.
      #
      # UnsetEnvironment names the loader variables as well as DISPLAY, because there is
      # exactly one environment channel into a box and all three arrive by it. A unit does
      # NOT inherit the shell that ran systemd-run -- measured: LD_PRELOAD set in the
      # calling shell arrives unset inside the unit -- it inherits the user manager's
      # environment block, which is where DISPLAY=:0 comes from and which any process
      # running as this user may write with `systemctl --user set-environment`. Left
      # unstripped, one such write loads an attacker's shared object into every boxed app
      # at launch, inside the box, holding that box's grants. Flatpak strips both names for
      # the same reason. Verified: a probe var set in the manager block reaches a unit, and
      # UnsetEnvironment removes it; the properties accumulate, so one name per line.
      journaledLauncher =
        name: wrapped:
        let
          # lib.getExe, never "${wrapped}/bin/${name}". nixpak wraps the package's
          # mainProgram, and a package whose mainProgram differs from the attribute name
          # leaves its other binaries passed through RAW: discord ships bin/Discord
          # (wrapped) beside bin/discord (the original, unsandboxed). Launching by
          # attribute name therefore ran the app with no box at all while the confined
          # registry counted it as protected -- a security report claiming coverage it
          # did not have, which is worse than no report. getExe resolves to the same
          # binary nixpak wrapped, by construction, so the two cannot drift apart.
          inner = lib.getExe wrapped;

          # The mainProgram's own name gets a launcher too, whenever it differs from the
          # attribute name. The desktop entry nixpak ships is upstream's, so its Exec is
          # upstream's command -- `Exec=Discord`, resolved off PATH -- and the wrapped tree
          # puts that exact name on PATH pointing STRAIGHT at the bwrap wrapper. Every
          # desktop and keybind launch of Discord therefore went around this launcher: boxed,
          # but with no unit, no `confined-discord` journal identity, and none of the
          # UnsetEnvironment stripping above. The same divergence that once launched the app
          # unboxed (getExe, below) and then resolved to the plain package (priority, below),
          # now at the layer that actually starts it. Shadowing both names ends the class:
          # whichever name anything invokes, it lands here.
          mainProg = baseNameOf inner;

          script = ''
            exec ${pkgs.systemd}/bin/systemd-run \
              --user --collect --same-dir \
              --property=UnsetEnvironment=DISPLAY \
              --property=UnsetEnvironment=LD_PRELOAD \
              --property=UnsetEnvironment=LD_AUDIT \
              --property=SyslogIdentifier=confined-${name} \
              --property=Description="Confined ${name}" \
              -- ${inner} "$@"
          '';
        in
        pkgs.symlinkJoin {
          name = "journaled-${name}";
          paths = [
            (pkgs.writeShellScriptBin name script)
          ]
          ++ lib.optional (mainProg != name) (pkgs.writeShellScriptBin mainProg script);
        };

      # Every box, resolved once: the nixpak-wrapped package, the binary it actually
      # wraps, that binary's name, the journaled launcher in front of it, and the
      # installed tree. The confined packages, the build-time check and the runtime
      # verifier all read from here, so the thing installed and the thing tested are
      # one thing and cannot drift apart.
      boxes = lib.mapAttrs (
        name: app:
        let
          wrapped = wrapApp name app;
          inner = lib.getExe wrapped;
          mainProg = baseNameOf inner;
          launcher = journaledLauncher name wrapped;

          # A helper command's launcher: the same box (nixpak wrapped it beside the
          # app), with the same three environment names stripped. Not a systemd unit,
          # because a command-line tool's output belongs to the terminal that ran it;
          # the box is the guarantee, the journal identity is the GUI app's.
          cliShims = map (
            c:
            pkgs.writeShellScriptBin c ''
              exec ${pkgs.coreutils}/bin/env -u DISPLAY -u LD_PRELOAD -u LD_AUDIT ${wrapped}/bin/${c} "$@"
            ''
          ) app.cli;

          # Everything the confined tree may put on PATH. The check and the verifier
          # fail on anything else.
          allowed = lib.unique (
            [
              name
              mainProg
            ]
            ++ app.cli
          );
        in
        {
          inherit
            inner
            launcher
            mainProg
            allowed
            ;
          inherit (app) id cli;

          # The wrapped app, with its binary shadowed by the journaled launcher. hiPrio
          # so the launcher wins over the package's own entry of the same name, while
          # the desktop files and everything else nixpak rewrote are kept.
          #
          # Priority -5, deliberately BETWEEN hiPrio (-10) and the default (5) --
          # LOWER numbers win in buildEnv, which the first attempt got backwards: 6 is
          # WORSE than the default, so the plain thunderbird beat the confined tree and
          # /etc/profiles/bin/thunderbird resolved to the raw unsandboxed binary while
          # the registry counted the app protected. The discord trap, reproduced at the
          # priority layer; caught by checking the launcher target before launching. A
          # programs.* Home Manager module (thunderbird's, notably) may install the same
          # app unwrapped for its own declarative config machinery: the confined tree
          # must beat that plain install (10) so the door owns the launch path. But the
          # focus-app keybind machinery ships its own hiPrio (5) desktop entries for
          # these apps, and matching hiPrio here made two priority-5 discord.desktop
          # files collide and fail the build. Between the two, everything resolves:
          # focus-app entry (-10) > confined tree (-5) > plain package (5).
          tree = lib.addMetaAttrs { priority = -5; } (
            pkgs.symlinkJoin {
              name = "confined-${name}";
              paths = [
                (lib.hiPrio launcher)
              ]
              ++ cliShims
              ++ [ wrapped ];
              # bin/ holds the launchers and the declared helpers, nothing else. The
              # package's remaining binaries (obsidian-cli before it was declared,
              # Thunderbird's .thunderbird-wrapped) are raw and unboxed, and putting
              # them on PATH beside a boxed app is exactly the false coverage this
              # module exists to prevent. Dropped here, asserted by the check below.
              postBuild = ''
                for f in "$out"/bin/* "$out"/bin/.[!.]*; do
                  [ -e "$f" ] || [ -L "$f" ] || continue
                  case "''${f##*/}" in
                    ${lib.concatMapStringsSep " | " lib.escapeShellArg allowed}) ;;
                    *) rm -f "$f" ;;
                  esac
                done
              '';
            }
          );
        }
      ) cfg;

      confinedPackages = lib.mapAttrsToList (_: b: b.tree) boxes;

      socketServices = lib.mapAttrs' (
        name: app:
        lib.nameValuePair "confined-wayland-${name}" {
          Unit = {
            Description = "Security-context Wayland socket for ${name} (way-secure)";
            PartOf = [ "graphical-session.target" ];
            After = [ "graphical-session.target" ];
          };
          Service = {
            # A stale socket file from a previous session makes bind() fail, so clear
            # it first; way-secure then creates, binds and serves until killed.
            ExecStartPre = "${pkgs.coreutils}/bin/rm -f %t/${socketName name}";
            ExecStart = lib.escapeShellArgs [
              (lib.getExe waySecure)
              "--socket-path"
              "%t/${socketName name}"
              "-e"
              "my.apps"
              "-a"
              app.id
            ];
            Restart = "on-failure";
          };
          Install.WantedBy = [ "graphical-session.target" ];
        }
      ) cfg;

      # ---- the regression test ----------------------------------------------------
      # Two layers, because each of the three launch-path bugs on record was invisible
      # to a check one layer below it (a raw binary launched by attribute name; a
      # buildEnv priority that let the plain package win; a desktop entry that ran the
      # bwrap wrapper around the launcher). A guarantee that is checked once by hand
      # and then trusted is a guarantee that rots, and every one of those did.
      #
      # Layer 1 runs at BUILD time against the assembled user profile, the same files
      # the shell and the desktop resolve: every name the app answers to must be the
      # journaled launcher, the launcher's target must be a nixpak wrapper, the
      # launcher must strip the three environment names, the confined desktop entry
      # must exist and start the app, and no desktop entry anywhere may point an
      # absolute path at anything but the launcher. A failure fails the rebuild, so a
      # broken box never becomes the live system.
      #
      # Layer 2 runs on the MACHINE, at login and after every switch: each real box is
      # started with confinement-probe in place of the app, and what the probe sees
      # from inside is judged and written where security-surface reads it. That is the
      # 2026-08-29 inside-the-box probe, made permanent.
      launchPathCheck = ''
        confinement_check() {
          local name=$1 main=$2 id=$3 launcher=$4 inner=$5 tree=$6
          shift 6
          local profile=$out/home-path
          local n live want f exec_line tok base first target ok
          fail() { echo "confinement: $name: $1" >&2; exit 1; }

          # Nothing on PATH from this tree but the launchers and declared helpers.
          for f in "$tree"/bin/* "$tree"/bin/.[!.]*; do
            [ -e "$f" ] || [ -L "$f" ] || continue
            base=''${f##*/}
            ok=0
            for n in "$name" "$main" "$@"; do [ "$base" = "$n" ] && ok=1; done
            [ "$ok" = 1 ] || fail "confined tree puts '$base' on PATH unboxed"
          done

          # Each declared helper: the profile's command is the tree's shim, and the
          # shim runs a nixpak wrapper with the loader variables stripped.
          for n in "$@"; do
            live=$(readlink -f "$profile/bin/$n" 2>/dev/null || true)
            want=$(readlink -f "$tree/bin/$n" 2>/dev/null || true)
            [ -n "$live" ] && [ "$live" = "$want" ] ||
              fail "cli bin/$n resolves to '$live', not the box's shim"
            target=$(sed -n 's/^exec .* \(\/nix\/store\/[^ ]*\) "\$@"$/\1/p' "$live")
            [ -n "$target" ] && grep -q BUBBLEWRAP_ARGS "$target" ||
              fail "cli bin/$n does not run a nixpak wrapper"
            grep -q -- "-u LD_PRELOAD -u LD_AUDIT" "$live" ||
              fail "cli bin/$n does not strip the loader variables"
          done

          for n in "$name" "$main"; do
            live=$(readlink -f "$profile/bin/$n" 2>/dev/null || true)
            want=$(readlink -f "$launcher/bin/$n")
            [ -n "$live" ] && [ "$live" = "$want" ] ||
              fail "bin/$n resolves to '$live', not the journaled launcher $want"
          done

          grep -qF -- "-- $inner " "$launcher/bin/$name" ||
            fail "launcher does not exec the wrapped binary $inner"
          grep -q BUBBLEWRAP_ARGS "$inner" ||
            fail "launcher target $inner is not a nixpak wrapper"
          for n in DISPLAY LD_PRELOAD LD_AUDIT; do
            grep -q "UnsetEnvironment=$n" "$launcher/bin/$name" ||
              fail "launcher does not strip $n"
          done

          f=$profile/share/applications/$id.desktop
          [ -e "$f" ] || fail "confined desktop entry $id.desktop is not installed"
          first=$(sed -n 's/^Exec=//p' "$f" | head -1 |
            awk '{ for (i = 1; i <= NF; i++) { if ($i == "env" || $i ~ /=/) continue; print $i; exit } }')
          base=''${first##*/}
          [ "$base" = "$name" ] || [ "$base" = "$main" ] ||
            fail "$id.desktop starts '$first', not the app"

          for f in "$profile"/share/applications/*.desktop; do
            exec_line=$(sed -n 's/^Exec=//p' "$f" 2>/dev/null | head -1)
            [ -n "$exec_line" ] || continue
            for tok in $exec_line; do
              base=''${tok##*/}
              [ "$base" = "$name" ] || [ "$base" = "$main" ] || continue
              case "$tok" in
                */*)
                  [ "$(readlink -f "$tok")" = "$(readlink -f "$launcher/bin/$base")" ] ||
                    fail "$(basename "$f") runs '$tok' directly, around the launcher"
                  ;;
              esac
            done
          done
        }
      ''
      + lib.concatStrings (
        lib.mapAttrsToList (
          name: b:
          "confinement_check ${
            lib.escapeShellArgs (
              [
                name
                b.mainProg
                b.id
                "${b.launcher}"
                b.inner
                "${b.tree}"
              ]
              ++ b.cli
            )
          }\n"
        ) boxes
      );

      probe = pkgs.writeShellScript "confinement-probe" (
        lib.replaceStrings
          [ "@wlPaste@" "@timeout@" ]
          [ "${pkgs.wl-clipboard}/bin/wl-paste" "${pkgs.coreutils}/bin/timeout" ]
          (builtins.readFile ./confinement-probe.sh)
      );

      manifest = pkgs.writeText "confinement-manifest.json" (
        builtins.toJSON (
          lib.mapAttrsToList (name: b: {
            inherit name;
            inherit (b)
              id
              mainProg
              inner
              cli
              allowed
              ;
            launcher = "${b.launcher}/bin/${name}";
            tree = "${b.tree}";
          }) boxes
        )
      );

      verify = pkgs.writeShellApplication {
        name = "confinement-verify";
        runtimeInputs = [
          pkgs.coreutils
          pkgs.jq
          pkgs.gnugrep
          pkgs.gnused
        ];
        text = ''
          MANIFEST=${manifest}
          PROBE=${probe}
        ''
        + builtins.readFile ./confinement-verify.sh;
      };

      verifyService = {
        confinement-verify = {
          Unit = {
            Description = "Verify every confined app's box from inside";
            PartOf = [ "graphical-session.target" ];
            # After the sockets, so the clipboard check has a compositor to be
            # refused by rather than no socket at all.
            After = [
              "graphical-session.target"
            ]
            ++ map (n: "confined-wayland-${n}.service") (lib.attrNames cfg);
          };
          Service = {
            Type = "oneshot";
            ExecStart = lib.getExe verify;
            # The same three names the journaled launcher strips, so the probe's
            # `display` line describes the box and not this unit's environment.
            UnsetEnvironment = [
              "DISPLAY"
              "LD_PRELOAD"
              "LD_AUDIT"
            ];
          };
          Install.WantedBy = [ "graphical-session.target" ];
        };
      };
    in
    {
      options.my.apps = lib.mkOption {
        type = lib.types.attrsOf (
          lib.types.submodule (
            { name, ... }:
            {
              options = {
                package = lib.mkOption {
                  type = lib.types.package;
                  description = "The unwrapped application package the door confines.";
                };
                id = lib.mkOption {
                  type = lib.types.str;
                  default = "app.confined.${name}";
                  description = ''
                    Application ID: the app's D-Bus/portal identity and its rewritten
                    desktop-entry name. Portal grants and bus policy key off it.
                  '';
                };
                desktopFile = lib.mkOption {
                  type = lib.types.str;
                  default = "${name}.desktop";
                  description = ''
                    The package's main .desktop file name, renamed to <id>.desktop in
                    the wrapped output so launchers pick up the confined entry point.
                  '';
                };
                homeRw = lib.mkOption {
                  type = lib.types.listOf lib.types.str;
                  default = [ ];
                  description = ''
                    $HOME-relative paths the app may read and write: its working data
                    and its own config directory. Everything else under $HOME does not
                    exist inside the box.
                  '';
                };
                homeRo = lib.mkOption {
                  type = lib.types.listOf lib.types.str;
                  default = [ ];
                  description = "$HOME-relative paths the app may read but not change.";
                };
                network = lib.mkOption {
                  type = lib.types.bool;
                  default = true;
                  description = "Network access (observed by OpenSnitch either way).";
                };
                gpu = lib.mkOption {
                  type = lib.types.bool;
                  default = false;
                  description = "GPU acceleration: /dev/dri, the host GL/Vulkan drivers, and on NVIDIA hosts the nvidia device nodes.";
                };
                audio = lib.mkOption {
                  type = lib.types.bool;
                  default = false;
                  description = "Sound and microphone: the PipeWire and PulseAudio sockets. One dial because the sockets do not separate playback from capture; per-direction control is a later PipeWire-policy job.";
                };
                x11 = lib.mkOption {
                  type = lib.types.bool;
                  default = false;
                  description = ''
                    A private X server inside the box, for apps whose native code
                    demands X11 unconditionally. Discord's discord_utils.node calls
                    libX11 without checking whether a display exists and segfaults
                    when none does (minidump-proven), so "no X11" is not survivable
                    for it.

                    This is NOT the host's X server: xwayland-satellite runs inside
                    the box, bridging X11 to the box's own security-context Wayland
                    socket. X exists for the app, and everything it can see or grab
                    through X terminates at the box boundary -- its own windows, on a
                    display no other app shares. The host X server, where other
                    clients' keystrokes live, stays invisible.
                  '';
                };

                camera = lib.mkOption {
                  type = lib.types.bool;
                  default = false;
                  description = ''
                    Camera access: binds /dev/video* into the box. Off by default and
                    absent rather than denied, so an app without it sees no camera at
                    all rather than a permission error.

                    Separate from `audio` deliberately. A video call needs both, but a
                    voice call needs only sound, and the difference between "can hear
                    the room" and "can see the room" is worth one line of config.

                    Honest limit: this is a switch, not a prompt. Linux has no working
                    per-app camera consent dialog outside Ubuntu's snap store, so an
                    app either has the device for its whole run or never does. What
                    this buys over the platform default is that the answer is written
                    down in one place instead of being implicit.
                  '';
                };

                dbusTalk = lib.mkOption {
                  type = lib.types.listOf lib.types.str;
                  default = [ ];
                  description = "Extra session-bus names the app may talk to, beyond the portal/notification/tray defaults.";
                };
                dbusOwn = lib.mkOption {
                  type = lib.types.listOf lib.types.str;
                  default = [ ];
                  description = "Extra session-bus names the app may own (claim as its own service names).";
                };
                env = lib.mkOption {
                  type = lib.types.attrsOf lib.types.str;
                  default = { };
                  description = "Extra environment variables inside the box (for example the Electron Wayland hint).";
                };
                cli = lib.mkOption {
                  type = lib.types.listOf lib.types.str;
                  default = [ ];
                  description = ''
                    Other commands the package ships that run in the SAME box, named by
                    their file under bin/: a helper that talks to the running app, such
                    as obsidian-cli. They share the app's private home, /tmp and runtime
                    dir, which is how a helper finds the app's socket. Everything else
                    the package puts in bin/ is dropped from PATH, so a boxed package
                    exposes nothing unboxed.
                  '';
                };
              };
            }
          )
        );
        default = { };
        description = ''
          The application door: GUI apps installed confined by default. Declaring an
          app here installs a wrapped package and its security-context Wayland socket
          service; the confined registry the surface report reads follows on its own.
        '';
      };

      config = lib.mkIf (cfg != { }) {
        home.packages = confinedPackages ++ [ verify ];
        home.extraBuilderCommands = launchPathCheck;
        systemd.user.services = socketServices // verifyService;
      };
    };

  # The registry half: every declared app, from every Home Manager user on the host,
  # reported by desktop-entry name so security-surface's coverage number moves without
  # a second list to maintain. Reading HM config from the NixOS layer is safe here
  # because nothing my.apps depends on reads this option back.
  flake.modules.nixos.confinement =
    { config, lib, ... }:
    {
      my.security.manager.confined = lib.flatten (
        lib.mapAttrsToList (
          _: user: lib.mapAttrsToList (_: app: "${app.id}.desktop") (user.my.apps or { })
        ) (config.home-manager.users or { })
      );
    };
}
