# 2026-08-30_verified-boot-plan.md: signed boot, and what has to be true first

_Snapshot: 2026-08-30. Status: **LANDED 2026-09-03, in this document's order**, except
step 0 (the BIOS password, still unverified) and the Windows boot check of step 6. The
record of what was built and measured is `subsystems/security/boot/2026-09-04_secure-boot-chain.md`;
the procedure is Parts 6 and 7 of `subsystems/portability/2026-09-03_root-reinstall.md`.
The open decision below closed on option A. Everything under this line is the 2026-08-30
diagnosis and plan, kept as written. Original status: PLANNED, not started, and
deliberately not next; the diagnosis is complete and measured; the work is sequenced
behind disk encryption for a reason this document explains. Subject: making the boot chain
verifiable — lanzaboote, key enrollment, and the firmware fix — plus the three things that
must be true for any of it to mean anything._

_Companion to the B section of `2026-08-30_security-register.md`, which carries the
one-paragraph summary. This is the full reasoning, the ordering argument, and the
procedure._

## What was measured, 2026-08-30

Every line here came from the running machine with root, not from assumption:

| Fact | Value |
|---|---|
| Secure Boot | reports **enabled**, `SetupMode: 0`, kernel logs `Secure boot enabled` at boot |
| Firmware enforcement | **none** — `sbctl` reports quirk **FQ0001 (CRITICAL)** |
| Enrolled keys | vendor only: Microsoft + `MSI SHIP PK`. No custom keys. |
| Boot chain | **unsigned** — plain systemd-boot 261.1 |
| Boot chain integrity | **clean** — both installed loader copies hash byte-identical to the store build; ESP holds nothing unexpected |
| Root filesystem | **unencrypted** — plain ext4 on `nvme0n1p2` |
| Other OS | **Windows dual-boot** on the second NVMe, Microsoft-signed, with its own recovery partition |
| GPU | NVIDIA — option ROM is Microsoft-signed |
| TPM2 | present, **unused**; `Measured UKI: no`, `Measured OS: no` |
| BIOS password | **unverified** — assume absent until confirmed |

## The finding: FQ0001

The board reports Secure Boot as enabled while performing **no verification at all**. It is
a documented MSI defect affecting a wide range of AMD (A320–X570) and Intel (H310–Z690)
boards from 2021–2022 firmware onward.

It was confirmed independently and by accident, which is the strongest kind of evidence:
the operator enabled Secure Boot in firmware so a game's anti-cheat would run under Windows,
and NixOS — with an unsigned bootloader — continued to boot. With working enforcement it
would have been refused.

**The fix is in firmware, not in NixOS:** Secure Boot Mode → Custom, then Image Execution
Policy → *Deny Execute* (or preset → Maximum Security).

## What this is actually for, stated honestly

Verified boot stops code from running *before* the operating system. That matters because
everything else this machine does for security — every box, every log, every audit rule —
runs inside the OS, and anything loading beneath it can lie to all of it. A bootkit survives
reinstalls, survives rollbacks, and reports nothing wrong.

**What it defends against:**

- **Someone who takes the machine.** Repair shop, break-in, border stop. With encryption and
  signing both in place, they can neither read the data nor leave anything behind that runs
  at startup. This case is closed completely.
- **Persistence after a root compromise.** Not the compromise itself — the *residency*.
  Without verified boot, malware that gets root once installs itself below the OS and
  survives every cleanup. With it, cleaning up actually cleans up.

**What it does not defend against, and this is the crux of the ordering:**

Root-level malware on a running machine, **if it can reach the signing key**. And here the
distinction is sharper than it first appears:

- Root **cannot disable Secure Boot** from the OS. That switch is firmware-side; the
  variable is read-only to the system and changing enrolled keys requires an update signed
  by a held key. Turning it off needs physical BIOS access. This is the one control that
  sits below root.
- Root **can replace the bootloader** — but the firmware then rejects the unsigned
  replacement and the machine fails to boot. That is denial of service: loud, obvious, and
  the opposite of what a stealthy attacker wants.
- Root **can only persist invisibly if it can sign**, which means reaching the key.

**Therefore the key's location is the entire question**, and it is left open below.

## The dependency chain: four things, and today we have none

For a signed boot chain to mean anything:

1. **A BIOS password.** Without it, anyone at the keyboard switches Secure Boot off and
   every layer above is moot. Free, two minutes, and currently the largest gap.
2. **An encrypted root.** The signing key lives on the root filesystem. On an unencrypted
   disk, an attacker who takes the machine reads the key, signs their own bootloader, and
   passes verification perfectly — defeating the primary purpose. This also closes the
   larger problem the staged rollout already flags: the age key that unlocks the backup
   credentials sits in plaintext on that same drive.
