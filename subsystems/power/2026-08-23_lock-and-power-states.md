# 2026-08-23_lock-and-power-states.md: what this machine does when you walk away

_Snapshot: 2026-08-23. Status: **the states are mapped and the lock is built; three of them
this host can never enter.** Idle locks the session after 15 minutes and mutes every audio
sink; nothing ever blanks the screen or suspends on its own, by policy; hibernation is
impossible on this kernel and its button is gone rather than dead. What is unverified or
undecided is listed under Open. Subject: `power/options.nix`, `power/idle.nix`,
`power/devices.nix`, `power/performance.nix`, `desktop/niri/noctalia-idle.nix`,
`desktop/niri/noctalia-lock-mute.nix`, `desktop/niri/noctalia-lock-clock/`,
`desktop/niri/noctalia-session-menu/`, `desktop/niri/config.kdl`, `hosts/nixos-scepter.nix`._

## What this subsystem owns

Every state between "you are using this machine" and "this machine is off", and every path
between them: idle, the lock screen, screen blanking, suspend, hibernation, logout, reboot
and shutdown. It owns the dials that decide when those happen (`my.power.*`), what runs at
the transitions, and what the machine refuses while it sits in one of them.

It does not own **starting** — `security/boot/` covers how the machine comes up (the signed
chain and the TPM2 unlock) and `typography/2026-08-18_boot-menu-readability.md` how the menu
that starts it is read. It does not own **coming back** — `recovery/` covers carrying a session
across a reboot, which is the other end of the same walk and a separate concern: this
subsystem is about leaving cleanly, that one is about arriving with your windows.

## The states, and which ones this host can reach

| State | Entered by | Reachable here |
| --- | --- | --- |
| Awake | default | yes |
| Locked | 15 min idle, `Mod+Shift+L`, or entering suspend | yes |
| Screen off (DPMS) | idle timer | **no** — timeout pinned to 0 by `preventIdle` |
| Suspend | session menu, launcher, power key | yes, by hand only |
| Hibernate | — | **no** — see Hibernation below |
| Logged out | `Mod+Shift+E` (niri `quit`) | yes, back to greetd/tuigreet |
| Reboot / shutdown | session menu, launcher, lock screen | yes |

## The dials

`my.power` is declared in one place (`power/options.nix`) and implemented per layer, so a
host flips policy without knowing which desktop is running. This host sets all three
(`hosts/nixos-scepter.nix`):

- **`performance.enable = true`** — power-profiles-daemon forced to `performance` on every
  boot (`power/performance.nix`), plus the device-level savers turned off
  (`power/devices.nix`, below).
- **`preventIdle.enable = true`** — nothing suspends or blanks from inactivity. Two layers:
  logind's `IdleAction = ignore` as the backstop (`power/idle.nix`) and the session's own
  idle timeouts zeroed (`desktop/niri/noctalia-idle.nix`). The sleep targets are
  deliberately **not** masked, so manual suspend still works.
- **`autoLock.minutes = 15`** — deliberately independent of `preventIdle`, because a
  workstation that must stay awake still wants its screen locked when nobody is at it.

Those land in Noctalia's idle block as `lockTimeout 900`, `screenOffTimeout 0`,
`suspendTimeout 0` (read back live from `settings.json`, 2026-08-23). The wall-clock lock
arrives 5 seconds after the timeout: a fade-to-black runs first and any input cancels it.

The idle monitors are Quickshell `IdleMonitor`s over `ext-idle-notify-v1`, and they respect
idle inhibitors — niri implements `zwp_idle_inhibit_manager_v1`, so a video player or a game
holding an inhibitor holds the lock off. That is the reason to lock through the compositor's
idle protocol rather than a timer of our own.

## The lock

Noctalia is the locker (`Modules/LockScreen/LockScreen.qml`), and it locks through
`ext-session-lock-v1`. That protocol is why the lock screen behaves differently from every
other surface on this desktop: **niri hides everything else while it is up**, layer-shell
surfaces included, so the bar, the OSD and notification popups are not merely covered, they
are not drawn. Notifications still arrive at the daemon and still land in history — see
`notifications/` for the funnel — they just have nowhere to appear until you unlock.

Three ways in, one way through:

- the idle timer above,
- `Mod+Shift+L` (`config.kdl`), which must send `lock` and not `toggle`: the IPC target has
  only `lock()`, and a wrong verb spawns fine, prints to a terminal nobody is reading, and
  exits 0, so the key is simply dead,
- `lockOnSuspend`, currently on, which locks before the machine goes down.

What runs at the transition is Noctalia's own lock/unlock hook pair
(`Services/Control/HooksService.qml`), which fires on the lock screen's active transition
whatever raised it. One pair of commands therefore covers all three entrances. The repo pins
`hooks.enabled` and both hook slots from `desktop/niri/noctalia-lock-mute.nix`; the other
hook slots stay app-managed and empty.

**Audio goes silent with the screen.** Nothing on the lock path touches PipeWire on its own,
so before 2026-08-23 music, video and game audio played on to a locked machine. The lock
hook now reads every audio sink out of `pw-dump` and mutes it with `wpctl`; the unlock hook
unmutes only the sinks that were audible when the lock came up, matched by `node.name`, so a
sink muted by hand stays muted. The record lives in `$XDG_RUNTIME_DIR` and the sync unit
replays it at shell start, so a shell that dies while locked does not leave the machine mute
with nothing left to say why. Mute rather than pause: pausing needs a per-player protocol,
and MPRIS reaches media apps but nothing reaches a game. A sink that appears **while** locked
is not muted — the hook fires once, this is not a policy the graph enforces.

