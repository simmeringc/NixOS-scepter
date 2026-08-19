# 2026-06-22_niri-layout-experiments.md: tabbed columns and layout tuning

_Snapshot: 2026-06-22._

> A scratchpad for experimenting with niri's column layout, tabbed columns, and the
> visual `layout {}` knobs (tab indicator, gaps, borders, focus ring). This is advice
> and sample config to try later, not committed config. The live keybinds and the actual
> compositor config are in `modules/features/desktop/niri/config.kdl`; this file explains
> the model and gives blocks you can paste in and hot-reload.

## How editing applies (no rebuild)

`config.kdl` is linked as an out-of-store symlink straight to the repo working-tree file
(authored config we iterate on), and niri **hot-reloads** it on save. So the loop is:

1. Edit `modules/features/desktop/niri/config.kdl`.
2. `niri validate -c modules/features/desktop/niri/config.kdl` (catches bad option names).
3. Save. niri applies it immediately. No `nixos-rebuild`.

Commit once you settle on something, so the change is backed up (`README.md` version-control
rules).

## The mental model: columns vs. windows-in-a-column

niri is a scrollable row of **columns**. Each column holds one or more **windows** stacked
vertically. Two facts that trip people up:

- **A new window opens as its own new column**, to the right of the focus. It does **not**
  join the focused column. So opening three terminals gives you three columns, not one
  column with three windows.
- **You build a multi-window column yourself** by consuming neighbors into the current
  column. That grouping is what tabbed display then operates on.

Current binds that matter here (see `config.kdl`):

| Key | Action |
|---|---|
| `Mod+[` / `Mod+]` | Consume/expel a window left/right (build & break a column) |
| `Mod+↑` / `Mod+↓` | Focus window up/down within the column |
| `Mod+Shift+↑` / `Mod+Shift+↓` | Move window up/down within the column |
| `toggle-column-tabbed-display` | Toggle the focused column between split and tabbed display (currently UNBOUND, see note) |

## Tabbed columns

> Note: the `Mod+W` bind for this was removed; `Mod+W` now closes the focused window
> (it took over `Mod+Q`). The `toggle-column-tabbed-display` action below is therefore
> unbound. To follow the recipe, temporarily bind it to a free key in config.kdl, e.g.
> `Mod+T { toggle-column-tabbed-display; }`, and substitute that key for `Mod+W` below.

A column can show its windows two ways:

- **Split (default):** every window visible, sharing the column's height.
- **Tabbed:** only the focused window shows full height; the rest are behind it, with a
  small tab indicator strip.

`Mod+W` toggles the focused column between the two. It is per-column and remembered per
column, so one column can be tabbed while others stay split.

Recipe to see it work:

1. `Mod+Return` twice → two terminals as two separate columns.
2. Focus one, `Mod+]` → merges the neighbor in. Now it is one column, two windows stacked.
3. `Mod+W` → the two collapse to a tabbed stack (one visible, full height).
4. `Mod+↑` / `Mod+↓` → switch tabs.
5. `Mod+W` → back to split.

If `Mod+W` looks like it does nothing, the column almost certainly has only one window
(nothing to tab), or the tab indicator is too subtle to notice (next section).

## Experiment 1: make the tab indicator obvious

By default the tab indicator is a faint segmented strip on the column's left edge, easy to
miss. Add a `layout {}` block at the top level of `config.kdl` (a sibling of `binds {}`,
not inside it) to make tabbed columns unmistakable. Sample to start from:

```kdl
layout {
    // Tab indicator for tabbed columns (Mod+W). Tune until the tabbed state is obvious.
    tab-indicator {
        // place-within-column   // draw inside the column instead of just outside it
        // hide-when-single-tab  // only show when a column actually has multiple tabs
        position "top"           // "left" | "right" | "top" | "bottom"
        width 4                  // thickness of the strip
        gap 5                    // gap between the strip and the window
        gaps-between-tabs 2
        corner-radius 4
        active-color "#e0a060"   // focused tab (warm tone to match the wallpaper)
        inactive-color "#5c5043"
    }
}
```

Validate, save, then `Mod+W` a multi-window column and watch the strip. Adjust `position`,
`width`, and the colors to taste. Option names can shift between niri releases, so lean on
`niri validate` and the niri wiki (below) if a key is rejected. This machine runs niri
26.04.

## Experiment 2: other layout knobs worth trying

All of these go in the same top-level `layout {}` block. Each is independent, so add one at
a time and hot-reload to feel the difference:

```kdl
layout {
    gaps 12                       // space between windows and screen edges
    center-focused-column "never" // "never" | "always" | "on-overflow"

    // Preset widths that Mod+R cycles through.
    preset-column-widths {
        proportion 0.33333
        proportion 0.5
        proportion 0.66667
    }
    default-column-width { proportion 0.5; }

    focus-ring {
        width 2
        active-color "#e0a060"
        inactive-color "#3a3a3a"
    }

    // border is an alternative to focus-ring (drawn on every window, not just the focused
    // one). Enable one or the other, not both, unless you want both.
    border {
        off
    }

    // struts carve out space at screen edges (for a bar that should not overlap windows).
    // Noctalia's bar usually manages its own exclusive zone, so leave these at 0 unless
    // windows end up under the bar.
    struts {
        left 0
        right 0
        top 0
        bottom 0
    }
}
```

## When you settle on something

Move the chosen `layout {}` block into `config.kdl` for real, `niri validate`, commit, and
push. If a setting turns out to be host-specific later (a second machine wants different
gaps or widths), that is a signal to lift it into a `my.desktop.*` option rather than
hard-coding it in the shared `config.kdl`; see the options pattern the README describes.

## References

- niri wiki, Configuration: Layout and Tab indicator sections (the authoritative option
  list for this version): <https://github.com/YaLTeR/niri/wiki>
- `niri validate -c <file>` to check any edit before relying on it.
- This repo: `modules/features/desktop/niri/config.kdl` (binds + compositor config) and
  `modules/features/desktop/niri/niri-session.nix` (the session services).
