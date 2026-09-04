# DRM master steal: prevention and recovery plan

Written after the 2026-08-20 outage in which both physical displays went blank for
roughly 80 minutes while the Moonlight stream stayed live. This is the plan for making
that class of failure survivable and, where possible, impossible. Tests are listed at
the end; each fix below states its own pass condition. Status 2026-09-04: Fix 1 is
declarative and passed its test, Fix 2 is pinned and its fd scan passes, Fix 3 was never
built (§6 results).

## 1. What happened

At 20:30:45 the logind session went briefly inactive (trigger unlogged; see §5).
logind suspended niri's DRM fds for the moment of inactivity, which left `card2` (the
RTX 5080, driving every physical display) with no DRM master. Sunshine — running since
17:06 for the screensharing work — had `/dev/dri/card2` open, and the kernel grants
implicit master to a card-node client when none exists. When logind reactivated the
session it could not hand master back to niri, and niri does not retry on its own.

Result: every atomic commit from niri returned `Permission denied` (~40k logged over
the evening), so DP-3 and the plug output were blank at the glass. Moonlight stayed
flawless throughout, because capture is the Wayland screencopy path — upstream of
scanout — which made the failure look impossible from inside the stream.

Compounding it: Moonlight was the only remote access. No sshd, no Tailscale SSH (the
state at the time; Tailscale SSH has been on since 2026-09-03, §2). Stopping Sunshine
mid-diagnosis severed the last way in.

Recovery, once derived: stop Sunshine (frees master), force a session
deactivate/reactivate cycle so logind re-grants master to niri, restart Sunshine.
The cycle was triggered with an unprivileged logind call, which worked from a local
shell outside the session scope:

```sh
busctl call org.freedesktop.login1 /org/freedesktop/login1/seat/seat0 \
  org.freedesktop.login1.Seat SwitchTo u 2
sleep 2
busctl call org.freedesktop.login1 /org/freedesktop/login1/seat/seat0 \
  org.freedesktop.login1.Seat SwitchTo u 1
```

Side effect to plan around: the output churn of the VT cycle migrated every DP-3
workspace onto DP-2, which by then was the TV. `wslayout` state plus
`move-workspace-to-monitor --reference` put it back, but a recovery procedure that
does not account for this recreates half the outage it fixes.

## 2. Fix 1 — out-of-band access: Tailscale SSH

The fix that turns any future variant of this into a two-minute SSH session instead of
an evening.

- **Runtime, now:** `sudo tailscale set --ssh`. This persists in tailscaled's state
  across reboots, so it protects the machine before any rebuild.
- **Declarative, for machine-rebuild parity:**
  `services.tailscale.extraSetFlags = [ "--ssh" ];` in the tailscale module. Not
  `extraUpFlags` — that option is only applied when `authKeyFile` is set, which this
  machine does not use, so it would be a silent no-op.
- **Never `tailscale up --ssh`:** bare `up` resets every flag not respecified.
- Enabling the server is not sufficient by itself: the tailnet ACL must carry an `ssh`
  rule. Personal tailnets ship a default one, but the pass condition is a real login,
  not the setting.

Residual risk, accepted: Tailscale SSH is itself a single point — if tailscaled or the
network stack dies, nothing gets in. A LAN sshd bound to the desk subnet would be the
second layer; deliberately not planned now.

## 3. Fix 2 — close the steal window: `capture = wlr`

Sunshine's KMS capture path cannot work on this machine (`capSysAdmin` deliberately
off, per the design doc), yet Sunshine still opens the card node — verified live: the
running process holds one `card2` fd alongside its render-node fds. That open is pure
liability: it does nothing useful here and it is the mechanism of the steal.

The hypothesis: pinning `capture = wlr` in `sunshine.conf` makes Sunshine enumerate
and capture entirely through Wayland, never touching a card node. **This is a
hypothesis, not a fix, until the fd scan passes:**

```sh
p=$(systemctl --user show sunshine -p MainPID --value)
ls -l /proc/$p/fd | grep -oE 'dri/(card|renderD)[0-9]+' | sort | uniq -c
```

