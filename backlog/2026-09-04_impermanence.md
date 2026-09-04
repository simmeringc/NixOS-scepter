# 2026-09-04_impermanence.md: an ephemeral root, separated out and not chosen

_Captured 2026-09-04. Status: **candidate work, deliberately not scheduled, and as of this
date decided against for how this machine is used.** Occasion: the storage plan's Phase 3
landed the night before (`subsystems/storage/2026-08-08_backup-encryption-plan.md`,
`subsystems/security/boot/2026-09-04_secure-boot-chain.md`) with impermanence as the one part not
done, and the question of whether to finish it was asked and answered. Subject: what
impermanence would be here, what it would cost, and the condition under which it comes
back._

## What it is

The root filesystem is discarded at every boot. The system comes up from the Nix store
as if freshly installed, and only the paths listed in the configuration survive: the
home directory, the secrets, the Tailscale identity, the Secure Boot signing keys, the
TPM policy, the logs, the machine id, the databases of the services that keep one.
Anything not listed is gone at the next boot: what a program left behind, what an
intruder left behind, and what nobody remembered to list.

## Why not, on 2026-09-04

- **This is a traditional desktop.** The decision of that night, in the operator's words:
  "we don't want to function impermanently." Programs are expected to keep their state
  between boots without a declaration for each one.
- **The failure mode was demonstrated the same week.** The reinstall's fresh home
  showed nine things nobody had declared (the runbook's fresh-home table), each found by
  its absence. Impermanence makes every reboot that fresh install for the whole root, not
  only home, and the persist list is discovered by losing things: the Tailscale node, the
  TPM policy, opensnitch's rules, the log-archive staging area, the Immich database.
- **The gain is narrow here.** It closes "something unwanted survives in the root between
  boots." This machine now has a signed boot chain the firmware enforces, a TPM-sealed
  root, an audited execve stream, store verification, and a root rebuildable from the
  repo. What impermanence would add on top of those is real and small.
- **The storage goals it was filed under are met without it.** Backups that survive a
  wipe, tested by restore; a root unreadable at rest; a vault unreadable at rest. It is a
  hygiene and integrity property, not a storage one, and it was only ever in the storage
  plan by adjacency.

## What doing it would take, if the condition below is met

1. A persist list written from the running system before anything is flipped: every
   directory under `/var/lib` and `/etc` that holds state today, with its owner. Not
   guessed; read from the machine.
2. The `impermanence` input (staged-rollout table), a `/persist` subvolume in the disko
   layout, and the bind mounts declared from that list.
3. One reboot with the rescue stick to hand, then a week of finding what the list missed.

## The condition

Daily use returns to this machine, and the operator wants a root that is provably
nothing but the repo. Until both are true, this file is the whole of the work.
