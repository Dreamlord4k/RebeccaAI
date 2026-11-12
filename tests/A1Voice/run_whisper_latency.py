#!/usr/bin/env python3
"""Measure first-partial latency and RAM for a loaded whisper-server.

A1's latency gate is "first partial after the end of the first speech phrase".
whisper.cpp has no native incremental callback in the CLI, so this harness feeds
the first phrase segment to a long-lived whisper-server (model loaded once),
measures the response, and records server RSS. A simple energy VAD prevents
silence clips from reaching the model, which is the capture-layer silence gate.

This is a test harness, not app code.
"""

from __future__ import annotations

import argparse
import array
import hashlib
import json
import math
import socket
import subprocess
import sys
import threading
import time
import uuid
import wave
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
LOCK = ROOT / "tests" / "fixtures" / "voice" / "manifest.lock.json"
AUDIO = ROOT / ".build" / "voice-corpus"
DEFAULT_OUT = ROOT / ".build" / "a1-whisper"
FRAME_SECONDS = 0.02


def sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def read_wav(path: Path) -> tuple[list[int], int]:
    with wave.open(str(path), "rb") as source:
        if source.getnchannels() != 1 or source.getsampwidth() != 2:
            raise SystemExit(f"{path}: expected mono 16-bit WAV")
        rate = source.getframerate()
        data = source.readframes(source.getnframes())
    samples = array.array("h")
    samples.frombytes(data)
    if sys.byteorder != "little":
        samples.byteswap()
    return list(samples), rate


def write_wav(path: Path, samples: list[int], rate: int) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    with wave.open(str(path), "wb") as target:
        target.setnchannels(1)
        target.setsampwidth(2)
        target.setframerate(rate)
        target.writeframes(array.array("h", samples).tobytes())


def frame_rms(samples: list[int], start: int, end: int) -> float:
    if end <= start:
        return 0.0
    return math.sqrt(sum(value * value for value in samples[start:end]) /
                     (end - start))


