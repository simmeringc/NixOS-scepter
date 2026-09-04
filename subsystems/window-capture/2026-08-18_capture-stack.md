# 2026-08-18_capture-stack.md: the capture ladder, and the GeForce-Experience question

_Snapshot: 2026-08-18. Status: **ladder SHIPPED (Hyper 1-6), window-pick overlay SHIPPED
and its compositor half confirmed live 2026-09-04, the overlay itself never verified on
screen; FPS overlay and replay buffer CONSIDERED, NOT BUILT.**
This subsystem started as "is there a GeForce Experience for Linux": the answer is that it
splits into a screenshot/recording half (built, this document) and an in-game FPS-overlay
half plus a ShadowPlay replay buffer (scoped, not built, see Considered below). Subject:
`desktop/niri/niri-screencapture.nix`, `desktop/niri/niri-ipc-geometry/`,
`desktop/niri/config.kdl`. Notifications follow the contract in
`subsystems/notifications/2026-08-18_notification-routing.md`._

## The ladder (Hyper = Caps = Mod+Ctrl+Alt+Shift)

| Bind | Script | Behavior |
|---|---|---|
| Hyper+1 | `shot-region-copy` | region (slurp) → clipboard |
| Hyper+2 | `shot-region-edit` | region → satty editor → save, no clipboard |
| Hyper+3 | `shot-ocr` | region → tesseract → text to clipboard |
| Hyper+4 | `shot-window-edit` | click a window → satty editor (+clipboard, see transport) |
| Hyper+5 | `shot-screen-edit` | focused output → satty editor → save, no clipboard |
| Hyper+6 | `screenrec-toggle` | gpu-screen-recorder start/stop → ~/Videos |

Order settled 2026-08-18 after two reshuffles: region shots lead, whole targets to the
editor, record last. satty's contract everywhere: **Enter saves, anything else discards**,
and both outcomes notify.

## Hard-won mechanics (each of these was a live failure first)

- **"Whole screen" means the FOCUSED OUTPUT, never bare `grim -`.** The layout parks
  DP-1/DP-2 at 20000+, so the full-layout canvas is ~22000x22500 and grim SEGFAULTS
  (exit 139, presented as Caps+4 doing nothing). `niri msg focused-output` names the
  output per press.
- **Window capture's transport is the clipboard.** `screenshot-window` cannot write to
  stdout; it writes the clipboard + niri's screenshot-path. The script hash-compares
  clipboard content before/after so a stale earlier image is never opened, then pipes
  into satty. Side effect: the raw window shot stays on the clipboard.
- **The pick fails gracefully.** 10 s `timeout` on the picker, synced to the
  notification countdown; niri drops pick mode when the requesting IPC connection dies.
  Timeout, Escape, and click each announce.
- **The hover-highlight overlay required patching niri.** Upstream fills
  `tile_pos_in_workspace_view` for floating windows only; `niri-ipc-geometry/` patches
  the scrolling layout to fill it for tiled ones (same semantics as floating: no
  animation offsets, physical-pixel rounding — the ingredients were all already in
  `scrolling.rs`). With geometry, Hyper+4 is a slurp `-r` overlay: screen dims, one box
  per window labelled with its id, hover highlights, `slurp -f '%l'` returns the id.
  Null geometry (stock niri, dropped patch) falls back to niri's bare-crosshair
  `pick-window` instead of breaking. **Geometry is served by the running compositor: the
  overlay goes live at the next niri session restart, not at switch.** Fourth niri
  patch, beside srgb-clamp, overview-ring, hide-spare-lane; rebase all on niri bumps.
- **The flake sees only git-tracked files.** The overlay module built a stock niri until
  the new directory was `git add`ed — caught by comparing niri store paths, not by any
  error.

## Considered, NOT built (the other half of GeForce Experience)

- **MangoHud 0.8.x — the FPS overlay.** Vulkan/OpenGL layer per process: FPS, frametime
  graph, CPU/GPU load/temps, VRAM. Works on any GL/Vulkan app (`mangohud mpv`,
  `mangohud godot` for Dragonstar frame-time work), toggled with Shift_R+F12, config in
  `~/.config/MangoHud/MangoHud.conf`. It can never be a desktop-wide HUD (per-process by
  design). Wiring when wanted: `pkgs.mangohud` is 64-bit only with no `mangohud32`
  passthru, so 32-bit Proton titles need `pkgs.pkgsi686Linux.mangohud` (verified to
  evaluate); both belong in `programs.steam.extraPackages` (`gaming/steam.nix`).
  GOverlay (config GUI) rejected: the config is ~20 lines and belongs in this repo.
- **gpu-screen-recorder replay buffer — the actual ShadowPlay.** Already installed (it
  is Hyper+6's engine, `-w portal` + NVENC). Replay mode is `-r <seconds>
  -replay-storage ram`, writing nothing until signaled: SIGUSR1 saves the whole buffer,
  SIGRTMIN+1/+2/+3 save the last 10/30/60 s. A resident replay service + a "save the
  last 60 s" bind is the missing piece. (The old note that gpu-screen-recorder "could
  not find a DRI device" was a different, non-portal capture path — the portal path
  records fine.)
- **kooha** is installed as the no-keybind GUI recorder, launched from Mod+Space.

## Open

- Verify the Hyper+4 overlay after the next session restart (boxes on DP-3, hover
  highlight, id round-trip, fallback never firing). _Amended 2026-09-04: many restarts
  since, including the 2026-09-03 reinstall, and no result was ever recorded. The
  compositor half is proven: `niri msg --json windows` reports `tile_pos_in_workspace_view`
  for a tiled window, so the patch is in the running niri. The on-screen behaviour is
  still unverified by hand._
- Decide MangoHud wiring (Steam-wide vs per-game) when the FPS overlay is actually
  wanted; the 32-bit note above is the only trap.
- Replay buffer: resident `gpu-screen-recorder -r` service + save-bind (natural fit:
  Hyper+7). RAM sizing unmeasured.
- Consider upstreaming the `tile_pos_in_workspace_view` patch; if upstream lands it, the
  fallback path and `niri-ipc-geometry/` both retire.
