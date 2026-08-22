# Measurements

Derived levels from the microphone path, produced by `../tools/`. One directory per
session:

```
measurements/<YYYY-MM-DD>/…
```

Date-only directory name, per the global rule in `~/.claude/CLAUDE.md`: the parent
already says these are measurements, and this machine has one analog capture path, so
*when* is the only thing distinguishing two of them. Files inside carry `NN-` prefixes
in the order the stages ran, so reading the directory replays the session.

**Only derived numbers are committed, unlike `../../color-management/measurements/`.**
The raw captures are recordings of someone speaking at home. They carry the content of
whatever was said, they are large, and they cost nothing to retake, so `*.wav` is
ignored here. A colorimeter reading is committed because it is anonymous and because
the hardware that produced it will eventually be gone; a voice recording is neither.

Record per session, in the session directory:

- `NOTES.md` — hardware, the PipeWire and WirePlumber versions, the exact gain and
  filter configuration in force at each stage, and the room. Also what the run did
  *not* establish.
- the `NN-` stage outputs, as the tools printed them.

Conclusions go in the dated record at the root of this subsystem, not here. This
directory holds evidence.
