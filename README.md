# darkroom

**English** | [简体中文](README_ZH.md)

**darkroom** is a native macOS film darkroom built specifically for developing camera RAW photos.

It isn't trying to be a do-everything photo suite. It's a quiet, focused place to look through a roll of negatives, pick a film stock, shape the light, and wait for a print to come out of the bath.

---

## Developing a Photo Like a Real Darkroom

darkroom only opens camera RAW files (`NEF`, `ARW`, `CR2/CR3`, `RAF`, `DNG`, etc.) — no JPEGs or PNGs. Starting from real sensor data gives you the room to pull back blown snow and clouds, open up deep shadows, and push colors without the image falling apart.

Editing follows four natural darkroom steps: **Film → Develop → Tone → Crop**.

- **46 Built-In Classic Film Stocks**: Curated across Kodak, Fuji, Ilford, Agfa, Polaroid, Rollei, and Lomography. Everything is ready out of the box — no hunting for external LUT packs. Black-and-white rolls render in pure silver monochrome.
- **CMY Color Head**: Balance color using Cyan, Magenta, and Yellow dichroic filtration just like under an enlarger — or flip to classic Temperature & Tint whenever you prefer.
- **Film Grain with Character**: Grain settles most naturally in upper shadows and midtones while tightening up in bright highlights, separates across color layers, and responds when you push exposure or lift shadows. Every grain physics option can be toggled in Settings (`⌘,`).

---

## Halation, Mist & Taking the Digital Edge Off

Modern digital lenses can look almost too sharp and clinical. Even with good film colors, an overly crisp edge gives it away immediately.

darkroom gives you a small set of optical tools to soften that digital bite:

- **Halation**: Bright highlights — neon signs, backlights, sun through windows — bloom with film's signature red-orange edge glow (or a neutral soft bloom; B&W rolls automatically glow in silver-white).
- **Black Mist & De-Sharpening**: Dial in a touch of Black Mist for creamy highlight roll-off, pull Sharpness left to gently melt harsh digital pixel edges, and finish with subtle Lens Vignette and Film Fade.

---

## Analog Lab Print: Keeping the Unrepeatable Imperfections

Real darkroom prints are never 100% spotless — and that slight distance from digital perfection is half the magic.

Toggle **Analog Lab Print** at export, and darkroom introduces unpredictable, real-world lab artifacts at the moment of printing:

- A warm light leak sneaking in along a door seal or corner
- A few microscopic specks of dust on the negative
- A fine curved lint fiber or stray hair
- Subtle uneven developer bath or a faint film-transport scratch

There is **no live preview, and no two prints are ever the same**. Each export gets its own random combination and edition number stamped into EXIF — sometimes completely clean, sometimes kissed by a warm corner flare. It turns exporting from a mechanical save into a real print reveal.

---

## Built for Real Trips & Culling

- **Session-Based Rolls**: Drop in a folder from a trip and `darkroom` remembers where you left off next time you open it. Once you've archived your photos elsewhere, close out the roll cleanly — no bloated lifelong catalog to maintain.
- **Worry-Free Reject Cleanup**: Cull fast with the keyboard (`P` Pick, `X` Reject, `1–5` Stars). Before deleting rejects, review every thumbnail and rescue any mis-flagged shot with one click; confirmed rejects go strictly to the **macOS Trash**, never permanent erasure.
- **Ready to Print / Printed**: Edited photos waiting to be exported are marked **Ready to Print** and flip to **Printed** once exported (and back again if you tweak them later).
- **Thoughtful Export**: Set a default export folder, choose keep-both or overwrite, cap file size in MB while prioritizing image sharpness, and optionally export a second smaller copy (`_2048px` / `_1200px` / `_4k`) at the same time.
- **Smooth Crop & Leveling**: Lag-free cropping with classic film ratios and a 3×3 alignment grid that appears automatically while straightening.

---

## Download & Install

Grab the latest `darkroom-v*-macos-arm64.zip` from [**GitHub Releases**](https://github.com/knwgo/darkroom/releases/latest), unzip it, and move `darkroom.app` to `/Applications`.

> Builds are currently ad-hoc signed. If macOS blocks the first launch, run once in Terminal:
> ```bash
> xattr -cr /Applications/darkroom.app
> ```

### Tech Stack & Building from Source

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
- **Bundled Film Profiles**: Derived from the **RawTherapee Film Simulation Collection (2015-09-20)** under **CC BY-SA 4.0** (Pat David, Pavlov Dmitry, Michael Ezra). See [THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md) for full credits and trademark disclaimer.
