# Trader Workstation: IBKR's trading platform (proprietary, free with an account).
# Officially supported on Linux, not in nixpkgs, self-updates inside ~/tws, so the
# thinkorswim.nix pattern applies: install Schwab-style on first run, own only the
# runtime contract. Two differences from thinkorswim, both because IBKR bundles a
# generic-Linux JRE that half-runs here (nix-ld executes it, then AWT dies on
# missing X libs): INSTALL4J_JAVA_HOME_OVERRIDE forces our Zulu 21, since it is
# the only hook that outranks the bundled JRE in install4j's search (PATH and
# JAVA_HOME do not), and the unattended install needs -Djava.awt.headless=true or
# the installer's own JRE aborts before extracting. Caveat: TWS embeds JxBrowser
# (a downloaded Chromium), a foreign binary running via nix-ld (dev/nix-ld.nix);
# if embedded web panels break, extend programs.nix-ld.libraries there. The
# headless API door is ibgateway.nix; charting stays in tradingview.nix.
{
  flake.modules.homeManager.trading =
    {
      osConfig,
      lib,
      pkgs,
      ...
    }:
    let
      tws = pkgs.writeShellScriptBin "tws" ''
        export JAVA_HOME=${pkgs.zulu}
        export INSTALL4J_JAVA_HOME=${pkgs.zulu}
        export INSTALL4J_JAVA_HOME_OVERRIDE=${pkgs.zulu}
        export PATH=${pkgs.zulu}/bin:$PATH
        export _JAVA_AWT_WM_NONREPARENTING=1
        if [ ! -x "$HOME/tws/tws" ]; then
          echo "TWS not installed; fetching IBKR's installer..." >&2
          tmp=$(mktemp -d)
          trap 'rm -rf "$tmp"' EXIT
          ${pkgs.curl}/bin/curl -fL --progress-bar \
            https://download2.interactivebrokers.com/installers/tws/latest/tws-latest-linux-x64.sh \
            -o "$tmp/tws-installer.sh"
          sh "$tmp/tws-installer.sh" -q -J-Djava.awt.headless=true -dir "$HOME/tws"
        fi
        exec "$HOME/tws/tws" "$@"
      '';
    in
    {
      config = lib.mkIf (osConfig.my.trading.enable or false) {
        home.packages = [ tws ];

        # The installer drops its own entry in ~/.local/share/applications with a
        # bare Exec on ~/tws/tws (no JVM override, so it can pick the half-broken
        # bundled JRE); this wrapper-routed entry is the one to launch from.
        xdg.desktopEntries.tws = {
          name = "Trader Workstation";
          genericName = "Trading Platform";
          exec = "tws";
          # Installed by the first run; a dangling icon just falls back to generic.
          icon = "/home/simmeringc/tws/.install4j/tws.png";
          terminal = false;
          categories = [
            "Office"
            "Finance"
          ];
        };
      };
    };
}
