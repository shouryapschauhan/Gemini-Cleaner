# Gemini Cleaner 1.3

Gemini Cleaner edits a visible four-point overlay in still photos and videos on Apple silicon Macs running macOS 14 or later. It runs locally using Swift, C, ImageIO, AVFoundation and FFmpeg. No internet connection, account or API key is required. Use it on files you own or have permission to edit.

## Clean several photos at once

1. Choose **Open files** and select multiple images with Command-click or Shift-click. You can also drop the photos together onto the app.
2. The sidebar checks each photo for a star near the bottom-right corner. Click any row to preview it, then move or resize its square as needed. Each photo keeps its own settings.
3. Choose **Export all PNGs** (Command-E) and select one destination folder. You can start while checks are still running. Each file is checked during export.
4. Files with no match or a read or write error stay marked **Needs review**. Adjust individual selections and choose **Export remaining** to retry. An already saved image returns to the queue only if you edit it.

The app saves full-size copies as `Name-Clean.png`, `Name-Clean-2.png` and so on. It leaves existing files untouched. Cancel stops the batch and keeps completed exports. Opening another selection replaces the current list. Videos open one at a time.

## Clean one file

1. Open a file or drop it onto the window. For photos, choose PNG, JPEG, HEIC/HEIF, WebP or TIFF. For video, choose MP4, MOV or M4V.
2. Click the star to center the square on it. Drag a corner to resize. Include the entire star with a little background on every side.
3. Start with Gemini star. Check the magnified previews. Increase Strength if a light outline remains or lower it if the result looks dark. If detection fails, try a smaller square. Fill square replaces the whole selection using nearby colors and works best over plain areas.
4. For photos, switch between Select and Clean preview before choosing Export clean PNG. For video, scrub the timeline to check several frames, then choose Export clean MP4. Save to a new filename. The app leaves the source alone.

## Format details

Photos export as full-size 8-bit sRGB PNGs with orientation applied and alpha preserved. Original metadata, wide color gamut and HDR are not preserved. Each still must have at least 32 pixels per side, at most 32,768 pixels on either side and up to 64 megapixels. For unsupported HEIF variants, export a PNG from Preview first.

Video works best with constant-frame-rate SDR clips. The app encodes H.264 MP4 and copies the first audio stream if AAC or converts it to AAC. The overlay must stay in the same position. Re-encoding and reconstruction can leave artifacts, particularly over fine detail. The app does not target invisible provenance signals. This independent utility has no affiliation with Google.

## Build

Use Xcode Command Line Tools on Apple silicon with macOS 14 or later and a standalone FFmpeg executable that includes libx264 and the delogo filter. From the repository root, run

```sh
bash build.sh /absolute/path/to/ffmpeg
open "dist/Gemini Cleaner.app"
```

The build script signs the app locally. It does not submit the app for Apple notarization. FFmpeg runs as a separate executable and is distributed under its own terms. Check [FFmpeg licensing](https://ffmpeg.org/legal.html) before sharing a build. This repository contains the application source and its 200 × 200 reference opacity mask (`Star.bin`). It excludes FFmpeg binaries, compiled apps and personal media.
