# The pointer cursor, and why it was never ours until now

> **Live since 2026-08-27.** `home.pointerCursor`: **Adwaita at size 24**, enabled
> explicitly. Before this the repo declared nothing, and the pointer was whatever the
> installed packages happened to make it.
>
> **Amended 2026-08-28.** The declaration moved out of `modules/features/desktop/gtk.nix`
> to `modules/features/desktop/niri/warm-pointer/`, and the theme is now a warmed build of
> Adwaita rather than stock Adwaita. Both because the pointer turned out to be the one
> surface the colour pipeline cannot reach — `2026-08-28_pointer-warmth-baked.md`. Nothing
> below about *why a cursor is declared at all* changed; the file paths and the theme name
> did.

## The failure this fixes

The cursor was **undeclared** — not in `niri/config.kdl`, not in GTK, not in the environment,
nowhere. That is not the same as "it defaults to something sensible". It means the pointer was
a side effect of the package set, and it moved when the package set moved.

It moved on 2026-08-26. Installing Plasma for a colour-management comparison
(`subsystems/window-management/2026-08-27_single-desktop-niri-only.md`) rewrote the system's
fallback theme:

    /run/current-system/sw/share/icons/default/index.theme
      [Icon Theme]
      Inherits=breeze_cursors

The pointer grew across the entire desktop **with no change to this repo**, and the cause was
three layers away from anything anyone had edited. The user's report was "why is my mouse now
really big" — a real, visible regression with no diff behind it.

**And removing Plasma would have been worse.** Breeze and Breeze Light were the *only* cursor
themes installed on the machine; both arrived with `plasma6`. Uninstalling it would have left
`Inherits=breeze_cursors` pointing at nothing, with no theme on the system to fall back to.
The cursor had to be declared **before** the removal, not after.

## What is declared, and why there

    home.pointerCursor = {
      enable = true;
      name = "Adwaita";
      package = pkgs.adwaita-icon-theme;
      size = 24;
      gtk.enable = true;
      x11.enable = true;
    };

**`home.pointerCursor` rather than a niri setting**, because a cursor has four consumers and
they read four different things:

| consumer | reads |
|---|---|
| the compositor (niri draws the pointer) | `XCURSOR_THEME` / `XCURSOR_SIZE` |
| Wayland clients setting their own cursor | the same environment |
| XWayland clients (Steam, via xwayland-satellite) | the X resource path |
| GTK applications | `gtk-cursor-theme-name` in the GTK config |

`home.pointerCursor` writes all of them, plus `~/.icons/default/index.theme` for anything
resolving through `XCURSOR_PATH`. A `cursor` block in `niri/config.kdl` would have covered only
the first two.

**It lived in `gtk.nix` until 2026-08-28** on the strength of that last row, which reads
oddly in a table that puts GTK one line out of four. The move out is recorded next door;
the short version is that a declaration serving four consumers was being kept in the file
that owns one of them.

**Adwaita**, because it is the theme most of the Linux desktop already assumes exists, it is
small, and — the point — **it depends on no desktop environment that can be uninstalled out from
under it**. That was the whole failure mode being closed. niri ships no cursors of its own;
there is no "niri default" to fall back to.

**Size 24** is the conventional default. The pointer is scaled by the output's scale factor, so
on DP-3 at scale 1.5 it renders at 36 device pixels. Changing the display scale changes the
apparent pointer size and is a separate knob.

## Applying a change

**A running compositor loads its cursor theme once, at startup.** Editing the config, rebuilding
and re-reading `~/.icons/default/index.theme` all leave the running session showing the old
pointer. **A change needs a full logout and login**, not a rebuild.

Before logging out, confirm the new theme actually resolves, or the session comes back with a
broken pointer:

```sh
# every directory the compositor will search
tr '\0' '\n' < /proc/$(pgrep -x niri)/environ | grep '^XCURSOR_PATH='

# the theme must exist in one of them, with cursors in it
ls ~/.icons/Adwaita-Warm/cursors | wc -l    # expect 63

# and 'default' must point at it
cat ~/.icons/default/index.theme            # expect Inherits=Adwaita-Warm
```

## Alternatives, if the look is ever wrong

Both are in nixpkgs. **Since 2026-08-28 a theme swap is no longer a one-line change**: the
shipped pointer carries the colour pipeline's transform pre-applied, so a different theme
has to be run through the same bake or it comes back cold against a warm desktop. Point the
generator at the new theme rather than pointing `home.pointerCursor` straight at the package.

- **`catppuccin-cursors`** — would match the GTK theme, which is Catppuccin Latte Blue
  (`desktop/gtk.nix`). The obvious choice if visual consistency matters more than neutrality.
- **`bibata-cursors`** — rounder and sharper-edged than Adwaita.

Breeze is *not* on this list on purpose. It is only present when a KDE application pulls it in,
so naming it re-creates the dependency this document exists to remove.

**Tone matters more than it looks like it should.** A mostly-black pointer hides the
warmth exemption; a pointer with a lot of white makes it obvious. That is not a reason to
pick a dark theme — it is a reason to keep the bake, because the exemption is there either
way and a dark theme only conceals it.

## The general rule

**A setting with a visible effect and no declaration is not "using the default" — it is
inheriting whatever the package set decides**, and it will change silently when the package set
does. Cursors, fonts and icon themes all have this shape: every layer has a fallback, so nothing
errors, and the first symptom is a user noticing the desktop looks different.

Same failure shape as `subsystems/*` records under "accepted but ignored": no error, no diff,
just a different result.
