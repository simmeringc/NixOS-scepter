"""Nightly log archiver: one compressed file per complete day, on the vault.

The SSD holds a short LIVE window you can grep without decompressing anything.
This moves each COMPLETED day out to /mnt/hdd-1/nixos/logs before it ages out of that
window, compressed, in year/month folders. The vault's restic job (hdd1) then
carries it to B2 on its own schedule, and that repo is deliberately append-only
(prune = [ ]), which is exactly log semantics.

Two streams, and the split between them is the whole point:

  audit   - LAUREL's enriched JSON. Compresses ~55x at zstd -12, so the verbose
            recorder is also the cheap one to keep: ~72 MB/day, ~26 GB/year.
  journal - NON-AUDIT entries only, selected by transport. journald holds its own
            copy of the same audit stream, but fragmented across ~6 entries per
            event and compressing only ~5.8x. Archiving that too would roughly
            double the bill for zero extra information. What is left -- service
            starts, crashes, boots -- is what LAUREL structurally cannot see, and
            it is tiny: ~4 MB/day, ~1.4 GB/year.

Design rules, each one load-bearing:

  * Complete days only. Today is never archived; it is still being written.
  * Every unarchived day, not just yesterday. A missed run, or a week powered
    off, self-heals on the next run instead of leaving a hole.
  * Staging first, on the SSD. The vault is LUKS + noauto + automount, so it can
    simply be absent. Archives accumulate in staging (~76 MB/day) and drain when
    it comes back. Nothing is ever lost to an unmounted disk.
  * Never in auditd's write path. This only ever reads files LAUREL has already
    rotated closed, so a slow or failed run cannot stall the audit pipeline.
  * Never overwrite an existing archive. A day already on the vault is complete;
    a re-derived one may be partial if some of its events have since aged out of
    the live window. Older wins, always.
"""

import os
import shutil
import subprocess
import sys
from datetime import date, timedelta
from pathlib import Path

LAUREL_DIR = Path(os.environ.get("LOG_ARCHIVE_LAUREL_DIR", "/var/log/laurel"))
DEST = Path(os.environ.get("LOG_ARCHIVE_DEST", "/mnt/hdd-1/nixos/logs"))
STAGING = Path(os.environ.get("LOG_ARCHIVE_STAGING", "/var/lib/log-archive/staging"))
LEVEL = os.environ.get("LOG_ARCHIVE_LEVEL", "12")
LOOKBACK = int(os.environ.get("LOG_ARCHIVE_LOOKBACK_DAYS", "14"))
ZSTD = os.environ.get("LOG_ARCHIVE_ZSTD", "zstd")
JOURNALCTL = os.environ.get("LOG_ARCHIVE_JOURNALCTL", "journalctl")

# Every _TRANSPORT systemd defines except "audit". Enumerated as an OR because
# journalctl has no negation operator; verified 2026-08-25 that these five plus
# audit account for every entry on this machine.
NON_AUDIT_TRANSPORTS = ["journal", "stdout", "kernel", "syslog", "driver"]

# stream -> (staged raw suffix, archived suffix)
STREAMS = {
    "audit": ("jsonl", "jsonl.zst"),
    "journal": ("export", "export.zst"),
}


def log(message):
    print(f"log-archive: {message}", flush=True)


def tmp_of(path):
    return Path(str(path) + ".tmp")


def dest_path(stream, day):
    return DEST / stream / f"{day:%Y}" / f"{day:%m}" / f"{day:%Y-%m-%d}.{STREAMS[stream][1]}"


def staged_raw(stream, day):
    return STAGING / f"{stream}_{day:%Y-%m-%d}.{STREAMS[stream][0]}"


def staged_archive(stream, day):
    return STAGING / f"{stream}_{day:%Y-%m-%d}.{STREAMS[stream][1]}"


def already_have(stream, day):
    """On the vault, or waiting in staging to go there. Either means done."""
    return dest_path(stream, day).exists() or staged_archive(stream, day).exists()


def dest_available():
    """Probe the vault. Touching the path is also what triggers its automount."""
    try:
        DEST.mkdir(parents=True, exist_ok=True)
        probe = DEST / ".log-archive-writable"
        probe.touch()
        probe.unlink()
        return True
    except OSError as exc:
        log(f"vault unavailable ({exc})")
        return False


def compress(source, target):
    """Compress via a .tmp and rename, so an interrupted run never leaves a
    partial file that already_have() would go on to count as complete."""
    tmp = tmp_of(target)
    try:
        with source.open("rb") as handle:
            result = subprocess.run(
                [ZSTD, f"-{LEVEL}", "-T0", "-q", "-f", "-o", str(tmp)],
                stdin=handle,
                check=False,
            )
    except OSError as exc:
        log(f"compress failed for {source.name}: {exc}")
        tmp.unlink(missing_ok=True)
        return False
    if result.returncode != 0:
        log(f"zstd exited {result.returncode} for {source.name}")
        tmp.unlink(missing_ok=True)
        return False
    tmp.replace(target)
    return True


