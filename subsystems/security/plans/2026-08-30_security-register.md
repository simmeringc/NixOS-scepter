# 2026-08-30_security-register.md: everything outside app containment, to consider one by one

_Living register, first written 2026-08-30. **This is the home for security work that is
NOT app confinement.** Containment has its own directory (`../containment/`) with a
roster, a playbook, and a coverage plan; anything that would be true even if every app
were already boxed belongs here instead. Moved 2026-09-03 from a top-level
`additional-security/` subsystem into `security/plans/`, beside the endpoint, update and
ingest plans it grew out of: it is a plan among plans, not a second security subsystem._

_The occasion: a fair criticism. The security programme was planned around the threats we
had already thought of — files, clipboard, screen — rather than around a systematic sweep of
what a hardened system can control. That is how an entire dimension (the kernel-call
surface) went unmentioned for a week. This register exists so the next blind spot is a
row somebody has to write "rejected, because…" against, rather than something nobody
raised._

**Every item carries a state.** `LIVE` (measured working), `NOMINAL` (claims to be on but
is not enforcing), `GAP` (absent and wanted), `REJECTED` (considered and declined, with
the reason), `OPEN` (undecided). Nothing sits unstated.

---

## A · Kernel self-protection

Measured 2026-08-30 against a standard hardening recommendation. **Six of six settled.**

| # | Item | State | Notes |
|---|---|---|---|
| A1 | `kernel.unprivileged_bpf_disabled = 1` | **LIVE** | verified `1` |
| A2 | `net.core.bpf_jit_harden = 2` | **LIVE** | verified `2` with root; readable only as root, which is why an earlier user-level read looked like it was missing |
| A3 | `kernel.kptr_restrict = 2` | **LIVE** | strictest setting |
| A4 | `kernel.dmesg_restrict = 1` | **LIVE** | kernel log not readable by unprivileged processes |
| A5 | `kernel.yama.ptrace_scope = 1` | **LIVE** | a process may read only its own children |
| A6 | Disable unprivileged user namespaces | **REJECTED — would break containment** | This is the headline finding of the exercise. The recommendation's first line disables the mechanism bubblewrap uses to build **every box**, and that Chromium uses for its **own internal sandbox**. Following it would delete our confinement and every Electron app's protection at once. Also note the specific knob quoted (`kernel.unprivileged_userns_clone`) is a Debian/Ubuntu patch and does not exist on mainline kernels like ours. |

**A7 — Kernel module blacklisting. OPEN.** Blacklisting unused filesystem and network
modules shrinks the kernel's reachable attack surface (a malicious USB filesystem image
cannot exploit a driver that is not loadable). Partially covered by Phase 1 hardening;
never audited as a list. Worth a pass at the end.

**A8 — Rolling release vs stable-tree backporting. REJECTED, deliberately.** Generic advice
recommends a distro with long-term backported fixes. We run rolling NixOS with a review
gate instead: fixes arrive faster, every change is reviewable, and every state is
bootable-rollback. That trade was made knowingly and is not revisited by this register.

---

## B · Boot integrity and hardware root of trust

**The full plan for this section lives in `2026-08-30_verified-boot-plan.md`** beside this
file: the measured state, the four-part dependency chain, the ordering argument, the
procedure with its risk points, and the open decision about where the signing key lives.
The entries below are the summary.

> **Amended 2026-09-04: B1, B2 (sealing) and B3 are LIVE.** The chain landed on
> 2026-09-03 in the plan's order: encrypted root (the reinstall), lanzaboote signing every
> generation, our keys enrolled with Microsoft's kept, Secure Boot on, the root's TPM slot
> sealed to PCR 7 afterwards. The unsigned USB stick was refused at the boot menu, so on
> BIOS 2.A07 the FQ0001 warning below did not translate into non-enforcement; the warning
> is still printed. The open decision on the signing key's location closed on option A
> (the encrypted root). B0, the BIOS password, was set on 2026-09-04 (the administrator
> password, in Bitwarden); Windows verified booting under our keys the same day. The record:
> `subsystems/security/boot/2026-09-04_secure-boot-chain.md`. The text below is the
> 2026-08-30 state, kept as the diagnosis it was.

**B1 — Secure Boot: NOMINAL, and the cause is now known: firmware quirk FQ0001.**