def find_first_phrase(samples: list[int], rate: int) -> tuple[int, int] | None:
    frame = max(1, int(rate * FRAME_SECONDS))
    levels = [frame_rms(samples, i, min(i + frame, len(samples)))
              for i in range(0, len(samples), frame)]
    if not levels:
        return None
    lead = levels[:max(1, int(0.25 / FRAME_SECONDS))]
    noise = sorted(lead)[len(lead) // 2]
    threshold = max(noise * 3.5, 500.0)
    speech_start = None
    for index in range(len(levels) - 2):
        if levels[index] > threshold and levels[index + 1] > threshold * 0.8:
            speech_start = index
            break
    if speech_start is None:
        return None
    silence_run = max(3, int(0.15 / FRAME_SECONDS))
    for index in range(speech_start + 2, len(levels) - silence_run):
        if all(level < threshold * 0.7 for level in levels[index:index + silence_run]):
            end_sample = min(len(samples), (index + silence_run) * frame)
            return speech_start * frame, end_sample
    return speech_start * frame, len(samples)


def wait_ready(port: int, process: subprocess.Popen, timeout: float) -> float:
    started = time.perf_counter()
    deadline = started + timeout
    while time.perf_counter() < deadline:
        if process.poll() is not None:
            raise SystemExit(f"whisper-server exited with {process.returncode}")
        try:
            with socket.create_connection(("127.0.0.1", port), timeout=0.5):
                return time.perf_counter() - started
        except OSError:
            time.sleep(0.1)
    raise SystemExit(f"whisper-server did not listen on port {port}")


def rss_bytes(pid: int) -> int | None:
    try:
        value = subprocess.check_output(
            ["ps", "-o", "rss=", "-p", str(pid)], text=True).strip()
        return int(value) * 1024 if value else None
    except (subprocess.CalledProcessError, ValueError):
        return None


class RssSampler:
    def __init__(self, pid: int) -> None:
        self.pid = pid
        self.values: list[int] = []
        self._stop = threading.Event()
        self._thread = threading.Thread(target=self._run, daemon=True)

    def start(self) -> None:
        self._thread.start()

    def stop(self) -> None:
        self._stop.set()
        self._thread.join(timeout=2)

    def _run(self) -> None:
        while not self._stop.is_set():
            value = rss_bytes(self.pid)
            if value:
                self.values.append(value)
            self._stop.wait(0.1)


def inference(port: int, wav_path: Path) -> tuple[dict, float]:
    command = [
        "curl", "-sS", "--fail", "--max-time", "120", "-X", "POST",
        f"http://127.0.0.1:{port}/inference",
        "-F", f"file=@{wav_path}",
        "-F", "response_format=json",
        "-F", "temperature=0.0",
    ]
    started = time.perf_counter()
    completed = subprocess.run(command, capture_output=True, text=True,
                               timeout=130, check=False)
    elapsed = time.perf_counter() - started
    if completed.returncode != 0:
        raise RuntimeError(
            f"inference exit {completed.returncode}: "
            f"{completed.stderr.strip()[:300] or completed.stdout.strip()[:300]}")
    return json.loads(completed.stdout), elapsed


def p95(values: list[float]) -> float | None:
    if not values:
        return None
    ordered = sorted(values)
    return ordered[max(0, math.ceil(0.95 * len(ordered)) - 1)]


def run_model(args, lock: dict, out_dir: Path) -> int:
    model = args.model.resolve()
    if not model.exists():
        raise SystemExit(f"model not found: {model}")
    model_out = out_dir / args.name
    model_out.mkdir(parents=True, exist_ok=True)
    segments = model_out / "segments"
    log_path = model_out / "server.log"
    port = args.port
    command = [
        "whisper-server", "-m", str(model), "-l", "ru", "-nt",
        "--host", "127.0.0.1", "--port", str(port),
    ]
    print(f"starting: {' '.join(command)}")
    with log_path.open("w") as log:
        process = subprocess.Popen(command, stdout=log, stderr=subprocess.STDOUT)
    sampler = RssSampler(process.pid)
    rows = []
    try:
        startup = wait_ready(port, process, args.startup_timeout)
        rss_after_load = rss_bytes(process.pid)
        sampler.start()
        speech_clips = [clip for clip in lock["clips"]
                        if not clip.get("text", "").strip() == ""]
        for position, clip in enumerate(speech_clips, 1):
            audio_path = args.audio_dir / clip["wav"]
            samples, rate = read_wav(audio_path)
            phrase = find_first_phrase(samples, rate)
            if phrase is None:
                print(f"{position:02d} {clip['id']} SKIP (no speech detected)")
                rows.append({"id": clip["id"], "requestID": str(uuid.uuid4()),
                             "final": None, "partials": [], "firstPartialSeconds": None,
                             "finalSeconds": None, "speechEndSeconds": None,
                             "error": "VAD found no speech"})
                continue
            start_sample, end_sample = phrase
            segment = samples[max(0, start_sample - int(rate * 0.05)):
                             min(len(samples), end_sample + int(rate * 0.2))]
            segment_path = segments / f"{clip['id']}-first.wav"
            write_wav(segment_path, segment, rate)
            try:
                result, elapsed = inference(port, segment_path)
                text = (result.get("text") or "").strip() or None
                error = None
            except Exception as exception:  # noqa: BLE001 - harness reports
                text = None
                elapsed = None
                error = str(exception)
            rows.append({
                "id": clip["id"],
                "requestID": str(uuid.uuid4()),
                "final": text,
                "partials": [{"text": text, "elapsedSeconds": elapsed}] if text else [],
                "firstPartialSeconds": elapsed,
                "finalSeconds": elapsed,
                "speechEndSeconds": end_sample / rate,
                "error": error,
            })
            shown = repr(text[:100]) if text else "<empty>"
            print(f"{position:02d} {clip['id']} end={end_sample / rate:.2f}s "
                  f"first={elapsed if elapsed is None else f'{elapsed:.3f}s'} {shown}"
                  + (f" error={error}" if error else ""))

        # Silence clips: VAD must prevent any ASR call and any insertion.
        for clip in lock["clips"]:
            if clip.get("text", "").strip():
                continue
            samples, rate = read_wav(args.audio_dir / clip["wav"])
            phrase = find_first_phrase(samples, rate)
            rows.append({
                "id": clip["id"],
                "requestID": str(uuid.uuid4()),
                "final": None,
                "partials": [],
                "firstPartialSeconds": None,
                "finalSeconds": None,
                "speechEndSeconds": None,
                "error": None if phrase is None else "VAD detected speech in silence clip",
            })
            print(f"silence {clip['id']}: "
                  f"{'PASS (not sent)' if phrase is None else 'FAIL (VAD speech)'}")
    finally:
        sampler.stop()
        process.terminate()
        try:
            process.wait(timeout=10)
        except subprocess.TimeoutExpired:
            process.kill()
            process.wait(timeout=5)

    speech_rows = [row for row in rows if row["final"] is not None]
    partials = [row["firstPartialSeconds"] for row in speech_rows
                if row["firstPartialSeconds"] is not None]
    warm = partials[1:]
    cold = partials[0] if partials else None
    rss_values = sampler.values + ([rss_after_load] if rss_after_load else [])
    result = {
        "model": args.name,
        "modelPath": str(model),
        "sha256": sha256(model),
        "runID": str(uuid.uuid4()),
        "startupSeconds": startup,
        "coldFirstPartialSeconds": cold,
        "warmP95FirstPartialSeconds": p95(warm),
        "warmPartials": warm,
        "speechClips": len(speech_rows),
        "silenceInsertions": sum(1 for row in rows
                                 if row["id"] in {c["id"] for c in lock["clips"]
                                                  if not c.get("text", "").strip()}
                                 and row["final"]),
        "maxRSSBytes": max(rss_values) if rss_values else None,
        "steadyRSSBytes": rss_after_load,
        "rows": rows,
    }
    (model_out / "latency.json").write_text(
        json.dumps(result, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(f"startup: {startup:.2f}s; cold: {cold}; warm p95: {result['warmP95FirstPartialSeconds']}")
    print(f"max RSS: {result['maxRSSBytes']}; latency: {model_out / 'latency.json'}")
    return 0


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--model", type=Path, required=True)
    parser.add_argument("--name", required=True)
    parser.add_argument("--out", type=Path, default=DEFAULT_OUT)
    parser.add_argument("--lock", type=Path, default=LOCK)
    parser.add_argument("--audio-dir", type=Path, default=AUDIO)
    parser.add_argument("--port", type=int, default=18081)
    parser.add_argument("--startup-timeout", type=float, default=120.0)
    args = parser.parse_args()
    lock = json.loads(args.lock.read_text(encoding="utf-8"))
    return run_model(args, lock, args.out.resolve())


if __name__ == "__main__":
    sys.exit(main())