Pass: render nodes only, zero `card*` entries, after a restart with the pin in place.
Fail: the card fd persists, the steal window stays open, and this fix needs a
different mechanism (revisit then; nothing obvious is on the shelf — user units
cannot use `DeviceAllow`).

Logistics: a Sunshine restart is already pending (the 22:06 `adapter_name` edit is
newer than the running process), so the pin rides in that one restart. The
device-manager's conf rewrite is filter-and-append on exactly two keys and preserves
everything else, and `capture` is a first-class Sunshine key, so the line survives
both the CLI and web-UI write paths. The conf and the surrounding rename are mid-edit
in a parallel session: coordinate before writing.

With this fix verified, a future session-inactive blip becomes harmless — master sits
free for the instant of inactivity and returns to niri on reactivation. That is why
the undiagnosed trigger (§5) does not block this plan.

## 4. Fix 3 — scripted recovery

The §1 procedure, wrapped so it cannot recreate the workspace scramble, as a
`device-manager` subcommand (`device-manager recover-master`) beside the streaming
commands it is kin to, per the CLI-first rule:

1. `wslayout session save`
2. `systemctl --user stop sunshine`
3. `busctl … SwitchTo u 2`, sleep 2, `busctl … SwitchTo u 1`
4. Verify: niri journal shows no new `Atomic Test failed` lines over a few seconds
5. `systemctl --user start sunshine`
6. `wslayout session restore --force`

Authorization caveat: the `busctl` call is proven only from a local shell. Over SSH
the polkit subject differs and may hit `auth_admin_keep`. The script should fall back
to `chvt 2; sleep 2; chvt 1` when running as root, and the fire drill below settles
which path an SSH session actually gets. No watchdog: with fixes 1–3 in place the
failure is preventable and recoverable, and a daemon that VT-switches on a heuristic
is a new way to lose a session.

## 5. What stays open

- The trigger of the 20:30:45 inactive blip is undiagnosed. Fix 2, if verified, makes
  it harmless; until then it is a known unknown, not a blocker.
- The tailscale module change and the recovery subcommand land in the repo alongside
  the in-flight DP-2/HDMI-A-2 rename work; rebuild timing is coordinated with that
  session, not driven by this plan.

## 6. Test plan and results

1. **SSH reachability:** after `tailscale set --ssh`, log in from the MacBook
   (`ssh simmeringc@nixos` over the tailnet). Pass: shell, no password prompt.
2. **Fd scan (fix 2 pass/fail):** restart Sunshine with `capture = wlr` pinned, run
   the §3 scan. Pass: zero card fds. Record the result in this doc either way.
3. **SSH fire drill (fix 3):** from an SSH session, run `device-manager
   recover-master` on a healthy desktop. Pass: VT blips, desktop returns, layout
   intact, Sunshine back, and the busctl-vs-chvt question answered. Do not induce a
   real master steal to test; the drill exercises the recovery path only.
4. **Stream sanity:** after the drill, one Moonlight session from the Mac connects and
   the prep/undo positioning still behaves.

**Results, 2026-09-04.**

1. **Passed** 2026-09-03: a login from the Mac over the tailnet
   (`subsystems/network/2026-09-03_tailnet-and-tailcat.md` §5). Fix 1 is declarative:
   `services.tailscale.extraSetFlags = [ "--ssh" "--operator=simmeringc" ]` in
   `network/tailscale.nix`.
2. **Passed.** `capture = wlr` is pinned (runbook §3a) and since 2026-09-03 seeded by
   `network/sunshine.nix` whenever the conf is absent or empty. The §3 scan on the running
   process today: `2 dri/renderD129`, zero `card*`. Fix 2 is verified.
3. **Not run.** `device-manager recover-master` was never written (no such verb in
   `device-manager/main.sh`), so Fix 3 is still the manual §1 procedure and the
   busctl-vs-chvt question is unanswered.
4. **Not run**; it depends on 3.
