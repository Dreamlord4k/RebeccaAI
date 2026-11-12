#!/usr/bin/env python3
"""Measure bond005 dictation latency while the configured chat model generates.

A1.01 requires a concurrent-chat policy, not a silent model unload. This test
starts one real local Ollama chat (gemma4:e4b, the actual configured model),
waits for the first token, then sends first-phrase segments to whisper-server.
It records only timings and counts; generated chat text is not saved.
"""

from __future__ import annotations

import argparse
import http.client
import json
import subprocess
import sys
import threading
import time
import uuid
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tests" / "A1Voice"))
import run_whisper_latency as lat  # noqa: E402

LOCK = ROOT / "tests" / "fixtures" / "voice" / "manifest.lock.json"
AUDIO = ROOT / ".build" / "voice-corpus"
OUT = ROOT / ".build" / "a1-whisper"


class ChatLoad:
    def __init__(self, model: str, port: int = 11434, num_predict: int = 1024) -> None:
        self.model = model
        self.port = port
        self.num_predict = num_predict
        self.first_token = threading.Event()
        self.done = threading.Event()
        self.error: str | None = None
        self.chunks = 0
        self.started = time.perf_counter()
        self.thread = threading.Thread(target=self._run, daemon=True)

    def start(self) -> None:
        self.thread.start()

    def _run(self) -> None:
        payload = json.dumps({
            "model": self.model,
            "stream": True,
            "think": False,
            "messages": [{
                "role": "user",
                "content": "Напиши развёрнутый текст о принципах локальных ассистентов, "
                           "не короче восьмисот слов.",
            }],
            "options": {"num_predict": self.num_predict, "num_ctx": 8192,
                        "temperature": 0.7},
        }).encode()
        connection = http.client.HTTPConnection("127.0.0.1", self.port, timeout=180)
        try:
            connection.request("POST", "/api/chat", body=payload,
                               headers={"Content-Type": "application/json"})
            response = connection.getresponse()
            if response.status != 200:
                self.error = f"HTTP {response.status}"
                return
            while True:
                line = response.readline()
                if not line:
                    break
                try:
                    event = json.loads(line)
                except json.JSONDecodeError:
                    continue
                content = event.get("message", {}).get("content", "")
                if content:
                    self.chunks += 1
                    self.first_token.set()
                if event.get("done"):
                    break
        except Exception as exception:  # noqa: BLE001 - harness reports
            self.error = str(exception)
        finally:
            try:
                connection.close()
            except Exception:  # noqa: BLE001
                pass
            self.done.set()


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--model", type=Path, required=True)
    parser.add_argument("--name", required=True)
    parser.add_argument("--chat-model", default="gemma4:e4b")
    parser.add_argument("--port", type=int, default=18082)
    parser.add_argument("--chat-port", type=int, default=11434)
    parser.add_argument("--limit", type=int)
    args = parser.parse_args()

    model = args.model.resolve()
    lock = json.loads(LOCK.read_text(encoding="utf-8"))
    model_out = OUT / f"{args.name}-concurrent"
    model_out.mkdir(parents=True, exist_ok=True)
    log_path = model_out / "server.log"
    command = [
        "whisper-server", "-m", str(model), "-l", "ru", "-nt",
        "--host", "127.0.0.1", "--port", str(args.port),
    ]
    print("starting whisper-server")
    with log_path.open("w") as log:
        process = subprocess.Popen(command, stdout=log, stderr=subprocess.STDOUT)
    sampler = lat.RssSampler(process.pid)
    rows = []
    chat = ChatLoad(args.chat_model, port=args.chat_port)
    try:
        startup = lat.wait_ready(args.port, process, 120)
        sampler.start()
        print(f"whisper ready in {startup:.2f}s; starting chat {args.chat_model}")
        chat.start()
        if not chat.first_token.wait(180):
            raise SystemExit(f"chat model did not produce a token: {chat.error}")
        print(f"chat first token after {time.perf_counter() - chat.started:.2f}s")
        speech = [clip for clip in lock["clips"] if clip.get("text", "").strip()]
        if args.limit:
            speech = speech[:args.limit]
        for position, clip in enumerate(speech, 1):
            if chat.done.is_set():
                print("chat finished before this clip; stopping concurrent rows")
                break
            samples, rate = lat.read_wav(AUDIO / clip["wav"])
            phrase = lat.find_first_phrase(samples, rate)
            if phrase is None:
                continue
            start, end = phrase
            segment = samples[max(0, start - int(rate * 0.05)):
                             min(len(samples), end + int(rate * 0.2))]
            path = model_out / f"{clip['id']}-first.wav"
            lat.write_wav(path, segment, rate)
            result, elapsed = lat.inference(args.port, path)
            text = (result.get("text") or "").strip() or None
            rows.append({
                "id": clip["id"],
                "requestID": str(uuid.uuid4()),
                "text": text,
                "firstPartialSeconds": elapsed,
                "chatActive": not chat.done.is_set(),
            })
            print(f"{position:02d} {clip['id']} {elapsed:.3f}s "
                  f"chat={'active' if not chat.done.is_set() else 'done'}")
    finally:
        sampler.stop()
        chat.done.wait(timeout=5)
        process.terminate()
        try:
            process.wait(timeout=10)
        except subprocess.TimeoutExpired:
            process.kill()
            process.wait(timeout=5)

    values = [row["firstPartialSeconds"] for row in rows if row["chatActive"]]
    warm = values[1:] if len(values) > 1 else values
    result = {
        "model": args.name,
        "modelPath": str(model),
        "sha256": lat.sha256(model),
        "chatModel": args.chat_model,
        "chatError": chat.error,
        "chatChunks": chat.chunks,
        "chatSeconds": time.perf_counter() - chat.started,
        "startupSeconds": startup,
        "concurrentSamples": len(values),
        "concurrentColdSeconds": values[0] if values else None,
        "concurrentWarmP95Seconds": lat.p95(warm),
        "maxRSSBytes": max(sampler.values) if sampler.values else None,
        "rows": rows,
    }
    (model_out / "concurrent.json").write_text(
        json.dumps(result, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(f"chat chunks: {chat.chunks}; error: {chat.error}")
    print(f"concurrent samples: {len(values)}; warm p95: {result['concurrentWarmP95Seconds']}")
    print(f"max RSS: {result['maxRSSBytes']}; output: {model_out / 'concurrent.json'}")
    return 0 if result["concurrentWarmP95Seconds"] is not None else 1


if __name__ == "__main__":
    sys.exit(main())
