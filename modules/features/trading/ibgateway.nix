# IB Gateway: IBKR's headless-ish API door (proprietary, free with an account).
# Runs the same market-data/order plumbing as TWS minus the trading UI, exposing
# the TWS API socket for algo work (the ~/trading project's natural endpoint);
# it still opens one small login window, so it is a desktop app, just a minimal
# one. Same runtime contract as tws.nix and for the same reasons (bundled
# generic-Linux JRE half-runs under nix-ld, so INSTALL4J_JAVA_HOME_OVERRIDE
# forces Zulu 21; unattended install needs the headless flag). One difference:
# IBKR ships no self-updating Gateway channel, only "latest-standalone", so
# staying current means deleting ~/ibgateway and letting the wrapper reinstall.
{
  flake.modules.homeManager.trading =
    {
      osConfig,
      lib,
      pkgs,
      ...
    }:
    let
      ibgateway = pkgs.writeShellScriptBin "ibgateway" ''
        export JAVA_HOME=${pkgs.zulu}
        export INSTALL4J_JAVA_HOME=${pkgs.zulu}
        export INSTALL4J_JAVA_HOME_OVERRIDE=${pkgs.zulu}
        export PATH=${pkgs.zulu}/bin:$PATH
        export _JAVA_AWT_WM_NONREPARENTING=1
        if [ ! -x "$HOME/ibgateway/ibgateway" ]; then
          echo "IB Gateway not installed; fetching IBKR's installer..." >&2
          tmp=$(mktemp -d)
          trap 'rm -rf "$tmp"' EXIT
          ${pkgs.curl}/bin/curl -fL --progress-bar \
            https://download2.interactivebrokers.com/installers/ibgateway/latest-standalone/ibgateway-latest-standalone-linux-x64.sh \
            -o "$tmp/ibgateway-installer.sh"
          sh "$tmp/ibgateway-installer.sh" -q -J-Djava.awt.headless=true -dir "$HOME/ibgateway"
        fi
        exec "$HOME/ibgateway/ibgateway" "$@"
      '';
    in
    {
      config = lib.mkIf (osConfig.my.trading.enable or false) {
        home.packages = [ ibgateway ];

        xdg.desktopEntries.ibgateway = {
          name = "IB Gateway";
          genericName = "Trading API Gateway";
          exec = "ibgateway";
          # Installed by the first run; a dangling icon just falls back to generic.
          icon = "/home/simmeringc/ibgateway/.install4j/ibgateway.png";
          terminal = false;
          categories = [
            "Office"
            "Finance"
          ];
        };
      };
    };
}
