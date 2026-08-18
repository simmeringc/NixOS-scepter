---
name: dolphin-save
description: Capture the live Dolphin file-manager configuration back into the nixos repo so it survives a reinstall - Places sidebar, dolphinrc, Baloo. Use when the user has changed something in Dolphin's GUI and wants it saved, made declarative, or "made Nixy". Trigger phrases: 'save dolphin', 'save my dolphin config', 'I changed the sidebar', 'make my dolphin settings permanent', '/dolphin-save'.
user-invocable: true
---

# Save Dolphin's configuration into NixOS

Dolphin's settings are split across files with different ownership. Capturing "the Dolphin
config" means knowing which file the change landed in, because two of them are read-only and
one of them is where almost every change actually goes.

Everything declared lives in one module: `~/nixos/modules/features/storage/file-manager/dolphin.nix`.

## The surfaces

| File | Owner | Writable by Dolphin? | Capture? |
|---|---|---|---|
| `~/.local/share/user-places.xbel` | `placesSeed` in dolphin.nix | yes | **yes, this is the usual one** |
| `~/.config/dolphinrc` | `xdg.configFile."dolphinrc"` | **no**, store symlink | only via the unpin loop below |
| `~/.config/baloofilerc` | `xdg.configFile."baloofilerc"` | **no**, store symlink | no, hand-authored policy |
| `~/.config/kdeglobals` | `modules/features/desktop/qt.nix` | **no**, store symlink | not this skill's file |
| `~/.local/share/dolphin/view_properties/**` | nobody | yes | **no**, deliberately mutable |

Per-folder view state (view mode, sort order, hidden files) is `view_properties` and is meant
to drift. Never capture it.

## Step 1 - find what actually changed

Check mtimes before assuming which file moved:

```bash
ls -la --time-style=full-iso ~/.local/share/user-places.xbel ~/.config/dolphinrc
find ~/.local/share/dolphin/view_properties -newermt "-1 day"
```

Then diff the Places sidebar against what the repo declares:

```bash
python3 - <<'EOF'
import pathlib, difflib
nix = pathlib.Path.home()/"nixos/modules/features/storage/file-manager/dolphin.nix"
live = (pathlib.Path.home()/".local/share/user-places.xbel").read_text().rstrip("\n")
src = nix.read_text()
start = src.index('placesSeed = pkgs.writeText "user-places.xbel" \'\'') + len('placesSeed = pkgs.writeText "user-places.xbel" \'\'')
end = src.index("\n      '';", start)
declared = "\n".join(l[8:] for l in src[start:end].split("\n")[1:])
print("IDENTICAL" if declared == live else "\n".join(
    difflib.unified_diff(declared.split("\n"), live.split("\n"), "repo", "live", lineterm="")))
EOF
```

If it prints `IDENTICAL` and no other file moved, there is nothing to save. Say so and stop.

## Step 2 - recapture the Places seed

The generator is idempotent. It reads the live file and rewrites the `placesSeed` string:

```bash
python3 - <<'EOF'
import pathlib
nix = pathlib.Path.home()/"nixos/modules/features/storage/file-manager/dolphin.nix"
xml = (pathlib.Path.home()/".local/share/user-places.xbel").read_text().rstrip("\n")
assert "${" not in xml and "''" not in xml, "xbel needs Nix escaping - handle by hand"
body = "\n".join(("        "+l) if l.strip() else "" for l in xml.split("\n"))
src = nix.read_text()
head = 'placesSeed = pkgs.writeText "user-places.xbel" \'\''
start = src.index(head) + len(head)
end = src.index("\n      '';", start)
nix.write_text(src[:start] + "\n" + body + src[end:])
print("recaptured", len(xml.split("\n")), "lines")
EOF
nix-instantiate --parse ~/nixos/modules/features/storage/file-manager/dolphin.nix >/dev/null && echo "PARSE OK"
```

The assert is not decoration: Nix indented strings treat `''` and `${` as escapes, and KDE will
happily put either into a bookmark title. If it fires, escape by hand (`'''` and `''${`).

Seeding only runs when the live file is **absent**, so this never fights the GUI and never needs
Dolphin closed. The repo copy is the reinstall source, not the runtime source.

## Step 3 - only if the change was a dolphinrc setting

Panel visibility, toolbar layout, menubar, window state. `dolphinrc` is a read-only store
symlink, so **Dolphin has already silently discarded the change** and it must be redone:

1. `pkill dolphin` - all instances. KConfig tests writability once at process start and caches
   the answer, so unpinning under a running Dolphin does nothing. This is the step that gets
   skipped and it makes the whole loop return an empty diff.
2. Unpin, keeping the store copy as the baseline to diff against:
   ```bash
   STORE=$(readlink ~/.config/dolphinrc); cp "$STORE" /tmp/dolphinrc.baseline
   rm ~/.config/dolphinrc && cp "$STORE" ~/.config/dolphinrc && chmod u+w ~/.config/dolphinrc
   ```
3. Launch Dolphin, redo the setting, quit **every** window. State is written on exit, not on
   change, and the last process to exit wins.
4. `diff /tmp/dolphinrc.baseline ~/.config/dolphinrc` - copy the new keys into the
   `xdg.configFile."dolphinrc".text` heredoc in dolphin.nix.
5. `rm ~/.config/dolphinrc` before rebuilding. `backupFileExtension = "backup"` is set
   (`modules/hosts/mkHost.nix`), so leaving it only produces a stray `dolphinrc.backup`, but the
   rebuild is cleaner without it.

Skip this whole step unless the user changed something that lives in `dolphinrc`. Sidebar
*entries* are not in it.

## Step 4 - build, verify, commit

```bash
sudo nixos-rebuild switch --flake ~/nixos#nixos
```

Verify the seed matches reality by re-running the Step 1 diff - it must print `IDENTICAL`.
Confirm the live sidebar file is still a plain writable file, not a symlink:

```bash
ls -la ~/.local/share/user-places.xbel   # must be -rw-, never lrwx
```

Then commit. Stage the exact paths, never `git add -A` (parallel sessions share this index),
and follow the repo's commit rules in `~/.claude/CLAUDE.md` - Conventional Commits, no trailers
of any kind:

```bash
git -C ~/nixos add modules/features/storage/file-manager/dolphin.nix
git -C ~/nixos diff --cached --stat     # must show only what you touched
git -C ~/nixos commit -m "feat(dolphin): recapture the places sidebar"
git -C ~/nixos push
```

Use `feat(dolphin):` when sidebar entries changed, `fix(dolphin):` when correcting a capture
that was wrong.
