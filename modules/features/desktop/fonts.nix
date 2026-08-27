# System fonts, the fontconfig rules that decide which one a request actually gets, and the
# two rasterisation toggles that change how the chosen face is drawn. All three live here
# because none works alone: installing a family does nothing until a rule points a requested
# name at it, a rule pointing at an absent family is dead, and a rasterisation setting is
# only worth arguing about once the right face is the one being drawn.
#
# A Nerd Font is required for the terminal stack: Powerlevel10k's prompt glyphs and eza's
# file-type icons render as boxes without one. MesloLGS Nerd Font is the family selected in
# Ghostty (dev/shell/ghostty.nix); it is the Nerd Fonts build of the font Powerlevel10k
# recommends ("MesloLGS NF"). JetBrainsMono stays available for other apps.
#
# Inter exists for the browser. Web pages name the macOS and Windows UI fonts directly
# (-apple-system, BlinkMacSystemFont, "Segoe UI", "Helvetica Neue"), none of which ship on
# Linux, so fontconfig falls back and the defaults are poor: 30-metric-aliases.conf sends
# Helvetica to TeX Gyre Heros, a URW clone of the print Helvetica that reads thin and
# mechanical at UI sizes, and "Segoe UI" has no rule at all so it lands on Noto Sans CJK KR,
# whose Latin glyphs are worse. Inter is drawn for screen UI on the same brief as Apple's
# SF Pro, which is what -apple-system resolves to on macOS, so it is what those stacks are
# actually asking for. SF Pro itself is not an option: Apple licenses it for designing
# Apple-platform interfaces, not as a system font on another OS.
#
# Trade-off, deliberate: aliasing bare "Helvetica" also retargets it in document and print
# apps, where Inter's larger x-height reflows text that a real Helvetica would not. Daily web
# reading wins over PDF metric fidelity on a workstation. Drop "Helvetica" from uiFamilies
# below to take the other side.
#
# Arial is deliberately absent from that list. It already resolves to Liberation Sans, which
# is metric-compatible, so pages that position text against Arial's metrics still lay out
# right. Retargeting it would spend that for nothing.
#
# The two rasterisation toggles default OFF, and that is the recommendation, not an
# oversight. The panel here is 4K at scale 1.5, roughly 163 DPI effective, and grayscale
# antialiasing with slight hinting at that density is what macOS itself settled on. Each
# toggle exists to be turned on alone, looked at for a day, and kept or reverted. Turning
# both on at once tells you nothing about either.
#
#   subpixel.enable sets fontconfig rgba to "rgb", drawing glyph edges with the panel's
#   red/green/blue stripes instead of gray. Buys apparent horizontal sharpness, costs
#   colour fringing on every stroke. Two things make it less of a free win than it sounds.
#   GTK4 ignores subpixel antialiasing outright, so the desktop stops agreeing with itself.
#   And it puts real colour into edges that are supposed to be neutral, which the niri sRGB
#   CTM then transforms along with everything else, so it must not be switched during a
#   colour measurement run. lcdfilter is deliberately left at its default: that option's own
#   documentation names "none" as the choice above 200 DPI, and this panel is below it.
#
#   stemDarkening.enable emboldens stems during rasterisation, which is the part of the
#   macOS look that font substitution alone cannot reach. It arrives as a session-wide
#   environment variable, so it hits every app on the machine and every app has to restart
#   before it shows. The autofitter half of the string is the half that does the work here,
#   because slight hinting routes TrueType outlines through the autofitter; the cff half
#   covers OTF and Type 1 outlines and is inert for the faces installed above, kept so an
#   OTF arriving later is not silently exempt. Measurements and the rest of the reasoning
#   are in subsystems/typography/2026-08-15_font-improvements.md.
#
# Gated on the graphical role: a headless server never renders them, so it skips the
# closure. nerd-fonts is the split packaging (one font per attribute) that replaced the
# monolithic nerdfonts package. See modules/features/profiles/profiles.nix.
{
  flake.modules.nixos.fonts =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      # UI family names the web asks for by name and Linux does not ship. Each is pointed at
      # Inter. "system-ui" is included for apps that resolve the CSS generic through
      # fontconfig, which is the route Chrome takes; the GTK font is unset and therefore
      # follows the sans-serif default below, so a GTK-resolving app lands on Inter too.
      uiFamilies = [
        "-apple-system"
        "BlinkMacSystemFont"
        "system-ui"
        "SF Pro"
        "SF Pro Display"
        "SF Pro Text"
        "Segoe UI"
        "Helvetica"
        "Helvetica Neue"
      ];
      # binding="same" keeps the rule from changing how strongly the match binds; prefer
      # inserts Inter directly behind the requested name, so it is tried before the metric
      # alias fontconfig would otherwise reach for.
      preferInter = family: ''
        <alias binding="same">
          <family>${family}</family>
          <prefer><family>Inter</family></prefer>
        </alias>
      '';
      cfg = config.my.desktop.fontRendering;
    in
    {
      options.my.desktop.fontRendering = {
        subpixel.enable = lib.mkEnableOption "subpixel antialiasing (fontconfig rgba=rgb) in place of grayscale";
        stemDarkening.enable = lib.mkEnableOption "FreeType stem darkening, which thickens glyph stems the way macOS does";
      };

      config = lib.mkIf config.my.roles.graphical {
        fonts = {
          packages = [
            pkgs.nerd-fonts.meslo-lg # terminal/prompt font (MesloLGS Nerd Font)
            pkgs.nerd-fonts.jetbrains-mono # kept for other apps that reference it
            pkgs.inter # UI face the web's system-font stacks are retargeted onto
            pkgs.noto-fonts # broad Latin and symbol coverage behind Inter
            pkgs.roboto # named directly by Material and Android-styled sites
          ];

          fontconfig = {
            # Only sans-serif is overridden. It is the one an unstyled page and every
            # UI-font stack ends up on. serif and monospace keep the NixOS defaults so this
            # does not quietly restyle documents or terminals. Noto Sans and DejaVu Sans stay
            # behind Inter for codepoints it does not cover.
            defaultFonts.sansSerif = [
              "Inter"
              "Noto Sans"
              "DejaVu Sans"
            ];

            # mkIf rather than a conditional value, so with the toggle off this option keeps
            # its own upstream default ("none") instead of this file asserting it.
            subpixel.rgba = lib.mkIf cfg.subpixel.enable "rgb";

            # Written verbatim to /etc/fonts/local.conf, which fontconfig reads at
            # 51-local.conf. That is after 30-metric-aliases.conf, which is why these rules
            # win over the Helvetica-to-TeX-Gyre-Heros mapping it installs. Order matters: it
            # is the only reason this works, so do not move it to a lower-numbered file.
            localConf = ''
              <?xml version="1.0"?>
              <!DOCTYPE fontconfig SYSTEM "urn:fontconfig:fonts.dtd">
              <fontconfig>
              ${lib.concatMapStrings preferInter uiFamilies}</fontconfig>
            '';
          };
        };

        # FreeType reads this once, at library init, so it reaches an app only through the
        # environment it was started with: nothing already running changes. It lands in
        # /etc/pam/environment, which pam_env applies at login, so the greetd session and
        # everything under it inherit it. Not a per-app scale variable and not subject to
        # that rule; there is no per-app spelling of this setting to prefer instead.
        environment.sessionVariables = lib.mkIf cfg.stemDarkening.enable {
          FREETYPE_PROPERTIES = "cff:no-stem-darkening=0 autofitter:no-stem-darkening=0";
        };
      };
    };
}
