"""Nightly log archiver: one compressed file per complete day, on the vault.

The SSD holds a short LIVE window you can grep without decompressing anything.
This moves each COMPLETED day out to /mnt/hdd-1/nixos-files/nixos-logs before it ages out of that
window, compressed, in year/month folders. The vault's restic job (hdd1) then
carries it to B2 on its own schedule, and that repo is deliberately append-only
(prune = [ ]), which is exactly log semantics.

Five streams, and the split between them is the whole point:

  audit   - LAUREL's enriched JSON. Compresses ~55x at zstd -12, so the verbose
            recorder is also the cheap one to keep: ~72 MB/day, ~26 GB/year.
  journal - NON-AUDIT entries only, selected by transport. journald holds its own
            copy of the same audit stream, but fragmented across ~6 entries per
            event and compressing only ~5.8x. Archiving that too would roughly
            double the bill for zero extra information. What is left -- service
            starts, crashes, boots -- is what LAUREL structurally cannot see, and
            it is tiny: ~4 MB/day, ~1.4 GB/year.
  network - every connection this machine makes, from conntrack. Unfiltered on
            purpose: filtering a recording is permanent, filtering a view is not.
            Measured 2026-08-29 at ~3.9 MB/day, ~1.4 GB/year compressed.
  connect - every connection at the instant the kernel makes it (eBPF), carrying
            the program, both addresses, and the confined app that owns it. The
            primary attribution record: nothing can open and close unseen.
  attribution
          - the socket table sampled every 60s. Not redundant with connect: it
            sees what is ALREADY OPEN, which is what a restart of the probe would
            otherwise lose forever, and it cross-checks that the probe still runs.

Audit answers what RAN, journal what services SAID, and the last three what the
machine TALKED TO and which program did it. None is a superset of another, which
is why all five are kept.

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
NETWORK_DIR = Path(os.environ.get("LOG_ARCHIVE_NETWORK_DIR", "/var/log/network"))
DEST = Path(os.environ.get("LOG_ARCHIVE_DEST", "/mnt/hdd-1/nixos-files/nixos-logs"))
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
    # The connection record and the process behind it. Separate streams rather
    # than one merged file because they are produced by separate collectors with
    # separate failure modes; a reader joins them on port and time.
    "network": ("log", "log.zst"),
    "attribution": ("jsonl", "jsonl.zst"),
    "connect": ("log", "log.zst"),
}

# stream -> folder under DEST. The three network collectors are one subject, so
# they file together under network/ (flows, attribution, connect) beside audit/
# and journal/; the stream names above stay as staging-file prefixes.
ARCHIVE_DIR = {
    "network": "network/flows",
    "attribution": "network/attribution",
    "connect": "network/connect",
}


def log(message):
    print(f"log-archive: {message}", flush=True)


def tmp_of(path):
    return Path(str(path) + ".tmp")


def dest_path(stream, day):
    folder = ARCHIVE_DIR.get(stream, stream)
    return DEST / folder / f"{day:%Y}" / f"{day:%m}" / f"{day:%Y-%m-%d}.{STREAMS[stream][1]}"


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


def rotated_files(directory, basename):
    """Oldest first, for any log that rotates <name> -> <name>.1 -> <name>.2.
    The highest numbered generation holds the oldest events and the bare name
    the newest, so this order keeps each day's archive chronological.

    Shared by LAUREL and by the network streams, which rotate the same way on
    purpose: one shape means one traversal, not a special case per stream."""
    numbered = []
    for path in directory.glob(f"{basename}.*"):
        try:
            numbered.append((int(path.name.rsplit(".", 1)[1]), path))
        except (ValueError, IndexError):
            continue
    numbered.sort(reverse=True)
    files = [path for _, path in numbered]
    current = directory / basename
    if current.exists():
        files.append(current)
    return files


def laurel_files():
    return rotated_files(LAUREL_DIR, "audit.log")


def _epoch_at(line, start, terminators):
    """Read whole seconds beginning at `start`, ending at any of `terminators`.

    Every stream writes a unix timestamp but they disagree on what follows the
    seconds: a decimal point, a quote, a comma, a closing bracket. Hard-coding
    one terminator per parser is what made the probe's whole-second timestamps
    undatable, and that failure is silent (the line is simply dropped)."""
    end = -1
    for index in range(start, min(len(line), start + 18)):
        if line[index] in terminators:
            end = index
            break
    if end < 0:
        return None
    try:
        return date.fromtimestamp(int(line[start:end]))
    except (ValueError, OverflowError, OSError):
        return None


def event_day(line):
    """LAUREL writes {"ID":"<unixtime>.<ms>:<serial>", ... as the first key, so
    the day can be read by slicing rather than parsing the whole object. At tens
    of gigabytes per pass that difference is the run finishing or not."""
    if not line.startswith('{"ID":"'):
        return None
    return _epoch_at(line, 7, '.:"')


def network_day(line):
    """Both network streams open each line with a bracketed unix timestamp, and
    the day is a slice rather than a parse. conntrack writes a fractional part
    ("[1788051596.350217]") and the eBPF probe writes whole seconds
    ("[1788057677]"), so the seconds end at whichever of "." or "]" comes first.
    Handling only the fractional form silently dated nothing from the probe,
    which would have archived an empty stream and said so quietly."""
    if not line.startswith("["):
        return None
    return _epoch_at(line, 1, ".]")


def attribution_day(line):
    """The attribution collector writes one JSON object per line opening with
    {"ts": <unixtime>. Sliced rather than parsed for the same reason."""
    if not line.startswith('{"ts":'):
        return None
    return _epoch_at(line, 6, '.,}')


def bucket_stream(stream, files, day_of, today):
    """One streaming pass over every generation, appending each line to its own
    day. Single-pass matters: per-day scans would re-read the whole live window
    once per day archived.

    Generalised from the audit-only version when the network streams landed:
    they rotate the same way and differ only in how a line carries its day."""
    handles = {}
    skip = set()
    written = set()
    undated = 0
    total = 0
    try:
        for path in files:
            try:
                source = path.open("r", errors="replace")
            except OSError as exc:
                log(f"cannot read {path.name}: {exc}")
                continue
            with source:
                for line in source:
                    total += 1
                    day = day_of(line)
                    if day is None:
                        # A line whose day cannot be read is dropped, and silence
                        # here is how a stream stops being archived while every
                        # signal still says the run was healthy. Counted, and
                        # reported below.
                        undated += 1
                        continue
                    if day >= today or day in skip:
                        continue
                    if day not in handles:
                        if already_have(stream, day):
                            skip.add(day)
                            continue
                        handles[day] = staged_raw(stream, day).open("w")
                        written.add(day)
                    handles[day].write(line)
    finally:
        for handle in handles.values():
            handle.close()
    if undated:
        share = (undated * 100) // total if total else 0
        log(f"WARNING {stream}: {undated} of {total} lines had no readable date "
            f"({share}%) -- format drift? those lines are NOT archived")
    return sorted(written)


def bucket_audit(today):
    return bucket_stream("audit", laurel_files(), event_day, today)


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


def hand_to_owner(path):
    """Give a placed archive, and the folders made for it, to whoever owns DEST.

    The service runs as root because the sources are root's, but the archive is
    the user's to read and rearrange, and a root-owned folder under a user-owned
    tree needs sudo for every move. Walks up from the file to just below DEST."""
    owner = DEST.stat()
    current = path
    while current != DEST:
        try:
            os.chown(current, owner.st_uid, owner.st_gid)
        except OSError as exc:
            log(f"could not hand {current.name} to the archive's owner: {exc}")
            return
        current = current.parent


def flush():
    """Drain staging into the archive. Runs even when this pass produced nothing,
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
            # Copy to a .tmp on the destination and rename, never a bare move.
            # Staging is the SSD and the destination is the vault, so this is
            # cross-filesystem: shutil.move degrades to copy + unlink, and the
            # vault is LUKS + automount, i.e. the thing most likely to vanish
            # mid-write. An interrupted bare move leaves a truncated archive that
            # already_have() counts as done, after which the intact staged copy is
            # deleted. Rename is atomic within the destination filesystem.
            staged_tmp = tmp_of(target)
            shutil.copyfile(str(source), str(staged_tmp))
            os.replace(str(staged_tmp), str(target))
            hand_to_owner(target)
            source.unlink()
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

    # The two network streams, same treatment: they rotate like LAUREL and each
    # line carries its own day, so they differ only in how that day is read.
    for stream, basename, day_of in (
        ("network", "network.log", network_day),
        ("attribution", "attribution.log", attribution_day),
        # connect.log opens each line "[<epoch>] EV ...", deliberately the same
        # shape conntrack emits, so it dates by the same slice.
        ("connect", "connect.log", network_day),
    ):
        files = rotated_files(NETWORK_DIR, basename)
        for day in bucket_stream(stream, files, day_of, today):
            raw = staged_raw(stream, day)
            if compress(raw, staged_archive(stream, day)):
                log(f"{stream} {day} archived ({raw.stat().st_size // 1048576} MB raw)")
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
        log(f"placed {moved} archive(s) in the archive")
    else:
        waiting = len(list(STAGING.glob("*.zst")))
        log(f"archive destination unavailable; {waiting} archive(s) held in {STAGING}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
