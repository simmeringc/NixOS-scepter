# 2026-07-05_future-considerations.md: architecture and organization ideas to revisit

> A living list of design and organization questions worth revisiting, with the current
> thinking captured so a later pass (or a stronger model) does not start cold. This is
> **not** committed work and **not** the apps menu.
>
> - Roadmap, now landed: `2026-08-19_staged-rollout.md` (sops, disko, LUKS, lanzaboote;
>   impermanence declined 2026-09-04).
> - Apps/features/hardening to consider installing: `backlog/2026-06-21_recommendations.md`.
> - This file: cross-cutting *structure/convention* questions (how the config is shaped),
>   not "what to add."
>
> Each entry states the observation, the current decision, and any open follow-up. When an
> item is acted on, move the rule into `README.md` (the source of truth) and leave a short
> "resolved" note here pointing at it.

---

## 1. File granularity: single-app files vs workflow files

_Raised 2026-07-05, alongside the monitoring split and the one-tool-per-file rule._

**Observation.** The tree has two shapes of feature file that look inconsistent side by
side: files that define one app (`comms/discord.nix`, `monitoring/btop.nix`) and files that
combine several packages into one working capability (`dev/shell/shell-tools.nix`,
`desktop/niri/niri-screencapture.nix`, `niri-session.nix`, `niri-clipboard.nix`). It reads
like two competing patterns.

**Current decision (the reconciliation).** They are not two patterns. They are the same
rule, **one concern per file**, applied to concerns of different sizes. Sometimes a concern
is one app; sometimes a concern is a capability that only works as a set of cooperating
packages (drop satty and the screencapture flow is gutted). So there is nothing to unify at
the mechanism level, only a boundary to state, which the README now does.

**The tiebreaker to apply per file.** One question decides every case: *would I ever want
one of these packages present without the others in this file?*

- Yes for all of them: separate files. They are independent (`comms/`, `monitoring/`).
- No, they are installed and configured as a set: one workflow file (`shell-tools`,
  `screencapture`, `clipboard`).
- Mixed: the standalone ones get their own file; the workflow file keeps only what is
  *dedicated* to the capability and depends on the shared ones being present, rather than
  owning them. (This is why `monitoring/lm-sensors.nix` is its own file even though btop
  reads it: `sensors` is a standalone command, so it is independent, and btop's file just
  notes the dependency.)

**The part that is easy to miss: file and grouping are separate axes.** In this dendritic
setup the *file* is the authoring/documentation unit (one concern, colocated, commented) and
the *module name* (`flake.modules.<class>.<name>`) is the composition/enablement unit (what
merges and turns on together). They are decoupled: `base/` is five files that merge into one
`nixos.base`. So "keep per-app files" and "group them into a workflow" are not mutually
exclusive. If you ever want per-app files that still compose as a workflow, have them
contribute to a shared workflow module name, or gate them behind one group option
(`my.dev.shell.enable`), instead of fusing the files.

**What to do / not do.**

- No mass refactor. The current mix is already correct once "concern, not app" is accepted
  as the unit. One-package-per-file everywhere would scatter tightly-coupled config (the
  screencapture keybind wiring plus six packages across six files is worse, because the
  coupling is the point). Category buckets (all monitors in one file) are what we just moved
  away from.
- Keep both shapes, but make workflow files **self-identify** so the split reads as
  deliberate. A reader should tell which kind a file is from its name and first comment line
  alone: workflow files get a capability name (`screencapture`, not `satty`) and a header
  that opens with "capability X, composed of A + B + C"; app files get the tool name.
- Reach for the two-axis trick (shared module name or a group enable option) only when you
  actually want to toggle or reason about the workflow as a unit. If you do not need that
  toggle, do not add the ceremony.

**Open follow-up (small, optional).** Audit the existing workflow files
(`shell-tools`, `niri-screencapture`, `niri-session`, `niri-clipboard`) and make sure each
header's first line states the capability and its parts in the "composed of A + B + C" form,
so the workflow-vs-app distinction is legible without reading the body. Nothing structural,
just comment hygiene.

**Status.** Rule codified in the README's file and folder conventions. This entry is the fuller rationale; the
follow-up above is not yet done.

---

## 3. `hosts/home.nix` hand-mirrors feature nixpkgs policy (noted 2026-08-08)

The standalone Home Manager output imports its own nixpkgs, so `hosts/home.nix` must
repeat nixpkgs *policy* that features rely on: `allowUnfree` (mirrors `base/nix.nix`) and
the `permittedInsecurePackages` Electron pin owned by `passwords/bitwarden.nix`. The
comments in both places acknowledge the mirroring, but the coupling is manual: when
bitwarden's pinned Electron bumps, `home.nix` goes stale silently, and the breakage only
surfaces when `nix flake check` evaluates the `homeConfigurations` output.

**Current thinking.** Live with it while there is exactly one such pin; `nix flake check`
(run before every commit per the README's Conventions) does evaluate the standalone
output, so the failure mode is loud at hygiene time, not at runtime. If a second pinned permit ever appears, hoist the
shared nixpkgs config into one place (e.g. a `flake/` module both paths read) instead of
mirroring a third time.
