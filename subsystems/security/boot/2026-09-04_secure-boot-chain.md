# 2026-09-04_secure-boot-chain.md: the boot chain, from firmware to an open root

_Written 2026-09-04, the night after it landed. Status: **LIVE, verified on this machine
on 2026-09-03 23:46.** Subject: the four things that now stand between power-on and the
login screen: an encrypted root (`hardware/nixos-scepter.nix`), TPM2 unlock of it
(`modules/features/boot/tpm2-unlock.nix`), a boot chain signed with this machine's own
keys (`modules/features/boot/secure-boot.nix`, lanzaboote), and firmware that enforces
those signatures. The procedure that built it is Parts 6 and 7 of
`subsystems/portability/2026-09-03_root-reinstall.md`; the plan it fulfils is
`subsystems/security/plans/2026-08-30_verified-boot-plan.md`, whose section B of the
security register this record updates. No key material appears here; the inventory says
where each key lives._

## What it does, in one paragraph

The disk is unreadable without a key. The key is handed over by a chip on the motherboard,
but only if the machine booted exactly the software this repo built, and the firmware
refuses to start anything else. So: take the disk out and it is noise; boot the machine
from a stick or a tampered kernel and it stops at the firmware; boot it normally and the
login screen appears with nothing typed. The passphrase still exists, in Bitwarden, as the
way in when the chip says no.

## The four layers, and what each one answers

| layer | what it stops | declared in | proven by |
|---|---|---|---|
| LUKS2 root, one passphrase slot | reading the disk anywhere else | `hardware/nixos-scepter.nix` (disko) | the reinstall, Part 4 |
| TPM2 keyslot bound to PCR 7 | typing the passphrase at every boot, without giving up the layer above | `boot/tpm2-unlock.nix`; the slot itself by hand, Part 6 | root open 3.5 s after the kernel, no prompt, 2026-09-03 23:46 |
| lanzaboote: every generation a signed stub over hash-checked kernel and initrd | running a kernel or initrd this repo did not build | `boot/secure-boot.nix`, input `lanzaboote` v1.1.0 | `sbctl verify`, and the boot went through `lanzastub 1.1.0` |
| Secure Boot on, our PK/KEK/db, Microsoft's kept, factory dbx | the firmware starting anything unsigned | firmware state, Part 7 steps 3 and 4 | the unsigned USB stick refused at F11; `Secure Boot: enabled (user)` |

The layers depend on each other in the order listed and were built in that order, which is
the argument the verified-boot plan makes: sign before enforcing, encrypt before signing
so the signing key is not readable off the disk, and only then seal the disk key to the
boot state, because sealing to an unverified boot state seals to nothing.

## Decisions, each with its cost

