# Voxtype: FOSS (MIT) push-to-talk voice dictation, replacing OpenWhispr (the removed
# ai/openwhispr.nix, itself a replacement for ai/handy.nix). Native Rust daemon from
# nixpkgs, voxtype-onnx variant: the ONNX engines are compiled in, and we run NVIDIA's
# Parakeet TDT 0.6B v3 model locally. Better English accuracy than whisper-large-v3-turbo,
# realtime-fast on CPU, no cloud paths at all (what OpenWhispr never quite was: its bundled
# whisper-server turned out to be a CPU-only build stuck on the weak `small` model, with
# local mode hidden behind manual localStorage edits).
#
# The dictation loop under niri:
#   1. Hotkey: voxtype's own evdev listener (hold Left Ctrl to record, release to
#      transcribe and type; energy VAD discards the speechless split-second takes that
#      every Ctrl+C shortcut produces). Same mechanism OpenWhispr used, same reason:
#      niri fires binds on press only and cannot bind a bare modifier, so hold-to-talk
#      cannot be a compositor bind. The listener reads /dev/input directly, which needs
#      the "input" group. NOTE: input-group membership lets any user process read all key
#      events (a keylogging surface); that is the accepted price of global hold-to-talk.
#   2. Transcription: Parakeet TDT v3 over ONNX Runtime on CPU. The model files are
#      app-managed cache (README.md 6.3), not in Nix: ~2.5GB downloaded once into
#      ~/.local/share/voxtype/models/parakeet-tdt-0.6b-v3/ (source noted in config.toml).
#   3. Typing: voxtype falls through wtype -> dotool -> ydotool -> clipboard. wtype does
#      not work under niri, so injection lands on dotool/ydotool via /dev/uinput,
#      compositor-agnostic (the same stack OpenWhispr used).
#
# The system layer here also owns the uinput/input plumbing that openwhispr.nix used to
# provide and that OTHER features rely on: pkgs.dotool in niri-session.nix (the
# niri-control skill's injection fallback) and the mac-keys.nix key daemon both need the
# input/uinput groups. Removing this module breaks them; rehome the groups first (the
# handy.nix -> openwhispr.nix migration hit exactly this with dotool, commit 6b18b4d).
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
    {
      config = lib.mkIf (osConfig.my.roles.graphical or false) {
        # CLI on PATH for voxtype status/config/transcribe; the daemon itself is the service below.
        home.packages = [ pkgs.voxtype-onnx ];

        # Authored config, out-of-store symlink for live edits (README.md 6.3). The daemon reads
        # it once at startup: `systemctl --user restart voxtype` after editing.
        xdg.configFile."voxtype/config.toml".source =
          config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/nixos/modules/features/ai/voxtype/config.toml";

        systemd.user.services.voxtype = {
          Unit = {
            Description = "Voxtype voice dictation daemon (hold Left Ctrl to talk)";
            PartOf = [ "graphical-session.target" ];
            After = [ "graphical-session.target" ];
          };
          Install.WantedBy = [ "graphical-session.target" ];
          Service = {
            ExecStart = "${pkgs.voxtype-onnx}/bin/voxtype daemon";
            Restart = "on-failure";
            RestartSec = 3;
          };
        };
      };
    };
}
