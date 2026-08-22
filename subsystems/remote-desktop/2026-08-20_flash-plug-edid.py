#!/usr/bin/env python3
"""Flash the WOIEYEK 4K120 dummy plug's EDID EEPROM over its DDC i2c bus.

Usage (root): flash-plug-edid.py <target-edid.bin>
  target = 2026-08-21_plug-edid-120-60-4k60.bin, the recommended image: both
             Mac-shaped timings plus the factory 4K60, all in DisplayID, which
             the adapter cannot strip,
           2026-08-21_plug-edid-3456x2234-120.bin for the 120-only DisplayID image,
           2026-08-20_plug-edid-3456x2234.bin for the 60-only CTA image,
           2026-08-20_plug-edid-original.bin to restore factory content.

Written 2026-08-20 because nvidia-drm rejects any mode not present in the
sink's EDID (see the sunshine design doc), so 3456x2234@60 has to live in
the plug itself. Both EDID variants sit beside this script; the original is
the recovery path and must stay committed.

Safety model:
- Only i2c buses whose adapter name contains "NVIDIA" are scanned; SMBus
  buses (DIMM SPD lives at the same 0x50 address) are never opened.
- A bus qualifies only if its full 128-byte base block equals the plug's
  known EDID (original or target base), so no other device can be written.
- Only differing bytes are written, each write carries its own offset, and
  a one-byte writability probe runs first; write-protected means untouched.
- A half-flashed state (bad checksum) is repaired by rerunning with either
  target.
"""
import fcntl, glob, os, sys, time

I2C_SLAVE = 0x0703
EDID_ADDR = 0x50
HERE = os.path.dirname(os.path.abspath(__file__))
ORIGINAL = os.path.join(HERE, "2026-08-20_plug-edid-original.bin")

def nvidia_buses():
    out = []
    for p in sorted(glob.glob("/sys/bus/i2c/devices/i2c-*/name")):
        n = int(p.split("/i2c-")[1].split("/")[0])
        with open(p) as f:
            if "NVIDIA" in f.read():
                out.append(n)
    return out

def read_block(fd, offset, length):
    os.write(fd, bytes([offset]))
    return os.read(fd, length)

def read_edid(fd, length=256):
    out = b""
    for off in range(0, length, 16):
        out += read_block(fd, off, 16)
    return out

def reprobe(original, target):
    # The plug has lived on an HDMI port and behind a DP adapter; match both.
    for c in glob.glob("/sys/class/drm/card*-HDMI-A-*") + glob.glob("/sys/class/drm/card*-DP-*"):
        try:
            edid = open(os.path.join(c, "edid"), "rb").read()
            if edid[0:128] in (original[0:128], target[0:128]):
                with open(os.path.join(c, "status"), "w") as f:
                    f.write("detect")
                print(f"reprobe triggered on {os.path.basename(c)}")
                return
        except OSError:
            continue
    print("no connector reprobe done - unplug and reseat the dongle to refresh")

def main():
    if len(sys.argv) != 2:
        sys.exit(f"usage: {sys.argv[0]} <target-edid.bin>")
    target = open(sys.argv[1], "rb").read()
    original = open(ORIGINAL, "rb").read()
    if len(target) != 256 or len(original) != 256:
        sys.exit("EDID files must be exactly 256 bytes")
    if sum(target[0:128]) % 256 or sum(target[128:256]) % 256:
        sys.exit("bad target checksum; refusing to flash")

    match = None
    buses = nvidia_buses()
    if not buses:
        sys.exit("no NVIDIA i2c adapters found")
    for n in buses:
        try:
            fd = os.open(f"/dev/i2c-{n}", os.O_RDWR)
        except OSError as e:
            print(f"i2c-{n}: open failed: {e}")
            continue
        try:
            fcntl.ioctl(fd, I2C_SLAVE, EDID_ADDR)
            base = read_edid(fd, 128)
        except OSError as e:
            print(f"i2c-{n}: no EDID readable ({e})")
            os.close(fd)
            continue
        ident = base[8:18].hex()
        if base in (original[0:128], target[0:128]):
            print(f"i2c-{n}: PLUG MATCH (ident {ident})")
            if match is not None:
                sys.exit("more than one matching bus; aborting")
            match = (n, fd)
        else:
            print(f"i2c-{n}: other device (ident {ident}), skipping")
            os.close(fd)

    if match is None:
        sys.exit("plug's EDID not found on any NVIDIA bus; nothing written")
    n, fd = match

    current = read_edid(fd)
    diffs = [i for i in range(256) if current[i] != target[i]]
    if not diffs:
        print("EEPROM already matches target; nothing to do")
        reprobe(original, target)
        return
    print(f"flashing {len(diffs)} bytes on i2c-{n}: {diffs}")

    # writability probe on one differing byte before committing to the rest. Behind the
    # DP-to-HDMI adapter the bridge NAKs writes outright (EIO) while passing reads, so
    # a thrown write means the same thing a silently-dropped one does: seat the plug
    # directly in an HDMI port to flash it.
    probe = diffs[-1]
    try:
        os.write(fd, bytes([probe, target[probe]]))
    except OSError as e:
        sys.exit(f"probe write failed ({e}): bus does not carry writes to the EEPROM; "
                 "nothing changed. Flash with the plug seated directly in an HDMI port.")
    time.sleep(0.02)
    if read_block(fd, probe, 1)[0] != target[probe]:
        sys.exit(f"byte {probe} did not take: EEPROM is write-protected; nothing changed")
    print(f"writability probe on byte {probe}: ok")

    for i in diffs:
        os.write(fd, bytes([i, target[i]]))
        time.sleep(0.02)

    back = read_edid(fd)
    bad = [i for i in range(256) if back[i] != target[i]]
    if bad:
        print(f"verify failed at {bad}; retrying once")
        for i in bad:
            os.write(fd, bytes([i, target[i]]))
            time.sleep(0.05)
        back = read_edid(fd)
        bad = [i for i in range(256) if back[i] != target[i]]
        if bad:
            sys.exit(f"STILL MISMATCHED at {bad} - rerun with {ORIGINAL} to restore")
    print("flash verified: EEPROM matches target")
    reprobe(original, target)

main()