Diagnosed 2026-08-30 with root. `sbctl` names it outright:

> `Firmware: ‼ Your firmware has known quirks`
> `FQ0001: Defaults to executing on Secure Boot policy violation (CRITICAL)`

This is an **MSI motherboard defect**, documented in sbctl's firmware-quirk registry,
affecting a wide range of AMD (A320–X570) and Intel (H310–Z690) boards from firmware
released 2021–2022 onward. The board reports Secure Boot as enabled — the kernel agrees,
logging `Secure boot enabled` at boot — while **performing no verification at all**. It
executes any bootloader or option ROM, signed or not.

**Confirmed independently by accident, which is the best kind of evidence.** The operator
enabled Secure Boot in firmware so a game's anti-cheat would run under Windows, and NixOS
continued to boot normally. With an unsigned bootloader and working enforcement, it should
have refused. It did not. Two OSes booting where one should have been rejected is FQ0001
behaving exactly as documented.

**Not a breach — verified, not assumed.** Both installed copies of the bootloader
(`/boot/EFI/systemd/systemd-bootx64.efi` and the firmware-fallback
`/boot/EFI/BOOT/BOOTX64.EFI`, the classic hiding place) hash byte-identical to the systemd
build in the store. The ESP holds nothing unexpected: the store-named kernel and initrd,
systemd-boot's own fallback, a random seed, a marker file. Nothing else.

**The vulnerability this creates, scoped honestly.** Working Secure Boot stops code running
*before* the OS — a bootkit that survives reinstalls and can lie to everything above it,
including all our logging. Without enforcement that protection is absent. But exploiting it
needs either root already (an attacker who has beaten a box, the kernel, and everything
else) or physical access — and without a BIOS password, physical access defeats Secure Boot
anyway by switching it off. It does not touch the threats this programme actually works on.

**The nuance that sets the order of work: fixing the firmware alone gains nothing.** The
boot chain is unsigned, so a perfectly-behaving board would have nothing to verify. The
quirk blocks a protection we have not built yet. Therefore: **sign first, enforce last.**

**Dual-boot constraint, discovered while planning.** Windows lives on the second NVMe with
its own recovery partition and boots on Microsoft's key. Enrolling custom keys **must**
retain Microsoft's, or Windows stops booting *and* the NVIDIA option ROM may fail, leaving
no display. `sbctl enroll-keys --microsoft` is the supported path; getting this wrong is
the real risk in the whole procedure.

**The sequence, in this order for a reason:**
1. Rescue USB confirmed present; rollback generations confirmed in the boot menu.
2. Add lanzaboote, generate keys, rebuild — the boot chain becomes signed. Safe: nothing
   enforces yet, so a mistake changes nothing about booting.
3. `sbctl verify` every boot file before touching firmware.
4. BIOS: Setup Mode, then enroll our keys **with Microsoft's retained**.
5. BIOS: fix FQ0001 — Secure Boot Mode → Custom, Image Execution Policy → *Deny Execute*
   (or preset → Maximum Security).
6. Reboot; confirm both NixOS and Windows boot, then confirm enforcement is real.
7. Only then do measured boot and TPM sealing become meaningful — which is what makes the
   staged encrypted-root work trustworthy.

**Unverified, flagged rather than assumed:** `efibootmgr` is not installed, so the firmware's
boot-entry list was never read; and whether TPM measurement is affected by FQ0001 is not
addressed by the quirk's documentation. Measurements are expected to be independent of
enforcement, but that is an expectation, not a measurement.

**B2 — Measured boot / TPM attestation. SEALING LIVE (2026-09-03), attestation not.** The
root's LUKS key is sealed in the TPM against PCR 7 and released only under our Secure
Boot policy; the machine does not yet prove its boot to anyone else, and the predicted
per-generation policy (pcrlock) is the follow-up in the boot record.

**B3 — Verified boot (lanzaboote). LIVE (2026-09-03).** Every generation is a signed
stub over hash-checked kernel and initrd; `sbctl verify` clean; the firmware refuses the
unsigned stick. The 2026-08-30 sequencing notes below stand as written:

- **Root cannot disable Secure Boot from the OS** — the switch is firmware-side and needs
  physical BIOS access. Root can *break* the boot (loud, obvious) but can only persist
  invisibly if it can reach the signing key. **The key's location is therefore the entire
  question**, and it is left open in the plan.
