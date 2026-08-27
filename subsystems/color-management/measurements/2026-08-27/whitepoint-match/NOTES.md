# Abandoned: shifting the white point through a KDE ICC profile — 2026-08-27

Kept so nobody rebuilds it. **This approach works but was superseded**, and the reason is
worth knowing before anyone reaches for it again.

## What it was

Under KDE, an ICC profile is the only route to a calibration curve. The goal was the panel's
native gamut with the white point moved onto the MacBook's, so the profile had to leave colour
alone and carry the white shift separately:

| file | what it is |
|---|---|
| `identity.ti3` | 43 SYNTHETIC patches describing the display as exactly sRGB, so KWin's transform comes out identity and the panel keeps its native gamut |
| `identity.icc` | that, profiled — the carrier |
| `whitepoint.cal` | the white shift as a calibration curve, scaling linear light |
| `lg-macwhite.icc` | the two combined by `applycal`, which is what KDE was actually given |

## Why it was dropped

Two reasons, in order of importance.

1. **The session moved to niri**, where the clamp patch already owns a CTM stage. A matrix is
   the better mechanism for this than a video-card curve — colour and white point in one
   colorimetric step, rather than a profile carrying a curve as a passenger.
2. **KDE's night light kept re-enabling itself** and stacking on top, and KWin would not
   reload the setting from any command-line route tried. Every measurement had to fight it.

## The one fact worth keeping

**An ICC profile cannot move a display's white point on its own.** Relative colorimetric
rendering maps content white to display white by definition, so characterisation alone does
nothing here; the shift has to ride in a `vcgt` calibration curve alongside.

That was measured, not assumed: assigning a Mac-targeted profile moved the gamut from 1.107×
to 0.985× and left the white at 0.0131 from the Mac — unchanged from before it was applied.
