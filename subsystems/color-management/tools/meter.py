#!/usr/bin/env python3
"""One spotread session, spoken to over a pty.

Shared by measure-paced.py and measure-server.py. spotread only flushes its log
on a clean exit, so close() always sends 'q' rather than killing the process.
"""

import os
import pty
import re
import select
import time

PROMPT = re.compile(r"any other key to take a reading:")
RESULT = re.compile(r"Result is XYZ:\s*([-\d.]+)\s+([-\d.]+)\s+([-\d.]+)")


def spotread_argv(out, dtype="l", avg="a"):
    argv = ["spotread", "-e", "-x", "-y", dtype]
    if avg:
        argv += ["-Y", avg]
    argv.append(out)
    return argv


class Meter:
    def __init__(self, argv, debug_path):
        self.debug = open(debug_path, "w")
        self.pid, self.fd = pty.fork()
        if self.pid == 0:
            os.execvp(argv[0], argv)
        self.buf = ""

    def _pump(self, pattern, timeout):
        deadline = time.time() + timeout
        while time.time() < deadline:
            m = pattern.search(self.buf)
            if m:
                self.buf = self.buf[m.end():]
                return m
            r, _, _ = select.select([self.fd], [], [], 0.2)
            if not r:
                continue
            try:
                chunk = os.read(self.fd, 4096).decode(errors="replace")
            except OSError:
                break
            if not chunk:
                break
            self.buf += chunk
            self.debug.write(chunk)
            self.debug.flush()
        return None

    def wait_ready(self, timeout=30):
        if not self._pump(PROMPT, timeout):
            raise RuntimeError(
                "spotread never showed its prompt. Tail of what it said:\n"
                + self.buf[-800:])

    def read(self, timeout=60):
        os.write(self.fd, b"\n")
        m = self._pump(RESULT, timeout)
        if not m:
            raise RuntimeError(
                "no reading came back. Tail of what spotread said:\n"
                + self.buf[-800:])
        xyz = tuple(float(v) for v in m.groups())
        self._pump(PROMPT, 15)
        return xyz

    def close(self):
        try:
            os.write(self.fd, b"q\n")
            time.sleep(1.5)
        except OSError:
            pass
        try:
            os.waitpid(self.pid, os.WNOHANG)
        except OSError:
            pass
        self.debug.close()
