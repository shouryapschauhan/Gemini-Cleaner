#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
if [[ "$(uname -m)" != arm64 ]]; then
  echo "This release targets Apple silicon." >&2
  exit 1
fi
helper="${1:-$(command -v ffmpeg || true)}"
if [[ -z "$helper" || ! -x "$helper" ]]; then
  echo "Usage: bash build.sh /absolute/path/to/standalone/ffmpeg" >&2
  exit 1
fi
if ! "$helper" -hide_banner -encoders 2>/dev/null | grep 'libx264' >/dev/null; then
  echo "FFmpeg must include libx264." >&2
  exit 1
fi
if ! "$helper" -hide_banner -filters 2>/dev/null | grep 'delogo' >/dev/null; then
  echo "FFmpeg must include the delogo filter." >&2
  exit 1
fi
app="dist/Gemini Cleaner.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$app/Contents/Helpers" .build
cp Info.plist "$app/Contents/"
cp Star.bin AppIcon.icns "$app/Contents/Resources/"
cp "$helper" "$app/Contents/Helpers/ffmpeg"
clang -target arm64-apple-macos14 -O3 -c Star.c -o .build/Star.o
swiftc -target arm64-apple-macos14 -module-cache-path .build -suppress-warnings -O -import-objc-header Star.h Engine.swift Photo.swift Batch.swift Smoke.swift Studio.swift Main.swift .build/Star.o -o "$app/Contents/MacOS/GeminiCleaner"
codesign --force --sign - "$app/Contents/Helpers/ffmpeg"
codesign --force --sign - "$app"
codesign --verify --deep --strict "$app"
echo "Built $app"
