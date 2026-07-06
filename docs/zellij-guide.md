# Zellij: A Guide for First-Time Multiplexer Users

## What a terminal multiplexer is, and why you'd want one

Normally, one terminal window runs one program. If you close the window, or your SSH connection drops, whatever was running dies with it. If you want three things side by side (an editor, a log tail, a shell) you open three windows and juggle them with your window manager.

A terminal multiplexer sits *inside* one terminal window and gives you:

- **Multiple panes** split within a single window (editor on the left, logs on the right).
- **Multiple tabs**, each with its own set of panes.
- **Sessions that outlive your terminal.** You can detach from a session (walk away, close the terminal, drop off SSH) and the programs keep running. Later you reattach and everything is exactly as you left it.

That last point is the real reason people use them. A long build, a training run, or a server started over SSH survives disconnection.

Zellij is one such multiplexer (tmux and GNU screen are the older, better-known ones). Zellij's distinguishing feature for a newcomer: **it shows you its keybindings in a bar at the bottom of the screen**, so you don't have to memorize anything to get started.

## Installing and starting

Install it however you install packages. On NixOS you'd add `zellij` to your packages or run `nix run nixpkgs#zellij` to try it. On other systems it's `cargo install zellij`, `brew install zellij`, or your distro's package manager.

Then just run:

```
zellij
```

You get a welcome screen the first time. Press Enter to start a session. Look at the **bottom bar**: it lists the modes you can switch into. That bar is your training wheels. Keep glancing at it.

To quit the whole session entirely, press `Ctrl q`.

## The one concept that makes Zellij click: modes

Zellij is **modal**, like the Vim editor. At any moment you are in one mode, and your keys mean different things depending on the mode.

You start in **Normal mode**, where typing goes to whatever program is running (your shell, an editor, etc.). To *do something to Zellij itself*, you switch into a mode, press a key, and usually drop back to Normal.

You enter each mode with `Ctrl` plus a letter:

| Press | Mode | What it's for |
|-------|------|---------------|
| `Ctrl p` | **Pane** | splitting, closing, moving between panes |
| `Ctrl t` | **Tab** | creating and switching tabs |
| `Ctrl n` | **Resize** | resizing the focused pane |
| `Ctrl s` | **Scroll / Search** | scrolling back through output, searching |
| `Ctrl o` | **Session** | detaching, the session manager |
| `Ctrl h` | **Move** | relocating a pane within the layout |
| `Ctrl g` | **Locked** | see the gotcha below |
| `Ctrl q` | **Quit** | ends the session |

The pattern is always: press `Ctrl <letter>` to enter the mode, then the bottom bar shows you what single keys now do. After the action, you often return to Normal automatically. If you get stuck in a mode, press `Enter` or `Esc` to get back to Normal.

## Panes: splitting one window into several

Enter Pane mode with `Ctrl p`, then:

- `n` — new pane
- `r` — split to the **right**
- `d` — split **down**
- `x` — close the focused pane
- `f` — toggle **fullscreen** for the focused pane (zoom in on one, then toggle back)
- arrow keys or `h` `j` `k` `l` — move focus between panes
- `w` — toggle **floating** panes (a pane that hovers over the others)
- `c` — rename the pane

There are also shortcuts you can use straight from Normal mode without entering Pane mode first:

- `Alt n` — new pane
- `Alt h` / `Alt j` / `Alt k` / `Alt l` (or `Alt` + arrows) — move focus between panes
- `Alt +` / `Alt -` — grow / shrink the focused pane
- `Alt f` — toggle floating panes

These `Alt` shortcuts are what you'll use most once you're comfortable.

## Tabs: separate workspaces

Each tab holds its own layout of panes. Enter Tab mode with `Ctrl t`, then:

- `n` — new tab
- `x` — close tab
- `r` — rename tab
- `1`–`9` — jump straight to that tab number
- arrows or `h` / `l` — previous / next tab
- `Tab` — toggle back to the last tab you were on
- `s` — **sync**: type once and it goes to every pane in the tab (handy for running the same command on several servers)

## Scrolling back through output

In a normal terminal you scroll with your mouse wheel. That still works in Zellij. For keyboard scrolling and search, enter Scroll mode with `Ctrl s`:

- arrows or `j` / `k` — scroll line by line
- `Ctrl f` / `Ctrl b` — page down / up
- `d` / `u` — half page down / up
- `s` — start a **search** (type a term, `n` / `N` to jump between matches)
- `e` — dump the scrollback into your `$EDITOR` (great for copying a big chunk of output)

Press `Enter` or `Esc` to leave Scroll mode.

## The feature that matters most: detach and reattach

