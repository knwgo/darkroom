<div align="center">
  <img src="Sources/darkroom/Resources/AppIcon.png" width="128" height="128" alt="darkroom icon" />
  <h1>darkroom</h1>
  <p><a href="README.md">简体中文</a> | <strong>English</strong></p>
  <p>A native macOS film darkroom for camera RAW photography — combining lightweight culling, film color &amp; optical developing, and analog-inspired JPEG printing.</p>
  <br />
  <img src="docs/screenshots/darkroom.jpg" width="840" alt="darkroom workspace" />
</div>

---

## Download & Install

1. Download the latest `darkroom-v*-macos-arm64.zip` from [**GitHub Releases**](https://github.com/knwgo/darkroom/releases/latest) (China mirror: [**CNB Releases**](https://cnb.cool/kaynw/darkroom/-/releases)).
2. Unzip it and drag `darkroom.app` into your `/Applications` folder.

> [!IMPORTANT]
> **First-Time Launch on macOS**: Because the app is not yet notarized with an Apple Developer certificate, macOS may say `"darkroom.app is damaged"` or `"cannot be verified"`. Open the **Terminal** app, paste this command, press **Return**, and then open `darkroom.app` normally:
> ```bash
> xattr -cr /Applications/darkroom.app
> ```

---

## Highlights

### 5000K Light Table & Optical Loupe
- **35mm Slide Light Table**: Switch to Light Table mode to inspect frames on a soft 5000K backlit surface with perforated 35mm film borders and edge numbering — automatically rotating for portrait shots, with one-click backlight toggle and Developed / Original preview for edited RAWs.
- **Optical Loupe (`2× / 4× / 8×`)**: Inspect focus, halation, and silver halide grain with a movable circular loupe in both Light Table and Darkroom without losing sight of the full frame.

<p align="center">
  <img src="docs/screenshots/light-table.jpg" width="820" alt="5000K 35mm Light Table" />
</p>

### 49 Built-In Film Stocks (Including 3 Darkroom Neutral Standards)
Includes 3 neutral-gray-axis Darkroom standard stocks (`Neutral 100` / `Print 200` / `Slide 50`) that preserve original colors while adding filmic highlight roll-off and subtractive color density, alongside 46 curated color negative, slide, instant, and monochrome stocks across Kodak, Fuji, Ilford, Agfa, Polaroid, Rollei, and Lomography, with favorites filtering and adjustable film strength.

### Film Atmosphere, Physical Grain & Darkroom Optics
Built for camera RAW files (`NEF`, `ARW`, `CR2/CR3`, `RAF`, `DNG`, etc.), crafted around authentic analog texture:
- **Film Atmosphere**: **Black Mist** optical veil, **Film Fade** shadow toe lift, and **Highlight Halation** (Red Glow / Soft Bloom / automatic B&W Silver).
- **Physical Silver Halide Grain**: Discrete crystal-cluster grain across ISO-graded profiles, with independently toggleable physical simulations — multi-layer RGB color dye clouds, natural tone-density grain curve, optical micro-softening (MTF), and shadow/exposure push grain boost.
- **Darkroom Color & Optics**: Exposure, Contrast, HDR Highlights & Shadows recovery, CMY Dichroic Color Head & Temp/Tint modes, RGB Tone Curves, Split Toning, Clarity, Sharpness & Vintage De-sharpening, and Lens Vignette.

### Analog Lab Print
An optional, unrepeatable export mode with no live preview. Each print randomly combines light leaks, microscopic dust, organic fibers, uneven development, and transport scratches, stamped with its own edition number in EXIF.

<p align="center">
  <img src="docs/screenshots/analog-print.jpg" width="460" alt="Analog Lab Print result" />
</p>

### Lightweight Culling & Export
- **Active Rolls**: Import a folder as a working batch that remembers your progress across launches, and remove it cleanly once archived.
- **Safe Reject Cleanup & Print Status**: Track Picks, Stars, and `Ready to Print` / `Printed` status. Rejected RAWs go through a thumbnail review (with one-click rescue) and are moved strictly to the macOS Trash.
- **Framing & Smart Export**: Classic film aspect-ratio cropping, 90° rotation, 3×3 straighten calibration grid, configurable default export folder, overwrite/suffix handling, quality-first MB size limits, and optional second-copy export (`_4k` / `_2048px` / `_1200px`).

---

## Tech Stack & Build

Built natively for macOS 14.0+ with **Swift**, **SwiftUI**, **Metal**, and **Core Image**, with zero third-party runtime dependencies.

```bash
git clone https://github.com/knwgo/darkroom.git
cd darkroom
./scripts/build-app.sh
open darkroom.app
```

---

## License & Credits

- **Source Code**: [MIT License](LICENSE)
- **Bundled Film Profiles**: Derived from the **RawTherapee Film Simulation Collection (2015-09-20)** under **CC BY-SA 4.0** (Pat David, Pavlov Dmitry, Michael Ezra). See [THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md) for full attribution and trademark disclaimer.
