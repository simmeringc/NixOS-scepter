#!/usr/bin/env python3
"""Read the CTM currently programmed on every DRM CRTC, and say whether it is identity.

Why this exists: atomic DRM properties persist until something overwrites them, and a
compositor is not obliged to reset a CTM it did not set. Boot a different compositor with
our sRGB clamp still programmed and every measurement is that compositor stacked on top of
our correction, with nothing on screen to say so. This is the check that catches it.

Reading a property blob needs no DRM master, so this works from any session, including
while another compositor owns the card. The card number drifts across boots, so every
/dev/dri/card* is scanned rather than one being assumed.

Usage:  python3 read-ctm.py            # all CRTCs on all cards
Exit 0 if every CRTC is identity or has no CTM, 1 if any CTM is programmed.
"""
import ctypes, fcntl, glob, os, struct, sys

DRM_IOCTL_MODE_GETRESOURCES     = 0xC04064A0
DRM_IOCTL_MODE_GETPROPERTY      = 0xC04064AA
DRM_IOCTL_MODE_GETPROPBLOB      = 0xC01064AC
DRM_IOCTL_MODE_OBJ_GETPROPERTIES= 0xC02064B9
DRM_MODE_OBJECT_CRTC            = 0xCCCCCCCC

def _buf(n):
    b = ctypes.create_string_buffer(n)
    return b, ctypes.addressof(b)

def crtcs(fd):
    r = bytearray(64)
    fcntl.ioctl(fd, DRM_IOCTL_MODE_GETRESOURCES, r)
    n = struct.unpack_from("<I", r, 36)[0]          # count_crtcs
    if not n:
        return []
    b, addr = _buf(n * 4)
    struct.pack_into("<Q", r, 8, addr)              # crtc_id_ptr
    # The kernel fills EVERY list whose count is non-zero, so a null fb/connector/encoder
    # pointer beside a non-zero count is EFAULT. Zero the counts we are not asking for
    # rather than allocating three buffers to throw away.
    struct.pack_into("<I", r, 32, 0)                # count_fbs
    struct.pack_into("<I", r, 40, 0)                # count_connectors
    struct.pack_into("<I", r, 44, 0)                # count_encoders
    fcntl.ioctl(fd, DRM_IOCTL_MODE_GETRESOURCES, r)
    return list(struct.unpack_from(f"<{n}I", b.raw, 0))

def props(fd, obj_id):
    r = bytearray(32)
    struct.pack_into("<II", r, 16, 0, obj_id)
    struct.pack_into("<I", r, 24, DRM_MODE_OBJECT_CRTC)
    fcntl.ioctl(fd, DRM_IOCTL_MODE_OBJ_GETPROPERTIES, r)
    n = struct.unpack_from("<I", r, 16)[0]
    if not n:
        return {}
    pb, pa = _buf(n * 4)
    vb, va = _buf(n * 8)
    struct.pack_into("<QQ", r, 0, pa, va)
    fcntl.ioctl(fd, DRM_IOCTL_MODE_OBJ_GETPROPERTIES, r)
    ids = struct.unpack_from(f"<{n}I", pb.raw, 0)
    vals = struct.unpack_from(f"<{n}Q", vb.raw, 0)
    out = {}
    for pid, val in zip(ids, vals):
        g = bytearray(64)
        struct.pack_into("<I", g, 16, pid)
        try:
            fcntl.ioctl(fd, DRM_IOCTL_MODE_GETPROPERTY, g)
        except OSError:
            continue
        name = bytes(g[24:56]).split(b"\0")[0].decode("latin1")
        out[name] = val
    return out

def blob(fd, blob_id):
    g = bytearray(16)
    struct.pack_into("<I", g, 0, blob_id)
    fcntl.ioctl(fd, DRM_IOCTL_MODE_GETPROPBLOB, g)
    ln = struct.unpack_from("<I", g, 4)[0]
    if not ln:
        return b""
    b, addr = _buf(ln)
    struct.pack_into("<Q", g, 8, addr)
    fcntl.ioctl(fd, DRM_IOCTL_MODE_GETPROPBLOB, g)
    return b.raw[:ln]

def decode(raw):
    """9 x S31.32 sign-magnitude, row-major. Bit 63 is the sign, not two's complement."""
    vals = struct.unpack("<9Q", raw[:72])
    out = []
    for v in vals:
        mag = (v & ((1 << 63) - 1)) / float(1 << 32)
        out.append(-mag if v >> 63 else mag)
    return out

IDENT = [1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0]

def main():
    found_any = False
    programmed = False
    for card in sorted(glob.glob("/dev/dri/card*")):
        try:
            fd = os.open(card, os.O_RDWR)
        except OSError as e:
            print(f"  {card}: cannot open ({e.strerror})")
            continue
        try:
            for c in crtcs(fd):
                p = props(fd, c)
                if "CTM" not in p:
                    continue
                found_any = True
                bid = p["CTM"]
                if bid == 0:
                    print(f"  {card} CRTC {c}: no CTM blob  ->  IDENTITY (nothing programmed)")
                    continue
                m = decode(blob(fd, bid))
                same = all(abs(a - b) < 1e-9 for a, b in zip(m, IDENT))
                tag = "IDENTITY" if same else "*** A CTM IS PROGRAMMED ***"
                print(f"  {card} CRTC {c}: blob {bid}  ->  {tag}")
                for r in range(3):
                    print("      " + "  ".join(f"{m[r*3+i]:+.6f}" for i in range(3)))
                if not same:
                    programmed = True
        finally:
            os.close(fd)
    if not found_any:
        print("  no CRTC exposed a CTM property on any card")
    print()
    print("  RESULT: " + ("a CTM is live on at least one CRTC — do NOT measure another "
                          "compositor until it is cleared" if programmed else
                          "no CTM programmed anywhere — safe to measure"))
    return 1 if programmed else 0

if __name__ == "__main__":
    sys.exit(main())
