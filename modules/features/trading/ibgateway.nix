# IB Gateway: IBKR's headless-ish API door (proprietary, free with an account).
# Runs the same market-data/order plumbing as TWS minus the trading UI, exposing
# the TWS API socket for algo work (the ~/trading project's natural endpoint);
# it still opens one small login window, so it is a desktop app, just a minimal
# one. Same runtime contract as tws.nix, declared once in jvm.nix, and the same
# headless-flag wrinkle at install time (see tws.nix). One difference:
# IBKR ships no self-updating Gateway channel, only "latest-standalone", so
# staying current means deleting ~/ibgateway and letting the wrapper reinstall.
{
  flake.modules.homeManager.trading =
    {
      config,
      osConfig,
      lib,
      pkgs,
      ...
    }:
    let
      ibgateway = pkgs.writeShellScriptBin "ibgateway" ''
        ${osConfig.my.trading.jvmEnv or ""}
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
          icon = "${config.home.homeDirectory}/ibgateway/.install4j/ibgateway.png";
          terminal = false;
          categories = [
            "Office"
            "Finance"
          ];
        };
      };
    };
}
