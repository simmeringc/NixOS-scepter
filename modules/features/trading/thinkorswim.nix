# thinkorswim: Schwab's trading platform (proprietary, free with a Schwab account).
# Officially supported on Linux as a Java app, but not in nixpkgs and the app
# self-updates inside ~/thinkorswim, so it is deliberately NOT repackaged: the
# wrapper below downloads Schwab's install4j installer on first run (quiet mode
# into ~/thinkorswim) and thereafter just launches the installed app. What the
# config owns is the runtime contract, declared once in jvm.nix and inlined here
# (Schwab is why that contract is Zulu 21: the exact JDK it requires on Linux,
# where no JRE is bundled). Runs under XWayland via xwayland-satellite on niri,
# like Steam. Charting stays in tradingview.nix; this is the brokerage terminal
# (orders, options chains).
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
      thinkorswim = pkgs.writeShellScriptBin "thinkorswim" ''
        ${osConfig.my.trading.jvmEnv or ""}
        tos_home="$HOME/thinkorswim"
        if [ ! -x "$tos_home/thinkorswim" ]; then
          echo "thinkorswim not installed; fetching Schwab's installer..." >&2
          tmp=$(mktemp -d)
          trap 'rm -rf "$tmp"' EXIT
          ${pkgs.curl}/bin/curl -fL --progress-bar \
            https://tosmediaserver.schwab.com/installer/InstFiles/thinkorswim_installer.sh \
            -o "$tmp/thinkorswim_installer.sh"
          sh "$tmp/thinkorswim_installer.sh" -q -dir "$tos_home"
        fi
        exec "$tos_home/thinkorswim" "$@"
      '';
    in
    {
      config = lib.mkIf (osConfig.my.trading.enable or false) {
        home.packages = [ thinkorswim ];

        # The installer's own desktop entry (if any) points straight at
        # ~/thinkorswim/thinkorswim without the env above; this one goes through
        # the wrapper so launcher-spawned sessions get the pinned JDK too.
        xdg.desktopEntries.thinkorswim = {
          name = "thinkorswim";
          genericName = "Trading Platform";
          exec = "thinkorswim";
          # Installed by the first run; a dangling icon just falls back to generic.
          icon = "${config.home.homeDirectory}/thinkorswim/.install4j/thinkorswim.png";
          terminal = false;
          categories = [
            "Office"
            "Finance"
          ];
        };
      };
    };
}
