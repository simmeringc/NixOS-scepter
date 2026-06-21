# System fonts. A Nerd Font is required for the terminal stack: Starship's prompt glyphs
# and eza's file-type icons render as boxes without one. JetBrainsMono Nerd Font is the
# monospace family selected in Ghostty (dev/ghostty.nix).
#
# Always-on (not gated on a desktop): fonts are cheap and harmless, and a headless host
# would simply never render them. nerd-fonts is the split packaging (one font per
# attribute) that replaced the monolithic nerdfonts package.
{
  flake.modules.nixos.fonts =
    { pkgs, ... }:
    {
      fonts.packages = [ pkgs.nerd-fonts.jetbrains-mono ];
    };
}
