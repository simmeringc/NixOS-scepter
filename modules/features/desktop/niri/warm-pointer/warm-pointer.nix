# The pointer, and the warmth that does not reach it.
#
# This module owns `home.pointerCursor` outright. It used to live in desktop/gtk.nix,
# which explains why the GTK file still carries a pointer to here: the cursor has four
# consumers and only one of them is GTK, so the declaration was never really GTK's.
# subsystems/cursors/2026-08-27_pointer-cursor-declared.md is why it is declared at all.
#
# THE FOURTH LAYER TOUCHING THE GLASS. The other three are enumerated in
# niri/warm-layer/warm-layer.nix -- panel (DDC), warm layer (gamma ramps), calibration
# (DEGAMMA -> CTM -> GAMMA in the patched niri). This is the one that has to undo the
# third by hand, because the pointer never goes through it:
#
#   NVIDIA scans the hardware cursor plane out WITHOUT the CRTC colour pipeline.
#
# Everything niri renders lands warm. The pointer lands neutral. With the pre-2026-08-27
# undeclared pointer that was invisible -- it was mostly black, and black is a fixed point
# of every matrix. Adwaita has a thick white outline, 35% of its opaque pixels, and white
# is exactly where a warm CTM does its most visible work: through the live matrix, white
# leaves the pipeline at (255, 186, 106). So the pointer read as a cold white hole punched
# in a warm desktop, and the user reported it as the cursor being "wrong" a day after the
# cursor itself had been fixed for an unrelated reason.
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
#   bake it in    THIS.    Pre-transform the bitmaps by the same function the pipeline
#                          applies, so the untransformed plane scans out an already-warm
#                          pointer. Zero runtime cost: no repaints, no latency change, no
#                          scanout change. Costs a rebuild whenever the matrix moves.
#
# The rebuild cost is the reason this was nearly rejected and the reason it was chosen: the
# meter (Calibrite Display Pro HL) has been returned and the warm constants cannot be
# re-measured on this hardware, so the matrix is effectively frozen. A knob that never turns
# is a cheap thing to hard-code, and an expensive thing to pay frame latency for.
#
# TWO WAYS THIS GOES SILENTLY WRONG, AND BOTH ARE CHECKS, NOT GUARDS.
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
# 2. GAMMA-HOLD STOPS HOLDING UNITY. This is the subtler one and it is NOT covered by the
#    diff above. The bake reproduces DEGAMMA -> CTM -> re-encode. But GAMMA_LUT does not
#    carry the re-encode alone: under a mode that encodes there, the patch composes it with
#    whatever ramp a wlr-gamma-control client last set, `lut[i] = ramp[OETF(i/(N-1))]`. That
#    client is gamma-hold. At 1.0/1.0/1.0 the composition IS the plain re-encode and the
#    bake is exact -- which is the settled design (warmth lives in the CTM precisely so it
#    cannot stack; see the colour-management record). But warm-layer.nix's DEFAULT, used
#    whenever ~/.config/niri/warm-layer is missing or reset, is 0.9854/0.6762/0.4046. Let
#    that come back and the desktop takes a second, large warm multiply that the pointer
#    never sees -- reinstating the exact bug this module closes, while the matrix diff above
#    still reports clean. So check both:
#
#      head -n1 ~/.config/niri/warm-layer        # must be: 1.0 1.0 1.0
#
# Output from either means the pointer is baked for a white the screen no longer shows.
#
# 3. THE THEME NAME IN config.kdl DANGLES. niri does not read XCURSOR_THEME; it reads its
#    own `cursor` block, which names Adwaita-Warm outright so no loader has to follow the
#    Inherits line in ~/.icons/default/index.theme. Setting enable = false here renames the
#    theme and leaves that block pointing at nothing, and niri answers a missing theme with
#    its compiled-in pointer -- a PURE WHITE arrow, this bug at full strength. Flip the two
#    together. The same block carries the size for niri's own pointer; `size` below only
#    reaches clients.
#
# NOT EXACT ON ANTIALIASED EDGES, and this is accepted. The cursor plane is alpha-blended
# with the framebuffer AFTER the colour pipeline, in encoded space; a composited pointer
# would blend BEFORE it, in the framebuffer. The two agree exactly at alpha 0 and alpha 255
# and differ slightly in between, so the outline's antialiased fringe is marginally off. It
# is a sub-pixel effect on a 1-2 px border and no measurement here can see it.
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

      themeName = "Adwaita-Warm";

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
        # home.pointerCursor covers every consumer at once: XCURSOR_THEME/XCURSOR_SIZE for
        # the compositor and Wayland clients, ~/.icons/default/index.theme for anything
        # resolving through XCURSOR_PATH, and the GTK cursor keys. Deliberately NOT set in
        # niri's config.kdl: the environment reaches X11 clients through xwayland-satellite
        # too, and config.kdl would not.
        #
        # Adwaita either way, because it is the neutral default most of the desktop already
        # assumes and it depends on nothing that can be uninstalled out from under it --
        # which was the entire point of declaring a cursor in the first place. The warm
        # build is the same theme with the pipeline's own transform already applied.
        home.pointerCursor = {
          # Explicit since Home Manager 26.05: relying on the block's presence to switch
          # cursor generation on is deprecated and warns on every evaluation.
          enable = true;
          name = if warm then themeName else "Adwaita";
          package = if warm then warmCursors else pkgs.adwaita-icon-theme;
          size = cfg.size or 24;
          gtk.enable = true;
          x11.enable = true;
        };
      };
    };
}
