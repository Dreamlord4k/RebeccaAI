#!/usr/bin/env python3
"""Generate and verify the fixed A1 Russian dictation corpus.

The corpus text lives in tests/fixtures/voice/corpus.json. This script writes
16 kHz mono WAV clips and a manifest.lock.json with normalized expected text,
duration and SHA-256. Synthetic TTS audio is a reproducible regression fixture;
it does not replace the manual real-microphone acceptance checks.

Usage:
  python3 scripts/voice-corpus.py [--out DIR] [--voice NAME]
  python3 scripts/voice-corpus.py --verify [--out DIR]
  python3 scripts/voice-corpus.py --normalize "Текст 9:30"
"""

from __future__ import annotations

import argparse
import hashlib
import json
import math
import random
import re
import shutil
import subprocess
import sys
import wave
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
CORPUS = ROOT / "tests" / "fixtures" / "voice" / "corpus.json"
DEFAULT_OUT = ROOT / ".build" / "voice-corpus"
SAMPLE_RATE = 16000
CLIP_SECONDS = 6.0

ONES = [
    "ноль", "один", "два", "три", "четыре", "пять", "шесть", "семь", "восемь",
    "девять", "десять", "одиннадцать", "двенадцать", "тринадцать", "четырнадцать",
    "пятнадцать", "шестнадцать", "семнадцать", "восемнадцать", "девятнадцать",
]
TENS = ["", "", "двадцать", "тридцать", "сорок", "пятьдесят", "шестьдесят",
        "семьдесят", "восемьдесят", "девяносто"]
HUNDREDS = ["", "сто", "двести", "триста", "четыреста", "пятьсот", "шестьсот",
            "семьсот", "восемьсот", "девятьсот"]