This is why you're here. From **Session mode** (`Ctrl o`), press `d` to **detach**. Your terminal returns to a plain prompt, but everything you had running is still alive in the background.

Reattach later with:

```
zellij attach          # reattach to the session (prompts if there are several)
zellij ls              # list running sessions
zellij attach my-work  # reattach to a specific named session
```

Because of this, the habit worth forming is to **name your sessions**:

```
zellij -s my-work                 # start a session named "my-work"
zellij attach -c my-work          # attach to "my-work", creating it if it doesn't exist
```

Over SSH this is the whole point: start `zellij -s deploy`, kick off a long job, detach or just lose your connection, reconnect tomorrow, `zellij attach deploy`, and the job's output is right there.

The `Ctrl o` session mode also has `w`, which opens a **session manager**: a visual list of your sessions to switch between or resurrect.

## The one gotcha to know early: Locked mode

Because Zellij grabs keys like `Ctrl p` and `Ctrl s`, it can collide with programs that use those same keys (many shells and editors bind `Ctrl s`, `Ctrl p`, etc.). When that happens, press `Ctrl g` to enter **Locked mode**. In Locked mode, Zellij passes *all* keys through to the running program and ignores its own shortcuts (except `Ctrl g` to unlock again). Press `Ctrl g` a second time to return to normal behavior.

If a key combination isn't reaching the program you're running, Locked mode is almost always the answer.

## Mouse support

Zellij has mouse support on by default. You can click a pane to focus it, drag pane borders to resize, click tabs to switch, and scroll with the wheel. Selecting text with the mouse copies it to your clipboard on release. This is a gentle on-ramp while your fingers learn the keys.

## Layouts: starting up pre-arranged

Once you know the shape of a workspace you use often (say, editor pane on top, two shells below), you don't want to rebuild it by hand each time. Zellij layouts describe an arrangement in a file, and you launch it with:

```
zellij --layout my-dev
```

Layouts live in `~/.config/zellij/layouts/` as `.kdl` files. A small example, `~/.config/zellij/layouts/my-dev.kdl`:

```kdl
layout {
    tab name="edit" {
        pane
    }
    tab name="run" {
        pane split_direction="vertical" {
            pane
            pane
        }
    }
}
```

That opens with two tabs: "edit" has one pane, "run" has two side by side. You can also specify a `command` for a pane so it starts a program automatically.

## Configuration

Global settings live in `~/.config/zellij/config.kdl` (KDL is the config format, the same one your niri config uses). Generate a fully-commented default to edit from:

```
zellij setup --dump-config > ~/.config/zellij/config.kdl
```

Common things people change:

- Rebinding or simplifying keys if the mode system isn't to their taste.
- `default_shell`, `default_layout`, theme, and whether pane frames are drawn.
- `copy_command` to integrate with a system clipboard tool (e.g. `wl-copy` on Wayland, which is relevant on your niri setup).

Since you're on NixOS with Home Manager, note that `programs.zellij` exists as a Home Manager module. It manages this config declaratively, so you'd set these options in your nix config rather than editing the KDL file by hand.

## A practical first-30-minutes path

1. Run `zellij`, press Enter past the welcome screen.
2. Split your screen: `Ctrl p` then `r`. You now have two panes.
3. Move between them: `Alt` + arrow keys.
4. Make one fullscreen and back: `Ctrl p` then `f`, then `f` again.
5. Open a second tab: `Ctrl t` then `n`. Switch with `Ctrl t` then `1` / `2`.
6. Scroll back through some output: `Ctrl s`, arrows, then `Esc`.
7. Detach: `Ctrl o` then `d`. You're back at a plain prompt.
8. Reattach: `zellij attach`. Everything's still there.

Once those eight steps feel natural, you know enough to live in it.

## Cheat sheet

```
Ctrl q            quit the whole session
Ctrl g            lock / unlock (pass keys through to the program)

Ctrl p  then...   r split right · d split down · x close · f fullscreen
                  w floating panes · h/j/k/l move focus
Ctrl t  then...   n new tab · x close · r rename · 1-9 jump · s sync input
Ctrl n  then...   arrows / h j k l resize
Ctrl s  then...   scroll; s search · e edit scrollback in $EDITOR
Ctrl o  then...   d detach · w session manager

Normal mode:      Alt n new pane · Alt+arrows move focus · Alt +/- resize
                  Alt f toggle floating

Shell commands:   zellij -s NAME          start named session
                  zellij ls               list sessions
                  zellij attach NAME      reattach
                  zellij attach -c NAME    attach or create
                  zellij --layout NAME    start from a saved layout
```

The single most important thing to remember: **watch the bottom bar.** It always tells you what your keys do right now. Everything above is just the bar written out in advance.
