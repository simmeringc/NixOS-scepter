# Voxtype: FOSS (MIT) push-to-talk voice dictation, replacing OpenWhispr (the removed
# ai/openwhispr.nix, itself a replacement for ai/handy.nix). Native Rust daemon from
# nixpkgs, voxtype-onnx variant: the ONNX engines are compiled in, and we run NVIDIA's
# Parakeet 0.6B locally. Whisper-large-class accuracy, realtime-fast on CPU, no cloud
# paths at all (what OpenWhispr never quite was: its bundled whisper-server turned out to
# be a CPU-only build stuck on the weak `small` model, with local mode hidden behind
# manual localStorage edits).
#
# The dictation loop under niri:
#   1. Hotkey: voxtype's own evdev listener (hold the BACKTICK key to record, release to
#      transcribe and type). Same mechanism OpenWhispr used, same reason: niri fires
#      binds on press only and cannot bind a bare modifier, so hold-to-talk cannot be a
#      compositor bind. The listener reads /dev/input directly, which needs the "input"
#      group. NOTE: input-group membership lets any user process read all key events (a
#      keylogging surface); that is the accepted price of global hold-to-talk.
#
#      The config says F13, not GRAVE, and the indirection is what makes the key usable:
#      the listener only reads and never GRABS, so a trigger key still types. xremap's
#      modmap rewrites the physical backtick to F13 first (input/mac-keys.nix job 6), which
#      types nothing anywhere, so a long hold inserts nothing; Shift+` still gives ~. This
#      replaced LEFTCTRL on 2026-08-18, where the trigger was silent but every Ctrl shortcut
#      was a micro-recording (harmless - the RNNoise source in audio/mic-denoise.nix gates
#      out non-speech and the model returns empty - but constant once Ctrl became the
#      browser-shortcut hand).
#      A second trigger: holding the MIDDLE MOUSE BUTTON for 0.25s (middle-mouse-ptt.py,
#      the voxtype-middle-ptt service; voxtype's own listener is keyboards-only and has
#      no hold-threshold concept). Short middle clicks are untouched.
#   2. Transcription: Parakeet TDT v3 over ONNX Runtime on CPU, recording from the
#      RNNoise-denoised source. TDT's inferred punctuation is stripped by the
#      strip-model-punctuation patch below, so punctuation is dictated ("period",
#      "comma") via voxtype's spoken-punctuation processing. Model files are app-managed
#      cache (README.md 6.3), not in Nix: downloaded once into
#      ~/.local/share/voxtype/models/ (sources and the CTC alternative in config.toml).
#   3. Output: paste mode (config.toml): the transcription goes to the clipboard and one
#      Shift+Insert keystroke inserts it whole. The keystroke goes out via wtype, which
#      works under niri since 26.04 added the virtual-keyboard protocol (older comments
#      claiming wtype is broken under niri predate that); dotool/ydotool over /dev/uinput
#      remain the fallbacks. Ghostty needs its own shift+insert bind (dev/shell/
#      ghostty.nix); GUI toolkits honor it natively.
#   4. Output ducking: while recording/transcribing, the voxtype-duck watcher service
#      lowers every OTHER app's playback stream to 25% volume and restores the exact
#      volumes on idle. Per-stream on purpose: the master sink volume (and Noctalia's
#      volume OSD) stays untouched, and voxtype's own cue playback is excluded. Driven
#      by voxtype's runtime state file, so the restore happens on every path back to
#      idle (including empty transcriptions and errors).
#
# The system layer here also owns the uinput/input plumbing that openwhispr.nix used to
# provide and that OTHER features rely on: pkgs.dotool in niri-session.nix (the
# niri-control skill's injection fallback) and the mac-keys.nix key daemon both need the
# input/uinput groups. Removing this module breaks them; rehome the groups first (the
# handy.nix -> openwhispr.nix migration hit exactly this with dotool, commit 671af7b).
#
# Gated on the graphical role: rides with the workstation profile, off on a headless host.
# See modules/features/profiles/profiles.nix.
{
  # ---- System layer: uinput/ydotool injection stack + input access for the evdev listener ----
  flake.modules.nixos.voxtype =
    { config, lib, ... }:
    {
      config = lib.mkIf config.my.roles.graphical {
        # /dev/uinput device + "uinput" group: what dotool (and ydotool's daemon) type through.
        hardware.uinput.enable = true;

        # ydotoold daemon + "ydotool" group: voxtype's last typing fallback before clipboard.
        programs.ydotool.enable = true;

        users.users.simmeringc.extraGroups = [
          "input" # read /dev/input/event*: the evdev hold-to-talk listener (keylogging surface, see header)
          "uinput" # write /dev/uinput: dotool injection (also used by mac-keys.nix and niri-control)
          "ydotool" # ydotoold socket access
        ];
      };
    };

  # ---- User layer: the daemon, its config, and the CLI on PATH ----
  flake.modules.homeManager.voxtype =
    {
      config,
      osConfig,
      lib,
      pkgs,
      ...
    }:
    let
      # nixpkgs' voxtype-onnx skips the optional OSD binaries, so the daemon would have no
      # recording waveform (it logs "voxtype-osd-gtk4 not found" and gives up). Rebuild the
      # same package with the osd-gtk4 cargo feature: a GTK4 + gtk4-layer-shell overlay
      # (bottom-center waveform while recording), layer-shell so it works under niri.
      # Source build rather than binary cache, the price of the extra feature.
      #
      # The override must target cargoBuildFeatures/cargoCheckFeatures, NOT buildFeatures:
      # buildRustPackage lowers buildFeatures into the cargo* attrs before mkDerivation,
      # so an overrideAttrs on buildFeatures lands in an attr the cargo hooks never read.
      voxtype = pkgs.voxtype-onnx.overrideAttrs (old: {
        cargoBuildFeatures = old.cargoBuildFeatures ++ [ "osd-gtk4" ];
        cargoCheckFeatures = old.cargoCheckFeatures ++ [ "osd-gtk4" ];
        buildInputs = old.buildInputs ++ [
          pkgs.gtk4
          pkgs.gtk4-layer-shell
        ];
        # Behavior patches (headers in each file):
        #  - ctc-words-mode: CTC transcriptions come out as space-joined subword tokens
        #    ("fe llow") in 0.7.2 (and 0.7.5, same parakeet-rs pin); pass Words mode.
        #  - strip-model-punctuation: drop TDT's inferred punctuation before text
        #    processing, so dictated spoken punctuation is the only punctuation source.
        #  - osd-fresh-waveform: wipe the waveform ring whenever a new recording session
        #    starts (detected by the gap in the frame stream), so each press starts with
        #    a clean meter even on a quick re-press while the overlay is still visible.
        #  - osd-late-monitor-height: recompute the bottom-center margin on every show
        #    instead of once at build. At cold-boot login GDK can report no monitors
        #    yet, so the one-shot query fell back to assuming a 1080-tall screen and
        #    parked the overlay mid-screen for the whole session. Amended 2026-08-09: the
        #    query also skips Virtual-* connectors and takes the tallest remaining
        #    monitor; GDK's list is connection-ordered, and once the parking output
        #    (niri-desktops, then vkms) exists it can sort first, so the recompute kept
        #    resolving 768 and re-parking the overlay mid-screen. The parking output has
        #    been DP-1 since 2026-08-18, which the skip does not match; max-height alone
        #    keeps it safe (768 < the panel's 1440), so the patch is left unchanged.
        patches = (old.patches or [ ]) ++ [
          ./voxtype-ctc-words-mode.patch
          ./voxtype-strip-model-punctuation.patch
          ./voxtype-osd-fresh-waveform.patch
          ./voxtype-osd-late-monitor-height.patch
        ];
      });

      # Duck other apps' audio while dictating (header, concern 4). Watches voxtype's
      # state file (state_file = "auto" writes idle/recording/transcribing on change) and
      # ducks/restores per-stream volumes. The saved-volumes file doubles as the "am I
      # ducked" flag; a trap restores on service stop so volumes can never stay stuck low.
      duckOtherAudio = pkgs.writeShellApplication {
        name = "voxtype-duck";
        runtimeInputs = [
          pkgs.pipewire # pw-dump
          pkgs.wireplumber # wpctl
          pkgs.jq
          pkgs.gawk
          pkgs.inotify-tools
          pkgs.coreutils
        ];
        text = ''
          state_file="''${XDG_RUNTIME_DIR}/voxtype/state"
          saved="''${XDG_RUNTIME_DIR}/voxtype-duck.saved"

          restore() {
            [ -f "$saved" ] || return 0
            while read -r id vol; do
              wpctl set-volume "$id" "$vol" 2>/dev/null || true
            done < "$saved"
            rm -f "$saved"
          }

          duck() {
            [ -f "$saved" ] && return 0
            tmp="$saved.tmp"
            : > "$tmp"
            # Every playback stream except voxtype's own cue player.
            pw-dump | jq -r '
              .[]
              | select(.info.props["media.class"] == "Stream/Output/Audio")
              | select((.info.props["node.name"] // "") | test("voxtype") | not)
              | .id' | while read -r id; do
              vol=$(wpctl get-volume "$id" 2>/dev/null | awk '{print $2}') || continue
              [ -n "$vol" ] || continue
              printf '%s %s\n' "$id" "$vol" >> "$tmp"
              # Duck TO 25%, not BY 75%. Multiplying compounds against whatever the stream
              # was already at, so an app sitting at 0.5 landed near 0.12 and one at 0.3
              # near 0.07: audibly gone rather than quieter, which defeats the point of
              # ducking instead of muting. An absolute target is predictable whatever the
              # app's own level is. A stream already quieter than the target is left alone,
              # since ducking must never make anything louder.
              ducked=$(awk "BEGIN{printf \"%.2f\", ($vol < 0.25) ? $vol : 0.25}")
              wpctl set-volume "$id" "$ducked" 2>/dev/null || true
            done
            mv "$tmp" "$saved"
          }

          trap restore EXIT

          # The daemon creates the state file on startup; wait for it, and clear any
          # duck state a previous run left behind.
          until [ -e "$state_file" ]; do sleep 2; done
          restore

          while :; do
            state=$(cat "$state_file" 2>/dev/null || echo idle)
            case "$state" in
              recording | transcribing) duck ;;
              *) restore ;;
            esac
            # Block until the state file changes; the daemon recreates it on restart,
            # so fall back to a short sleep when the watch itself dies.
            inotifywait -qq -e modify -e close_write -e delete_self "$state_file" 2>/dev/null || sleep 1
          done
        '';
      };

      # Fullscreen variant of the config: identical, except the push-to-talk key moves off
      # the backtick and onto Hyper+Space. Backtick is the console key in most engines, and
      # while the modmap that produces F13 already exempts ^steam_app_ (so a game gets a real
      # backtick and cannot trigger dictation at all), that exemption only covers Steam: this
      # swap is what covers every other fullscreen app.
      #
      # The listener stays ENABLED, and that is the whole point. A niri bind cannot express
      # hold-to-talk: niri fires binds on key press and never reports the release, so a
      # compositor-driven trigger can only ever be press-to-start / press-again-to-stop.
      # voxtype's own listener reads evdev, which has both edges, so keeping it on with a
      # different key gives the SAME hold gesture inside a fullscreen app as outside it.
      #
      # Hyper is Caps (input/mac-keys.nix), which the modmap expands to exactly
      # RightCtrl+LeftAlt+LeftShift+LeftMeta, so those four are what voxtype must match.
      # No game binds that chord, and holding it never reads as a crouch.
      #
      # The matching niri bind (desktop/niri/fullscreen-focus/) is a deliberate no-op: it
      # exists only so niri swallows the keystroke, otherwise the app would ALSO receive a
      # bare Space and dictating in a game would make the character jump.
      #
      # Scoped edits only: [audio.feedback] and [osd] carry `enabled` lines of their own
      # that must pass through untouched (feedback is deliberately off, osd on).
      # Generated from config.toml at BUILD time, so unlike the live out-of-store
      # config it needs a rebuild to pick up edits; the daemon reads its config once at
      # startup anyway.
      fullscreenConfig = pkgs.runCommand "voxtype-fullscreen.toml" { } ''
        awk '/^\[/ { section = $0 }
             section == "[hotkey]" && /^key = / {
               print "key = \"SPACE\"";
               print "modifiers = [\"RIGHTCTRL\", \"LEFTALT\", \"LEFTSHIFT\", \"LEFTMETA\"]";
               next
             }
             { print }' ${./config.toml} > $out
      '';

      # Middle-mouse hold-to-talk (header, concern 1): hold BTN_MIDDLE 0.25s to dictate.
      # A python-evdev watcher because voxtype's listener is keyboards-only and nothing
      # off the shelf does "only when held past a threshold". Caveats in the .py header.
      middleMousePtt = pkgs.writeShellApplication {
        name = "voxtype-middle-ptt";
        runtimeInputs = [
          voxtype
          (pkgs.python3.withPackages (ps: [ ps.evdev ]))
        ];
        text = ''
          exec python3 ${./middle-mouse-ptt.py}
        '';
      };
    in
    {
      config = lib.mkIf (osConfig.my.roles.graphical or false) {
        # CLI on PATH for voxtype status/config/transcribe; the daemon itself is the service below.
        home.packages = [ voxtype ];

        # Authored config, out-of-store symlink for live edits (README.md 6.3). The daemon reads
        # it once at startup: `systemctl --user restart voxtype` after editing.
        xdg.configFile."voxtype/config.toml".source =
          config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/nixos/modules/features/ai/voxtype/config.toml";

        systemd.user.services.voxtype-middle-ptt = {
          Unit = {
            Description = "Middle-mouse hold-to-talk trigger for voxtype";
            PartOf = [ "graphical-session.target" ];
            # graphical-session.target must be listed explicitly: without an ordering
            # between this unit and the target, systemd implicitly orders the target
            # After this unit, which cycles with voxtype's After=graphical-session.target
            # and gets voxtype's start job dropped at login.
            After = [
              "graphical-session.target"
              "voxtype.service"
            ];
          };
          Install.WantedBy = [ "graphical-session.target" ];
          Service = {
            ExecStart = "${middleMousePtt}/bin/voxtype-middle-ptt";
            Restart = "on-failure";
            RestartSec = 3;
          };
        };

        systemd.user.services.voxtype-duck = {
          Unit = {
            Description = "Duck other audio while voxtype records or transcribes";
            PartOf = [ "graphical-session.target" ];
            # Same as voxtype-middle-ptt: explicit target ordering prevents the
            # implicit reverse edge that creates an ordering cycle.
            After = [
              "graphical-session.target"
              "voxtype.service"
            ];
          };
          Install.WantedBy = [ "graphical-session.target" ];
          Service = {
            ExecStart = "${duckOtherAudio}/bin/voxtype-duck";
            Restart = "on-failure";
            RestartSec = 3;
          };
        };

        # Started only while a fullscreen app is focused, by the fullscreen-focus daemon
        # (desktop/niri/fullscreen-focus/), which stops voxtype.service first. Deliberately
        # NOT wantedBy graphical-session.target: exactly one of the two must ever run, since
        # both grab the same microphone and typing path.
        #
        # Two daemons rather than one reconfigured daemon because the hotkey listener can
        # only be turned off in the config, which voxtype reads once at startup: there is no
        # runtime toggle, so a swap is the only way to silence the backtick. What makes the
        # swap cheap is --on-demand-loading: this instance starts in milliseconds and loads
        # the model on the first Hyper+Space press instead of at service start, so flicking
        # in and out of fullscreen costs nothing. The first dictation after entering
        # fullscreen pays the model load once; every one after that is instant.
        systemd.user.services.voxtype-fullscreen = {
          Unit = {
            Description = "Voxtype without the evdev hotkey (fullscreen apps; Hyper+Space triggers)";
            PartOf = [ "graphical-session.target" ];
            After = [ "graphical-session.target" ];
            Conflicts = [ "voxtype.service" ];
          };
          Service = {
            # -c and --on-demand-loading are GLOBAL options and must precede the
            # subcommand: `voxtype daemon -c X` is rejected with "unexpected argument".
            ExecStart = "${voxtype}/bin/voxtype -c ${fullscreenConfig} --on-demand-loading daemon";
            Restart = "on-failure";
            RestartSec = 3;
          };
        };

        systemd.user.services.voxtype = {
          Unit = {
            Description = "Voxtype voice dictation daemon (hold backtick to talk)";
            PartOf = [ "graphical-session.target" ];
            After = [ "graphical-session.target" ];
          };
          Install.WantedBy = [ "graphical-session.target" ];
          Service = {
            ExecStart = "${voxtype}/bin/voxtype daemon";
            Restart = "on-failure";
            RestartSec = 3;
          };
        };
      };
    };
}
