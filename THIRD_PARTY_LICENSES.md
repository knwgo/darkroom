# Third-Party Licenses & Notices

While the **darkroom** source code (Swift / Metal / scripts) is licensed under the **MIT License** (see [LICENSE](LICENSE)), the bundled film simulation LUT assets are licensed under a separate open-content license as detailed below.

---

## Bundled Film Simulation LUTs (`Sources/DarkroomCore/Resources/FilmLUTs/*.dlut`)

- **Origin**: Resampled to 48×48×48 16-bit binary `.dlut` format (with monochromatic luminance enforcement for Black-and-White stocks) from the **RawTherapee Film Simulation Collection (version 2015-09-20)**.
- **License**: **Creative Commons Attribution-ShareAlike 4.0 International (CC BY-SA 4.0)**
  https://creativecommons.org/licenses/by-sa/4.0/
- **Credits**:
  - Pat David
  - Pavlov Dmitry
  - Michael Ezra
- **Modifications**: Each selected Hald CLUT PNG was trilinearly resampled into a compact 48³ 16-bit `.dlut` table using `scripts/bake-dluts.swift` so that `darkroom` has zero runtime dependency on external PNG archives. Under CC BY-SA 4.0, these `.dlut` files (and any modified derivatives of them) remain licensed under **CC BY-SA 4.0**.

### Trademark Disclaimer

The trademarked names appearing in film stock titles (e.g., Kodak, Portra, Ektar, Tri-X, Fuji, Velvia, Provia, Acros, Ilford, Agfa, Polaroid, Rollei, Lomography) are used strictly for informational purposes to indicate which classic film stock each LUT profile is designed to approximate. `darkroom` is not affiliated with, sponsored by, or endorsed by any of those trademark owners.
