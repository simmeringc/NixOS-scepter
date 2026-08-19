# 2026-08-19_display-scaling.md: one DPI for every X11 client, and who sets it

_Snapshot: 2026-08-19. Status: **the mechanism is live and holds**; two of the statements
this document inherited from `README.md` §6.4 were stale and are corrected below. Subjects:
`modules/features/desktop/niri/config.kdl` (the output scales) and
`modules/features/desktop/niri/niri-xwayland.nix` (xwayland-satellite). The README keeps
only the convention that follows from all of this._

## The mechanism

Wayland-native applications get per-output scale for free. X11 applications do not: they go
through xwayland-satellite, which is also the **XSettings manager** for the X11 display. It
publishes exactly one global `Xft/DPI` that every X11 client reads, and it derives that
number from the **smallest** scale across all outputs:

> `Mixed output scales detected, choosing to give apps the smallest detected scale`

**Every output's scale is therefore load-bearing, including outputs nobody can see.** The
parking output — an unused connector, forced connected from the kernel command line so
workspaces have somewhere invisible to sit — is a real output as far as that comparison is
concerned. Left at the default scale of 1.0 it won the comparison and pinned every X11
application on the machine to 1x while the visible display ran 1.5x. Matching the parking
output's scale to DP-3's is the entire fix, and it is one line.

**Correction (2026-08-18): the parking output is `DP-1`, not vkms.** The README described
it as "the vkms parking output" and that has been wrong since rendering moved to the RTX
5080. vkms was deleted, and the parking output is now a forced-connected DP-1 on the same
card. The mechanism is unchanged, only the name. `config.kdl` is the accurate source and
carries the re-check note against DP-3's scale.

## The convention that follows

**No per-app scale environment variables.** `QT_SCALE_FACTOR`, `GDK_SCALE` and friends do
not merely become redundant once the output scales are right, they **multiply** with them.
Qt's xcb backend already honours the published `Xft/DPI`, so an explicit 1.5 on a 1.5
display yields 2.25x. If an X11 application comes up the wrong size, the output scales are
wrong; fix those rather than papering over it in a wrapper. The OpenSnitch GUI wrapper
carried exactly such a workaround and it is gone.

Three tiers, in the order to reach for them:

1. **GTK and Qt on X11.** Correct automatically from XSettings. Nothing to do.
2. **Anything Wayland-capable.** Force the native backend rather than scaling XWayland at
   all. The Electron applications here pass `--ozone-platform=wayland`, which sidesteps
   this entirely and renders sharper besides. `--ozone-platform=auto` is not enough: it has
   picked x11 every time it was tested here.
3. **Toolkits that ignore XSettings.** Use the application's own setting and treat it as
   app-managed state. Java/Swing reads only `GDK_SCALE`, and its X11 scale is
   **integer-only** — ask for 1.5 and you get 1 — so the install4j trading applications
   cannot reach 1.5 by any environment variable and want their in-app font size instead.

## Steam: the correction that cost an afternoon

**The README said Steam's CEF UI ignores `Xft.dpi` and every scaling variable, and that its
only knob is Settings > Accessibility > UI Scale. That is wrong, or at least incomplete.**

Measured 2026-08-18. A fourth output (a TV on HDMI-A-1) appeared at scale 1.0, and Steam's
UI came up small. The obvious reading was the smallest-scale rule above: the TV had dragged
the global DPI down. It had not — `dump_xsettings` reported `Xft/DPI 147456`, which is 144
DPI at 1.5x, the correct value. Satellite's X screen had been computed before the TV
appeared and never grew.

A plain Steam restart fixed it, with `DesktopUIScale` untouched. So **Steam does read the X
DPI, at launch, once**, and what actually happened was Steam racing satellite as it settled.
It does not follow later changes, which is what makes it look like it ignores the setting.

The operational rule: **run `dump_xsettings` before chasing output scales.** If the DPI is
already right, the application is stale and the fix is to restart it. Chasing scales when
the published value is correct is how an afternoon goes.

## Debugging

```sh
dump_xsettings            # from the xsettingsd package: what X11 clients actually see
```

`Xft/DPI 98304` is 96 DPI at 1x; `147456` is 144 DPI at 1.5x. The value is computed live and
reads 1x until the first X11 surface maps, then settles — so measure it with a real X11
window already open, or the reading is a false negative.

To see satellite's own reasoning, run a second instance on a spare display:

```sh
RUST_LOG=debug xwayland-satellite :12
```
