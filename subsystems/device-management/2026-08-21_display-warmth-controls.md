# Device management: the display layers get individual dials

The Device Manager could read the glass and change one thing about it. It showed the
sRGB clamp, showed DDC brightness, and stopped there — while the state that actually
decided what colour the screen was, the warm layer measured into place the night before
([`color-management/2026-08-21_lived-white-match.md`](../color-management/2026-08-21_lived-white-match.md)),
lived in a hand-typed `systemd-run` against a binary in a scratch directory and died at
every logout.

This is that layer given a control surface, and the other two given the seams that make
all three legible side by side. Displays in
[`2026-08-18_display-manager-design.md`](./2026-08-18_display-manager-design.md), which
stays the reference for everything else display-shaped; the sound/mic/Bluetooth surfaces
in [`2026-08-19_device-manager-expansion.md`](./2026-08-19_device-manager-expansion.md).

## 1. Three layers, named

The thing that was missing was not a control. It was the distinction between the
controls:

| Layer | What it decides | Where it lives | Who owns it |
|---|---|---|---|
| Panel | how much light | monitor's own memory, set over DDC `0x10`/`0x12` | device-manager |
| Warm layer | where the white sits | wlr output gamma ramps, one client at a time | `warm-layer.nix` |
| Calibration | whether colour is correct | DEGAMMA → CTM → GAMMA in the patched niri | `srgb-clamp/` |

_Amended 2026-09-04: the split moved on 2026-08-28. The LG's warmth is now the calibration
layer's CTM (`srgb-clamp-mode` = `warm`, seeded by `niri-srgb-clamp.nix`), and the warm
layer's ramp rests at unity on every panel: `nixos.nix` declares DP-3, DP-2 and HDMI-A-2 all
at `1.0 1.0 1.0`, and the live state file carries `DP-3 1.0 1.0 1.0`. The dial still moves
any panel at runtime; the measured multipliers remain its 100._

They compose bottom to top and they fail differently. The panel survives reboots because
nothing on this machine holds it. The calibration is not a preference and has no taste to
test — switching it off does not produce a neutral screen, it produces an uncorrected one.
Only the warm layer is preference, and it was the one with no dial.

Conflating them had already cost something concrete: "turn off the screen tint to look at
a photo" had no correct answer, because the only visible switch was the clamp, and
throwing that switch made the photo *less* accurate.

## 2. The warm layer, and why one engine at a time

`zwlr_gamma_control_v1` admits exactly one client per output, so the two engines are
mutually exclusive by protocol, not by policy:

- **gamma-hold** — per-channel multipliers, two axes. Meter-exact at
  R 1.0000 / G 0.7013 / B 0.4337. Now a packaged binary and a user service rather than a
  scratch build. _Amended 2026-09-04: re-solved on glass 2026-08-26 to R 0.9854 / G 0.6762 /
  B 0.4046, the module defaults in `warm-layer.nix`; the live state file's first line
  matches._
- **wlsunset**, via Noctalia's night light — one temperature dial. Its closest approach
  to the measured white matched x exactly and missed y by +0.0072, a green cast visible
  in a side-by-side of whites and structural rather than a tuning miss. Kept as the
  fallback: temperature is what every other machine means by warmth.

Every switch is therefore a handover — release, wait, acquire — and never an addition.

**`~/.config/niri/warm-layer` is the seam.** One line: `off`, `night-light [kelvin]`, or
three multipliers; missing means the measured default, the same rule the clamp mode file
uses. device-manager writes it, the two login units read it. Before this, a relogin
silently replaced the meter-exact white with the tinted approximation and the
color-management doc had to record that swap as expected behavior.

## 3. Decisions

- **D12 — the warm layer is a card on Color, not a fourth page.** It is one layer of the
  page's own subject and the page already had the other. A sidebar entry per layer would
  have split a three-line comparison across three screens, and the comparison is the
  thing that was missing.
- **D13 — per-channel dials, with the measured set one click away.** Three steppers at
  ±0.001 and ±0.01, a tick on each meter marking the measured value, and the value going
  amber the moment it leaves it. Presets alone would have been safer and would have made
  the tool unable to do the only thing left that the meter used to do. The meter has been
  returned, so a moved value can never be verified again; that is a reason to mark the
  drift clearly, not a reason to forbid it.
