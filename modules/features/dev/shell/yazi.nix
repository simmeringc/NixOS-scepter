# Yazi: fast keyboard-driven terminal file manager. Stands in for the GUI file manager that
# GNOME used to bundle (Nautilus); niri pulls in no desktop environment, so nothing provided
# one until this feature. Lives with the shell stack and gates on the cli role (it runs in the
# terminal and is useful on any interactive host, server included), not the graphical role.
# See modules/features/profiles/profiles.nix.
#
# enableZshIntegration installs the `y` shell wrapper: launch with `y`, and on quit the shell
# cd's to the directory you left yazi in (plain `yazi` cannot change the parent shell's cwd).
# Preview helpers (ripgrep, fd, fzf, zoxide) already come from shell-tools.nix; richer previews
# (PDFs, video thumbnails, archives) would need poppler/ffmpegthumbnailer/p7zip added here, left
# out for now to keep the closure small. yazi.toml is authored config, not app-rewritten, so it
# can be declared via programs.yazi.settings later if we want non-default behavior.
{
  flake.modules.homeManager.yazi =
    {
      osConfig,
      lib,
      ...
    }:
    {
      config = lib.mkIf osConfig.my.roles.cli {
        programs.yazi = {
          enable = true;
          enableZshIntegration = true; # provides `yy`; matches the zsh stack (dev/shell/zsh.nix)
        };
      };
    };
}