3. **A signed boot chain** (lanzaboote).
4. **Firmware that enforces** (the FQ0001 fix).

**Doing 3 before 2 builds the lock and leaves the key under the mat.** This is why the plan
is sequenced as it is, and it matches the ordering the staged rollout already specified.

## Order of work, and why each step sits where it does

**Step 0 — BIOS password.** Free, immediate, independent of everything else. Do it at the
next reboot regardless of whether the rest ever happens.

**Step 1 — Encrypted root (LUKS).** Its own project, already staged
(`backlog/2026-08-19_staged-rollout.md` step 5). Protects the signing key at rest and the
backup credentials at the same time. Friction lands once per boot, which suits a machine
that boots rarely and rebuilds constantly.

**Step 2 — lanzaboote, keys generated, boot chain signed.** Safe and reversible: with
enforcement still broken, an unsigned or misconfigured result changes nothing about whether
the machine boots. **This is the window the firmware bug accidentally gives us** — get
signing right while mistakes are free.

**Step 3 — Verify before touching firmware.** `sbctl verify` every boot file. Confirm the
rescue USB exists and rollback generations are present in the boot menu.

**Step 4 — BIOS: enroll keys, keeping Microsoft's.** Enter Setup Mode, then
`sbctl enroll-keys --microsoft`. **This is the highest-risk step in the plan.** Windows boots
on Microsoft's key and the NVIDIA option ROM is Microsoft-signed: enrolling only our own keys
loses Windows *and* possibly the display.

**Step 5 — BIOS: fix FQ0001.** Enforcement becomes real. Must come after signing, or NixOS
stops booting.

**Step 6 — Verify both OSes boot**, then confirm enforcement actually enforces.

**Step 7 — Measured boot and TPM sealing** become meaningful only now. This is what would
let an encrypted disk unlock automatically without a passphrase, and it is the reason
encryption and boot integrity are entangled.

## Open decision: where the signing key lives

Deliberately unresolved, to be revisited once encryption lands and the rebuild rhythm can be
felt rather than guessed.

**Option A — on the encrypted root** (the default, and what most setups do). No friction:
signing happens automatically on every `nixos-rebuild switch`. Closes the physical-theft case
completely. Does **not** stop root-level malware from signing its own bootloader, because the
disk is unlocked while the machine runs.

**Option B — on a removable USB.** Closes the root-persistence case too: without the key,
root can break the boot but cannot produce anything the firmware accepts. The costs are real
— signing happens on every `switch`, and this machine sees ~20 rebuilds on an active day, so
the stick would be in and out constantly, and the temptation to leave it plugged in defeats
the point. The failure mode is worse than the friction: rebuild without it and the resulting
generation is unsigned, which is only discovered at the next reboot, after enforcement is on.

**Option C — offline signing on a separate machine.** The high-security answer; every rebuild
becomes a ceremony. Rejected for a daily-driver workstation.

**Leaning:** A, with B reconsidered if the threat model changes. Note the honest correction
recorded during this discussion: B's protection against root-level malware is **real**, not
cosmetic — an earlier assessment understated it — but it buys that at a per-rebuild cost on a
machine that rebuilds constantly.

## Failure modes and how to survive them

- **No bootable entry after enrollment.** Rescue USB, boot it, re-sign or restore. Confirm the
  USB exists *before* step 4, not after.
- **Windows stops booting.** Caused by dropping Microsoft's keys. Recovery is re-enrolling with
  them retained. Avoid rather than recover.
- **No display after enrollment.** Same cause, NVIDIA option ROM. Same avoidance.
- **A generation signed with a key that is later rotated** will not boot. Key rotation means
  re-signing every generation to keep rollback intact.
- **Rollback is the safety net throughout.** Every prior generation was signed when built, so
  rolling back after a bad change still works with enforcement on.

## Why this is not next

Every threat this programme actually works on — a malicious plugin, a poisoned update, a
compromised app — happens *above* this layer and is untouched by it. Boot integrity protects
the thing that enforces everything else, which makes it genuinely worth having and genuinely
last: it only gets tested after an attacker has already beaten containment, hardening, and
the kernel.

The work that decides whether this layer is ever exercised is the work that stops root being
obtained in the first place: coverage, the service hardening sweep, and a current kernel.
Those come first.

## Unverified, flagged rather than assumed

- `efibootmgr` is not installed, so the firmware's boot-entry list has never been read.
- Whether TPM measurement is affected by FQ0001 is not addressed by the quirk's
  documentation. Measurements are expected to be independent of enforcement — that is an
  expectation, not a measurement, and it matters because step 7 depends on it.
- Whether a BIOS password is set. Assume not.