- **D14 — bounded [0.05, 1.0] per channel, enforced in the CLI and again in the login
  wrapper.** Above one the ramp clips. Below 0.05 the screen is effectively black — and
  because this value survives a relogin, an unusable one would come back at every login
  and need a TTY and a text editor to undo. Anything unparseable loses to the measured
  default rather than being applied.
- **D15 — brightness and warmth stay independent, and cross-reference.** Chromaticity
  held within 0.001 across the whole measured brightness ladder, so the two dials genuinely
  do not interact. The Brightness page offers 21 and 18 as *values* carrying what each one
  measured, never as a mode that also moves the white. A single Warm/Clean switch would
  have been fewer clicks and would have made two independent things look coupled.
- **D16 — the effective engine is read from processes, not only from units.** A
  `gamma-hold` started by hand holds the ramps exactly as hard as the service does, and
  that is how this layer was tuned in the first place. A collector that only knew about
  the unit would have reported "off" at a visibly warm screen. When an unmanaged holder is
  found the page says so and offers the handover, because that state is not broken now and
  is wrong tomorrow.
- **D17 — DDC displays are configured by connector; the bus is discovered.** See §4.

## 4. The bus that moved

`ddcDisplays` used to pin `DP-3` to i2c bus 8. The NVIDIA driver assigns `/dev/i2c-N` in
enumeration order, that order changed, and the LG now answers on bus 9. Bus 8 is the
VIZIO, which enumerates and never replies.

Nothing failed loudly. The Brightness page kept working, against the wrong monitor, and
reported the LG as a display that does not answer DDC — a wrong-but-plausible answer, which
is the worst failure shape available. Every fact on the page was true about a panel nobody
was looking at.

