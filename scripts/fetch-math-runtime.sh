#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
DEST="${REBECCAI_MATH_RUNTIME_DIR:-$ROOT/.build/math-runtime}"
DOWNLOADS="$DEST/downloads"
PYTHON="$DEST/python/bin/python3"

RUNTIME_URL="https://github.com/astral-sh/python-build-standalone/releases/download/20261026/cpython-3.13.18%2B20261026-aarch64-apple-darwin-install_only_stripped.tar.gz"
RUNTIME_SHA="8392b6ea51d94391befb2c31ebe75463f045d0b69dfcf5e1bb3234e1f5fa3405"
SYMPY_URL="https://files.pythonhosted.org/packages/a2/09/77d55d46fd61b4a135c444fc97158ef34a095e5681d0a6c10b75bf356191/sympy-1.14.0-py3-none-any.whl"
SYMPY_SHA="e091cc3e99d2141a0ba2847328f5479b05d94a6635cb96148ccb3f34671bd8f5"
MPMATH_URL="https://files.pythonhosted.org/packages/13/f2/abeec3db71d221ccd3cd89d206be1fabf5a3ee7178862f5fba23a59607e0/mpmath-1.4.1-py3-none-any.whl"
MPMATH_SHA="dc4f0ea2304480d4a9a48a94c1020571558ade522b44a6912efac63a586e140f"

if [ "$(uname -m)" != "arm64" ]; then
  echo "Math runtime is pinned for Apple Silicon (arm64)." >&2
  exit 1
fi

mkdir -p "$DOWNLOADS"

fetch() {
  url="$1"; sha="$2"; name="$3"
  path="$DOWNLOADS/$name"
  if [ ! -f "$path" ]; then
    curl -fL --retry 2 --output "$path.part" "$url"
    mv "$path.part" "$path"
  fi
  actual=$(shasum -a 256 "$path" | awk '{print $1}')
  if [ "$actual" != "$sha" ]; then
    echo "SHA256 mismatch for $name" >&2
    exit 1
  fi
}

fetch "$RUNTIME_URL" "$RUNTIME_SHA" "cpython.tar.gz"
fetch "$SYMPY_URL" "$SYMPY_SHA" "sympy-1.14.0-py3-none-any.whl"
fetch "$MPMATH_URL" "$MPMATH_SHA" "mpmath-1.4.1-py3-none-any.whl"

if [ ! -x "$PYTHON" ]; then
  rm -rf "$DEST/python"
  tar -xzf "$DOWNLOADS/cpython.tar.gz" -C "$DEST"
  if [ ! -x "$PYTHON" ]; then
    echo "Unexpected Python runtime layout in $DEST" >&2
    exit 1
  fi
fi
if ! "$PYTHON" -c 'import sympy, mpmath' >/dev/null 2>&1; then
  "$PYTHON" -m pip install --no-index --no-deps --disable-pip-version-check \
    --find-links "$DOWNLOADS" "sympy==1.14.0" "mpmath==1.4.1"
fi

"$PYTHON" -c 'import sympy, mpmath; print("math runtime ready: sympy", sympy.__version__, "mpmath", mpmath.__version__)'
