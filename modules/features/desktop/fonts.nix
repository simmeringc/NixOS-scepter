# System fonts. A Nerd Font is required for the terminal stack: Powerlevel10k's prompt
# glyphs and eza's file-type icons render as boxes without one. MesloLGS Nerd Font is the
# family selected in Ghostty (dev/shell/ghostty.nix); it is the Nerd Fonts build of the font
# Powerlevel10k recommends ("MesloLGS NF"). JetBrainsMono stays available for other apps.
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
        fonts.packages = [
          pkgs.nerd-fonts.meslo-lg # terminal/prompt font (MesloLGS Nerd Font)
          pkgs.nerd-fonts.jetbrains-mono # kept for other apps that reference it
        ];
      };
    };
}