- **An earlier assessment understated the USB-key option.** Keeping the key off the machine
  genuinely does defend against root-level malware, not just physical theft. It costs
  per-rebuild friction on a machine that rebuilds ~20 times on an active day, and its
  failure mode (an unsigned generation, discovered only at the next reboot) is worse than
  the friction. Leaning toward the encrypted root, revisit after encryption lands.
- **B0 — a BIOS password is the free prerequisite** and currently the largest gap: without
  one, anyone at the keyboard switches Secure Boot off and every layer above it is moot.
  Do it at the next reboot regardless of whether the rest ever happens.

**Does this layer matter?** Honest answer: it is the last mile, not the weak link. Every
threat actually worked on this year — a malicious plugin, a poisoned update, a compromised
chat app — operates *above* this layer. Its value is that it protects the thing that
enforces everything else: if the kernel is tampered with, every box is theatre. We have a
real compensating control Apple does not (the whole system is rebuildable from verified
hashes, and store verification detects tampering), but the difference is
**prevention versus detection**, and a sufficiently compromised kernel can defeat
detection.

---

## C · What macOS has that we do not

Recorded because the comparison keeps coming up, and because one item is genuinely
unmatchable.

| # | Item | Our position |
|---|---|---|
| C1 | **TCC — per-app consent prompts** for camera, mic, and protected folders, enforced whether the app cooperates or not | **GAP, unmatchable.** No Linux mechanism provides this outside Ubuntu's snap store. Our answer is deny-by-default plus the file picker: different, and for a boxed app arguably stricter. **Worth knowing:** TCC protects a *list of folders* (Desktop, Documents, Downloads, removable media) — **not** `~/.ssh`, `~/.aws`, or `~/.config`. On stock macOS, unsandboxed Obsidian reads your SSH key with no prompt. Our box denies it. For that specific threat we are ahead. |
| C2 | **Code signing + notarization** — every binary verified before execution | **DIFFERENT.** We have content-addressed hashes, a read-only verified store, and a review gate on every update. Stronger provenance, weaker runtime enforcement: nothing checks a signature at exec time. |
| C3 | **Hardware root of trust** — boot ROM in silicon, Secure Enclave | **GAP, narrowed.** See B1/B2. Ours is firmware-level and LIVE since 2026-09-03 (own keys enrolled, root sealed to the TPM); the silicon root of trust stays the Mac's. |
| C4 | **Sealed system volume** | **EQUIVALENT.** Read-only `/nix/store` plus store verification covers this in spirit, and covers *every* package rather than a protected list. |

---

## D · Detection and response

**D1 — Crown-jewel tripwires. GAP, high value.** An audit watch on the SSH key, the age
key, and the password database, so *any* process touching them fires — boxed or not. This
is the one gap boxing structurally cannot close: a box denies by absence, so there is no
denial to log. Covers unconfined processes too, which is most of the machine today.

**D2 — OpenSnitch graduation. OPEN.** It can block and prompt; it is deliberately only
watching, and its decisions currently live in a GUI that log-only never starts, so they are
discarded rather than recorded. Two separate jobs: get its decisions into the durable
stream (owed regardless), and eventually move it from watching to blocking (needs coverage
first, or the prompts are unanswerable).

**D3 — Continuous vulnerability inventory. GAP, cheap.** All **3,252** packages in the
trusted-base closure are enumerable exactly and checkable against public vulnerability
databases on a timer. This is the honest answer to "audit everything" for the ~90M lines we
will never read: not review, but *accountability* — always knowing exactly what is running
and whether any of it is known-bad. A service, not a project.

**D4 — Network logging. LIVE.** Three collectors, attribution to the owning process and
confined app, archived nightly to `~/nixos-logs` on the root SSD (the vault until
2026-09-03). Verified end to end 2026-08-30. Recorded here only so the register is
complete; it lives in `../logging/`.

---

## E · Data-at-rest and access

**E1 — SSH key to a hardware token. GAP, highest value in this section.** A stolen key file
becomes worthless: signing requires the physical device and a touch. **The only item in the
entire security programme that survives total compromise of the machine.** Costs one
purchase. Owed since the original plan (S2) and still not done.

