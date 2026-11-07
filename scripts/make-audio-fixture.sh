#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
OUT=${1:-"$ROOT/.build/model-comparison/fixtures"}
mkdir -p "$OUT"
TMP="$OUT/voice-source.aiff"
say -v Milena -r 150 -o "$TMP" "Проверка связи. Код семьсот сорок два."
afconvert -f WAVE -d LEI16@16000 -c 1 "$TMP" "$OUT/voice-ru.wav"
rm -f "$TMP"
afinfo "$OUT/voice-ru.wav" | grep -E "File type|Data format|estimated duration" || true
ls -l "$OUT/voice-ru.wav"
