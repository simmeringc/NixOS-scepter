# System fonts. A Nerd Font is required for the terminal stack: Starship's prompt glyphs
# and eza's file-type icons render as boxes without one. JetBrainsMono Nerd Font is the
# monospace family selected in Ghostty (dev/ghostty.nix).
#
# Gated on the graphical role: a headless server never renders them, so it skips the
# closure. nerd-fonts is the split packaging (one font per attribute) that replaced the
# monolithic nerdfonts package. See modules/features/profiles/profiles.nix.
{
  flake.modules.nixos.fonts =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    {
      config = lib.mkIf config.my.roles.graphical {
        fonts.packages = [ pkgs.nerd-fonts.jetbrains-mono ];
      };
    };
}
