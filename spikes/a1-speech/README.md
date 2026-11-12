# A1 Speech spike — on-device file measurement

Standalone measurement for A1.01. It is **not** part of the app, it does not
open the microphone, and it does not change settings. It reads the synthetic
WAV corpus from `.build/voice-corpus` and feeds it in real time through
`SFSpeechAudioBufferRecognitionRequest` (the same streaming API the app will
use), forced to on-device recognition.

The speech-recognition permission is a user action. The tool does not request
it unless `--request-permission` is passed, so an accidental run cannot show a
system prompt.

## Prepare the corpus

```sh
python3 scripts/voice-corpus.py
```

This writes 20 WAV clips and `manifest.lock.json` to `.build/voice-corpus`.
The committed lock is `tests/fixtures/voice/manifest.lock.json`; verify it with:

```sh
python3 scripts/voice-corpus.py --verify \
  --lock tests/fixtures/voice/manifest.lock.json
```

## Check the device

```sh
sh spikes/a1-speech/build.sh
.build/a1-speech --check
```

`--check` only prints locale/on-device/authorization facts. It neither prompts
nor reads audio.

## Measure (requires the user at the Mac)

After agreeing to use macOS Speech, run:

```sh
.build/a1-speech --request-permission
python3 scripts/voice-score.py \
  --hypotheses .build/voice-corpus/hypotheses.json \
  --lock tests/fixtures/voice/manifest.lock.json --gate --verbose
```

The first clip is the cold observation; the p95 gate excludes it. Partial
times are measured from the WAV start, so they conservatively include the
0.25 s leading padding. A checkpoint is written after every clip; an
interrupted run keeps prior results.

## Limits

- Synthetic TTS is not a substitute for the manual real-microphone test in
  A1.05.
- The gate is clean WER ≤ 15%, warm p95 first partial ≤ 2 s, and zero silence
  insertions. Noisy WER is reported separately and is never merged into clean.
- If `ru-RU` is unavailable or on-device recognition is unsupported, the tool
  exits instead of using a network fallback.
- Hypotheses contain transcript text. Keep the output under `.build/` and do not
  attach it to app logs or commits.
