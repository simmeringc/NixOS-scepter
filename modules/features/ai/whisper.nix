# OpenAI Whisper speech-to-text (user CLI). Package only; models are downloaded at
# runtime to ~/.cache/whisper on first use, which is app-managed state and stays out
# of Nix (see nixos_readme.md §6.3).
#
# This is the upstream Python/PyTorch build, so it runs on CPU. It is a large closure.
# To use the RTX 5080 instead, Whisper needs a CUDA-enabled PyTorch, which means an
# override with `cudaSupport = true` and pulling in the full CUDA stack. That is a
# deliberate, heavy step, so it is left off until actually wanted rather than wired
# speculatively. CLI: `whisper audio.mp3 --model small`.
{
  flake.modules.homeManager.whisper =
    { pkgs, ... }:
    {
      home.packages = [ pkgs.openai-whisper ];
    };
}
