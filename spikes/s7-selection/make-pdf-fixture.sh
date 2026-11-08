#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
/usr/sbin/cupsfilter "$ROOT/pdf-fixture.txt" > "$ROOT/pdf-fixture.pdf" 2>/dev/null
printf '%s\n' "$ROOT/pdf-fixture.pdf"
