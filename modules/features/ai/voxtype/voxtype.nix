# Voxtype: FOSS (MIT) push-to-talk voice dictation, replacing OpenWhispr (the removed
# ai/openwhispr.nix, itself a replacement for ai/handy.nix). Native Rust daemon from
# nixpkgs, voxtype-onnx variant: the ONNX engines are compiled in, and we run NVIDIA's
# Parakeet 0.6B locally. Whisper-large-class accuracy, realtime-fast on CPU, no cloud
# paths at all (what OpenWhispr never quite was: its bundled whisper-server turned out to
# be a CPU-only build stuck on the weak `small` model, with local mode hidden behind
# manual localStorage edits).
#
# The dictation loop under niri:
#   1. Hotkey: voxtype's own evdev listener (hold RIGHT CTRL to record, release
#      to transcribe and type). Same mechanism OpenWhispr used, same reason: niri fires
#      binds on press only and cannot bind a bare modifier, so hold-to-talk cannot be a
#      compositor bind. The listener reads /dev/input directly, which needs the "input"
#      group. NOTE: input-group membership lets any user process read all key events (a
#      keylogging surface); that is the accepted price of global hold-to-talk.
#
#      The config names F13, not Right Ctrl, and the indirection is what makes the key
#      usable: the listener only reads and never GRABS, so a trigger key would keep
#      doing its old job as well. xremap rewrites the physical key to F13 first
#      (input/mac-keys.nix job 6), which is absent from this keyboard and bound by nothing.
#
#      The cost: Right Ctrl stops being a Ctrl modifier (shortcut Ctrl is the left one),
#      and is remapped in games too, which is what lets dictation work inside one. This
#      A Ctrl-key trigger is the trap this design escapes: every Ctrl shortcut becomes
#      a silent micro-recording (harmless, since the RNNoise source in
#      audio/mic-denoise.nix gates out non-speech and the model returns empty, but
#      wrong), and Escape must stay a plain Escape. The dead trigger candidates and the
#      rule they bought are in subsystems/keybinds/2026-08-18_keybind-stack.md.
#
#      THREE MORE triggers bypass F13 entirely: holding the MIDDLE MOUSE BUTTON for
#      0.5s, holding ALT+GRAVE (hold to talk), and tapping ALT+SHIFT+GRAVE (latch:
#      records until a bare Escape stops it). All live in ptt-watcher.py (the
#      voxtype-ptt-watcher service), which drives the daemon over its signal interface
#      (`voxtype record start/stop`) instead of emitting a key. They are watcher
#      triggers because xremap cannot express them (a modmap sees single keys, never
#      chords or hold thresholds, and a keymap rule taps rather than holds) and because
#      holding them is already a no-op, so nothing needs to be destroyed the way Right
#      Ctrl does. All stop while a fullscreen
#      window is focused (fullscreen-focus pauseUnits); Right Ctrl stays.
#   2. Transcription: Parakeet TDT v3 over ONNX Runtime on CPU, recording from the
#      RNNoise-denoised source. NO PUNCTUATION from any source: the model's inferred
#      punctuation is stripped by the strip-model-punctuation patch below, and voxtype's
#      spoken-punctuation words are off in config.toml. The model files come from the
#      Nix store (parakeetModel below, five fetchurl files from the pinned Hugging Face
#      revision, 2.5 GB), linked into ~/.local/share/voxtype/models/ where voxtype
#      looks. They were app-managed cache until 2026-09-03, when the reinstall's empty
#      home left the daemon crash-looping on a missing model; a rebuild fetches them now
#      and the install cache carries them. Never run `voxtype setup --download` here: it
#      writes through the config symlink into the repo's config.toml.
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

        users.users.${config.my.user.name}.extraGroups = [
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
        #  - strip-model-punctuation: drop TDT's inferred punctuation. Paired with
        #    spoken_punctuation = false in config.toml this leaves NO punctuation at all,
        #    which is the point: it is typed by hand afterwards.
        #  - osd-fresh-waveform: wipe the waveform ring whenever a new recording session
        #    starts (detected by the gap in the frame stream), so each press starts with
        #    a clean meter even on a quick re-press while the overlay is still visible.
        #  - osd-edge-anchor: anchor the bottom-center overlay to the bottom EDGE with
        #    an absolute margin, the model the corner positions always used, instead of
        #    to the top edge at `top_margin x monitor_height`. The overlay is not pinned
        #    to an output -- it follows the compositor's active one and changes screens
        #    whenever focus does -- and its margin is committed before the surface maps,
        #    so the height it needs belongs to a screen not yet chosen. One height for
        #    all three of DP-3 (1440), DP-2 (1117) and HDMI-A-2 (720) can only be right
        #    on one of them. An absolute margin needs no height at all: layer-shell
        #    resolves it against whatever output the surface lands on.
        #    Supersedes osd-monitor-placement, which guessed and then corrected from
        #    GdkSurface::enter-monitor -- a signal that fires on DP-3 and never once
        #    fired on DP-2 in three days of journal, so on the streamed output the guess
        #    was final AND the remembered height never advanced. Its two inherited fixes
        #    survive (cold-boot 1080 fallback, parking output excluded); it still reads
        #    VOXTYPE_OSD_SKIP_OUTPUTS (set on the service below) to know which attached
        #    outputs are not screens. Trade-off: the gap is a fixed distance from the
        #    edge on every output rather than a fraction of each.
        patches = (old.patches or [ ]) ++ [
          ./voxtype-ctc-words-mode.patch
          ./voxtype-strip-model-punctuation.patch
          ./voxtype-osd-fresh-waveform.patch
          ./voxtype-osd-edge-anchor.patch
        ];
      });

      # Duck other apps' audio while dictating (header, concern 4). Watches voxtype's
      # state file (state_file = "auto" writes idle/recording/transcribing on change) and
      # ducks/restores per-stream volumes. The saved-volumes file doubles as the "am I
      # ducked" flag; a trap restores on service stop so volumes can never stay stuck low.
      # The transcription model, pinned to one Hugging Face revision and hashed, so a
      # rebuild anywhere yields the same bytes and an offline install from the cache has
      # them. linkFarm builds the directory layout voxtype expects under models/<name>/.
      parakeetModel =
        let
          rev = "8f23f0c03c8761650bdb5b40aaf3e40d2c15f1ce";
          file =
            name: hash:
            pkgs.fetchurl {
              url = "https://huggingface.co/istupakov/parakeet-tdt-0.6b-v3-onnx/resolve/${rev}/${name}";
              inherit name hash;
            };
        in
        pkgs.linkFarm "parakeet-tdt-0.6b-v3" [
          {
            name = "config.json";
            path = file "config.json" "sha256-ZmkDx2uXmMrywhCv1PbNYLCKjb+YAOyNejvA0hSKxGY=";
          }
          {
            name = "decoder_joint-model.onnx";
            path = file "decoder_joint-model.onnx" "sha256-6Xjd9miFJxgsEP3i60uDBoQhZImF7yP3qGvnMr6HBsE=";
          }
          {
            name = "encoder-model.onnx";
            path = file "encoder-model.onnx" "sha256-mKdLIbTMABfB5wMDGaSpb0qVBuUPBwjzpRbQKnfJa7E=";
          }
          {
            name = "encoder-model.onnx.data";
            path = file "encoder-model.onnx.data" "sha256-miLTcsUUVcNPE0BdolILrvtxJb0WmBOXVhQj7TLSTzY=";
          }
          {
            name = "vocab.txt";
            path = file "vocab.txt" "sha256-1YVEZ56kvGrFY9H1Ret9R0vWz6Rn8KbiwdwcfTfjw10=";
          }
        ];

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

      # ONE DAEMON, EVERYWHERE, deliberately. A second fullscreen-only voxtype (its own
      # generated config, a swap-in trigger, unit juggling from fullscreen-focus) is a
      # design this file rejects: it is only ever needed when the push-to-talk key is one
      # a game binds, and Right Ctrl is not. No game binds it, nothing else on the machine
      # emits it (input/mac-keys.nix keeps every synthetic Ctrl on the left), so one
      # daemon with one key is correct everywhere and dictation is genuinely always on.
      #
      # The WATCHER triggers (middle mouse, Alt+Grave) are a different case and are still
      # stopped in a fullscreen app (fullscreen-focus's pauseUnits): a mouse button has no
      # left and right side to separate the way Ctrl does, its hold threshold has no
      # movement-cancel, and the grave chord would reach the game (the fullscreen bind set
      # is deliberately tiny and does not swallow it).

      # Hold-to-talk watcher (header, concern 1): hold BTN_MIDDLE 0.5s or Alt+Grave to
      # dictate, or tap Alt+Shift+Grave to latch. A python-evdev watcher because voxtype's
      # listener takes one keyboard key and nothing off the shelf does "only when held past
      # a threshold" or "only this chord". Caveats in the .py header.
      pttWatcher = pkgs.writeShellApplication {
        name = "voxtype-ptt-watcher";
        runtimeInputs = [
          voxtype
          (pkgs.python3.withPackages (ps: [ ps.evdev ]))
        ];
        text = ''
          exec python3 ${./ptt-watcher.py}
        '';
      };
    in
    {
      config = lib.mkIf (osConfig.my.roles.graphical or false) {
        # CLI on PATH for voxtype status/config/transcribe; the daemon itself is the service below.
        home.packages = [ voxtype ];

        # Authored config, out-of-store symlink for live edits. The daemon reads
        # it once at startup: `systemctl --user restart voxtype` after editing.
        # The model directory voxtype searches first (config.toml names the model), as a
        # link into the store. Read-only is fine: inference only reads.
        xdg.dataFile."voxtype/models/parakeet-tdt-0.6b-v3".source = parakeetModel;

        xdg.configFile."voxtype/config.toml".source =
          config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/nixos/modules/features/ai/voxtype/config.toml";

        systemd.user.services.voxtype-ptt-watcher = {
          Unit = {
            Description = "Hold-to-talk triggers for voxtype (middle mouse, Alt+Grave)";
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
            ExecStart = "${pttWatcher}/bin/voxtype-ptt-watcher";
            Restart = "on-failure";
            RestartSec = 3;
          };
        };

        systemd.user.services.voxtype-duck = {
          Unit = {
            Description = "Duck other audio while voxtype records or transcribes";
            PartOf = [ "graphical-session.target" ];
            # Same as voxtype-ptt-watcher: explicit target ordering prevents the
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

        # ONE dictation daemon, running everywhere, per the design note above.
        systemd.user.services.voxtype = {
          Unit = {
            Description = "Voxtype voice dictation daemon (hold Right Ctrl to talk)";
            PartOf = [ "graphical-session.target" ];
            After = [ "graphical-session.target" ];
          };
          Install.WantedBy = [ "graphical-session.target" ];
          Service = {
            ExecStart = "${voxtype}/bin/voxtype daemon";
            # Which attached outputs are not screens. The OSD reads the tallest and
            # shortest monitors it can see to size its margin, and the desktops
            # parking output is both attached and by far the shortest (1024x768), so
            # left unnamed it wins that comparison and drags the margin down toward a
            # display nobody is looking at. The OSD cannot work this out alone: the
            # parking output is a real DP connector forced connected from the kernel
            # cmdline, so no prefix rule finds it and no geometry test separates it
            # from a monitor that simply sits far from the origin. Inherited by the
            # OSD child, which the daemon spawns. Source of truth for the name is
            # my.desktop.niri.parkingOutput (desktop/niri/niri.nix).
            Environment = [
              "VOXTYPE_OSD_SKIP_OUTPUTS=${osConfig.my.desktop.niri.parkingOutput or "DP-1"}"
              # Keep the OSD's placement line in the journal. This is the one
              # failure in the dictation loop that can leave nothing to look at: an
              # oversized margin puts the waveform past the far edge of the screen it
              # landed on, so it is absent rather than wrong, and the only account of
              # it is this log. (Edge-anchoring makes that unreachable rather than
              # unlikely, and the log is what proved the previous design was not
              # reaching every output.) Cheap to leave on -- one line per
              # recording, since the per-frame audio logging sits on a separate
              # target (osd::frames) that this does not enable. The bare `info`
              # keeps every other voxtype log at its normal level.
              "RUST_LOG=info,voxtype_osd_gtk4=debug"
            ];
            Restart = "on-failure";
            RestartSec = 3;
          };
        };
      };
    };
}