**E2 — Vault access restriction. OPEN, assessed.** The proposal was to make the 4 TB vault
unreadable by programs, reachable only by deliberate browsing.

- The literal form **cannot be built**: the kernel cannot distinguish "the user" from "a
  program running as the user," and file browsing *is* a program.
- **Boxed apps already cannot see it** — so the real mechanism is the boxing roster, and it
  improves with every app confined. Today's gap is the ~71 unboxed apps, not the mount.
- **The workable increment:** the drive is already `noauto` + automount. Adding an
  **idle-unmount timeout** (~10–15 min) means it is genuinely absent most of the day, and an
  unmounted filesystem is unreadable by everything. The nightly archiver and restic still
  mount it for the seconds they need. _Amended 2026-09-04: this increment already holds in
  stronger form. `my.services.mediaVault.automount = false` since 2026-09-02, so the vault
  is opened by hand and absent otherwise; the archiver targets the SSD and restic is off,
  so nothing mounts it on its own._
- **Rejected alternatives:** a separate owning user (real isolation, but breaks browsing,
  media, and the archiver — the Kicksecure pattern whose friction guarantees abandonment);
  root-only + sudo (you cannot browse it either, and it trains password-reflex habits).
- **Caveat:** SMR drive — set the timeout generously and watch for anything waking it
  unprompted.

**E3 — Clipboard retention. GAP, small.** History expires on a clock, secret-flagged copies
never stored, file mode tightened. The unfinished remainder of the original S0. Independent
of everything else.

**E4 — Per-app secret compartments. GAP, blocked upstream.** The Secret Service keyring has
no per-app compartments: any app holding that grant reads *every* stored secret. Until apps
cooperate with a compartmented alternative, the mitigation is social — keep the grant list
short enough to recite. Today: Discord only.

**E5 — Tailscale SSH is the only remote door. LIVE, assessed 2026-09-03.** `sshd` is off;
`tailscaled` serves SSH and, under the personal tailnet's default ACL, grants root with no key
and no password to any signed node. Nothing on this box gates it. The controls are all
upstream of the machine: tailnet lock (on; an account compromise cannot add a node), the
ACL, and the Mac's own security. Two things keep it honest and both are owed: this node's key
expiry is not yet disabled after the reinstall, and the lock's disablement secret has never
been confirmed saved. Record: `subsystems/network/2026-09-03_tailnet-and-tailcat.md`. Do not
add tailcat to this machine as a second door; the same record says why.

---

## F · Service hardening (the trusted base)

**F1 — The sweep. GAP, biggest single win outside containment.** Measured 2026-08-30:
**31 of 60 services rate UNSAFE**, 3 EXPOSED, only 35% at an acceptable level. Worst:
`greetd` 9.8 (parses your password before anything else exists), then a wall at 9.6
including `tailscaled`, `nix-daemon`, `udisks2`, `cups` — and, pointedly, our own
`opensnitchd`, `osqueryd`, and `auditd`. **The watchers are among the least confined
processes on the machine.**

This is where the trusted base gets its treatment. The portals, the compositor, the
terminal, and the security tooling can never be boxed — a box cannot contain the thing
providing it — so they are protected by being pinned, reviewed, hardened, audited, and
watched instead. Hardening is the "hardened" half and it is entirely undone.

Method: SHH (in nixpkgs) profiles a running service and generates fitting options; review
its output rather than trusting it. **Ours first.** Delete before hardening — seven libvirt
units at 9.6 is an argument for disabling unused virtualization, not for hardening seven
daemons. Acceptance: no repo-declared unit above 5.0, before/after counts recorded.

Our own collectors set the target shape: `network-log` already scores **4.7 (OK)** because
it was written with hardening from the start.

---

## G · How to use this register

1. **Nothing here is scheduled.** Containment coverage and the service sweep (F1) come
   first; this is the queue behind them.
2. **Every item gets a decision, not silence.** Moving an item to `REJECTED` with a written
   reason is a complete outcome, and preferable to leaving it `OPEN` indefinitely.
3. **Re-run the measurements before acting on any row.** Several states here were wrong
   when first assumed and only became right when measured — A2 read as missing until
   checked as root, and B1 still reads as "enabled" while measuring nothing.
4. **When a new dimension is discovered, add a section rather than a footnote.** The reason
   this document exists is that a whole dimension had no place to live.
