# darkroom

**English** | [简体中文](README_ZH.md)

A native macOS analog darkroom RAW photo editor & culling workbench built with **SwiftUI**, **Metal**, and **Core Image (`CIRAWFilter`)**.

---

## Philosophy

Most modern photo editors are either bloated all-in-one catalogs or sterile filter wrappers. **darkroom** is designed around how film photographers actually work:

1. **RAW-Only, Linear-Light Pipeline**: Accepts only genuine camera RAW negatives (`NEF`, `ARW`, `CR2`, `CR3`, `RAF`, `DNG`, `ORF`, `RW2`, `PEF`, etc.) decoded at 16-bit half-float linear precision with full Extended Dynamic Range highlight headroom. Non-RAW files (`JPEG`, `PNG`, `HEIC`) are rejected.
2. **Curated Film Catalog (Zero Clutter)**: Instead of asking you to hunt for and manage hundreds of LUT files, `darkroom` ships with **46 hand-curated classic film stocks** across 7 brands (`Kodak`, `Fuji`, `Ilford`, `Agfa`, `Polaroid`, `Rollei`, `Lomography`) baked into self-contained 48³ 16-bit `.dlut` tables.
3. **Session-Based Darkroom Bench**: Import a travel folder, cull duplicates, safely send rejects to the macOS Trash, develop your keepers in the darkroom, print JPEGs, and close out the roll when you archive your originals elsewhere.

---

## Core Features

### 1. Light Table & Active Rolls Workbench
- **Persistent Active Rolls**: Remembers your in-progress RAW folders (`rolls.json`) and restores your last session automatically on launch. Supports custom roll labels (without touching disk folders), rescanning, and clean close-out when finished.
- **Fast Culling**: Grid & Loupe views with keyboard shortcuts (`←/→` navigate, `P` Pick, `X` Reject, `U` Unflag, `1–5` Stars, `Return` enter Darkroom).
- **3-Layer Safe Reject Deletion**:
  1. Mark rejects with `X` (non-destructive).
  2. Click **Clean Rejected** to open a review grid showing total count & disk space, with one-click **Keep** recovery for any mis-flagged frame.
  3. Final confirmation dialog moves rejected RAWs strictly to the **macOS Trash** (`FileManager.trashItem`) — never silent permanent erasure.
- **Print Status Tracking**: Automatically distinguishes **`Ready to Print`** (edited, not yet exported) and **`Printed`** (exported; reverts to `Ready to Print` if re-edited).

### 2. 4-Stage Darkroom Lab Bench
- **Film**: 46 curated color & B&W film stocks (B&W stocks enforce strict neutral monochrome), Developer Strength, GPU **Halation** (Red-Orange film base bounce / Natural Bloom / B&W Silver), and **Film Grain** (`Fine ISO 100`, `Classic ISO 400`, `Coarse ISO 800`, `B&W Grain 400`).
- **Develop**: Linear-light Exposure (`±4 EV`), Contrast (HDR-safe filmic S-curve around 0.18 gray), **HDR Highlights** (monotonically recovers overexposed snow/clouds with local micro-contrast), **Shadows** (deep shadow lift with local contrast preservation), **CMY Dichroic Enlarger Head** (default) or **Temp / Tint** (luminance-normalized), gamut-aware Saturation, plus **Clarity**, **Sharpness / De-sharpening**, **Gaussian Black Mist**, and **Lens Vignette**.
- **Tone**: Interactive `RGB / R / G / B` Monotone Cubic Spline **Tone Curve**, **Film Fade** (matte black toe lift), and black/white-guarded **Split Toning**.
- **Crop**: Zero-lag 8-handle crop overlay (L-brackets + edge bars, locked aspect ratios, live output pixel dimensions), 90° rotation, and **3×3 + 6×6 Straighten Calibration Grid** while dragging.
- **Progressive Full-Res Metal Canvas**: Instant 2048px proxy preview with seamless background upgrade to native full sensor resolution for crisp **12× zoom & pan** inspection.

### 3. Smart Print & Export
- Configurable **Export Folder** (ask every time or save directly to a chosen directory).
- Duplicate file handling: **Keep Both (Add Suffix)** or **Replace Existing**.
- **Quality-First File Size Limit (MB)**: Losslessly strips proprietary maker blobs, binary-searches JPEG quality above a `78%` visually lossless floor, and uses `CILanczosScaleTransform` only if needed — avoiding blocky low-quality compression.
- **Simultaneous Second Copy**: Export a full-resolution master and a smaller copy (e.g., `_2048px`, `_1200px`, `_4k`) in one pass.

---

## Signature Features

### Kodak-Inspired Emulsion Grain Physics Engine
Inspired by Kodak's technical publications (*Print Grain Index E-58*, *Color Grain Ruler*, and *Crowded Emulsions*), `darkroom` models 4 physical behaviors on the GPU (each individually toggleable in **Settings `⌘,`**):
1. **Multi-Layer Dye Cloud NPS**: Independent spatial frequencies for Green/Magenta (finest), Red/Cyan (medium), and Blue/Yellow (coarsest).
2. **Crowded Emulsions Density Curve**: Asymmetric RMS granularity peaking in upper shadows/midtones and compacting cleanly in dense highlights.
3. **Emulsion MTF Micro-Softening**: Subtle linear-space optical scatter before grain synthesis to soften harsh digital pixel edges.
4. **Push-Exposure Grain Coupling**: Pushing Exposure or lifting Shadows selectively amplifies shadow-region grain.

### Analog Lab Print (模拟真实冲印)
Toggleable at export time (default OFF, zero live preview, unrepeatable): uses a deterministic SplitMix64 seed to introduce **5 orthogonal random analog imperfections** — 4 linear-light light leak styles, microscopic dust specks, 4 organic morphologies of tapered micro-fibers/hairs, 3 uneven development patterns, and intermittent transport scratches — stamped with an Edition number (`#0001`) and Seed in EXIF.

---

## Installation & Building

### Download Release
Download `darkroom-v0.0.1-macos-arm64.zip` from [GitHub Releases](https://github.com/knwgo/darkroom/releases), unzip `darkroom.app`, and move it to `/Applications`.

> **Note**: Builds are currently ad-hoc signed. If macOS Gatekeeper blocks the first launch, run:
> ```bash
> xattr -cr /Applications/darkroom.app
> ```

### Build from Source
**Requirements**: macOS 14.0+ (Sonoma or later), Swift 5.10+ (Xcode or Apple Command Line Tools).

```bash
git clone https://github.com/knwgo/darkroom.git
cd darkroom

# Run the 11-check verification suite (LUTs, HDR recovery, GPU pipeline, export, etc.)
swift run darkroom-verify

# Build Release binary and package darkroom.app
./scripts/build-app.sh
open darkroom.app
```

---

## License & Acknowledgments

- **Source Code**: Licensed under the **MIT License** — see [LICENSE](LICENSE).
- **Bundled Film LUTs (`Sources/DarkroomCore/Resources/FilmLUTs/*.dlut`)**: 48³ 16-bit resampled derivatives of the **RawTherapee Film Simulation Collection (2015-09-20)**, licensed under **CC BY-SA 4.0** (Pat David, Pavlov Dmitry, Michael Ezra). See [THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md) for full attribution and trademark fair-use disclaimer.
