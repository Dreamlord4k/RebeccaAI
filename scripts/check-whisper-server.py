#!/usr/bin/env python3
"""Warm the local Whisper runtime and preserve its startup diagnostics in CI."""

from __future__ import annotations

import socket
import subprocess
import sys
import time
import urllib.error
import urllib.request
from pathlib import Path


ROOT = Path(__file__).resolve().parent.parent
MODEL = ROOT / ".build/whisper-models/bond005-q8_0.bin"
SERVER = Path("/opt/homebrew/bin/whisper-server")
LOG = ROOT / ".build/whisper-startup.log"


def fail(message: str) -> int:
    print(f"FAIL whisper startup: {message}", file=sys.stderr)
    if LOG.exists():
        for line in LOG.read_text(errors="replace").splitlines()[-25:]:
            print(line, file=sys.stderr)
    return 1


def main() -> int:
    if not SERVER.is_file() or not MODEL.is_file():
        return fail("runtime or model is missing")
    LOG.parent.mkdir(parents=True, exist_ok=True)
    with socket.socket() as listener:
        listener.bind(("127.0.0.1", 0))
        port = listener.getsockname()[1]
    started = time.monotonic()
    with LOG.open("wb") as output:
        process = subprocess.Popen(
            [str(SERVER), "-m", str(MODEL), "-l", "ru", "-nt",
             "--host", "127.0.0.1", "--port", str(port)],
            stdin=subprocess.DEVNULL, stdout=output, stderr=subprocess.STDOUT,
        )
        try:
            while time.monotonic() - started < 90:
                if process.poll() is not None:
                    return fail(f"process exited with {process.returncode}")
                try:
                    with urllib.request.urlopen(f"http://127.0.0.1:{port}/", timeout=1) as response:
                        if response.status == 200:
                            print(f"PASS whisper startup: {time.monotonic() - started:.1f}s")
                            return 0
                except (OSError, urllib.error.URLError):
                    time.sleep(0.25)
            return fail("server did not become ready within 90s")
        finally:
            if process.poll() is None:
                process.terminate()
                try:
                    process.wait(timeout=5)
                except subprocess.TimeoutExpired:
                    process.kill()
                    process.wait(timeout=5)


if __name__ == "__main__":
    sys.exit(main())
