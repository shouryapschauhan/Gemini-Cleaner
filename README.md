# Gemini Cleaner

An independent, unofficial native macOS utility for local editing of a visible four-point overlay in videos you own or have permission to edit. Version 1.1 targets Apple silicon and macOS 14 or later.

## How to use

- Open or drop in an MP4, MOV or M4V file.
- Move and resize the square around the visible overlay.
- Compare the original and preview at several timeline positions. Adjust strength if necessary.
- Export to a new MP4. The source file is never overwritten.

The star mode estimates alignment and reverses a translucent overlay using a small reference alpha mask. The fill-square mode estimates pixels across the selected region. It cannot recover obscured detail perfectly.

Processing uses Swift, C, AVFoundation and FFmpeg on the Mac. No cloud service, API credentials or internet is needed during conversion.

## Build

Requires macOS 14 or later, Apple silicon, Xcode Command Line Tools, and a standalone compatible FFmpeg executable with the libx264 encoder and delogo filter.

```sh
bash build.sh /absolute/path/to/ffmpeg
open "dist/Gemini Cleaner.app"
```

The resulting app is locally signed, not notarized. FFmpeg is a separate dependency licensed under its applicable terms; no FFmpeg binaries, compiled app, example videos, or personal data are included in this repository. See [FFmpeg licensing](https://ffmpeg.org/legal.html) before distributing a bundled executable. The included Star.bin holds a 200 × 200 floating-point opacity mask, not a video frame.

## Limitations

Designed for ordinary constant-frame-rate SDR clips. Output is H.264 MP4, with first audio stream copied when AAC or re-encoded to AAC. Video is re-encoded and visual artifacts may remain, especially for heavy compression or complex backgrounds. Moving overlays, HDR preservation, or removal of invisible provenance signals are not supported. This project is not affiliated with Google.
