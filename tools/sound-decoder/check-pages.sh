#!/usr/bin/env bash
# Checks that the sound decoder inside a finished app file is laid out for devices with 16 KB memory
# pages, which Google Play asks of every native library.
#
# Usage: tools/sound-decoder/check-pages.sh app.apk lib/arm64-v8a/libffmpegJNI.so
set -euo pipefail
ARCHIVE="${1:?Give the .apk or .aab.}"
INSIDE="${2:?Give the path of the library inside it.}"
WORK="$(mktemp -d)"
unzip -q -o "$ARCHIVE" "$INSIDE" -d "$WORK"
SEGMENTS="$(readelf -lW "$WORK/$INSIDE" | grep "^ *LOAD")"
test -n "$SEGMENTS" || { echo "$INSIDE in $ARCHIVE could not be read."; exit 1; }
if echo "$SEGMENTS" | grep -qv "0x4000 *$\|0x10000 *$"; then
  echo "$INSIDE in $ARCHIVE is not laid out for 16 KB pages:"
  echo "$SEGMENTS"
  exit 1
fi
echo "$INSIDE in $ARCHIVE is laid out for 16 KB pages."