So the option names connectors, which are stable, and the CLI resolves the bus:
`ddcutil detect` once per session, cached in `XDG_RUNTIME_DIR` (which dies with the login,
exactly the lifetime of a driver's numbering), re-run on a miss, on a failed read, and on
`ddc-rescan`. The probe costs ~9 s because it tries buses that will never answer — measured
— which is why it is cached and why a failed read rescans once before calling anything
unsupported.

## 5. Health

- **warmth** — `warn` when the state file asks for one engine and another holds the ramps
  (the handover did not complete), or when an unmanaged `gamma-hold` owns them (dies at
  logout), or when the unit's last result is not success. `off` when the layer is
  deliberately off — a posture, not a degradation, same rule as the Bluetooth radio (D11).
  Never `bad`: no arrangement of this layer is a failure, only a colour nobody chose.
- **color**, in the sidebar, is now the worse of the clamp and the warmth, so the entry
  cannot read green while a card on the page reads amber. Each card keeps its own dot.

## 6. Costs

`warmth` joined the default overview at **6 execve**, taking it from 43 to 49 (`strace -f
-c`, 2026-08-21). It earns them: this is state a person changes by hand and expects the
window to already know about. The naive shape measured 9 — the state file is read with a
bash builtin rather than `head | tr`, both engines share one `pgrep`, and the two jq
outputs are not re-validated by a third jq, because jq's output is valid by construction.

DDC stays out of the default set, and bus discovery stays out of everything but a miss.

## 7. What lands, and what to check after the switch

The QML is an out-of-store symlink and is already live on the next launch; the CLI, the
`gamma-hold` package and both units need the rebuild.

1. `device-manager warmth` names `gamma-hold` as engine with `unmanaged: false` — the
   service, not the scratch binary, is holding the ramps.
2. `device-manager brightness` reads bus 9 and reports the LG as supported.
3. Each engine button switches and the screen follows: off is visibly cooler, night light
   is visibly greener beside the measured white.
4. A channel stepper moves the white and the value goes amber; **Lived white** puts it back.
5. Log out and back in. The white returns to whatever was last chosen — the point of the
   whole state file.

## 8. The one dial, and the review that added it (2026-08-21, later)

A clear-eyes pass over §1–§7's implementation found and fixed three things:

1. **The night-light state with a kelvin (`night-light 3300`) broke the login split.**
   `warm-layer-hold` matched the engine word against the whole line, so that form fell
   through to the multiplier parse, failed it, and held the *default* ramps while the
   night-light sync simultaneously started wlsunset — two clients fighting for the
   ramps. The case now matches the engine word.
2. **Hotplug held nothing.** gamma-hold applied ramps once in `main()`; an output that
   appeared mid-session (plug day's whole scenario) stayed unwarmed until a service
   restart. Ramps now apply from the `gamma_size` event, which is also the path a
   mode-change re-size takes.
3. **The §7 handoff had not happened.** The switch installed the service while the
   scratch-directory holder still owned the ramps, so the unit burned its start
   limit and sat `failed` overnight. Stopping the transient and starting the service
   completed it; the screen did not change, which was the point.

And one addition, from the operator's own use: three channel steppers are the wrong
speed for "a bit warmer". **`device-manager warmth-level <0-125>`** is the one dial —
every reference multiplier raised to level/100, an exponent that passes cleanly through
the ramp encoding, so every level sits on the lived white's own hue path and no level
can introduce a cast. 0 is engine-off, 100 is the meter-exact lived white, 125 the cap.
The Color page leads with it (steppers and presets: off / 60 / 80 / 100 / 110); the
channel dials remain below for deliberate tint work, and when they leave the curve the
dial honestly reads "custom" rather than pretending one number describes a hand-tuned
white. Brightness now sits before Color in the nav — how bright, then how warm, is the
order the questions get asked in.

Until the next rebuild the dial's buttons spawn a CLI verb the installed store path
does not know yet; the QML is live (out-of-store), the verb is not. Both land together
with the switch that carries the fixes above.

## 9. Per-monitor warmth, and the pipeline drawn (2026-08-21, later still)

The operator asked for three things: per-monitor warmth, a diagram of what touches the
glass, and a card that leads with controls instead of measurements. All three landed.

**Per-monitor.** The state file grew a second dimension: lines after the first are
`<output> <r> <g> <b>` overrides, preserved across engine switches, validated by the
hold script the same way as the default (a bad line is dropped, never fatal).
gamma-hold now binds wl_output at version 4 for connector names and takes
`NAME:r:g:b` arguments; each output resolves its own triple, hotplug included, and the
name-arrives-after-size race re-applies from whichever event lands last. Verified live
before commit: a DP-1:1:1:1 override held identity on the parking output while the
other three took the default. CLI: `--output NAME` on `warmth-set`, `warmth-level`,
and `warmth-reset`; level 0 per-output means "this monitor unwarmed" (identity), not
"kill the layer". The collector reports `overrides` beside `multipliers`.

**The diagram.** "What is touching the glass" now draws the pipeline for every output
actually plugged in, parking excluded: app buffer → sRGB clamp → warm layer → panel →
glass. The clamp box appears on every output because the KMS patch programs every CRTC
niri drives — the matrix was measured on the primary and the sub-labels say so. The
warm box reads the per-output truth. The footnote states the capture rule: screenshots
and streams tap the app buffer, which is why they never show either layer.

**The card.** Order is now: the warmth dial, the per-monitor rows, the engine buttons,
then a Fine-tune disclosure holding the engine status rows, the channel dials, the
measured set, and the provenance prose — everything kept, one click down.

Liveness split, same as §8: the QML is live at next launch; gamma-hold, the hold
script, and the CLI verbs ride the next rebuild, and the per-monitor buttons spawn a
CLI that refuses them until it lands.

## 10. Declared resting states, and the write that lied (2026-08-21, night)

Two changes from the first real day of per-monitor use.

**The bug.** `_warm_write` and `_warm_override` ended their write groups with
`[ -n ... ] && printf`, so the group's exit status was the last test's — and a false
test fired the `cannot write` die after a successful write. Clearing an override
("follow the dial") always hit it: the state file lost the line, the die aborted the
holder restart, and the glass kept the override the file no longer had. The same
pattern broke the global dial whenever the state file had no override lines. Both
groups now use `if`, so the die means what it says.

**Declared resting states.** The operator's HDMI-A-2 rule — external panels stay
unwarmed unless dialed by hand — was a runtime override, which is one state-file loss
away from gone. `warmLayer.outputDefaults` (connector name → `"r g b"`) now declares
it: the hold script applies a declared triple wherever the state file names no
override, through the same validator as the runtime lines. A runtime override always
wins, so the per-output dial still works; clearing it returns the connector to its
declared state, and the button says "declared default" instead of "follow the dial"
when that is where it goes. The collector reports `defaults` beside `overrides`, and
the per-monitor row labels a declared value `(declared)`.

_Amended 2026-09-04: DP-3 is declared at unity too now (`1.0 1.0 1.0`, beside DP-2 and
HDMI-A-2); its warmth is in the clamp's CTM, see the amendment under the layer table._
