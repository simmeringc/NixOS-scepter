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
      enabled = osConfig.my.network.tailscale.enable or false;
      dir = config.xdg.userDirs.download;
    in
    {
      config = lib.mkIf enabled {
        systemd.user.services.taildrop = {
          Unit = {
            Description = "Receive Taildrop files into ${dir}";
            Documentation = "https://tailscale.com/kb/1106/taildrop";
            After = [ "network-online.target" ];
            Wants = [ "network-online.target" ];
          };
          Service = {
            Type = "simple";
            # The directory is created here as well as by user-dirs.nix, so the unit does
            # not depend on activation order or on the graphical role having set it.
            ExecStartPre = "${pkgs.coreutils}/bin/mkdir -p ${lib.escapeShellArg dir}";
            ExecStart = "${lib.getExe pkgs.tailscale} file get --loop --verbose --conflict=rename ${lib.escapeShellArg dir}";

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
