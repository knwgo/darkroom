# darkroom

**English** | [简体中文](README_ZH.md)

A native macOS analog darkroom RAW photo editor & culling workbench, designed to bring the calm, tactile ritual of film developing to your digital RAW workflow.

---

## Why darkroom?

Most photo editors today are either heavy, lifelong asset-management suites or one-click filter toys. **darkroom** is built around a clean, lightweight darkroom session:

1. **RAW-Only Focus**: Built specifically for camera RAW files (`NEF`, `ARW`, `CR2`, `CR3`, `RAF`, `DNG`, `ORF`, `RW2`, `PEF`, etc.) so every exposure, highlight recovery, and color adjustment starts from full sensor data.
2. **46 Built-In Classic Film Stocks**: Instead of hunting down and managing external LUT folders, `darkroom` comes with **46 curated film stocks** across 7 iconic brands (`Kodak`, `Fuji`, `Ilford`, `Agfa`, `Polaroid`, `Rollei`, `Lomography`), ready out of the box.
3. **Import → Cull → Develop → Close Out**: Bring in a trip folder, pick your keepers, safely clean up rejects, print your JPEGs, and remove the roll from the bench once you've archived your files elsewhere.

---

## Features

### Light Table & Active Rolls
- **Session Persistence**: Automatically remembers your active RAW folders and restores where you left off on next launch. Rename rolls freely inside `darkroom` without touching your folders on disk.
- **Fast Keyboard Culling**: Switch between Grid and Loupe views (`←/→` navigate, `P` Pick, `X` Reject, `U` Unflag, `1–5` Stars, `Return` develop in Darkroom).
- **Safe 3-Step Reject Cleanup**: Review all rejected RAWs in a dedicated grid with disk-space preview, rescue any mis-flagged shots with one click, and move confirmed rejects strictly to the **macOS Trash** — never silent permanent deletion.
- **Print Status Tracking**: Clearly marks frames as **`Ready to Print`** (edited, not yet exported) or **`Printed`** (exported; automatically resets to `Ready to Print` if you tweak the edit later).

### 4-Stage Darkroom Bench
- **Film**: 46 curated color and B&W film stocks, Film Strength, Highlight **Halation** (Red Glow / Soft Bloom / B&W Silver), and **Film Grain** presets (`Fine ISO 100`, `Classic ISO 400`, `Coarse ISO 800`, `B&W Grain 400`) with customizable grain physics options in **Settings (`⌘,`)**.
- **Develop**: Exposure, Contrast, Highlights (recovers overexposed skies and snow smoothly), Shadows, **Darkroom CMY Color Head** or **Temp / Tint**, Saturation, plus **Clarity**, **Sharpness / De-sharpening**, **Black Mist**, and **Lens Vignette**.
- **Tone**: Interactive `RGB / R / G / B` **Tone Curve**, **Film Fade**, and **Split Toning**.
- **Crop**: Smooth 8-handle crop frame with classic film aspect ratios, 90° rotation, and a **3×3 alignment grid** while straightening.
- **Instant Zoom & Compare**: Fast 12× zoom & pan inspection and one-click Original / Developed comparison (`\`).

### Print & Export
- **Flexible Destination**: Choose a default export folder for one-click printing, or pick a location each time.
- **Duplicate Handling**: Automatically keep both (`_1`, `_2`) or replace existing files.
- **Smart File Size Limit**: Cap output file size in MB while prioritizing visual quality so social platforms don't aggressively re-compress your photos.
- **Second Copy Export**: Optionally export a smaller copy alongside your full-resolution print (e.g., `_2048px`, `_1200px`, `_4k`) in a single pass.
- **Analog Lab Print (Optional)**: Turn on at export for unrepeatable, no-preview analog imperfections — random light leaks, dust, micro-fibers, uneven development, and film scratches — stamped with a unique Edition number in EXIF.

---

## Tech Stack

- **Swift & SwiftUI** — Native macOS interface, bilingual (`English` / `简体中文`) localization, zero third-party runtime dependencies.
- **Metal** — Hardware-accelerated GPU image processing, live 12× canvas zoom/pan, halation, film grain, and analog print effects.
- **Core Image (`CIRAWFilter`)** — Native Apple camera RAW decoding and high-precision color space & JPEG export.

---

## Installation

### Download
Download the latest macOS archive (`darkroom-v*-macos-arm64.zip`) from the [**Latest GitHub Release**](https://github.com/knwgo/darkroom/releases/latest), unzip it, and drag `darkroom.app` to `/Applications`.

> **First Launch Note**: Releases are ad-hoc signed. If macOS Gatekeeper blocks opening the app for the first time, run:
> ```bash
> xattr -cr /Applications/darkroom.app
> ```

### Build from Source
Requires **macOS 14.0+** and **Swift 5.10+** (Xcode or Apple Command Line Tools).

```bash
git clone https://github.com/knwgo/darkroom.git
cd darkroom

# Build Release app bundle
./scripts/build-app.sh
open darkroom.app
```

---

## License & Credits

- **Source Code**: [MIT License](LICENSE)
- **Bundled Film Simulation LUTs**: Based on the **RawTherapee Film Simulation Collection (2015-09-20)** under **CC BY-SA 4.0** (Pat David, Pavlov Dmitry, Michael Ezra). See [THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md) for attribution and trademark disclaimer.