- **The TPM slot is bound to PCR 7 alone.** PCR 7 is the Secure Boot policy: which keys
  are enrolled and which certificate verified each image. With our keys enrolled and
  enforcement on, nobody reproduces that measurement without the signing key. Before
  enforcement (Part 6) it was bound to 0+2+7, firmware code and option ROMs added, because
  PCR 7 alone said nothing yet. Not bound: PCR 4 (the loaded images), which would need a
  re-enrolment at every kernel update; and PCR 11 with a predicted policy per generation
  (lanzaboote's pcrlock mode), which caps the ESP at eight generations and systemd still
  calls experimental. That is the follow-up, not a gap: PCR 7 with enforcement is what
  systemd itself recommends.
- **Microsoft's certificates are enrolled beside ours.** The GPU's option ROM and the
  Windows loader are signed by them. `sbctl enroll-keys --microsoft`. Dropping them is how
  a desktop ends up with no display and no Windows.
- **The signing keys live on the encrypted root** (`/var/lib/sbctl`, root-only), option A
  of the plan's open decision. Signing happens on every switch with no friction; the disk
  is unreadable at rest, which closes the theft case. It does not stop root-level malware
  signing its own image while the disk is open; the plan weighed the removable-key
  alternative and its failure mode (an unsigned generation discovered at the next reboot)
  and this record closes the decision the way the plan leaned.
- **The forbidden list is the firmware's factory copy**, written back under our KEK after
  the MSI firmware's only route to Setup Mode ("Delete all Secure Boot variables") wiped
  it. Its 431 entries contain every one of Microsoft's 2024-11-01 revocations. Microsoft's
  own signed update was refused afterwards for carrying an older timestamp than our write;
  fwupd cannot manage it on this board because the 2023 certificates put it under a
  scheme LVFS does not publish for yet. Runbook Part 7 has the order for a future list.
  _2026-09-15: no longer that copy alone. A second signature list of 14 Microsoft-owned
  SHA-256 hashes now sits after the 431, 445 in all, appended while the machine was off
  between 2026-09-05 and 2026-09-15. Not fwupd, whose history is empty, and not us;
  Microsoft's own servicing is the writer that fits, and Windows Boot Manager is first in
  `BootOrder`. The seal broke with it, below._
- **The passphrase stays.** Slot 0, in Bitwarden. It opens the disk when the TPM refuses:
  a firmware update, Secure Boot toggled, the disk in another machine, or the chip's
  policy simply out of date after a change. Every one of those is a prompt, never a loss.
  Seen once already: the dbx restore of 2026-09-03 23:56 came after the seal, and the
  next boot asked (PCR 7 measures every Secure Boot variable, the forbidden list
  included). Seen a second time on 2026-09-15, this one from outside: the dbx grew by 14
  entries while the machine was off and the first boot back asked, `TPM policy does not
  match current system state` from `systemd-cryptsetup`. Re-sealed the same day
  (`--wipe-slot=tpm2 --tpm2-device=auto --tpm2-pcrs=7`, new slot 2), the header re-taken
  with `rotate-keys root S6` and the `drive-boot-keys/` copy on the vault replaced; the
  T7 copy stayed stale until 2026-09-16, when the drive was plugged in and the 2026-09-15
  header copied across (sha256 `8299b810…`, identical to the vault's) and the superseded
  2026-09-05 root header shredded, as S6 would have done had the drive been present. Both
  drives now hold the same three files. Re-seal after any of them
  changes; the BIOS password, set 2026-09-04, does not touch PCR 7.

## What the reinstall runbook must now carry, and does

A fresh install lands with the passphrase prompt and Secure Boot off: the stick is
unsigned and the new system has no signing keys until they are restored. Parts 6 and 7
are therefore part of every reinstall, in order, after Part 5. The keys come back from
the inventory below; without them every generation is unsigned and the firmware refuses
it until it is put back into Setup Mode.

## The inventory, with no values

| what | where it lives | rolled by |
|---|---|---|
| root passphrase | Bitwarden; slot 0 on the disk | `rotate-keys root` (typed twice, never generated: the record lives inside the disk) |
| root header backup | `nixos-files/drive-boot-keys/` on the HDD and the T7 while Bitwarden uploads are broken; Bitwarden when they work | `rotate-keys root S6`, after every keyslot change |
| TPM keyslot | slot 2 on the disk since the 2026-09-15 re-seal, sealed in the chip; nothing to back up | re-enrolment (runbook Part 6 step 2, Part 7 step 5) |
| Secure Boot signing keys (PK, KEK, db) | `/var/lib/sbctl` on the root, root-only; a tar in `drive-boot-keys/` on both drives | not yet: a roll means a new Setup Mode trip; open in the key-rotation record |

The T7 copy of the header and the keys sits on an unencrypted drive until that drive is
locked (the handoff notes, the T7 lock-up step). Accepted on 2026-09-03 with that step in view.
_Locked 2026-09-04: the T7 is a Cryptomator vault (`../../storage/2026-09-04_t7-lock.md`)
and `drive-boot-keys/` sits inside it. 2026-09-05: the root container was labelled
`ssd-1-luks` and the filesystem inside it `ssd-1` (the vault's `hdd-1-luks` and `hdd-1`),
so the file manager names them; labels live in the LUKS header, so both header backups
were re-taken (`rotate-keys S6 S6`, 02:02) and the older copies shredded. A reinstall
formats with the same labels (`hardware/nixos-scepter.nix`)._

## What was measured, against the 2026-08-30 plan

| plan said | found on 2026-09-03 |
|---|---|
| Secure Boot nominal: FQ0001 makes the firmware execute on policy violation | sbctl still reports FQ0001 on BIOS 2.A07, and setup shows no Image Execution Policy to switch. **The stick test says otherwise**: with our keys enrolled and Secure Boot on, the unsigned stick was refused. On this firmware the quirk did not bite; the warning stays, the test is the fact |
| BIOS password: the free prerequisite, unverified | set 2026-09-04, MSI's administrator password, in Bitwarden |
| encrypted root before signing | done in that order, 2026-09-03 |
| Setup Mode, then enrol with Microsoft's kept | done; on MSI only "Delete all Secure Boot variables" reaches Setup Mode, which also drops the dbx (restored, above) |
| verify both OSes boot | both verified: Linux 2026-09-03 23:46, Windows 2026-09-04 (BitLocker off there, no recovery prompt) |
| TPM sealing meaningful only after enforcement | sealed to PCR 7 after enforcement, as the plan required |

## Open, in order

1. ~~**BIOS password.**~~ Set 2026-09-04 (the administrator password, gating setup; in
   Bitwarden). The plan's B0 is closed with it.
2. ~~**Boot Windows once**~~ Done 2026-09-04: Windows started normally under our keys,
   Microsoft's certificates having been kept at enrolment.
3. **Measured boot proper** (lanzaboote's pcrlock mode, PCRs 0+4+7 with a predicted
   policy) when its generation cap and systemd's "experimental" are acceptable.
4. **Key rolling for the signing keys**: a procedure in `rotate-keys` that re-signs every
   generation and re-enrols, so a roll does not orphan rollback.
5. **fwupd and the dbx**: revisit when LVFS publishes the newer scheme.
