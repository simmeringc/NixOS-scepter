# Measurements

Raw instrument output from the Calibrite Display Pro HL, driven by ArgyllCMS
(`my.hardware.argyllcms.enable`). One directory per session:

```
measurements/<YYYY-MM-DD>/<display>/…
```

ISO dates, because the whole point of these directories is chronology and `MM-DD-YY`
(the convention for doc filenames in this repo) does not sort. `<display>` names the
panel measured — `lg-dp3`, `macbook` — because the useful readings are comparisons
between two displays taken in one sitting.

**Committed, unlike `security/outputs/`.** These files carry no paths and no PII, they
are small, and they outlive the hardware: once the MacBook is sold its numbers exist
nowhere else. That irreversibility is the reason this directory exists.

Record per session, in the session directory:

- `NOTES.md` — meter model, ArgyllCMS version, spectral correction used, room
  conditions, warm-up time, and the exact display settings in force (brightness
  slider position, colour profile, night light / True Tone / Night Shift state).
  A reading without its conditions is not a measurement.
- the raw `spotread` / `dispread` / `dispcal` output, unedited.

What to capture and why is in `../2026-07-05_srgb-clamp-results.md` §14.3. Summaries and
ΔE tables go back into that document as §14.6, not here — this directory holds evidence,
not conclusions.
