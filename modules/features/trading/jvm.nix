# The trading stack's Java engine, chosen once. Three install4j brokerage apps
# (thinkorswim.nix, tws.nix, ibgateway.nix) launch on an identical JVM contract;
# at three copies that stopped being an app detail, so it lives here. Zulu 21
# because Schwab names it as thinkorswim's required JDK on Linux and IBKR runs
# fine on it, so one engine serves all; if a future nixpkgs major bump ever
# breaks an app, pin the older zulu attribute here, one line. jvmEnv is the
# launch preamble the wrappers inline: INSTALL4J_JAVA_HOME_OVERRIDE is first in
# install4j's JVM search, the only hook that outranks a bundled JRE (IBKR ships
# one that half-runs under nix-ld, dev/nix-ld.nix); JAVA_HOME and PATH cover the
# apps' own java lookups; _JAVA_AWT_WM_NONREPARENTING avoids the Swing gray
# window on tiling WMs. nixos class beside the options.nix toggle; HM tool files
# read it via osConfig with an `or ""` default (README.md §5.4).
{
  flake.modules.nixos.trading =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    {
      options.my.trading = {
        jvm = lib.mkOption {
          type = lib.types.package;
          default = pkgs.zulu;
          defaultText = lib.literalExpression "pkgs.zulu";
          description = "JDK the trading app wrappers pin at every launch";
        };
        jvmEnv = lib.mkOption {
          type = lib.types.lines;
          default = ''
            export JAVA_HOME=${config.my.trading.jvm}
            export INSTALL4J_JAVA_HOME=${config.my.trading.jvm}
            export INSTALL4J_JAVA_HOME_OVERRIDE=${config.my.trading.jvm}
            export PATH=${config.my.trading.jvm}/bin:$PATH
            export _JAVA_AWT_WM_NONREPARENTING=1
          '';
          description = "Shell preamble handing an install4j app the pinned JDK";
        };
      };
    };
}