The lock screen itself prints the same time string the bar does
(`desktop/niri/noctalia-lock-clock/`, which moves the clock onto the header card's date line
because the stock 90x90 slot cannot fit a 12-hour string with seconds), draws on every
monitor (`lockScreenMonitors` empty means all of them), and offers the session buttons behind
a 10-second countdown that a second press skips. Those buttons are
reachable **without** the password, which is standard for a lock screen and worth knowing:
the lock protects the session, not the power state.

## What a locked session refuses

Two coupled hazards, both hit on 2026-08-23:

1. **niri ignores every `niri msg action` while locked** — nothing may drive a locked
   session — but still serves queries, and the CLI exits 0 either way. Every
   compositor-driving tool on this box silently no-ops. Check
   `loginctl show-session <id> -p LockedHint --value` first when actions look dead, and
   verify actions by reading state back, never by return code.
2. **Noctalia is the locker, so restarting it while locked kills the lock.** niri then holds
   a dead lock: screen locked, no UI to type a password, until something re-locks (the
   journal says `locking session (replacing existing dead lock)`). Never
   `systemctl --user restart noctalia-shell` while `LockedHint=yes`.

## Suspend, hibernation, and going down

**Suspend is manual only here**, and only because `preventIdle` zeroes the idle path — the
capability is untouched. Nothing in this repo hooks `sleep.target` in either direction: no
pre-sleep work, no resume actions.

**Hibernation is impossible on this host**, for two independent reasons, either one fatal:
`nohibernate` on the kernel cmdline (set by `security.protectKernelImage` in
`security/hardening.nix`, because a hibernation image is a way to replace the running
kernel), and `randomEncryption` on the swap device (`base/swapfile.nix`), which gives swap a
fresh key every boot so an image written under one boot's key is unreadable by the next.
Stock Noctalia offered the button anyway; it ran its 10-second countdown and then did
nothing, with no error anywhere a user could see. `desktop/niri/noctalia-session-menu/`
removes the entry instead, and **derives** availability from the kernel cmdline rather than
pinning it off, so a host that grows the ability gets a live button back with no edit. A
greyed, struck-through button was built first and rejected in use: a full-size card in a row
of cards reads as pressable whatever colour it is.

**Logout** is `Mod+Shift+E`, niri's own `quit`, which drops back to greetd/tuigreet on VT1.

## Device power saving

The device half of `performance.enable` (`power/devices.nix`) turns off the savers that only
cost latency, as kernel params so they cover built-in and loadable modules alike and the whole
policy is auditable in `/proc/cmdline`: HDA `power_save=0`, USB autosuspend off, SATA link PM
at `max_performance`. This is not a preference — one of these corrupted real work. The ALC897
codec powers down after 10 idle seconds and its mic ADC returns full-scale rail garbage for
several seconds while waking, so short dictation takes that started against a cold codec
transcribed to `""` and pasted nothing.

NVMe APST and PCI runtime PM stay at kernel defaults **by decision**: APST wake is
microseconds and a cool idle is kind to NAND. Do not re-disable them.

## How to read the current state

```sh
loginctl show-session "$(loginctl list-sessions --no-legend | awk '{print $1}' | head -1)" \
  -p LockedHint -p IdleHint -p Active
jq '{idle: .idle, hooks: .hooks, lockOnSuspend: .general.lockOnSuspend}' \
  ~/.config/noctalia/settings.json
wpctl status                      # sink mute state, both sides of a lock cycle
grep -o 'nohibernate' /proc/cmdline   # empty means hibernation is back on the table
```

## Open

- **O1 — `lockOnSuspend` is app-managed.** It is on, and nothing in the repo declares it, so a
  UI toggle turns it off silently and permanently. Either pin it beside the idle block or
  accept that it is taste rather than policy.
- **O2 — the monitors never blank.** `preventIdle` zeroes screen-off along with suspend, so
  the lock screen sits lit indefinitely. Auto-lock already earned its own dial for exactly
  this reason; screen-off has the same argument and does not have one.
- **O3 — the audio mute has not been watched through a real lock cycle.** The script was
  exercised end to end against the live PipeWire graph with `wpctl` stubbed out on
  2026-08-23 (5 sinks muted, recorded by name, all unmuted on restore); the hook firing from
  an actual lock is still unobserved.
- **O4 — sinks that appear while locked stay audible** (O3's mechanism, stated as a known
  gap rather than a bug).
- **O5 — dictation against a lock screen is unexamined.** The voxtype PTT watcher reads
  evdev directly and does not know the session is locked. Whether a held PTT can type into
  the password field has not been tested; it should be, since the answer is either "harmless"
  or "typing into a field you cannot see".
- **O6 — nothing re-asserts state on resume.** No module hooks the sleep targets, so anything
  that needs re-applying after a suspend (display modes, the warm layer, a stream) is
  currently assumed to survive on its own. Unverified either way.
- **O7 — the dead-lock hazard has no guard.** Restarting the shell while locked still kills
  the locker; the only defence is knowing not to.
