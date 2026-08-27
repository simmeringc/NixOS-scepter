# System fonts, the fontconfig rules that decide which one a request actually gets, and the
# two rasterisation toggles that change how the chosen face is drawn. All three live here
# because none works alone: installing a family does nothing until a rule points a requested
# name at it, a rule pointing at an absent family is dead, and a rasterisation setting is
# only worth arguing about once the right face is the one being drawn.
#
# A Nerd Font is required for the terminal stack: Powerlevel10k's prompt glyphs and eza's
# file-type icons render as boxes without one. JetBrainsMono Nerd Font is the family Ghostty
# actually selects (dev/shell/ghostty.nix pins Ghostty's own embedded default explicitly).
# MesloLGS Nerd Font is installed beside it because it is the font Powerlevel10k recommends
# ("MesloLGS NF") and is the one-line alternative that file's comment offers.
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
# Both rasterisation toggles still DEFAULT off, but the host now turns stem darkening on and
# subpixel remains off, so the two have stopped being symmetric and the notes below should be
# read with that in mind. The panel here is 4K at scale 1.5, roughly 163 DPI effective, and
# grayscale antialiasing is what macOS itself settled on at this kind of density when it
# dropped subpixel rendering (its rasteriser does no grid-fitting at all, so the light hinting
# here has no macOS counterpart either way). Turning both on at once still tells you nothing
# about either, because stem darkening and LCD filtering interact.
#
# Judge either one with subsystems/typography/tools/stem-darkening-ab.sh rather than by
# living with it for a day. FreeType reads its properties once at library init, so a running
# process can never be toggled -- but two processes launched together with opposing values
# are a true side-by-side, and that is how stem darkening and its curve were both decided.
#
#   subpixel.enable sets fontconfig rgba to "rgb", drawing glyph edges with the panel's
#   red/green/blue stripes instead of gray. Apparent horizontal sharpness, paid for in
#   colour fringing. Its reach was MEASURED, not reasoned about, because reasoning about it
#   got it wrong twice. Rendering one page under both settings, coloured glyph-edge pixels
#   went from 4.8% to 30.7% in Chromium, and at high zoom every stem carries an orange and
#   cyan fringe. So Brave and Obsidian move, and that is the whole of what moves.
#
#   Nothing else does, including the thing that looks like it should. GTK never consults
#   fontconfig here at all: it builds its cairo font options from gtk-xft-rgba
#   (gtksettings.c), fed on Wayland by the settings portal key
#   org.gnome.desktop.interface font-rgba-order (gdksettings-wayland.c), and GTK4 then
#   resets the order to CAIRO_SUBPIXEL_ORDER_DEFAULT in gsk_reload_font regardless. Ghostty
#   rasterises through its own freetype-load-flags and exposes no subpixel setting. And Qt
#   QUICK does not honour it either, which is the correction that matters most here: the
#   same measurement on the Quickshell apps moved 345 pixels against a 102-pixel
#   run-to-run noise floor, where swapping the font family outright moved 32955. The bar and
#   all five shell apps are Qt Quick, so the desktop's own furniture does not change. Dolphin
#   is Qt Widgets, a different text path, and is the one app here still unmeasured.
#
#   So the honest trade is "sharpen the browser, leave the desktop around it alone", not
#   "sharper text". Two further costs: the colour it puts into edges that are meant to be
#   neutral is then transformed by the niri sRGB CTM, so it must not be switched during a
#   colour measurement run, and the fringes survive
#   resampling into screenshots and the Sunshine stream. lcdfilter stays at its default,
#   whose own documentation names "none" as the choice above 200 DPI; this panel is below.
#
#   stemDarkening.enable emboldens stems during rasterisation, the part of the macOS look
#   that font substitution cannot reach. Its reach was measured the same way, and it is the
#   MIRROR IMAGE of the toggle above: this one changes the terminal and, so far as measured,
#   nothing else. Ghostty gained 2.9% ink over the whole window. Chromium did not move by a
#   single pixel, under two different FreeType properties, with the sandbox on and off, in
#   the same harness where FONTCONFIG_FILE changed its rendering dramatically. Qt Quick did
#   not move either (307 pixels against a 102-pixel noise floor, 0.00% ink). Chromium and Qt
#   set these properties programmatically and do not read the environment. GTK is unmeasured.
#
#   So between the two toggles: subpixel is a browser setting and stem darkening is a
#   terminal setting. Neither is a desktop-wide one, which is the opposite of how both read.
#
#   The size of the effect is also per face, and that now matters more, not less: Inter and
#   MesloLG gain about 9% ink but JetBrainsMono gains 19%, and JetBrainsMono is exactly the
#   face Ghostty uses. This toggle is, in practice, "make terminal text 19% heavier".
#
#   FreeType keeps the property per module and the four modules do not share it, so all four
#   are set: autofitter is the one that acts here, because slight hinting routes the
#   installed TrueType faces through the auto-hinter (measured, not assumed), while cff,
#   type1 and t1cid are inert until a CFF or Type 1 face arrives and are set so that face is
#   not silently exempt. Upstream calls the auto-hinter half experimental, and warns that
#   without linear-space compositing with gamma correction glyphs "appear heavy and fuzzy".
#   Ghostty composites that way on Linux by default (alpha-blending = linear-corrected),
#   which is a piece of luck: the one surface this reaches is also the one rendering it under
#   the conditions it was designed for.
#
#   stemDarkening.curve decides HOW HARD, and it turns out to matter more than the toggle:
#   the toggle is worth +2.1% ink across a Ghostty window and swapping FreeType's curve for
#   lucidglyph's is worth another +6.3% on top. It is a separate option because it is a
#   separate decision, and because FreeType's own curve is a default rather than a choice.
#   Measurements are in subsystems/typography/2026-08-15_font-improvements.md.
#
# The monospace generic points at JetBrainsMono so the mono text inside the shell apps
# matches the mono text in the terminal. It does NOT reach Ghostty, which names its own
# family; it reaches the 24 sites across the four Quickshell apps that ask for "monospace",
# and it costs 13% taller lines there. serif is deliberately left alone: nothing in this
# desktop asks for it.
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
      # fontconfig, which is the route Brave takes; the GTK font names Inter directly and
      # follows the sans-serif default below, so a GTK-resolving app lands on Inter too.
      #
      # Cantarell is in this list to repair a regression this file caused. It is GNOME's UI
      # font, so GTK apps and GNOME-adjacent web properties ask for it by name, and it used
      # to land on DejaVu Sans. Installing noto-fonts for codepoint coverage handed
      # fontconfig a pile of "* UI" subfamilies that win a fallback sort, and Cantarell
      # silently started resolving to Noto Sans Arabic UI. A family-specific prefer at
      # priority 51 lands ahead of the generic expansion 60-latin.conf adds, which is the
      # same mechanism that fixed Segoe UI.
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
        "Cantarell"
      ];

      # The monospace stacks code blocks ask for: GitHub, docs sites and dashboards all name
      # some subset of these. 45-latin.conf knows Consolas and gives it the monospace
      # generic, but Menlo and Monaco are Apple fonts it has never heard of, so they fell
      # through to sans-serif and landed on a PROPORTIONAL face once Inter became the
      # sans-serif default. Code in a proportional font is the loudest possible wrong answer
      # and it was invisible, because the wrong answer got prettier rather than uglier.
      monoFamilies = [
        "Menlo"
        "Monaco"
        "Consolas"
        "SF Mono"
        "SFMono-Regular"
      ];

      # binding="same" keeps the rule from changing how strongly the match binds; prefer
      # inserts the target directly behind the requested name, so it is tried before the
      # metric alias fontconfig would otherwise reach for. Two-argument because the two
      # groups above want different targets through identical machinery.
      preferFamily = target: family: ''
        <alias binding="same">
          <family>${family}</family>
          <prefer><family>${target}</family></prefer>
        </alias>
      '';
      cfg = config.my.desktop.fontRendering;
    in
    {
      options.my.desktop.fontRendering = {
        subpixel.enable = lib.mkEnableOption "subpixel antialiasing (fontconfig rgba=rgb) in place of grayscale";
        stemDarkening.enable = lib.mkEnableOption "FreeType stem darkening, which thickens glyph stems the way macOS does";

        # Separate from the toggle above because it is a separate decision with a much bigger
        # effect: measured on this machine the toggle is worth +2.1% ink and swapping the
        # curve under it is worth another +6.3%. Whoever turns darkening on should get to
        # choose how hard, rather than inheriting an amount nobody picked.
        stemDarkening.curve = lib.mkOption {
          type = lib.types.nullOr lib.types.str;
          default = null;
          example = "500,0,1000,500,2500,500,4000,0";
          description = ''
            Control points for the autofitter's stem-darkening curve, as
            `x1,y1,x2,y2,x3,y3,x4,y4`. The x values are stem widths and the y values are how
            much to thicken a stem of that width, both in thousandths of a pixel, with
            straight lines in between. Null leaves FreeType's own curve
            (`500,400,1000,275,1667,275,2333,0`) in place.

            Only meaningful when `stemDarkening.enable` is on, and only the `autofitter`
            module reads it, which is the module that does the work here: both Inter and
            JetBrainsMono route through the auto-hinter under `hintslight`.

            FreeType documents that the y values "must be monotonically decreasing", and the
            lucidglyph curve in the example rises from 0 to 500. It was measured rather than
            trusted and FreeType honours it as written, but that is observed behaviour and
            not a promise: re-measure with
            `subsystems/typography/tools/stem-darkening-ab.sh curve-measure` after a FreeType
            bump, because a curve that starts being rejected fails silently and identical
            output is the only symptom.
          '';
        };
      };

      config = lib.mkIf config.my.roles.graphical {
        fonts = {
          packages = [
            pkgs.nerd-fonts.jetbrains-mono # the terminal/prompt font Ghostty selects
            pkgs.nerd-fonts.meslo-lg # P10k's own recommendation, the offered alternative
            pkgs.inter # UI face the web's system-font stacks are retargeted onto
            pkgs.noto-fonts # broad Latin and symbol coverage behind Inter
            pkgs.roboto # named directly by Material and Android-styled sites
            # Georgia needs no alias rule of ours: fontconfig's own 30-metric-aliases.conf
            # already pairs Georgia with Gelasio, which is metric-compatible the way
            # Liberation Sans is to Arial. Installing it is the entire fix, and it retires
            # DejaVu Serif as the stand-in on every news site and long-form page.
            pkgs.gelasio # metric-compatible Georgia, which the web asks for by name
          ];

          fontconfig = {
            # sans-serif is where an unstyled page and every UI-font stack ends up. Noto Sans
            # and DejaVu Sans stay behind Inter for codepoints it does not cover.
            defaultFonts.sansSerif = [
              "Inter"
              "Noto Sans"
              "DejaVu Sans"
            ];

            # NOT the terminal: Ghostty names JetBrainsMono itself and never reads the
            # generic. What this moves is the 24 places across nixos-manager,
            # security-manager, device-manager and disk-manager that say
            # `font.family: "monospace"`, plus unstyled code on web pages. Qt Quick resolving
            # the generic through fontconfig was measured rather than assumed (FontMetrics at
            # pixelSize 32: "monospace" matched Hack exactly, 192.656 wide by 37.250 tall).
            #
            # The cost is vertical. JetBrainsMono is the same width to within half a percent
            # but 13% taller line for line (42.219 against Hack's 37.250), so every monospace
            # pane in those four apps gets taller lines. Columns do not reflow; rows do.
            #
            # serif is deliberately left on the NixOS default. Nothing in this desktop asks
            # for it -- no QML names it -- so it only shows on unstyled web pages, and Noto
            # Serif is the better general screen serif. Gelasio is installed for Georgia
            # specifically, which is a substitution job, not a default.
            defaultFonts.monospace = [
              "JetBrainsMono Nerd Font"
              "Noto Sans Mono"
              "DejaVu Sans Mono"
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
              ${lib.concatMapStrings (preferFamily "Inter") uiFamilies}${lib.concatMapStrings (preferFamily "JetBrainsMono Nerd Font") monoFamilies}</fontconfig>
            '';
          };
        };

        # FreeType reads this once at library init, so it reaches an app only through the
        # environment that app was started with: nothing already running changes, and
        # neither does anything launched from a shell that predates the rebuild. It lands in
        # /etc/pam/environment, which pam_env applies at login, so a fresh login is what
        # actually delivers it to the greetd session and everything under it. Session-wide
        # is the only spelling this setting has, so there is no per-app form to prefer.
        environment.sessionVariables = lib.mkIf cfg.stemDarkening.enable {
          FREETYPE_PROPERTIES = lib.concatStringsSep " " (
            [
              "autofitter:no-stem-darkening=0"
              "cff:no-stem-darkening=0"
              "type1:no-stem-darkening=0"
              "t1cid:no-stem-darkening=0"
            ]
            ++ lib.optional (
              cfg.stemDarkening.curve != null
            ) "autofitter:darkening-parameters=${cfg.stemDarkening.curve}"
          );
        };
      };
    };
}
