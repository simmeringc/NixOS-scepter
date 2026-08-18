# fastfetch: one-shot system summary (distro logo beside OS, kernel, WM, CPU/GPU, memory,
# disk) - the maintained C rewrite of the archived neofetch. The inventory answer to the
# question the rest of this directory answers live: btop.nix says what the machine is doing
# right now, this says what the machine is.
#
# Uses the programs.fastfetch Home Manager module rather than a bare package (README.md
# §6.3). Left at defaults: `settings` is a JSON attrset written to
# ~/.config/fastfetch/config.jsonc, and is where a trimmed or reordered module list would go.
#
# Gated on the cli role; reads it via osConfig. See modules/features/profiles/profiles.nix.
{
  flake.modules.homeManager.fastfetch =
    {
      osConfig,
      lib,
      ...
    }:
    {
      config = lib.mkIf osConfig.my.roles.cli {
        programs.fastfetch.enable = true;
      };
    };
}
