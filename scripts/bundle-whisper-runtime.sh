#!/bin/sh
set -eu

[ "$#" -eq 3 ] || { echo 'usage: bundle-whisper-runtime.sh SERVER MODEL DEST' >&2; exit 2; }
SERVER=$1
MODEL=$2
DEST=$3
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
WHISPER_LIB=/opt/homebrew/opt/whisper.cpp/lib
GGML_LIB=/opt/homebrew/opt/ggml/lib
LIBOMP_LIB=/opt/homebrew/opt/libomp/lib

[ -x "$SERVER" ] && [ -f "$MODEL" ] || { echo 'whisper server or model is missing' >&2; exit 1; }
mkdir -p "$DEST/lib"
cp -L "$SERVER" "$DEST/whisper-server"
chmod u+w "$DEST/whisper-server"

resolve_library() {
  dependency=$1
  name=${dependency##*/}
  case "$dependency" in
    /opt/homebrew/opt/*/lib/*) [ -f "$dependency" ] && { printf '%s\n' "$dependency"; return; } ;;
    @loader_path/*|@rpath/*|@executable_path/*)
      for candidate in "$WHISPER_LIB/$name" "$GGML_LIB/$name" "$LIBOMP_LIB/$name"; do
        [ -f "$candidate" ] && { printf '%s\n' "$candidate"; return; }
      done ;;
  esac
  echo "unsupported whisper dependency: $dependency" >&2
  return 1
}

set -- "$DEST/whisper-server"
while [ "$#" -gt 0 ]; do
  binary=$1
  shift
  for dependency in $(otool -L "$binary" | awk 'NR > 1 {print $1}'); do
    case "$dependency" in
      /usr/lib/*|/System/Library/*) continue ;;
    esac
    name=${dependency##*/}
    if [ "$binary" = "$DEST/lib/$name" ]; then continue; fi
    source=$(resolve_library "$dependency")
    target="$DEST/lib/$name"
    if [ ! -f "$target" ]; then
      cp -L "$source" "$target"
      chmod u+w "$target"
      set -- "$@" "$target"
    fi
    if [ "$binary" = "$DEST/whisper-server" ]; then
      replacement="@executable_path/lib/$name"
    else
      replacement="@loader_path/$name"
    fi
    install_name_tool -change "$dependency" "$replacement" "$binary"
  done
  if [ "$binary" != "$DEST/whisper-server" ]; then
    install_name_tool -id "@loader_path/${binary##*/}" "$binary"
  fi
done

cp "$MODEL" "$DEST/ggml-whisper-podlodka-turbo-q8_0.bin"
cp "$ROOT/resources/whisper/THIRD_PARTY_LICENSES.md" "$DEST/THIRD_PARTY_LICENSES.md"
cp "$ROOT/resources/whisper/LICENSE.apache-2.0.txt" "$DEST/LICENSE.apache-2.0.txt"
cp /opt/homebrew/opt/whisper.cpp/LICENSE "$DEST/LICENSE.whisper.cpp.txt"
cp /opt/homebrew/opt/ggml/LICENSE "$DEST/LICENSE.ggml.txt"
if [ -f "$DEST/lib/libomp.dylib" ]; then
  cp /opt/homebrew/opt/libomp/LICENSE.TXT "$DEST/LICENSE.libomp.txt"
fi
if command -v brew >/dev/null 2>&1; then
  brew list --versions whisper.cpp ggml > "$DEST/VERSIONS.txt"
  if [ -f "$DEST/lib/libomp.dylib" ]; then brew list --versions libomp >> "$DEST/VERSIONS.txt"; fi
fi
for binary in "$DEST"/lib/*.dylib "$DEST/whisper-server"; do
  codesign --force --sign - "$binary" >/dev/null
done
echo 'bundled local whisper runtime and q8_0 model'
