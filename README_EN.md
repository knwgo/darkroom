<div align="center">
  <img src="Sources/darkroom/Resources/AppIcon.png" width="112" height="112" alt="darkroom icon" />
  <h1>darkroom</h1>
  <p><a href="README.md">简体中文</a> ｜ <strong>English</strong></p>
  <p>A native macOS film darkroom for camera RAW photography — combining lightweight culling, film color &amp; optical developing, and analog-inspired JPEG printing.</p>
  <p>
    <code>macOS 14.0+ (Apple Silicon)</code> · <code>Native Swift &amp; Metal</code> · <code>69 Film Stocks</code> · <code>Open Source (MIT)</code>
  </p>
  <p>
    <a href="https://github.com/knwgo/darkroom/releases/latest"><strong>Download on GitHub</strong></a>
    &nbsp;｜&nbsp;
    <a href="https://cnb.cool/kaynw/darkroom/-/releases"><strong>China Mirror (CNB)</strong></a>
  </p>
  <br />
  <img src="docs/screenshots/darkroom.jpg" width="860" alt="darkroom workspace" />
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
Importing a RAW folder opens straight into a low-glare 5000K backlit Light Table. Every frame is mounted inside a perforated 35mm slide frame with brand-accurate edge numbering and quartz capture date, automatically rotating for portrait shots, with one-click backlight toggle and Developed / Original preview.

Both the Light Table and Darkroom canvas include a movable **`2× / 4× / 8×` circular Optical Loupe** (with trackpad pinch and scroll-wheel magnification) so you can inspect focus, halation, and silver halide grain without losing sight of the full frame.

<p align="center">
  <img src="docs/screenshots/light-table.jpg" width="820" alt="5000K 35mm Light Table with Optical Loupe" />
</p>

---

### 69 Built-In Film Stocks & Darkroom Optics
Built for camera RAW files (`NEF`, `ARW`, `CR2/CR3`, `RAF`, `DNG`, etc.), crafted around authentic analog color and optics:
- **69 Curated Film Stocks**: Includes 3 neutral-gray-axis Darkroom standard stocks (`Neutral 100` / `Print 200` / `Slide 50`) alongside 66 color negative, motion-picture cinema (`Vision3 50D / 250D / 500T`, `Verita 200D`, `Eastman 5247 II`, `Double-X 5222`, `Fuji Eterna 500T`, etc.), slide, instant, and monochrome stocks across Kodak, Fuji, Ilford, Agfa, Polaroid, Rollei, and Lomography, with favorites filtering and adjustable film strength.
- **Film Atmosphere**: Built-in **Black Mist** optical veil, **Film Fade** shadow toe lift, and **Highlight Halation** (Red Glow / Soft Bloom / automatic B&W Silver).
- **Darkroom Developing & Lens Character**: CMY Dichroic Color Head & Temp/Tint modes, Exposure, Contrast, HDR Highlights & Shadows recovery, RGB Tone Curves, Split Toning, Clarity, Sharpness & Vintage De-sharpening, and Lens Vignette.

---

### Physical Silver Halide Grain
Discrete crystal-cluster grain across ISO-graded profiles, with four independently toggleable physical simulations in Settings — multi-layer RGB color dye clouds, natural tone-density grain distribution, optical micro-softening (MTF), and shadow-lift grain boost.

<p align="center">
  <img src="docs/screenshots/grain-settings.png" width="474" alt="Physical film grain simulation settings" />
</p>

---

### Analog Lab Print & Physical Developing Tray
An optional, unrepeatable export mode with no live preview. On export, each print randomly combines physical light leaks, microscopic dust, organic fibers, uneven development, and transport scratches, stamping its unique edition number and print notes directly into EXIF.

Powered by a real-time 60fps Metal optical-density shader, your finished print slowly emerges in a physical darkroom tray (~38–45s) following the chemistry of the selected film stock across five distinct processes:
- **B&W Silver Gelatin**: Under a deep ruby safelight, the deepest shadows break through the induction period first out of blank fiber paper, followed by stop/fix and a 5000K viewing lamp;
- **C-41 / RA-4 Color Darkroom**: Staggered C/M/Y dye couplers emerge alongside an unbleached metallic silver veil that visibly clears during Bleach-Fix before the 5000K viewing lamp turns on;
- **ECN-2 Cinema Lab**: Tailored for motion-picture color negatives — opens with an alkaline pre-bath dissolving the matte carbon Remjet backing into the warm amber emulsion base, followed by CD-3 color development, Bleach-Fix, and a 5000K cinema light, with rare outer-edge Remjet residue and cinema gate transport scratches during Analog Lab Print;
- **E-6 Slide Reversal**: True inverted B&W negative first development, followed by a warm chemical reversal exposure sweep, positive color dye emergence, and a 5000K backlit light table;
- **Instant Diffusion**: Roller-spread teal-grey opacifier paste slowly clears as dyes diffuse in staggered order into a classic instant print frame.

Paired with subtle procedural mechanical audio (bath agitation, viewing lamp switch, film advance, edition stamp) and trackpad haptics — all independently toggleable in Settings alongside the developing tray animation itself. Aborting mid-development leaves zero files written to your export folder.

<p align="center">
  <img src="docs/screenshots/developing-tray.gif" width="540" alt="C-41 physical darkroom developing tray reveal (sped up)" /><br />
  <sub>C-41 Color Darkroom Tray Reveal (~5× sped up · full physical cycle ~42s · Edition #0216)</sub>
</p>

<p align="center">
  <img src="docs/screenshots/sample-print.jpg" width="820" alt="darkroom sample print Edition #0216" /><br />
  <sub>Sample Print · Nikon Z7 II RAW · Kodak Portra 800 · Edition #0216 (Multi-Path Door Seal Leak + Advance Streak · Subtle Uneven Bath)</sub>
</p>

---

### Lightweight Culling & Export
- **One Folder, One Roll**: Designed for real shoots like a trip or street walk — drop in a folder to start a working roll that remembers your culling and edits, then remove it once archived, without maintaining a large catalog library.
- **Fast Culling with a Safety Net**: Filter by Picks, Stars, and `Untagged / Ready to Print / Printed` status. Before clearing rejects, review them in a thumbnail sheet and rescue any keeper in one click — confirmed rejects go strictly to the macOS Trash, never permanently deleted.
- **Framing & Social-Ready Export**: Classic & custom aspect-ratio crops (press Return to apply, Esc to cancel), 90° rotation, 3×3 straighten grid, and live developed filmstrip thumbnails. Export your full-resolution master archive with default folder, filename conflict rules, and quality-first MB size limits, and optionally save a companion copy (`_4k` / `_2048px` / `_1200px`) alongside it — sized for crisp social media sharing without heavy platform re-compression.

---

## Tech Stack & Build from Source

Built natively for macOS 14.0+ (Apple Silicon) with **Swift**, **SwiftUI**, **Metal**, and **Core Image**, with zero third-party runtime dependencies.

```bash
git clone https://github.com/knwgo/darkroom.git
cd darkroom
./scripts/build-app.sh
open darkroom.app
```

---

## License & Credits

- **Source Code**: [MIT License](LICENSE)
- **Bundled Film Profiles**: 46 profiles derived from the **RawTherapee Film Simulation Collection (2015-09-20)** under **CC BY-SA 4.0** (Pat David, Pavlov Dmitry, Michael Ezra), and 20 profiles baked from **spectral_film_lut** under the **MIT License** (Copyright © 2026 Jan Lohse). See [THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md) for full attribution and trademark disclaimer.
