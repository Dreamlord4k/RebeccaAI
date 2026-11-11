#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
# First run downloads the pinned CPython/SymPy runtime (network required);
# subsequent runs reuse the verified local copy.
sh "$ROOT/scripts/fetch-math-runtime.sh"
exec sh "$ROOT/scripts/check.sh"