def number_words(value: int) -> str:
    if value < 0:
        return "минус " + number_words(-value)
    if value < 20:
        return ONES[value]
    if value < 100:
        rest = value % 10
        return TENS[value // 10] + ((" " + ONES[rest]) if rest else "")
    if value < 1000:
        rest = value % 100
        return HUNDREDS[value // 100] + ((" " + number_words(rest)) if rest else "")
    if value < 1_000_000:
        rest = value % 1000
        return number_words(value // 1000) + " тысяча" + ((" " + number_words(rest)) if rest else "")
    return " ".join(ONES[int(d)] for d in str(value))


def normalize(text: str) -> str:
    """Canonical form for WER comparison. Applied before any engine answer."""
    text = text.lower().replace("ё", "е")

    def clock(match: re.Match[str]) -> str:
        hour, minute = int(match.group(1)), int(match.group(2))
        return number_words(hour) + " " + number_words(minute)

    text = re.sub(r"(?<!\d)(\d{1,2}):(\d{2})(?!\d)", clock, text)
    text = re.sub(r"\d+", lambda m: number_words(int(m.group(0))), text)
    text = re.sub(r"[^a-zа-я\s]", " ", text)
    return re.sub(r"\s+", " ", text).strip()


def read_wav(path: Path) -> tuple[list[int], int]:
    with wave.open(str(path), "rb") as src:
        if src.getnchannels() != 1 or src.getsampwidth() != 2:
            raise SystemExit(f"{path}: expected mono 16-bit WAV")
        rate = src.getframerate()
        data = src.readframes(src.getnframes())
    samples = [int.from_bytes(data[i:i + 2], "little", signed=True)
               for i in range(0, len(data), 2)]
    return samples, rate


def write_wav(path: Path, samples: list[int], rate: int = SAMPLE_RATE) -> None:
    clipped = [max(-32768, min(32767, s)) for s in samples]
    with wave.open(str(path), "wb") as dst:
        dst.setnchannels(1)
        dst.setsampwidth(2)
        dst.setframerate(rate)
        dst.writeframes(b"".join(s.to_bytes(2, "little", signed=True) for s in clipped))


def rms(samples: list[int]) -> float:
    if not samples:
        return 0.0
    return math.sqrt(sum(s * s for s in samples) / len(samples))


def mix_noise(samples: list[int], snr_db: float, seed: int) -> list[int]:
    """Add deterministic white noise. For silence text, emit noise only."""
    rng = random.Random(seed)
    noise = [rng.uniform(-1.0, 1.0) for _ in samples]
    signal_rms = rms(samples)
    if signal_rms == 0:
        noise_rms = 32768 * 0.01
    else:
        noise_rms = signal_rms / (10 ** (snr_db / 20))
    noise_rms_value = rms(noise) or 1.0
    scale = noise_rms / noise_rms_value
    return [int(s + n * scale) for s, n in zip(samples, noise)]


def synthesize(clip: dict, out: Path, voice: str) -> Path:
    target = out / f"{clip['id']}.wav"
    text = clip.get("text", "")
    if not text:
        samples = [0] * int(SAMPLE_RATE * float(clip.get("silence_seconds", CLIP_SECONDS)))
        if "noise" in clip.get("tags", []):
            samples = mix_noise(samples, float(clip.get("noise_snr_db", 12.0)),
                                int(clip.get("noise_seed", 1)))
        write_wav(target, samples)
        return target

    aiff = out / f"{clip['id']}.aiff"
    try:
        subprocess.run(
            ["say", "-v", voice, "-r", "180", "-o", str(aiff), text],
            check=True, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE,
        )
        subprocess.run(
            ["afconvert", "-f", "WAVE", "-d", "LEI16@16000", "-c", "1",
             str(aiff), str(target)],
            check=True, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE,
        )
    except FileNotFoundError as error:
        raise SystemExit(f"missing macOS tool: {error.filename}") from error
    except subprocess.CalledProcessError as error:
        detail = error.stderr.decode("utf-8", "replace").strip()
        raise SystemExit(f"say/afconvert failed for {clip['id']}: {detail}") from error
    finally:
        aiff.unlink(missing_ok=True)

    samples, rate = read_wav(target)
    if rate != SAMPLE_RATE:
        raise SystemExit(f"{target}: expected {SAMPLE_RATE} Hz, got {rate}")
    pad = [0] * int(SAMPLE_RATE * 0.25)
    samples = pad + samples + pad
    if "noise" in clip.get("tags", []):
        samples = mix_noise(samples, float(clip.get("noise_snr_db", 12.0)),
                            int(clip.get("noise_seed", 1)))
    write_wav(target, samples)
    return target


def build_lock(corpus: dict, out: Path, voice: str) -> dict:
    clips = []
    for clip in corpus["clips"]:
        wav = out / f"{clip['id']}.wav"
        if not wav.exists():
            raise SystemExit(f"missing generated clip: {wav}")
        samples, rate = read_wav(wav)
        payload = wav.read_bytes()
        clips.append({
            "id": clip["id"],
            "tags": clip["tags"],
            "text": clip.get("text", ""),
            "expected_normalized": normalize(clip.get("text", "")),
            "wav": wav.name,
            "sha256": hashlib.sha256(payload).hexdigest(),
            "sample_rate": rate,
            "duration_seconds": round(len(samples) / rate, 3),
        })
    return {
        "version": 1,
        "corpus": "tests/fixtures/voice/corpus.json",
        "generator": "scripts/voice-corpus.py",
        "locale": corpus["locale"],
        "voice": voice,
        "clips": clips,
    }


def validate_corpus(corpus: dict) -> None:
    clips = corpus.get("clips", [])
    if len(clips) != 20:
        raise SystemExit(f"expected 20 clips, got {len(clips)}")
    ids = [c.get("id") for c in clips]
    if len(set(ids)) != 20:
        raise SystemExit("clip ids are not unique")
    tags = {tag for clip in clips for tag in clip.get("tags", [])}
    for required in ("numbers", "terms", "silence", "noise"):
        if required not in tags:
            raise SystemExit(f"corpus is missing required tag: {required}")


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--out", type=Path, default=DEFAULT_OUT)
    parser.add_argument("--voice", default="Milena")
    parser.add_argument("--verify", action="store_true")
    parser.add_argument("--lock", type=Path, help="lock file for --verify")
    parser.add_argument("--normalize", metavar="TEXT")
    args = parser.parse_args()

    if args.normalize is not None:
        print(normalize(args.normalize))
        return 0

    corpus = json.loads(CORPUS.read_text(encoding="utf-8"))
    validate_corpus(corpus)
    out = args.out.resolve()
    out.mkdir(parents=True, exist_ok=True)

    if args.verify:
        lock_path = (args.lock or (out / "manifest.lock.json")).resolve()
        if not lock_path.exists():
            raise SystemExit(f"missing {lock_path}; generate the corpus first")
        expected = json.loads(lock_path.read_text(encoding="utf-8"))
        actual = build_lock(corpus, out, expected.get("voice", args.voice))
        if actual != expected:
            for left, right in zip(expected["clips"], actual["clips"]):
                for key in ("sha256", "duration_seconds", "expected_normalized"):
                    if left.get(key) != right.get(key):
                        print(f"FAIL {left['id']} {key}: {left.get(key)} != {right.get(key)}")
            raise SystemExit("corpus verification FAILED")
        print(f"PASS corpus verified: {len(actual['clips'])} clips")
        return 0

    if shutil.which("say") is None:
        raise SystemExit("macOS `say` is required")
    for clip in corpus["clips"]:
        synthesize(clip, out, args.voice)
    lock = build_lock(corpus, out, args.voice)
    lock_path = out / "manifest.lock.json"
    lock_path.write_text(json.dumps(lock, ensure_ascii=False, indent=2) + "\n",
                         encoding="utf-8")
    print(f"generated {len(lock['clips'])} clips in {out}")
    print(f"lock: {lock_path}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
