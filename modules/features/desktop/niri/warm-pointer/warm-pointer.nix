# The pointer, and the warmth that does not reach it.
#
# This module owns `home.pointerCursor` outright. It used to live in desktop/gtk.nix,
# which explains why the GTK file still carries a pointer to here: the cursor has four
# consumers and only one of them is GTK, so the declaration was never really GTK's.
# subsystems/cursors/2026-08-27_pointer-cursor-declared.md is why it is declared at all.
#
# THE FOURTH LAYER TOUCHING THE GLASS. The other three are enumerated in
# niri/warm-layer/warm-layer.nix -- panel (DDC), warm layer (gamma ramps), calibration
# (DEGAMMA -> CTM -> GAMMA in the patched niri). This is the one that has to undo PART of
# the third by hand, and which part is the entire design:
#
#   The NVIDIA hardware cursor plane composites BETWEEN the CTM and GAMMA_LUT.
#   It misses DEGAMMA and the CTM. It does NOT miss GAMMA_LUT.
#
# So the bake supplies decode and the matrix, and stops. GAMMA_LUT supplies the encode to
# the cursor exactly as it does to everything else, and the bitmaps are therefore stored
# LINEAR. See warm-cursors.py, which carries the transform and the arithmetic.
#
# Everything niri renders lands warm. The pointer lands neutral. With the pre-2026-08-27
# undeclared pointer that was invisible -- it was mostly black, and black is a fixed point
# of every matrix. Adwaita has a thick white outline, 35% of its opaque pixels, and white
# is exactly where a warm CTM does its most visible work: through the live matrix, white
# leaves the pipeline at (255, 186, 106). So the pointer read as a cold white hole punched
# in a warm desktop, and the user reported it as the cursor being "wrong" a day after the
# cursor itself had been fixed for an unrelated reason.
#
# THE FIRST BAKE GOT THE JOIN POINT WRONG AND THE SYMPTOM BARELY MOVED. It assumed the
# plane missed all three stages and applied panel_encode itself; GAMMA_LUT then encoded the
# result a second time, putting white at roughly (255, 220, 169) against the desktop's
# (255, 186, 106) -- still lighter than everything around it, reported as still bright
# white. Two encodes is a subtler wrong answer than none, which is why it survived a
# rebuild, a relogin and a review. Cursors are the tell: if the pointer is WHITER than the
# desktop's white, a stage is being applied twice; if it is ORANGER, one is missing.
#
# THE JOIN POINT IS INFERRED AND HAS NOT BEEN PROBED. What is proven on the glass is only
# that an inverted CRTC DEGAMMA_LUT leaves the pointer alone. "Between the CTM and
# GAMMA_LUT" is elimination from the symptom, and the first bake was equally confident and
# wrong, so hold it loosely. `regamma-invert` settles it in ten seconds -- NV_CRTC_REGAMMA
# shares its hardware OLUT with GAMMA_LUT, so if the pointer inverts with the screen the
# OLUT does reach the plane. Commands in subsystems/cursors/.
#
# AN OUTPUT WITHOUT THE CLAMP NOW GETS A WRONG POINTER, where the encoded bake gave it a
# right-looking one. The bake leans on GAMMA_LUT carrying the panel OETF, so a CRTC the
# patch never programmed shows a dark orange arrow instead of a neutral one. Every current
# output is programmed (the patch runs per-CRTC on surface build); a new monitor or a
# virtual output that misses it is the case to watch.
#
# This was NOT a surprise to the record: subsystems/color-management notes it twice, on
# 2026-08-20 and 2026-08-26, both times as an NVIDIA caveat inside the KWin evaluation
# ("the hardware cursor goes uncorrected on the KMS-offload path"). It was written down as
# someone else's problem and not carried across to our own pipeline, which is the whole
# reason it cost a bug report to rediscover.
#
# TWO WAYS TO FIX IT, AND WHY THIS ONE:
#
#   disable-cursor-plane   niri's debug option. Composites the pointer into the primary
#                          framebuffer, so it goes through the CTM like everything else.
#                          One line, no build. Costs a full output repaint per pointer
#                          move, pins pointer motion to the frame cadence (16.7 ms on
#                          DP-3 at 60 Hz, which is felt as the pointer trailing the hand),
#                          and blocks direct scanout whenever the pointer is over a
#                          fullscreen surface.
#   bake it in    THIS.    Pre-transform the bitmaps by the stages the plane misses, so
#                          what it scans out is already what the rest of the pipeline would
#                          have produced by that point. Zero runtime cost: no repaints, no
#                          latency change, no scanout change. Costs a rebuild whenever the
#                          matrix moves.
#
# The rebuild cost is the reason this was nearly rejected and the reason it was chosen: the
# meter (Calibrite Display Pro HL) has been returned and the warm constants cannot be
# re-measured on this hardware, so the matrix is effectively frozen. A knob that never turns
# is a cheap thing to hard-code, and an expensive thing to pay frame latency for.
#
# TWO WAYS THIS GOES SILENTLY WRONG, AND BOTH ARE CHECKS, NOT GUARDS. (A third, below, is
# a coupling rather than a drift.)
#
# 1. THE MATRIX DRIFTS. `matrix` below is a COPY of the runtime
#    ~/.config/niri/srgb-clamp-matrix, which stays hand-tunable on purpose (the patch reads
#    it on every apply, so a white can be tuned without a rebuild or a relogin). Nothing
#    makes the two agree. Retune the live one without rebuilding and the desktop moves while
#    the pointer stays. The built theme ships the matrix it was baked with, so:
#
#      diff <(grep -v '^#' ~/.icons/Adwaita-Warm/warm-matrix) \
#           <(grep -v '^#' ~/.config/niri/srgb-clamp-matrix)
#
#    THE MATRIX IS NOT THE WHOLE OF WHAT WAS BAKED, which is how the encoded bake survived a
#    review: right matrix, wrong pipeline stages, diff clean. The theme therefore also ships
#    `warm-bake` naming the transform, so a built theme says what it is:
#
#      cat ~/.icons/Adwaita-Warm/warm-bake     # output=linear, encode=gamma-lut
#
# 2. THE CLAMP MODE STOPS PUTTING THE ENCODE IN GAMMA_LUT. The bake now reproduces only
#    DEGAMMA -> CTM and hands GAMMA_LUT a linear value, so the pointer is correct exactly
#    while that stage carries the panel's OETF. Mode `warm` and mode `clamp` both do; `off`
#    leaves GAMMA_LUT holding the bare client ramp and the pointer goes out unencoded, a
#    dark orange arrow. Every other mode moves the encode elsewhere or removes it and none
#    has been checked against the pointer, so treat a non-`warm` mode as a pointer of
#    unknown colour rather than a result:
#
#      cat ~/.config/niri/srgb-clamp-mode       # must be: warm
#
#    A CLIENT RAMP IS NO LONGER A DRIFT, and the previous version of this note had that
#    wrong. GAMMA_LUT composes the encode with whatever ramp a wlr-gamma-control client last
#    set, `lut[i] = ramp[OETF(i/(N-1))]`; that client is gamma-hold, whose default outside
#    ~/.config/niri/warm-layer is 0.9854/0.6762/0.4046. When the bake ended in an encode the
#    pointer skipped that ramp and the desktop did not, so a reset silently reinstated this
#    bug. Now both index the same LUT with a linear value, so a ramp lands on the pointer
#    and the desktop alike. Keep `warm-layer` at unity for the reasons the colour-management
#    record gives -- the pointer is no longer one of them.
#
# 3. THE THEME NAME IN config.kdl DANGLES -- and this one IS guarded, unlike the two above.
#    niri does not read XCURSOR_THEME; cursor.rs only ever env::set_var's it. niri reads its
#    own `cursor` block, which names Adwaita-Warm outright so no loader has to follow the
#    Inherits line in ~/.icons/default/index.theme, and which carries the size for niri's
#    own pointer (`size` below reaches only clients). Setting enable = false renames the
#    theme and leaves that block pointing at nothing; niri answers a missing theme with its
#    compiled-in arrow, PURE WHITE, this bug at full strength. The assertions at the foot of
#    this module read config.kdl and fail the build rather than let that ship, so the two
#    declarations cannot diverge in silence. They can still both be wrong together.
#
# THE ANTIALIASED FRINGE IS NOW BLENDED CORRECTLY AND QUANTISED COARSELY, which is the
# better half of a trade the encoded bake had backwards. The plane blends where it joins,
# between the CTM and GAMMA_LUT, so both operands are linear and the fringe composites in
# linear light exactly as a composited pointer would. What it costs is precision: a linear
# value in 8 bits spends its codes on the highlights, and the OLUT stretches the darks back
# out. Measured over every pixel of the stock theme, against what the desktop path emits
# for the same colour: 92.6% exact, 96.3% within two codes, worst case 13.8 codes on a
# near-black pixel at 36% alpha. Accepted -- the tail is entirely dark, mostly transparent
# fringe, and flat black and flat white are both exact.
{
  flake.modules.nixos.warm-pointer =
    { lib, ... }:
    {
      options.my.desktop.niri.warmPointer = {
        enable = lib.mkEnableOption "baking the srgb-clamp warm CTM into the pointer bitmaps";

        size = lib.mkOption {
          type = lib.types.ints.positive;
          default = 20;
          description = ''
            Nominal pointer size, for CLIENTS ONLY: this reaches XCURSOR_SIZE and the GTK
            cursor key, and niri's own pointer is sized by the `cursor` block in
            config.kdl, which niri reads instead of the environment. Keep the two equal or
            the pointer changes size as it crosses between niri's own drawing and a client
            that draws its own.

            The value picks a bitmap rather than scaling one. A theme ships discrete sizes
            (Adwaita: 24, 30, 36, 48, ...) and the nearest is chosen, so the apparent size
            snaps to that ladder and most single-step changes do nothing at all.
          '';
        };

        matrix = lib.mkOption {
          type = lib.types.lines;
          # Verbatim from ~/.config/niri/srgb-clamp-matrix as of 2026-08-28, comments and
          # all, so the two can be diffed by eye as well as by the command above. Kept as
          # text rather than a list of floats for the reason warm-layer keeps its
          # multipliers as strings: these are measured constants and Nix would re-render
          # 0.749842 as 0.749842000, which reads like precision nobody measured.
          default = ''
            # CTM in signal space, row-major. Nine floats, nothing else -- the reader takes every token
            # that parses as a number, so a comment containing a bare decimal is silently counted and the
            # whole file is rejected. Keep prose free of numerals. Documented in the colour-management
            # subsystem; delete this file to fall back to the constants baked into the patch.
             0.749842   0.238768   0.024631
            -0.007926   0.507171   0.004931
            -0.002146  -0.006161   0.151847
          '';
          description = ''
            The CTM to bake into the pointer, in the same nine-float format the runtime
            `~/.config/niri/srgb-clamp-matrix` uses. MUST match that file: see the drift
            note at the head of this module. Comments are stripped before parsing.
          '';
        };
      };
    };

  flake.modules.homeManager.warm-pointer =
    {
      osConfig,
      lib,
      pkgs,
      ...
    }:
    let
      # `or` defaults for the standalone Home Manager path, like the other niri modules.
      onNiri = (osConfig.my.desktop.environment or "niri") == "niri";
      cfg = osConfig.my.desktop.niri.warmPointer or { };
      warm = cfg.enable or false;

      # True only where a NixOS layer actually declares this feature, which is what makes the
      # assertions below meaningful. The standalone entrypoint (hosts/home.nix) injects a stub
      # osConfig holding only my.roles, so `warm` falls to its default there while config.kdl
      # still names the warm theme -- a disagreement that is an artefact of the stub rather
      # than anything to fix, and it aborted the whole standalone evaluation. On the host the
      # option is always declared, so the assertions keep their entire job: catching
      # warmPointer.enable = false left beside a config.kdl that still says "Adwaita-Warm".
      systemDeclares = (osConfig.my.desktop.niri or { }) ? warmPointer;

      themeName = "Adwaita-Warm";
      pointerTheme = if warm then themeName else "Adwaita";
      pointerSize = cfg.size or 20;

      # niri's own pointer is themed and sized by the `cursor` block in config.kdl, NOT by
      # anything below: cursor.rs only ever calls env::set_var on XCURSOR_THEME and
      # XCURSOR_SIZE, never env::var. So the two declarations have to be kept equal by hand,
      # and this turns a divergence into an evaluation failure instead of a white pointer.
      # Reading the file is exact rather than clever on purpose -- a parser for one line of
      # KDL would be more code and more ways to pass while wrong.
      niriConfig = builtins.readFile ../config.kdl;
      niriDeclares = decl: lib.hasInfix decl niriConfig;

      # A cursor theme is `cursors/` plus an index.theme; the icons in adwaita-icon-theme
      # are not part of what XCursor resolves, so none of them are copied. GTK reads this
      # through gtk-cursor-theme-name, which is the same XCursor lookup.
      warmCursors =
        pkgs.runCommand "adwaita-warm-cursors"
          {
            nativeBuildInputs = [ pkgs.python3 ];
          }
          ''
            mkdir -p "$out/share/icons/${themeName}"
            python3 ${./warm-cursors.py} \
              ${pkgs.adwaita-icon-theme}/share/icons/Adwaita \
              ${pkgs.writeText "srgb-clamp-matrix" (cfg.matrix or "")} \
              "$out/share/icons/${themeName}" \
              "${themeName}"
          '';
    in
    {
      config = lib.mkIf onNiri {
        # The pointer has four consumers and this covers three of them: XCURSOR_THEME and
        # XCURSOR_SIZE for Wayland clients that draw their own cursor,
        # ~/.icons/default/index.theme for anything resolving through XCURSOR_PATH, and the
        # GTK keys. The fourth is niri itself, which reads NONE of these and takes the
        # `cursor` block in config.kdl instead -- the assertions below hold the two equal.
        # This declaration still cannot move into config.kdl: the environment is what
        # reaches X11 clients through xwayland-satellite, and config.kdl would not.
        #
        # Adwaita either way, because it is the neutral default most of the desktop already
        # assumes and it depends on nothing that can be uninstalled out from under it --
        # which was the entire point of declaring a cursor in the first place. The warm
        # build is the same theme with the pipeline's own transform already applied.
        home.pointerCursor = {
          # Explicit since Home Manager 26.05: relying on the block's presence to switch
          # cursor generation on is deprecated and warns on every evaluation.
          enable = true;
          name = pointerTheme;
          package = if warm then warmCursors else pkgs.adwaita-icon-theme;
          size = pointerSize;
          gtk.enable = true;
          x11.enable = true;
        };

        assertions = lib.optionals systemDeclares [
          {
            assertion = niriDeclares ''xcursor-theme "${pointerTheme}"'';
            message = ''
              niri's cursor block does not name "${pointerTheme}".

              desktop/niri/config.kdl carries the theme niri draws its OWN pointer with, and
              it has to be the theme this module installs. niri answers a theme it cannot
              find with its compiled-in arrow, which is pure white -- exactly the fault
              my.desktop.niri.warmPointer exists to close, and it fails silently.

              Set `xcursor-theme "${pointerTheme}"` in that file's cursor block, or flip
              my.desktop.niri.warmPointer.enable back.
            '';
          }
          {
            assertion = niriDeclares "xcursor-size ${toString pointerSize}";
            message = ''
              niri's cursor block does not carry size ${toString pointerSize}.

              desktop/niri/config.kdl sizes the pointer niri draws and
              my.desktop.niri.warmPointer.size sizes the one clients draw. Left unequal the
              pointer changes size as it crosses between them, with no error anywhere.
            '';
          }
        ];
      };
    };
}
