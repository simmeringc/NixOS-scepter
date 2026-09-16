---
name: dolphin-save
description: Capture the live Dolphin file-manager configuration back into the nixos repo so it survives a reinstall - Places sidebar, dolphinrc, Baloo. Use when the user has changed something in Dolphin's GUI and wants it saved, made declarative, or "made Nixy". Trigger phrases: 'save dolphin', 'save my dolphin config', 'I changed the sidebar', 'make my dolphin settings permanent', '/dolphin-save'.
user-invocable: true
---

# Save Dolphin's configuration into NixOS

Dolphin's settings are split across files with different ownership. Capturing "the Dolphin
config" means knowing which file the change landed in, because two of them are read-only and
one of them is where almost every change actually goes.

Everything lives in `~/nixos/modules/features/storage/file-manager/dolphin/`:
`dolphin.nix` (the module) beside `user-places.xbel` (its data file).

## The surfaces

| Live file | Declared as | Dolphin can write it? | Capture? |
|---|---|---|---|
| `~/.local/share/user-places.xbel` | `dolphin/user-places.xbel` | yes | **yes, this is the usual one** |
| `~/.local/state/dolphinstaterc` | `dolphin/dolphinstaterc` | yes | **yes, when the panel set changes** (Folders, Information, Terminal; also window geometry) |
| `~/.local/share/dolphin/view_properties/global/.directory` | `dolphin/view-properties.directory` | yes | **yes, when the default view changes** (view mode, previews) |
| `~/.config/dolphinrc` | `xdg.configFile."dolphinrc"` | **no**, store symlink | only via the unpin loop below |
| `~/.config/baloofilerc` | `xdg.configFile."baloofilerc"` | **no**, store symlink | no, hand-authored policy |
| `~/.config/kdeglobals` | `modules/features/desktop/qt.nix` | **no**, store symlink | not this skill's file |
| `~/.local/share/dolphin/view_properties/**` | nothing | yes | **no**, deliberately mutable |

Per-folder view state (view mode, sort order, hidden files) is `view_properties` and is meant
to drift. Never capture it.

## Step 1 - find what actually changed

Check mtimes first rather than assuming which file moved:

```bash
ls -la --time-style=full-iso ~/.local/share/user-places.xbel ~/.config/dolphinrc \
       ~/.local/state/dolphinstaterc ~/.local/share/dolphin/view_properties/global/.directory
find ~/.local/share/dolphin/view_properties -newermt "-1 day"
```

Then diff the sidebar against what the repo declares:

```bash
diff ~/nixos/modules/features/storage/file-manager/dolphin/user-places.xbel \
     ~/.local/share/user-places.xbel && echo "IDENTICAL - nothing to save"
```

If that says `IDENTICAL` and no other file moved, there is nothing to do. Say so and stop.

## Step 2 - recapture the sidebar

```bash
cp ~/.local/share/user-places.xbel \
   ~/nixos/modules/features/storage/file-manager/dolphin/user-places.xbel
chmod 0644 ~/nixos/modules/features/storage/file-manager/dolphin/user-places.xbel
```

That is the whole capture. The module references the file by relative path
(`placesSeed = ./user-places.xbel`), so nothing in `dolphin.nix` needs touching.

The panel set and the default view are captured the same way, into the two seeds beside it.
Quit every Dolphin window first: the state file is written on exit.

```bash
cp ~/.local/state/dolphinstaterc ~/nixos/modules/features/storage/file-manager/dolphin/dolphinstaterc
cp ~/.local/share/dolphin/view_properties/global/.directory \
   ~/nixos/modules/features/storage/file-manager/dolphin/view-properties.directory
```

Keep only the `[State]` group in `dolphinstaterc`; the `N screens:` size keys are this
monitor's and add nothing to a seed.

Seeding only runs when the live file is **absent**, so this never fights the GUI and never
needs Dolphin closed - `user-places.xbel` is written the moment a place is added. The repo
copy is the reinstall source, not the runtime source.

Review the diff before committing rather than copying blind. The file carries this host's
block-device UUIDs in its `<separator>` entries; those are expected and inert elsewhere, but
a sidebar entry pointing at a path that only exists on one machine is worth a question.

## Step 3 - only if the change was a dolphinrc setting

Menubar, Places icon size, the per-mode icon sizes, anything else Dolphin's Settings dialog
writes to `dolphinrc`. Panel visibility and window geometry are NOT here; they are
`dolphinstaterc`, step 2. `dolphinrc` is a read-only store symlink, so **Dolphin has already
silently discarded the change** and it has to be redone:

1. `pkill dolphin` - every instance. KConfig tests writability once at process start and
   caches the answer, so unpinning under a running Dolphin does nothing and the diff in step 4
   comes back empty. Nothing is lost to the kill, because the config it would have saved was
   already unwritable. This is the step that gets skipped.
2. Unpin, keeping the store copy as the baseline to diff against:
   ```bash
   STORE=$(readlink ~/.config/dolphinrc); cp "$STORE" /tmp/dolphinrc.baseline
   rm ~/.config/dolphinrc && cp "$STORE" ~/.config/dolphinrc && chmod u+w ~/.config/dolphinrc
   ```
3. Launch Dolphin, redo the setting, quit **every** window. State is written on exit, not on
   change, and the last process to exit wins.
4. `diff /tmp/dolphinrc.baseline ~/.config/dolphinrc` - copy the new keys into the
   `xdg.configFile."dolphinrc".text` heredoc in `dolphin.nix`.
5. `rm ~/.config/dolphinrc` before rebuilding. `backupFileExtension = "backup"` is set
   (`modules/hosts/mkHost.nix`), so leaving it only strands a `dolphinrc.backup`, but the
   rebuild is cleaner without it.

Skip this whole step unless the change lives in `dolphinrc`. Sidebar *entries* do not.

## Step 4 - build, verify, commit

```bash
sudo nixos-rebuild switch --flake ~/nixos#nixos-scepter
```

Then verify, because a passing build proves nothing about this change - the seed is inert on a
machine where the file already exists:

```bash
diff ~/nixos/modules/features/storage/file-manager/dolphin/user-places.xbel \
     ~/.local/share/user-places.xbel && echo "repo matches live"
ls -la ~/.local/share/user-places.xbel    # must stay -rw-, never lrwx
```

A symlink there means the seed got pinned by mistake and the GUI can no longer edit the
sidebar. Fix that before committing.

Then commit. Stage the exact paths, never `git add -A` - parallel sessions share this index -
and follow the commit rules in `~/.claude/CLAUDE.md`: Conventional Commits, no trailers of any
kind naming an agent, model, or session.

```bash
git -C ~/nixos add modules/features/storage/file-manager/dolphin/user-places.xbel
git -C ~/nixos diff --cached --stat     # must show only what you touched
git -C ~/nixos commit -m "feat(dolphin): recapture the places sidebar"
git -C ~/nixos push
```

Use `feat(dolphin):` when sidebar entries changed, `fix(dolphin):` when correcting a capture
that was wrong.
