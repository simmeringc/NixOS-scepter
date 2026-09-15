# Taildrop receive: files sent to this node land in the download directory on their own.
#
# Taildrop has no auto-save on Linux. The Mac and the phone write straight into a folder,
# but here the daemon parks an incoming file in an inbox inside /var/lib/tailscale and
# nothing collects it; `tailscale file get <dir>` is a manual pull, and it MOVES rather
# than copies, so a file sits invisible until someone remembers the command. That is the
# whole gap this closes: `--loop` keeps the pull running, so "send it to the desktop"
# behaves the way it does on every other platform.
#
# It lands in the XDG download directory, which on this machine is ~/inbox rather than
# ~/Downloads (desktop/user-dirs.nix makes that substitution for every app that honours
# XDG_DOWNLOAD_DIR). Taildrop now joins the five other things that already save there,
# which is the point of an inbox: one folder for everything still to be sorted. Reading
# the option rather than hardcoding a path means this follows if that decision changes.
#
# `--conflict=rename` on purpose. The default is `skip`, which leaves a same-named file in
# the daemon's inbox and prints an error into the journal - invisible in exactly the way
# this module exists to prevent. Renaming means a resend always arrives.
#
# Needs no sudo because network/tailscale.nix passes `--operator=simmeringc`, which is what
# lets this user drive tailscaled at all. If that flag ever goes, this unit fails with a
# permission error rather than silently receiving nothing.
{
  flake.modules.homeManager.taildrop =
    {
      osConfig,
      config,
      lib,
      pkgs,
      ...
    }:
    let
      # `or false` because the standalone Home Manager entry point (hosts/home.nix) injects
      # only a roles stub for osConfig, with no my.network in it. Without this the
      # `home-manager switch --flake ~/nixos#simmeringc` path fails to evaluate.
      # Also gated on xdg.userDirs, and that is not belt-and-braces. With user-dirs off,
      # `xdg.userDirs.download` falls back to its stock default of ~/Downloads, and the
      # ExecStartPre below would then CREATE that folder - manufacturing the very
      # directory desktop/user-dirs.nix exists to replace, on a host that never asked for
      # it. Better to have no Taildrop receiver than a surprise second download folder.
      enabled = (osConfig.my.network.tailscale.enable or false) && config.xdg.userDirs.enable;
      dir = config.xdg.userDirs.download;
    in
    {
      config = lib.mkIf enabled {
        systemd.user.services.taildrop = {
          Unit = {
            Description = "Receive Taildrop files into ${dir}";
            Documentation = "https://tailscale.com/kb/1106/taildrop";
            # Deliberately no After/Wants on network-online.target: that is a SYSTEM unit
            # and this is a USER one, where it does not exist (`systemctl --user` reports
            # even network.target as not-found). Ordering against it would be a dead
            # reference that reads as a dependency. Restart below is the real mechanism -
            # if tailscaled is not up yet the command fails and is retried.
          };
          Service = {
            Type = "simple";
            # mkdir as well as user-dirs.nix's own createDirectories, so the unit does not
            # depend on activation order - only that the directory it was told about is
            # there by the time the receiver starts.
            #
            # Not escapeShellArg: no shell runs here, systemd parses this line itself,
            # and that function's escaping of an embedded apostrophe (`'\''`) is shell
            # syntax systemd would not understand. The path is repo-controlled (the option
            # below), so plain interpolation is the honest form. It must contain no space.
            ExecStartPre = "${pkgs.coreutils}/bin/mkdir -p ${dir}";
            ExecStart = "${lib.getExe pkgs.tailscale} file get --loop --verbose --conflict=rename ${dir}";

            # tailscaled restarts, the tailnet drops, the machine suspends. None of those
            # should end the receiver for good.
            Restart = "always";
            RestartSec = 10;

            # ProtectSystem is "full" rather than "strict" deliberately: strict would make
            # the home directory read-only too, which is the one place this must write.
            ProtectSystem = "full";
            NoNewPrivileges = true;
            PrivateTmp = true;
          };
          Install.WantedBy = [ "default.target" ];
        };
      };
    };
}
