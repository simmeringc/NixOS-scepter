# LibreOffice: the office suite (FOSS, MPL 2.0, The Document Foundation). Writer,
# Calc, Impress as the Word/Excel/PowerPoint stand-ins; the standard suite on Linux
# and the one governments migrate to. Fresh branch over still: this is a rolling
# workstation and fresh tracks the current release with the newer .docx/.xlsx
# import filters. Known limit: complex MS-authored .docx can shift layout; the
# fallback for perfect fidelity is Office on the web, not another local suite.
{
  flake.modules.homeManager.office =
    {
      osConfig,
      lib,
      pkgs,
      ...
    }:
    {
      config = lib.mkIf (osConfig.my.office.enable or false) {
        home.packages = [ pkgs.libreoffice-fresh ];
      };
    };
}
