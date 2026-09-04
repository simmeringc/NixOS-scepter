# 2026-08-18_wd-blue-smart-baseline.md: the vault drive's first health reading

_Snapshot: 2026-08-18. Status: **healthy, wear modest, no action taken.** First SMART
reading of the vault disk (WD Blue 4 TB, `WD-WX22DB02ZKED`, `/dev/sda`, LUKS mapper
`hdd1`, filesystem label `hdd-1`, at `/mnt/hdd-1`), taken while chasing a voxtype dictation failure that turned out
to be the audio codec's power saving (`modules/features/power/devices.nix`). The question
that prompted it: does any power saving here sacrifice hardware? For a spinning disk the
answer would be firmware head-parking or spin-down timers, so we read the counters. This
note is the baseline future readings diff against._

## The reading

Taken 02:02 MDT with `sudo smartctl -n standby -i -g apm -A /dev/sda`. The `-n standby`
guard matters: it exits without waking a spun-down drive, and a "STANDBY" response would
itself prove spin-down is happening. The drive answered awake ("ACTIVE or IDLE").

| Attribute | Raw | Reading of it |
|---|---|---|
| Power_On_Hours | 9,163 | ~382 days powered, mostly a previous life |
| Power_Cycle_Count | 1,141 | a machine booted daily for years |
| Start_Stop_Count | 7,621 | ~6,500 lifetime spin-down/up cycles beyond power cycles; ~15% of a 50k class rating |
| Load_Cycle_Count | 21,500 | ~2.4 parks/hour lifetime; ~7% of the 300k class rating |
| Power-Off_Retract_Count | 113 | emergency retracts, unremarkable at this count |
| Temperature | 20 °C | cool |
| Reallocated / Pending / Offline-Uncorrectable / CRC | all 0 | no bad sectors, no cable trouble |

## What it means

- **No IntelliPark pathology.** WD's notorious 8-second idle parking produces hundreds of
  load cycles a day; 2.4 an hour is mild. At this rate the 300k rating is ~13 powered
  years away.
- **The spin-down history is inherited.** ~6,500 spin cycles against 1,141 power cycles
  happened somewhere before vault duty. Nothing on this machine spins the disk down: no
  hdparm/tlp standby timers exist in the config, and the drive reports **APM Unavailable**,
  so there is no APM level to get wrong (and no `hdparm -B` knob to set). Any future
  spin-down tuning would be the ATA standby timer, which the drive supports independently
  of APM.
- **The device power-saving pass does not touch it.** `power/devices.nix` pins the SATA
  *link* to `max_performance`, which is the PHY between controller and drive — electrical
  only, no mechanical effect either way.

## The delta procedure

One reading is a lifetime average; whether the drive still parks or spins under near-idle
vault duty needs a diff. Re-run the same command after a day or more of normal use and
compare Load_Cycle_Count and Start_Stop_Count against this note:

- a handful of cycles per day → leave it alone;
- a sustained climb (tens per day) → set the standby timer long, and fold the check into
  the storage-health work (`2026-08-16_storage-health-plan.md`), where smartd belongs
  anyway.

## The recovery warning

smartctl's drive database flags this exact model family: data recovery specialists report
serious problems recovering older WD SMR drives after failure. Health is clean today, but
the warning reinforces the standing rule from `2026-08-16_media-vault-plan.md`: nothing
lives on the vault without a second copy.