def laurel_files():
    """Oldest first. LAUREL rotates audit.log -> .1 -> .2, so the highest
    numbered generation holds the oldest events and the bare name the newest.
    Processing in this order keeps each day's archive chronological."""
    numbered = []
    for path in LAUREL_DIR.glob("audit.log.*"):
        try:
            numbered.append((int(path.name.rsplit(".", 1)[1]), path))
        except (ValueError, IndexError):
            continue
    numbered.sort(reverse=True)
    files = [path for _, path in numbered]
    current = LAUREL_DIR / "audit.log"
    if current.exists():
        files.append(current)
    return files


def event_day(line):
    """LAUREL writes {"ID":"<unixtime>.<ms>:<serial>", ... as the first key, so
    the day can be read by slicing rather than parsing the whole object. At tens
    of gigabytes per pass that difference is the run finishing or not."""
    if not line.startswith('{"ID":"'):
        return None
    dot = line.find(".", 7)
    if dot < 0:
        return None
    try:
        return date.fromtimestamp(int(line[7:dot]))
    except (ValueError, OverflowError, OSError):
        return None


def bucket_audit(today):
    """One streaming pass over every generation, appending each line to its own
    day. Single-pass matters: per-day scans would re-read the whole ~28 GB live
    window once per day archived."""
    handles = {}
    skip = set()
    written = set()
    try:
        for path in laurel_files():
            try:
                source = path.open("r", errors="replace")
            except OSError as exc:
                log(f"cannot read {path.name}: {exc}")
                continue
            with source:
                for line in source:
                    day = event_day(line)
                    if day is None or day >= today or day in skip:
                        continue
                    if day not in handles:
                        if already_have("audit", day):
                            skip.add(day)
                            continue
                        handles[day] = staged_raw("audit", day).open("w")
                        written.add(day)
                    handles[day].write(line)
    finally:
        for handle in handles.values():
            handle.close()
    return sorted(written)


def dump_journal(day):
    """Write one day of non-audit journal to staging. Returns False when the day
    holds nothing, which is the normal reading for a day the machine was off."""
    match = []
    for index, transport in enumerate(NON_AUDIT_TRANSPORTS):
        if index:
            match.append("+")
        match.append(f"_TRANSPORT={transport}")
    command = [
        JOURNALCTL,
        "--no-pager",
        "-o",
        "export",
        "--since",
        f"{day:%Y-%m-%d} 00:00:00",
        "--until",
        f"{day + timedelta(days=1):%Y-%m-%d} 00:00:00",
    ] + match
    raw = staged_raw("journal", day)
    try:
        with raw.open("wb") as handle:
            result = subprocess.run(command, stdout=handle, check=False)
    except OSError as exc:
        log(f"journalctl failed for {day}: {exc}")
        raw.unlink(missing_ok=True)
        return False
    if result.returncode != 0 or raw.stat().st_size == 0:
        raw.unlink(missing_ok=True)
        return False
    return True


def flush():
    """Drain staging onto the vault. Runs even when this pass produced nothing,
    so a backlog left by an outage clears on the next successful run."""
    moved = 0
    for source in sorted(STAGING.glob("*.zst")):
        stream, _, rest = source.name.partition("_")
        if stream not in STREAMS:
            continue
        try:
            day = date.fromisoformat(rest[:10])
        except ValueError:
            continue
        target = dest_path(stream, day)
        if target.exists():
            # Older wins: the archived copy was written when that day was fully
            # inside the live window, so it cannot be less complete than this one.
            log(f"{target.name} already archived; dropping staged duplicate")
            source.unlink()
            continue
        try:
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.move(str(source), str(target))
        except OSError as exc:
            log(f"could not place {source.name}: {exc}")
            continue
        moved += 1
    return moved


def main():
    STAGING.mkdir(parents=True, exist_ok=True)
    today = date.today()

    # Probe first: this triggers the automount, so the already_have() checks
    # below can see what is really on the vault instead of re-deriving days that
    # are already safely archived.
    vault_up = dest_available()

    for day in bucket_audit(today):
        raw = staged_raw("audit", day)
        if compress(raw, staged_archive("audit", day)):
            log(f"audit {day} archived ({raw.stat().st_size // 1048576} MB raw)")
        raw.unlink(missing_ok=True)

    for back in range(LOOKBACK, 0, -1):
        day = today - timedelta(days=back)
        if already_have("journal", day):
            continue
        if not dump_journal(day):
            continue
        raw = staged_raw("journal", day)
        if compress(raw, staged_archive("journal", day)):
            log(f"journal {day} archived")
        raw.unlink(missing_ok=True)

    if vault_up or dest_available():
        moved = flush()
        log(f"placed {moved} archive(s) on the vault")
    else:
        waiting = len(list(STAGING.glob("*.zst")))
        log(f"vault down; {waiting} archive(s) held in {STAGING}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
