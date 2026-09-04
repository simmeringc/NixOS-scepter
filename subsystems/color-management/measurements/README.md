# Measurements

Raw instrument output from the Calibrite Display Pro HL, driven by ArgyllCMS
(`my.hardware.argyllcms.enable`). One directory per session:

```
measurements/<YYYY-MM-DD>/<display>/…
```

Date-only directory name, per the global rule in `~/.claude/CLAUDE.md`: the parent
already says these are measurements, so *when* is the only thing distinguishing two of
them. `<display>` names the panel — `lg-dp3`, `macbook` — because the useful readings are
comparisons between two displays taken in one sitting, and one session covers both.

**Committed, unlike `subsystems/security/outputs/`.** These files carry no paths and no PII, they
are small, and they outlive the hardware: the MacBook's numbers exist nowhere else, and
the MacBook itself was once expected to go (it did not). That irreversibility is the reason
this directory exists.

Record per session, in the session directory:

- `NOTES.md` — meter model, ArgyllCMS version, spectral correction used, room
  conditions, warm-up time, and the exact display settings in force (brightness
  slider position, color profile, night light / True Tone / Night Shift state).
  A reading without its conditions is not a measurement.
- the raw `spotread` / `dispread` / `dispcal` output, unedited.

What to capture and why is in `../2026-07-05_srgb-clamp-results.md` §14.3. Summaries and
ΔE tables go back into that document as §14.6, not here — this directory holds evidence,
not conclusions.
