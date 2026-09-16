# 2026-08-19_staged-rollout.md: the advanced layers, and the order they land in

> Dated by when it was first written, like everything in `backlog/`, and edited in place as
> steps land and get struck off. The rule it enforces - never enable one of these
> speculatively - is a README convention; everything else about the rollout is here.

The advanced layers of this configuration — declarative disks, secure boot, an ephemeral
root — were scaffolded as **disabled features** and enabled **one at a time**, verifying
boot between each. Doing them simultaneously on a fresh install is how people end up
reinstalling. _2026-09-04: every step below has landed or been declined; the order stays
written down because it is the reasoning._

Each layer depends on the previous one's persisted state or on its proven
reproducibility. That dependency is the whole reason there is an order at all, and it is
why an out-of-order shortcut is not a shortcut.

## Landed

Every step has been exercised in this order. Detail lives in git and in the
subsystem records, not here.

1. **Flake, Home Manager, and dendritic skeleton.** Reproduce the old inline
   `configuration.nix` behavior exactly, just modularized.
2. **`mcp-nixos` wiring.** Landed 2026-08-08, declared in `ai/claude/claude-code.nix`:
   the NixOS/HM/nixpkgs option MCP server, so module edits stop hallucinating option
   names. _2026-09-02: switched off again with every other outside connection from the
   agent; `claude-code.nix` declares no MCP servers, and the option searches named in the
   README are the manual path._
4. **Secrets (`sops-nix`).** Landed 2026-08-08, deliberately ahead of step 3, with a
   standalone age key rather than one derived from the SSH host key. The backup layer
   needed credentials *before* the step 3 disk wipe, and the key guarding the backups had
   to survive that reinstall — a host-key-derived key would not have.
   (`subsystems/storage/2026-08-08_backup-encryption-plan.md`.)

3. **Disko, then a clean reinstall.** Landed 2026-09-03. This gave declarative
   partitioning and, more importantly, *proved* the config is truly reproducible. Nothing
   else on this list was trustworthy until a wipe-and-rebuild had actually been done once.

_2026-09-03: disko is in (`hardware/nixos-scepter.nix`), with LUKS2 declared in the layout, so
steps 3 and the LUKS half of 5 land together. `nixos-anywhere` is not used: it installs
over SSH from a second machine, and the live USB runs the format script and
`nixos-install --flake` itself. A binary cache of the built system sits on the T7 and the
HDD as the no-network fallback only. Runbook and status:
`subsystems/portability/2026-09-03_root-reinstall.md`._

5. **LUKS and TPM, then lanzaboote (secure boot).** Landed in full 2026-09-03, one at a
   time, verifying boot between each. Keep a USB rescue stick handy from here on. This is
   the **root** disk only; the media vault's LUKS is a separate, non-boot concern with its
   own order (`subsystems/storage/2026-08-16_media-vault-plan.md`) and did not wait on
   this step.

_2026-09-03: LUKS landed with the reinstall. The systemd initrd turned out to be this
nixpkgs's default already. TPM2 unlock is `boot/tpm2-unlock.nix` plus a one-time
enrolment, Part 6 of the reinstall runbook, against PCRs 0+2+7 until lanzaboote changes
the measurements. Lanzaboote is next; Secure Boot stays OFF until it is the bootloader.
Later the same night: `lanzaboote` v1.1.0 is an input, `boot/secure-boot.nix` is the
module (off until the keys exist), and Part 7 of the reinstall runbook is the procedure:
keys, signed images with Secure Boot still off, Setup Mode and enrolment with the
Microsoft keys kept, Secure Boot on, TPM re-bound to PCR 7. **Step 5 landed in full on
2026-09-03**; the record is `subsystems/security/boot/2026-09-04_secure-boot-chain.md`. Only
step 6, impermanence, remains of this list._

> **This step carried the largest remaining hole in the design.** Since 2026-08-17 the
> cloud backups are live, and the age key that unlocks their credentials sat in plaintext
> on the unencrypted root disk. The client-side AES-256 and the delete-less application
> keys were all real, and all of them rested on a drive that anyone holding the machine
> could read. Encrypting the root is what closes it; nothing else does. _Closed
> 2026-09-03: the root is LUKS2 and the age key sits inside it._

## Declined

**6. Impermanence, last.** Only once we actually know what needs persisting, learned the
easy way rather than by losing data.

_2026-09-04: separated into its own backlog entry, `2026-09-04_impermanence.md`, and
decided against for a traditional desktop; the condition for revisiting is written there.
With that, this rollout is complete._

## Inputs these steps added

Each was added to `flake.nix` with `inputs.nixpkgs.follows = "nixpkgs"` when its step
landed, its feature off until the step's procedure turned it on. Status as of 2026-09-04:

| Concern | Tool | Step | Outcome | Link |
|---|---|---|---|---|
| Declarative disk | `disko` | 3 | input since 2026-09-03, on | https://github.com/nix-community/disko |
| Remote install | `nixos-anywhere` | 3 | never used: the live USB installs itself | https://github.com/nix-community/nixos-anywhere |
| Secure boot | `lanzaboote` | 5 | input since 2026-09-03 (v1.1.0), on | https://github.com/nix-community/lanzaboote |
| Ephemeral root | `impermanence` | 6 | declined 2026-09-04, never an input | https://github.com/nix-community/impermanence |

Graduated to real inputs earlier: `sops-nix` (step 4, ahead of step 3) and `mcp-nixos`
(step 2, which needed no input at all — it ships from nixpkgs; off since 2026-09-02).
