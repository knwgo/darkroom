import Foundation

public enum ShaderSource {
    public static let metalSource: String = """
    #include <metal_stdlib>
    using namespace metal;

    struct ProcessUniforms {
        float4 basic0;      // exposure, contrast, highlights, shadows
        float4 basic1;      // saturation, temperature, tint, straightenRadians
        float4 split0;      // shadowHue, shadowSat, highlightHue, highlightSat
        float4 split1;      // balance, lutIntensity, lutSize, lutInputSpace
        float4 lutMin;      // domainMin.xyz, lutMode (0=none, 1=color, 2=bw)
        float4 lutMax;      // domainMax.xyz, rotationSteps90 (0..3)
        float4 grain0;      // intensity, size, roughness, chromaAmount
        float4 cropRect;    // x, y, width, height
        float4 dimensions;  // srcW, srcH, outW, outH
        float4 wbGain;      // linear RGB white balance / CMY filter gain
        float4 grainPhysics; // multiLayerNPS, crowdedEmulsions, emulsionMTF, exposureCoupling
        float4 optics0;     // fade, vignette, inlineGrain (0/1), leakKnee
        float4 optics1;     // sharpness, hasLeak (0/1), leakMargin, leakSeed
        float4 film0;       // processCode (0=none, 1=colorNeg, 2=bwNeg, 3=slide, 4=instant, 5=cinemaNeg/ECN-2), grainSeed, storeHDRAlpha (0/1), stockExposureEV
    };

    struct DisplayUniforms {
        float4 viewTransform; // scaleX, scaleY, offsetX, offsetY
    };

    struct DisplayFragmentUniforms {
        float4 flags;         // x: isLinearSource
        float4 viewTransform; // scaleX, scaleY, offsetX, offsetY
        float4 loupe0;        // centerPxX, centerPxY, radiusPx, magnification
        float4 loupe1;        // active (0/1), drawableW, drawableH, 0
    };

    struct BlindUniforms {
        float4 meta;       // seedFloat, outW, outH, isBW
        float4 leak0;      // leakIntensity, remjetStrength, remjetEdge (0..3), remjetSpan
        float4 leak1;      // 0, 0, dustScale, dustOpacity
        float4 leakColor;  // 0, 0, 0, unevenStrength
        float4 leakColor2; // 0, 0, 0, dustBrightRatio
        float4 uneven0;    // unevenStyle, unevenFreq, unevenAngle, fiberLengthScale
        float4 misc;       // dustCount, fiberCount, fiberOpacity, scratchCount
        float4 scratch0;   // scratchIntensity, scratchHorizontal, processCode (0..5), isCinemaGateScratch (0/1)
    };

    struct LightLeakSourceGPU {
        float4 p0; // a.uv, b.uv (or center, aim / radii / fog params)
        float4 p1; // kind, intensity, lambda, fan
        float4 p2; // T.r, T.g, T.b, seed
        float4 p3; // gapFreq, gapThreshold, gapSharpness, flicker
        float4 p4; // width/radius, rotation, edgeBias, reserved
    };

    struct LightLeakFieldGPU {
        float4 h0; // sourceCount, aspect, margin, isBW
        float4 h1; // dwellNext, dwellCur, dwellPrev, framePitch
        float4 h2; // stripPosition, transportSign, smearLength, smearDecay
        float4 h3; // psfWeights (w0, w1, w2, w3)
        float4 h4; // blurScale, globalGain, enabled, seed
        float4 h5; // occluder: angle, offset, penumbra, residual
        float4 h6; // occluderNoiseAmp, occluderNoiseFreq, emulsionKnee, reserved
        LightLeakSourceGPU s0;
        LightLeakSourceGPU s1;
        LightLeakSourceGPU s2;
        LightLeakSourceGPU s3;
        LightLeakSourceGPU s4;
        LightLeakSourceGPU s5;
    };

    // MARK: - Color Space Helpers

    inline float linearToSRGBChannel(float c) {
        float a = abs(c);
        float enc = (a <= 0.0031308f)
            ? (12.92f * a)
            : (1.055f * pow(a, 1.0f / 2.4f) - 0.055f);
        return (c < 0.0f) ? -enc : enc;
    }

    inline float3 linearToSRGB(float3 c) {
        return float3(
            linearToSRGBChannel(c.x),
            linearToSRGBChannel(c.y),
            linearToSRGBChannel(c.z)
        );
    }

    inline float srgbToLinearChannel(float c) {
        float a = abs(c);
        float lin = (a <= 0.04045f)
            ? (a / 12.92f)
            : pow((a + 0.055f) / 1.055f, 2.4f);
        return (c < 0.0f) ? -lin : lin;
    }

    inline float3 srgbToLinear(float3 c) {
        return float3(
            srgbToLinearChannel(c.x),
            srgbToLinearChannel(c.y),
            srgbToLinearChannel(c.z)
        );
    }

    inline float3 linearToRec709(float3 c) {
        c = max(0.0f, c);
        float3 low = 4.5f * c;
        float3 high = 1.099f * pow(c, float3(0.45f)) - 0.099f;
        return select(high, low, c < 0.018f);
    }

    inline float3 linearToCineonLog(float3 c) {
        c = max(0.0f, c);
        // Standard Cineon 10-bit log curve normalized to 0..1
        float3 val = (685.0f + 300.0f * log10(max(c, 1e-5f) * (1.0f - 0.0108f) + 0.0108f)) / 1023.0f;
        return clamp(val, 0.0f, 1.0f);
    }

    // Closed-form Generalized Photographic H&D Filmic Curve:
    //   f(x) = scale * x^p / (x^(p*q) + k)^(1/q)
    // Exact analytic invariants for any p > 1, q > 0, W > 1:
    //   f(0) == 0.0, f(0.18) == 0.18 (exact 18% gray anchor), f(W) == 1.0 (exact finite white),
    //   C^infinity smooth & strictly increasing everywhere on (0, W] (zero Mach-band creases).
    inline float hdFilmicChannel(float x, float p, float q, float W, float k, float scale) {
        if (x <= 1e-7f) return 0.0f;
        float xc = clamp(x, 1e-7f, W);
        float xp = pow(xc, p);
        float denom = pow(pow(xp, q) + k, 1.0f / q);
        return (scale * xp) / max(denom, 1e-6f);
    }

    // Hybrid Capture-One-style Filmic Base Tone Map:
    //   - Shadows / toe: per-channel H&D curve for rich contrast & deep twilight blues
    //   - Midtones / highlights: smoothly blends (0.14..0.44 luma) to luminance-preserving H&D scaling
    //     so saturated warm highlights (sunsets, golden skin, lamps) keep pure rich chroma with zero
    //     milky washout and zero luminance-reversal halo rings
    //   - Single-channel excursions > capKnee: exact C2-continuous finite-white D-logE safety shoulder
    //     (S'(k+) == 1.0, S''(k+) == 0.0) rolling only the exceeding channel without crushing G/B
    //   - Preserves negative wide-gamut Display P3 / Adobe RGB linear excursions
    inline float3 applyFilmicToneMap(
        float3 rgb,
        float p,
        float q,
        float W,
        float capKnee
    ) {
        float3 gamutFloor = min(rgb, float3(0.0f));
        float3 pos = max(rgb, float3(0.0f));

        float pq = p * q;
        float u0q = pow(0.18f, pq);
        float uWq = pow(W, pq);
        float m0q = pow(0.18f, q);
        float k = (1.0f - m0q) / max(m0q / u0q - 1.0f / uWq, 1e-5f);
        float scale = pow(1.0f + k / uWq, 1.0f / q);

        float3 pc = float3(
            hdFilmicChannel(pos.r, p, q, W, k, scale),
            hdFilmicChannel(pos.g, p, q, W, k, scale),
            hdFilmicChannel(pos.b, p, q, W, k, scale)
        );

        float luma = dot(pos, float3(0.2126f, 0.7152f, 0.0722f));
        float lMapped = hdFilmicChannel(luma, p, q, W, k, scale);
        float lScale = (luma > 1e-6f) ? (lMapped / luma) : 0.0f;
        float3 lu = pos * lScale;

        // Per-channel C2-continuous finite-white safety shoulder applied ONLY to the luminance-scaled branch
        // so single-channel chromatic excursions (e.g. intense sunset Red > 1.0) roll off cleanly without
        // crushing G/B, while neutral whites converging to pc at luma -> W still reach exact 1.0 paper white!
        float maxLu = max(lu.r, max(lu.g, lu.b));
        if (maxLu > capKnee) {
            float capSpan = max(1.0f - capKnee, 0.02f);
            float hdrSpan = 2.5f;
            float a = 8.0f / capSpan;
            for (int it = 0; it < 6; it++) {
                float poly = 1.0f + a * hdrSpan + 0.5f * a * a * hdrSpan * hdrSpan;
                float fVal = capSpan * a - log(poly);
                float dfVal = capSpan - (hdrSpan + a * hdrSpan * hdrSpan) / poly;
                a = max(a - fVal / max(dfVal, 1e-4f), 0.1f);
            }
            float invLogNorm = 1.0f / log(1.0f + a * hdrSpan + 0.5f * a * a * hdrSpan * hdrSpan);
            if (lu.r > capKnee) {
                float ex = min(lu.r - capKnee, hdrSpan);
                lu.r = capKnee + capSpan * log(1.0f + a * ex + 0.5f * a * a * ex * ex) * invLogNorm;
            }
            if (lu.g > capKnee) {
                float ex = min(lu.g - capKnee, hdrSpan);
                lu.g = capKnee + capSpan * log(1.0f + a * ex + 0.5f * a * a * ex * ex) * invLogNorm;
            }
            if (lu.b > capKnee) {
                float ex = min(lu.b - capKnee, hdrSpan);
                lu.b = capKnee + capSpan * log(1.0f + a * ex + 0.5f * a * a * ex * ex) * invLogNorm;
            }
        }

        // Pure per-channel toe in shadows (rich twilight blue) -> 85% luminance-preserving across midtones
        // and golden highlights (0.44..2.0) -> smoothly converges back to per-channel pc as luma -> W so
        // extreme speculars & paper white naturally hit exact 1.000 white without dimming!
        float wLuma = 0.85f * smoothstep(0.14f, 0.44f, luma) * (1.0f - smoothstep(2.0f, W, luma));
        float3 mapped = mix(pc, lu, wLuma);

        float gamutScale = lScale * (1.0f - smoothstep(0.85f, 2.5f, luma));
        return mapped + gamutFloor * clamp(gamutScale, 0.0f, 1.5f);
    }

    inline float3 hslToRGB(float h, float s, float l) {
        float c = (1.0f - abs(2.0f * l - 1.0f)) * s;
        float hp = fract(h) * 6.0f;
        float x = c * (1.0f - abs(fmod(hp, 2.0f) - 1.0f));
        float3 rgb;
        if (hp < 1.0f) rgb = float3(c, x, 0.0f);
        else if (hp < 2.0f) rgb = float3(x, c, 0.0f);
        else if (hp < 3.0f) rgb = float3(0.0f, c, x);
        else if (hp < 4.0f) rgb = float3(0.0f, x, c);
        else if (hp < 5.0f) rgb = float3(x, 0.0f, c);
        else rgb = float3(c, 0.0f, x);
        float m = l - 0.5f * c;
        return rgb + m;
    }

    // MARK: - Tetrahedral 3D LUT Interpolation

    inline float3 sampleLUTTetrahedral(texture3d<float, access::read> lutTex, float3 rgb, float lutSize, float3 domainMin, float3 domainMax) {
        float3 norm = (rgb - domainMin) / max(domainMax - domainMin, float3(1e-5f));
        norm = clamp(norm, 0.0f, 1.0f);
        float maxIdx = lutSize - 1.0f;
        float3 pos = norm * maxIdx;
        int3 i0 = int3(floor(pos));
        int3 i1 = min(i0 + 1, int3(int(maxIdx)));
        float3 f = pos - float3(i0);

        float3 c000 = lutTex.read(uint3(i0.x, i0.y, i0.z)).rgb;
        float3 c111 = lutTex.read(uint3(i1.x, i1.y, i1.z)).rgb;

        float3 c1, c2;
        if (f.x >= f.y) {
            if (f.y >= f.z) {
                // x >= y >= z
                c1 = lutTex.read(uint3(i1.x, i0.y, i0.z)).rgb;
                c2 = lutTex.read(uint3(i1.x, i1.y, i0.z)).rgb;
                return c000 + f.x * (c1 - c000) + f.y * (c2 - c1) + f.z * (c111 - c2);
            } else if (f.x >= f.z) {
                // x >= z >= y
                c1 = lutTex.read(uint3(i1.x, i0.y, i0.z)).rgb;
                c2 = lutTex.read(uint3(i1.x, i0.y, i1.z)).rgb;
                return c000 + f.x * (c1 - c000) + f.z * (c2 - c1) + f.y * (c111 - c2);
            } else {
                // z >= x >= y
                c1 = lutTex.read(uint3(i0.x, i0.y, i1.z)).rgb;
                c2 = lutTex.read(uint3(i1.x, i0.y, i1.z)).rgb;
                return c000 + f.z * (c1 - c000) + f.x * (c2 - c1) + f.y * (c111 - c2);
            }
        } else {
            if (f.z >= f.y) {
                // z >= y >= x
                c1 = lutTex.read(uint3(i0.x, i0.y, i1.z)).rgb;
                c2 = lutTex.read(uint3(i0.x, i1.y, i1.z)).rgb;
                return c000 + f.z * (c1 - c000) + f.y * (c2 - c1) + f.x * (c111 - c2);
            } else if (f.z >= f.x) {
                // y >= z >= x
                c1 = lutTex.read(uint3(i0.x, i1.y, i0.z)).rgb;
                c2 = lutTex.read(uint3(i0.x, i1.y, i1.z)).rgb;
                return c000 + f.y * (c1 - c000) + f.z * (c2 - c1) + f.x * (c111 - c2);
            } else {
                // y >= x >= z
                c1 = lutTex.read(uint3(i0.x, i1.y, i0.z)).rgb;
                c2 = lutTex.read(uint3(i1.x, i1.y, i0.z)).rgb;
                return c000 + f.y * (c1 - c000) + f.x * (c2 - c1) + f.z * (c111 - c2);
            }
        }
    }

    // MARK: - Film Grain Noise Helpers

    // PCG32 integer hash -> zero floating-point offset artifacts
    inline uint pcg32(uint v) {
        uint state = v * 747796405u + 2891336453u;
        uint word = ((state >> ((state >> 28u) + 4u)) ^ state) * 277803737u;
        return (word >> 22u) ^ word;
    }

    inline float hash21(float2 p) {
        float3 p3 = fract(float3(p.xyx) * 0.1031f);
        p3 += dot(p3, p3.yzx + 33.33f);
        return fract((p3.x + p3.y) * p3.z);
    }

    inline float gaussianHash(float2 p) {
        // Sum of 3 uniform hashes -> smooth bell-shaped distribution centered at 0
        float u1 = hash21(p);
        float u2 = hash21(p + float2(37.17f, 19.83f));
        float u3 = hash21(p + float2(71.41f, 53.29f));
        return ((u1 + u2 + u3) / 3.0f - 0.5f) * 2.4f;
    }

    inline float valueNoise(float2 p) {
        float2 i = floor(p);
        float2 f = fract(p);
        float2 u = f * f * (3.0f - 2.0f * f);
        float a = gaussianHash(i);
        float b = gaussianHash(i + float2(1.0f, 0.0f));
        float c = gaussianHash(i + float2(0.0f, 1.0f));
        float d = gaussianHash(i + float2(1.0f, 1.0f));
        return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
    }

    inline float silverCrystalNoise(float2 p, float roughness) {
        // 2x2 jittered cell lookup for discrete silver halide crystal clusters
        float2 cell = floor(p);
        float2 frac = fract(p);

        float minDist = 8.0f;
        float2 bestCell = cell;

        for (int dy = -1; dy <= 1; dy++) {
            for (int dx = -1; dx <= 1; dx++) {
                if ((dx == 1 && frac.x < 0.35f) || (dx == -1 && frac.x > 0.65f)) continue;
                if ((dy == 1 && frac.y < 0.35f) || (dy == -1 && frac.y > 0.65f)) continue;
                float2 nCell = cell + float2(float(dx), float(dy));
                float2 jitter = float2(
                    hash21(nCell + float2(13.1f, 7.7f)),
                    hash21(nCell + float2(41.9f, 29.3f))
                );
                float2 center = float2(float(dx), float(dy)) + mix(0.15f, 0.85f, jitter);
                float2 diff = center - frac;
                float d = dot(diff, diff);
                if (d < minDist) {
                    minDist = d;
                    bestCell = nCell;
                }
            }
        }

        float dist = sqrt(minDist);
        float r = clamp(roughness, 0.0f, 1.0f);
        float polarity = gaussianHash(bestCell + float2(5.3f, 17.9f));
        // Higher roughness yields peakier, irregular cubic-crystal contrast (zero-mean odd shaping)
        polarity *= (1.0f + r * (0.42f * abs(polarity) - 0.08f));
        float radLo = mix(0.46f, 0.28f, r);
        float radHi = mix(0.54f, 0.68f, r);
        float rad = mix(radLo, radHi, hash21(bestCell + float2(83.7f, 11.3f)));
        // Larger inner edge = sharper, grittier crystal boundary (0% smooth soft T-grain -> 100% crisp cubic grain)
        float innerEdge = mix(0.15f, 0.82f, r);
        float profile = 1.0f - smoothstep(rad * innerEdge, rad, dist);
        return polarity * profile;
    }

    inline float filmNoise(float2 p, float roughness) {
        // Rotated octaves eliminate axis-aligned grid/linen artifacts
        const float2x2 rot1 = float2x2(0.80f, -0.60f, 0.60f, 0.80f);
        const float2x2 rot2 = float2x2(0.36f, -0.933f, 0.933f, 0.36f);
        const float2x2 rot3 = float2x2(0.928f, -0.371f, 0.371f, 0.928f);

        float r = clamp(roughness, 0.0f, 1.0f);
        float n1 = valueNoise(p);
        float n2 = valueNoise((rot1 * p) * 2.07f + float2(17.3f, 31.7f));
        float n3 = valueNoise((rot2 * p) * 4.19f + float2(43.1f, 11.9f));

        // L2-normalized octaves preserve constant variance while shifting energy toward finer grit as roughness increases
        float w2 = mix(0.25f, 0.65f, r);
        float w3 = mix(0.05f, 0.50f, r);
        float organic = (n1 * 0.70f + n2 * w2 + n3 * w3) * rsqrt(0.49f + w2 * w2 + w3 * w3);

        // Discrete silver halide crystal clusters with acutance edge controlled monotonically by roughness
        float c1 = silverCrystalNoise((rot2 * p) * 1.35f + float2(9.2f, 27.4f), r);
        float c2 = silverCrystalNoise((rot3 * p) * 2.65f + float2(51.8f, 14.6f), r);
        float wc2 = mix(0.20f, 0.70f, r);
        float crystal = (c1 * 0.85f + c2 * wc2) * rsqrt(0.7225f + wc2 * wc2) * 1.38f;

        // Equal-power blend (sqrt weights) prevents uncorrelated mid-range variance dip;
        // 0% = silky fine organic grain, 100% = crisp, gritty, irregular silver-halide clumps
        float crystalMix = mix(0.12f, 0.84f, r);
        float blended = sqrt(1.0f - crystalMix) * organic + sqrt(crystalMix) * crystal;
        float roughGain = mix(0.80f, 1.10f, r);
        return blended * (1.05f * roughGain);
    }

    // Soft organic C-41 dye-cloud fluctuation (no discrete Voronoi silverCrystalNoise facets;
    // coupler dye clouds diffuse ~10-15 um into soft overlapping spheres with lower NPS cutoff).
    inline float dyeCloudNoise(float2 p, float roughness) {
        const float2x2 rot1 = float2x2(0.80f, -0.60f, 0.60f, 0.80f);
        float r = clamp(roughness, 0.0f, 1.0f);
        float n1 = valueNoise(p);
        float n2 = valueNoise((rot1 * p) * 1.85f + float2(23.7f, 41.3f));
        float w2 = mix(0.18f, 0.42f, r);
        return (n1 * 0.88f + n2 * w2) * rsqrt(0.7744f + w2 * w2) * 1.12f;
    }

    // Grain coordinates in crystal-cell units, anchored to the final (cropped / straightened) print frame:
    // for a digital photo the crop IS the photograph, so grain keeps the same size relative to the finished
    // frame regardless of crop or straighten zoom, and the field is identical across preview proxy / full-res /
    // every export resolution. `footprintCells` returns the frame area (in cells) integrated by one output
    // pixel (the scan aperture).
    inline float2 grainFilmCoord(
        uint2 gid,
        uint outW,
        uint outH,
        constant ProcessUniforms& u,
        thread float& footprintCells
    ) {
        float cellsPerLong = 2200.0f / max(u.grain0.y, 0.25f);
        float outLong = float(max(max(outW, outH), 1u));
        footprintCells = cellsPerLong / outLong;
        float2 seedOffset = float2(0.0f);
        if (u.film0.y > 0.5f) {
            uint gs = uint(round(u.film0.y));
            float ox = float(pcg32(gs ^ 0x9E3779B9u) & 0x00FFFFFFu) * (4096.0f / 16777216.0f);
            float oy = float(pcg32(gs ^ 0x85EBCA6Bu) & 0x00FFFFFFu) * (4096.0f / 16777216.0f);
            seedOffset = float2(ox, oy);
        }
        return (float2(gid) + 0.5f) * footprintCells + seedOffset;
    }

    // Silver-halide / dye-cloud grain modelled as print-density granularity (Kodak E-58, Kane & Cookingham 1998):
    //  1. The density field lives on the film plane; each output pixel area-integrates it over its footprint,
    //     so RMS granularity obeys Selwyn's law (sigma * sqrt(A) ~ const) and a 2048px render matches a
    //     full-res render downsampled to 2048px instead of showing aliased per-pixel white noise.
    //  2. Density noise is applied multiplicatively in linear light (T = 10^-D), so blacks stay clean and
    //     the visual tone response follows print density, peaking in the lighter middle tones
    //     (Kodak: "graininess reproduced in the print is most apparent in the lighter middle tones").
    //  3. Color-negative dye layers: channel-independent printing-density noise with sigma_B ~ 2 sigma_R ~ 2 sigma_G,
    //     normalised to constant visual RMS granularity sigma_v = sqrt(.2368 sR^2 + .6579 sG^2 + .1053 sB^2).
    inline float3 applySilverHalideGrain(
        float3 srgb,
        uint2 gid,
        uint outW,
        uint outH,
        constant ProcessUniforms& u
    ) {
        float grainIntensity = u.grain0.x;
        if (grainIntensity <= 1e-4f) return srgb;

        float grainRoughness = u.grain0.z;
        float grainChroma = clamp(u.grain0.w, 0.0f, 1.0f);
        bool hasChroma = grainChroma > 0.001f;
        bool multiLayer = u.grainPhysics.x > 0.5f;

        float footprint;
        float2 filmCoord = grainFilmCoord(gid, outW, outH, u, footprint);

        // Scan-aperture integration of the achromatic (visually dominant, Bartleson) grain: stratified 2x2 taps
        // across the pixel footprint whenever a pixel spans a noticeable part of a crystal cell. The tap spread
        // eases in from 0 (= point sample) over footprint 0.24..0.40 cells so granularity stays continuous.
        int taps = (footprint < 0.24f) ? 1 : 2;
        float tapSpread = footprint * smoothstep(0.24f, 0.40f, footprint);
        float4 acc = float4(0.0f);
        for (int sy = 0; sy < taps; sy++) {
            for (int sx = 0; sx < taps; sx++) {
                float2 c = filmCoord + ((float2(float(sx), float(sy)) + 0.5f) / float(taps) - 0.5f) * tapSpread;
                acc.x += filmNoise(c, grainRoughness);
            }
        }
        acc.x /= float(taps * taps);
        // Beyond the tap budget the taps decorrelate, so finish the aperture integral analytically with
        // Selwyn's law (sigma^2 * A ~ const). The factor is exactly 1 at footprint ~0.77 cells (continuous);
        // the effective correlation area eases from 0.196 to 0.36 cell^2 as the 2x2 taps fully decorrelate
        // (calibrated against full-res renders box-downsampled to 1024..3072px).
        if (taps == 2) {
            float corrArea = min(0.196f + 0.15f * max(footprint - 0.9f, 0.0f), 0.36f);
            acc.x *= min(1.0f, 2.0f * sqrt(corrArea / (corrArea + footprint * footprint)));
        }

        // Dye-layer (chromatic) grain: lower spatial frequency (~0.38-0.55x of silver crystals) + soft
        // dye-cloud morphology + 2-tap diagonal aperture integration to prevent 2048px chroma aliasing
        // and 1:1 digital red/blue pixel speckles.
        if (hasChroma) {
            int cTaps = (footprint < 0.36f) ? 1 : 2;
            float cSpread = footprint * smoothstep(0.36f, 0.68f, footprint);
            float3 cAcc = float3(0.0f);
            for (int ct = 0; ct < cTaps; ct++) {
                float2 cOff = (cTaps == 1)
                    ? float2(0.0f)
                    : ((ct == 0) ? float2(-0.25f, -0.20f) : float2(0.25f, 0.20f)) * cSpread;
                float2 c = filmCoord + cOff;
                if (multiLayer) {
                    // Multi-Layer Dye Cloud NPS: R medium (0.46x, softer), G sharpest dye (0.55x), B coarsest (0.38x)
                    cAcc.x += dyeCloudNoise(c * 0.46f + float2(19.7f, 7.3f), grainRoughness * 0.70f);
                    cAcc.y += dyeCloudNoise(c * 0.55f + float2(5.3f, 11.7f), grainRoughness * 0.85f);
                    cAcc.z += dyeCloudNoise(c * 0.38f + float2(41.1f, 23.9f), grainRoughness * 0.50f);
                } else {
                    float2 cc = c * 0.44f;
                    cAcc.x += dyeCloudNoise(cc + float2(19.7f, 7.3f), grainRoughness * 0.5f);
                    cAcc.y += dyeCloudNoise(cc + float2(41.1f, 23.9f), grainRoughness * 0.5f);
                }
            }
            cAcc /= float(cTaps);
            float dyeFoot = footprint * 0.48f;
            float chromaSelwyn = (cTaps == 1)
                ? 1.0f
                : min(1.0f, 1.32f * sqrt(0.55f / (0.55f + dyeFoot * dyeFoot)));
            acc.yzw = cAcc * chromaSelwyn;
        }

        float gLuma = acc.x;
        float3 layerNoise = float3(gLuma);
        if (hasChroma) {
            if (multiLayer) {
                float w = grainChroma;
                float3 indep = float3(acc.y, acc.z, acc.w * 2.0f);
                // Keep visual RMS granularity constant as chroma grain is mixed in
                float norm = rsqrt((1.0f - w) * (1.0f - w) + w * w * (0.2368f + 0.6579f + 0.1053f * 4.0f));
                layerNoise = ((1.0f - w) * float3(gLuma) + w * indep) * norm;
            } else {
                float cWarmCool = acc.y;
                float cGreenMag = acc.z;
                layerNoise += float3(
                    0.70f * cWarmCool - 0.35f * cGreenMag,
                    0.60f * cGreenMag,
                    -0.70f * cWarmCool - 0.35f * cGreenMag
                ) * (grainChroma * 0.55f);
            }
        }

        // Print density of the local tone (reflection density relative to paper white)
        float3 srgbClamped = clamp(srgb, 0.0f, 1.0f);
        float pLuma = dot(srgbClamped, float3(0.2126f, 0.7152f, 0.0722f));
        float printD = -log10(max(srgbToLinearChannel(pLuma), 1e-3f));

        // Exposure / Push Coupling: printing up a thin negative (or lifting shadows) amplifies shadow grain
        float pushBoost = 1.0f;
        if (u.grainPhysics.w > 0.5f) {
            pushBoost += (max(0.0f, u.basic0.x) * 0.22f + max(0.0f, u.basic0.w) * 0.35f) * pow(clamp(1.0f - pLuma, 0.0f, 1.0f), 2.0f);
        }

        float3 outSRGB;
        if (u.grainPhysics.y > 0.5f) {
            // Natural tone grain curve: peaks in lighter middle tones (sRGB ~0.74), fades into paper white (D -> 0),
            // with a scanner base+fog transmittance pedestal so dark shadows (sRGB 0.06..0.28) retain organic
            // negative-scan silver texture without greying pure black (pLuma -> 0).
            float toneShape = smoothstep(0.0f, 0.25f, printD) * (1.0f - 0.42f * smoothstep(0.9f, 2.1f, printD));
            float3 deltaD = layerNoise * (grainIntensity * 0.283f * toneShape * pushBoost);
            float3 baseLin = srgbToLinear(srgb);
            float3 multFactor = exp2(-3.3219281f * deltaD);
            float shadowFog = 0.016f * smoothstep(0.012f, 0.13f, pLuma) * (1.0f - smoothstep(0.20f, 0.50f, pLuma));
            float3 lin = baseLin * multFactor + float3(shadowFog) * (multFactor - 1.0f);
            lin = max(lin, min(baseLin, float3(0.0f)));
            outSRGB = linearToSRGB(lin);
        } else {
            // Scanner-flat perceptual grain: uniform perceptual sigma across shadows, midtones & highlights,
            // fading out only at pure black and paper white to prevent one-sided clipping bias.
            float flatMask = smoothstep(0.0f, 0.05f, pLuma) * (1.0f - smoothstep(0.92f, 1.0f, pLuma));
            float3 deltaD = layerNoise * (grainIntensity * 0.283f * flatMask * pushBoost);
            outSRGB = srgb - deltaD * 0.495f;
        }
        bool isBWLUT = u.lutMin.w > 1.5f;
        return isBWLUT
            ? clamp(outSRGB, 0.0f, 1.0f)
            : clamp(outSRGB, -0.5f, 1.25f);
    }

    // MARK: - Main Compute Kernel

    kernel void darkroom_process(
        texture2d<float, access::sample> srcTex [[texture(0)]],
        texture2d<float, access::write> dstTex [[texture(1)]],
        texture1d<float, access::sample> curveTex [[texture(2)]],
        texture3d<float, access::read> lutTex [[texture(3)]],
        texture2d<float, access::sample> leakTex [[texture(4)]],
        constant ProcessUniforms& u [[buffer(0)]],
        uint2 gid [[thread_position_in_grid]]
    ) {
        uint outW = uint(u.dimensions.z);
        uint outH = uint(u.dimensions.w);
        if (gid.x >= outW || gid.y >= outH) return;

        constexpr sampler linearSampler(coord::normalized, address::clamp_to_edge, filter::linear);

        // 1. Geometry Transform (Crop + Auto-Inscribed Straighten + 90-degree rotation)
        float2 uvOut = (float2(gid) + 0.5f) / float2(outW, outH);
        float2 uvRot = u.cropRect.xy + uvOut * u.cropRect.zw;

        int rotSteps = int(round(u.lutMax.w)) & 3;
        float srcW = u.dimensions.x;
        float srcH = u.dimensions.y;
        float rotW = (rotSteps % 2 == 0) ? srcW : srcH;
        float rotH = (rotSteps % 2 == 0) ? srcH : srcW;
        float rotAspect = rotW / max(rotH, 1.0f);

        // Straighten around (0.5, 0.5) with exact inscribed scale (eliminates black corner triangles)
        float theta = -u.basic1.w;
        float inscribeScale = 1.0f;
        if (abs(theta) > 1e-5f) {
            float c = cos(theta);
            float s = sin(theta);
            float maxAxisRatio = max(rotAspect, 1.0f / max(rotAspect, 1e-4f));
            inscribeScale = 1.0f / max(abs(c) + maxAxisRatio * abs(s), 1.0f);
            float2 p = (uvRot - 0.5f) * inscribeScale * float2(rotAspect, 1.0f);
            float2 pr = float2(p.x * c - p.y * s, p.x * s + p.y * c);
            uvRot = pr / float2(rotAspect, 1.0f) + 0.5f;
        }
        uvRot = clamp(uvRot, 0.0f, 1.0f);

        // Inverse 90-degree CW rotation
        float2 uvSrc;
        if (rotSteps == 0) {
            uvSrc = uvRot;
        } else if (rotSteps == 1) {
            uvSrc = float2(uvRot.y, 1.0f - uvRot.x);
        } else if (rotSteps == 2) {
            uvSrc = float2(1.0f - uvRot.x, 1.0f - uvRot.y);
        } else {
            uvSrc = float2(1.0f - uvRot.y, uvRot.x);
        }

        // Uniform anti-aliased box-bilinear prefilter when downscaling a large source texture directly
        float footprintX = (rotW * u.cropRect.z * inscribeScale) / max(float(outW), 1.0f);
        float footprintY = (rotH * u.cropRect.w * inscribeScale) / max(float(outH), 1.0f);
        float downsampleRatio = max(footprintX, footprintY);
        float3 rgb;
        if (downsampleRatio > 1.8f) {
            int gridN = (downsampleRatio > 3.8f) ? 4 : 2;
            float2 spanSrc = (rotSteps % 2 == 0)
                ? float2(footprintX / srcW, footprintY / srcH)
                : float2(footprintY / srcW, footprintX / srcH);
            float3 acc = float3(0.0f);
            for (int sy = 0; sy < gridN; sy++) {
                float fy = (float(sy) + 0.5f) / float(gridN) - 0.5f;
                for (int sx = 0; sx < gridN; sx++) {
                    float fx = (float(sx) + 0.5f) / float(gridN) - 0.5f;
                    acc += srcTex.sample(linearSampler, clamp(uvSrc + float2(fx, fy) * spanSrc, 0.0f, 1.0f)).rgb;
                }
            }
            rgb = acc / float(gridN * gridN);
        } else {
            rgb = srcTex.sample(linearSampler, uvSrc).rgb;
        }
        float resScale = max(srcW, srcH) / 2048.0f;
        float clampedResScale = clamp(resScale, 1.0f, 1.5f);
        float2 pxUnit = float2(clampedResScale / srcW, clampedResScale / srcH);

        // Emulsion MTF Micro-Softening (kept within <=1.5 source pixels to prevent multi-res ghosting)
        if (u.grain0.x > 1e-4f && u.grainPhysics.z > 0.5f) {
            float2 mtfRadius = pxUnit * (0.70f * (0.5f + max(u.grain0.y, 0.25f) * 0.5f) * u.grain0.x);
            float3 n1 = srcTex.sample(linearSampler, uvSrc + float2( mtfRadius.x,  mtfRadius.y)).rgb;
            float3 n2 = srcTex.sample(linearSampler, uvSrc + float2(-mtfRadius.x,  mtfRadius.y)).rgb;
            float3 n3 = srcTex.sample(linearSampler, uvSrc + float2( mtfRadius.x, -mtfRadius.y)).rgb;
            float3 n4 = srcTex.sample(linearSampler, uvSrc + float2(-mtfRadius.x, -mtfRadius.y)).rgb;
            float3 blurred = (rgb * 2.0f + n1 + n2 + n3 + n4) / 6.0f;
            rgb = mix(rgb, blurred, u.grain0.x * 0.42f);
        }

        // Positive Sharpness (isotropic 3x3 Gaussian USM with noise-floor threshold;
        // negative sharpness / vintage de-sharpening runs as a cascaded separable Gaussian pass in RenderEngine)
        float sharpness = u.optics1.x;
        if (sharpness > 1e-4f) {
            float2 o1 = pxUnit * 1.0f;
            const float3 lumaW = float3(0.2126f, 0.7152f, 0.0722f);
            float sLuma = dot(rgb, lumaW);
            float c1 = dot(srcTex.sample(linearSampler, uvSrc + float2( o1.x,  0.0f)).rgb, lumaW);
            float c2 = dot(srcTex.sample(linearSampler, uvSrc + float2(-o1.x,  0.0f)).rgb, lumaW);
            float c3 = dot(srcTex.sample(linearSampler, uvSrc + float2( 0.0f,  o1.y)).rgb, lumaW);
            float c4 = dot(srcTex.sample(linearSampler, uvSrc + float2( 0.0f, -o1.y)).rgb, lumaW);
            float d1 = dot(srcTex.sample(linearSampler, uvSrc + float2( o1.x,  o1.y)).rgb, lumaW);
            float d2 = dot(srcTex.sample(linearSampler, uvSrc + float2(-o1.x,  o1.y)).rgb, lumaW);
            float d3 = dot(srcTex.sample(linearSampler, uvSrc + float2( o1.x, -o1.y)).rgb, lumaW);
            float d4 = dot(srcTex.sample(linearSampler, uvSrc + float2(-o1.x, -o1.y)).rgb, lumaW);
            float blurLuma = (4.0f * sLuma + 2.0f * (c1 + c2 + c3 + c4) + (d1 + d2 + d3 + d4)) / 16.0f;
            float relDetail = (sLuma - blurLuma) / max(sLuma, 0.06f);
            float gate = smoothstep(0.008f, 0.028f, abs(relDetail));
            float detail = clamp(relDetail, -0.32f, 0.32f) * gate;
            rgb *= max(0.0f, 1.0f + detail * sharpness * 1.05f);
        }

        // 2. Linear-Light Basic Adjustments
        // White balance / CMY dichroic filtration
        rgb *= max(u.wbGain.xyz, float3(0.2f));

        // Physical Exposure
        rgb *= exp2(u.basic0.x);

        // Highlights & Shadows in linear space (HDR-aware)
        float luma = dot(rgb, float3(0.2126f, 0.7152f, 0.0722f));
        float maxC = max(rgb.r, max(rgb.g, rgb.b));
        float peakLuma = max(luma, maxC * 0.85f);
        float highlights = u.basic0.z;
        float shadows = u.basic0.w;

        if (abs(shadows) > 1e-4f) {
            float pShadowLuma = linearToSRGBChannel(clamp(luma, 0.0f, 1.0f));
            float shMask = pow(clamp(1.0f - pShadowLuma / 0.55f, 0.0f, 1.0f), 1.8f);
            if (shadows > 1e-4f) {
                // Smooth perceptual shadow lift with gentle black-point toe anchor (zero 5px edge halo)
                float toeAnchor = mix(0.78f, 1.0f, smoothstep(0.0f, 0.045f, pShadowLuma));
                rgb *= exp2(shadows * shMask * toeAnchor * 2.5f);
            } else {
                rgb *= exp2(shadows * shMask * 1.6f);
            }
        }
        if (highlights < -1e-4f) {
            float h = -highlights;
            float pivot = 0.18f;
            if (peakLuma > pivot) {
                float uExcess = peakLuma - pivot;
                // Strictly monotonic HDR compression (p = 0.82 < 1 guarantees f'(u) > 0 for all u >= 0)
                float compressed = pivot + uExcess / pow(1.0f + (1.80f * h) * uExcess, 0.82f);
                float gain = compressed / max(peakLuma, 1e-5f);
                rgb *= gain;

                // Subtle hue-preserving desaturation only on extreme recovered HDR highlights
                if (peakLuma > 0.75f) {
                    float recLuma = dot(rgb, float3(0.2126f, 0.7152f, 0.0722f));
                    float satDrop = smoothstep(0.75f, 1.80f, peakLuma) * h * 0.18f;
                    rgb = mix(rgb, float3(recLuma), satDrop);
                }
            }
        } else if (highlights > 1e-4f) {
            float hiMask = smoothstep(0.22f, 1.0f, peakLuma);
            rgb *= exp2(highlights * hiMask * 1.15f);
        }

        // Contrast around 0.18 middle gray (HDR-safe & wide-gamut-preserving filmic S-curve)
        float contrast = u.basic0.y;
        if (abs(contrast) > 1e-4f) {
            float3 gamutFloor = min(rgb, float3(0.0f));
            float cLuma = max(dot(rgb, float3(0.2126f, 0.7152f, 0.0722f)), 1e-5f);
            float t = cLuma / (cLuma + 0.18f);
            float k = exp2(contrast * 0.75f);
            float tC = (t < 0.5f)
                ? (0.5f * pow(2.0f * t, k))
                : (1.0f - 0.5f * pow(2.0f * (1.0f - t), k));
            float newLuma = 0.18f * tC / max(1.0f - tC, 1e-4f);
            float lumaScale = newLuma / cLuma;
            rgb *= lumaScale;
            // Gentle filmic chroma coupling without neon oversaturation
            float cSat = 1.0f + contrast * 0.10f;
            float3 minAllowed = min(gamutFloor * lumaScale * max(cSat, 1.0f), float3(0.0f));
            rgb = max(float3(newLuma) + (rgb - float3(newLuma)) * cSat, minAllowed);
        }

        // Capture pre-filmic HDR linear peak energy for physically-scaled halation extraction
        float3 hdrPos = max(rgb, float3(0.0f));
        float hdrLuma = dot(hdrPos, float3(0.2126f, 0.7152f, 0.0722f));
        float hdrMaxC = max(hdrPos.r, max(hdrPos.g, hdrPos.b));
        float hdrPeak = min(max(hdrPos.r, max(hdrLuma, hdrMaxC * 0.90f)), 64.0f);

        // Process-aware Generalized Photographic H&D Filmic Base Curve (scene-referred linear -> display linear):
        // Replaces Apple's consumer boost with a Capture-One-grade Film Standard curve for Original RAW
        // and process-calibrated latitude shoulders for Negatives / Slide / Instant while keeping exact
        // 0.18 -> 0.18 middle-gray anchor and finite paper white W across all 5 processes.
        // - Original RAW (0): p=1.38, q=1.45, W=5.5, capKnee=0.86 (Film Standard)
        // - Color Negative (1): p=1.28, q=1.40, W=6.4, capKnee=0.82 (multi-stop negative latitude)
        // - B&W Negative (2): p=1.26, q=1.36, W=6.2, capKnee=0.80 (silver-gelatin latitude)
        // - Slide / Reversal (3): p=1.35, q=1.68, W=4.2, capKnee=0.90 (punchy backlit slide clarity)
        // - Instant (4): p=1.30, q=1.44, W=5.0, capKnee=0.85
        int filmProcess = int(round(u.film0.x));
        float shoulderBlend = (u.lutMin.w > 0.5f) ? clamp(u.split1.y, 0.0f, 1.0f) : 0.0f;
        float targetP = 1.38f;
        float targetQ = 1.45f;
        float targetW = 5.5f;
        float targetCap = 0.86f;
        if (filmProcess == 1 || filmProcess == 5) {
            targetP = 1.28f;
            targetQ = 1.40f;
            targetW = 6.4f;
            targetCap = 0.82f;
        } else if (filmProcess == 2) {
            targetP = 1.26f;
            targetQ = 1.36f;
            targetW = 6.2f;
            targetCap = 0.80f;
        } else if (filmProcess == 3) {
            targetP = 1.35f;
            targetQ = 1.68f;
            targetW = 4.2f;
            targetCap = 0.90f;
        } else if (filmProcess == 4) {
            targetP = 1.30f;
            targetQ = 1.44f;
            targetW = 5.0f;
            targetCap = 0.85f;
        }
        float filmP = mix(1.38f, targetP, shoulderBlend);
        float filmQ = mix(1.45f, targetQ, shoulderBlend);
        float filmW = mix(5.5f, targetW, shoulderBlend);
        float filmCap = mix(0.86f, targetCap, shoulderBlend);

        float preFilmicMax = max(rgb.r, max(rgb.g, rgb.b));
        rgb = applyFilmicToneMap(rgb, filmP, filmQ, filmW, filmCap);

        // Gentle dye-layer highlight desaturation only for genuine >1.8 HDR overexposure on color film stocks
        if (preFilmicMax > 1.8f && u.lutMin.w > 0.5f && u.lutMin.w < 1.5f) {
            float desatMax = (filmProcess == 1 || filmProcess == 5) ? 0.22f : 0.12f;
            float hiDesat = smoothstep(1.8f, 5.5f, preFilmicMax) * desatMax * shoulderBlend;
            float rolledLuma = dot(rgb, float3(0.2126f, 0.7152f, 0.0722f));
            rgb = mix(rgb, float3(rolledLuma), hiDesat);
        }

        // Per-stock middle-gray (0.18) H&D exposure calibration (white-anchored Mobius rational curve):
        // Applied post-filmic so stockExposureEV shifts 0.18 middle gray by exact EV stops while keeping
        // black (0.0) and paper white (1.0) strictly pinned across all 49 film stocks.
        float stockBiasEV = u.film0.w;
        if (abs(stockBiasEV) > 1e-4f) {
            float3 gamutFloorS = min(rgb, float3(0.0f));
            float3 posS = max(rgb, float3(0.0f));
            float sLuma = max(dot(posS, float3(0.2126f, 0.7152f, 0.0722f)), 1e-5f);
            float maxChS = max(posS.r, max(posS.g, posS.b));
            float targetMid = clamp(0.18f * exp2(stockBiasEV), 0.04f, 0.55f);
            float aMid = (0.82f * targetMid) / max(0.18f * (1.0f - targetMid), 1e-4f);
            float anchorSig = (aMid > 1.0f) ? max(sLuma, maxChS) : mix(sLuma, maxChS, 0.65f);
            float aEff = mix(aMid, 1.0f, smoothstep(0.68f, 1.0f, anchorSig));
            float mappedLuma = (aEff * sLuma) / max(1.0f + (aEff - 1.0f) * sLuma, 1e-4f);
            float scaleS = mappedLuma / sLuma;
            rgb = max(rgb * scaleS, min(gamutFloorS * scaleS, float3(0.0f)));
        }

        // Saturation in linear space (soft-shoulder gamut-aware, preserving true wide-gamut RAW colors)
        float sat = 1.0f + u.basic1.x;
        if (abs(u.basic1.x) > 1e-4f) {
            float3 gamutFloor = min(rgb, float3(0.0f));
            float minCh = min(rgb.r, min(rgb.g, rgb.b));
            float lumaSat = dot(rgb, float3(0.2126f, 0.7152f, 0.0722f));
            float effSat = sat;
            if (sat > 1.0f) {
                float maxCh = max(rgb.r, max(rgb.g, rgb.b));
                float curSat = (maxCh > 1e-4f) ? clamp((maxCh - max(minCh, 0.0f)) / maxCh, 0.0f, 1.0f) : 0.0f;
                effSat = 1.0f + (sat - 1.0f) * (1.0f - 0.55f * curSat * curSat);
            }
            float3 boosted = float3(lumaSat) + (rgb - float3(lumaSat)) * effSat;
            float minB = min(boosted.r, min(boosted.g, boosted.b));
            if (minCh >= 0.0f && minB < 0.0f && lumaSat > 1e-5f) {
                float safeScale = lumaSat / max(lumaSat - minB, 1e-5f);
                boosted = float3(lumaSat) + (boosted - float3(lumaSat)) * safeScale;
            }
            rgb = max(boosted, max(gamutFloor * 1.15f, float3(-0.5f)));
        }

        // Optical Lens Vignette in linear space (diagonal-normalized cos^4 falloff)
        float vignette = u.optics0.y;
        if (vignette > 1e-4f) {
            float outAspect = float(outW) / max(float(outH), 1.0f);
            float2 aspectScale = (outAspect >= 1.0f)
                ? float2(outAspect, 1.0f)
                : float2(1.0f, 1.0f / outAspect);
            float2 vp = (uvOut - 0.5f) * 2.0f * aspectScale;
            float maxR2 = dot(aspectScale, aspectScale);
            float rNorm = sqrt(clamp(dot(vp, vp) / max(maxR2, 1e-5f), 0.0f, 1.0f));
            float cosTheta = cos(rNorm * 0.96f);
            float vFalloff = pow(max(cosTheta, 0.0f), 4.0f);
            float vFactor = mix(1.0f, vFalloff, vignette);
            rgb *= vFactor;
            hdrPeak *= vFactor;
        }

        // 2b. Physical 35mm Film Light-Leak Exposure (pre-curve, pre-LUT, pre-grain, pre-halation)
        if (u.optics1.y > 0.5f) {
            // Canonical 35mm camera coordinates: u along film-transport (long) axis, v across it
            float2 canUV = (srcW >= srcH) ? uvSrc : float2(uvSrc.y, 1.0f - uvSrc.x);
            float margin = max(u.optics1.z, 0.0f);
            float2 leakUV = (canUV + margin) / (1.0f + 2.0f * margin);
            float3 leakAdded = max(leakTex.sample(linearSampler, leakUV).rgb, float3(0.0f));
            float peakLeak = max(leakAdded.r, max(leakAdded.g, leakAdded.b));
            if (peakLeak > 1e-5f) {
                // Sub-LSB optical micro-dither only when Film Grain is off (grain already breaks 8-bit banding;
                // avoids injecting redundant 1px high-frequency Cr noise that inflates 45MP 100%-quality JPEGs).
                if (u.grain0.x <= 0.01f) {
                    float lSeed = u.optics1.w;
                    float dither = 1.0f + (hash21(float2(gid) + float2(lSeed * 0.13f, lSeed * 0.29f)) - 0.5f) * 0.0035f;
                    leakAdded = max(leakAdded * dither, float3(0.0f));
                }

                // Three-layer emulsion exposure (E_total = S^-1(baseLin) + E_leak) + per-channel D-logE shoulder:
                // Inverting the shoulder on baseLin first guarantees exact C^inf identity at leakAdded = 0
                // and strictly monotonic warming even on bright clouds/highlights (>0.65) with zero dead zone.
                float3 gamutNeg = min(rgb, float3(0.0f)) * exp(-peakLeak * 2.5f);
                float3 baseLin = clamp(rgb, 0.0f, 0.996f);
                float knee = clamp(u.optics0.w, 0.25f, 0.85f);
                float span = 1.0f - knee;
                float3 hiExcess = max(baseLin - knee, float3(0.0f));
                float3 eScene = min(baseLin, float3(knee)) + (span * hiExcess) / max(float3(1.0f) - baseLin, float3(0.004f));
                float3 E = eScene + leakAdded;
                float3 excess = max(E - knee, float3(0.0f));
                float3 rolled = min(E, float3(knee)) + span * (excess / (excess + span));
                rgb = gamutNeg + clamp(rolled, 0.0f, 1.0f);
            }
        }

        // 3. Perceptual Space (Extended sRGB preserves Display P3 / Adobe RGB wide-gamut excursions)
        float3 srgbFull = clamp(linearToSRGB(rgb), -0.5f, 1.25f);
        float3 srgbClamped = clamp(srgbFull, 0.0f, 1.0f);
        float3 gamutDelta = srgbFull - srgbClamped;

        // Curves (1D LUT: R, G, B, Master with half-texel center alignment + linear gamut continuation)
        float mR = curveTex.sample(linearSampler, (srgbClamped.r * 1023.0f + 0.5f) / 1024.0f).a;
        float mG = curveTex.sample(linearSampler, (srgbClamped.g * 1023.0f + 0.5f) / 1024.0f).a;
        float mB = curveTex.sample(linearSampler, (srgbClamped.b * 1023.0f + 0.5f) / 1024.0f).a;
        float3 curvedRGB = float3(
            curveTex.sample(linearSampler, (clamp(mR, 0.0f, 1.0f) * 1023.0f + 0.5f) / 1024.0f).r,
            curveTex.sample(linearSampler, (clamp(mG, 0.0f, 1.0f) * 1023.0f + 0.5f) / 1024.0f).g,
            curveTex.sample(linearSampler, (clamp(mB, 0.0f, 1.0f) * 1023.0f + 0.5f) / 1024.0f).b
        );
        float3 srgb = curvedRGB + gamutDelta;

        // 4. Film 3D LUT with Tetrahedral Interpolation
        float lutMode = u.lutMin.w;
        bool isBWLUT = lutMode > 1.5f;
        float lutIntensity = u.split1.y;
        if (lutMode > 0.5f && lutIntensity > 1e-4f) {
            int inputSpace = int(round(u.split1.w));
            float3 srgbIn = clamp(srgb, 0.0f, 1.0f);
            float3 preLUTDelta = srgb - srgbIn;
            float3 lutIn = srgbIn;
            if (inputSpace == 1) {
                // Rec.709
                lutIn = linearToRec709(srgbToLinear(srgbIn));
            } else if (inputSpace == 2) {
                // Cineon Log
                lutIn = linearToCineonLog(srgbToLinear(srgbIn));
            } else if (inputSpace == 3) {
                // Linear
                lutIn = srgbToLinear(srgbIn);
            }

            float3 lutOut = clamp(sampleLUTTetrahedral(
                lutTex,
                lutIn,
                u.split1.z,
                u.lutMin.xyz,
                u.lutMax.xyz
            ), 0.0f, 1.0f);
            if (isBWLUT) {
                srgb = lutOut;
            } else {
                srgb = mix(srgb, lutOut + preLUTDelta * 0.75f, lutIntensity);
            }
        }

        // Split Toning (applied after Film LUT so B&W stocks can be toned & color LUTs don't shift hue)
        float shSat = u.split0.y;
        float hiSat = u.split0.w;
        if (shSat > 1e-4f || hiSat > 1e-4f) {
            float3 stClamped = clamp(srgb, 0.0f, 1.0f);
            float pLuma = dot(stClamped, float3(0.2126f, 0.7152f, 0.0722f));
            // Negative balance (left) shifts pivot higher -> favors Shadows; positive balance (right) shifts pivot lower -> favors Highlights
            float pivot = clamp(0.5f - u.split1.x * 0.35f, 0.1f, 0.9f);
            float shWeight = clamp((pivot - pLuma) / pivot, 0.0f, 1.0f);
            float hiWeight = clamp((pLuma - pivot) / (1.0f - pivot), 0.0f, 1.0f);

            float blackGuard = smoothstep(0.0f, 0.10f, pLuma);
            float whiteGuard = 1.0f - smoothstep(0.90f, 1.0f, pLuma);
            float3 shColor = hslToRGB(u.split0.x, 1.0f, 0.5f) - 0.5f;
            float3 hiColor = hslToRGB(u.split0.z, 1.0f, 0.5f) - 0.5f;
            shColor -= dot(shColor, float3(0.2126f, 0.7152f, 0.0722f));
            hiColor -= dot(hiColor, float3(0.2126f, 0.7152f, 0.0722f));

            float3 stDelta = shColor * (shSat * 0.42f * shWeight * shWeight * blackGuard)
                           + hiColor * (hiSat * 0.42f * hiWeight * hiWeight * whiteGuard);
            float3 minFloor = min(srgb, float3(0.0f));
            float3 maxCeil = max(srgb, float3(1.0f));
            srgb = clamp(srgb + stDelta, minFloor, maxCeil);
        }

        // Film Fade / Matte Black (luminance-unified toe lift without shadow color cast)
        float fade = u.optics0.x;
        if (fade > 1e-4f) {
            float fLuma = clamp(dot(srgb, float3(0.2126f, 0.7152f, 0.0722f)), 0.0f, 1.0f);
            float lift = fade * 0.14f;
            float toe = max(1.0f - fLuma / 0.48f, 0.0f);
            float toe2 = toe * toe;
            float3 matteRGB = mix(srgb, float3(fLuma), fade * toe2 * 0.28f);
            float3 minFloor = min(srgb, float3(0.0f));
            float3 maxCeil = max(srgb, float3(1.0f));
            srgb = clamp(matteRGB + float3(lift * toe2), minFloor, maxCeil);
        }

        // 5. Inline Silver Halide Grain when no optical post-passes follow
        // (when De-sharpen / Clarity / Black Mist / Halation are active, grain runs post-optics via film_grain_apply)
        if (u.optics0.z > 0.5f) {
            srgb = applySilverHalideGrain(srgb, gid, outW, outH, u);
        }

        float outAlpha = (u.film0.z > 0.5f) ? hdrPeak : 1.0f;
        dstTex.write(float4(srgb, outAlpha), gid);
    }

    kernel void film_grain_apply(
        texture2d<float, access::read> baseTex [[texture(0)]],
        texture2d<float, access::write> dstTex [[texture(1)]],
        constant ProcessUniforms& u [[buffer(0)]],
        uint2 gid [[thread_position_in_grid]]
    ) {
        uint outW = uint(u.dimensions.z);
        uint outH = uint(u.dimensions.w);
        if (gid.x >= outW || gid.y >= outH) return;

        float3 srgb = baseTex.read(gid).rgb;
        srgb = applySilverHalideGrain(srgb, gid, outW, outH, u);
        dstTex.write(float4(srgb, 1.0f), gid);
    }

    // MARK: - Film Halation Compute Kernels

    kernel void halation_extract(
        texture2d<float, access::sample> srcTex [[texture(0)]],
        texture2d<float, access::write> haloTex [[texture(1)]],
        constant float4& params [[buffer(0)]], // x: threshold, y: haloW, z: haloH, w: mode (0=Halation, 1=Bloom, 2=B&W Silver)
        uint2 gid [[thread_position_in_grid]]
    ) {
        uint w = uint(params.y);
        uint h = uint(params.z);
        if (gid.x >= w || gid.y >= h) return;

        constexpr sampler s(coord::normalized, address::clamp_to_edge, filter::linear);
        int mode = int(round(params.w));
        float thresh = clamp(params.x, 0.0f, 0.99f);

        // Area-integrating multi-tap prefilter so 45MP->512px (16x) never drops thin 1-2px specular highlights
        float ratio = max(float(srcTex.get_width()) / float(w), float(srcTex.get_height()) / float(h));
        int gridN = clamp(int(ceil(ratio * 0.5f)), 1, 8);
        float2 cellSize = float2(1.0f / float(w), 1.0f / float(h));
        float2 uvBase = float2(gid) * cellSize;
        float3 accHalo = float3(0.0f);

        for (int sy = 0; sy < gridN; sy++) {
            float v = uvBase.y + ((float(sy) + 0.5f) / float(gridN)) * cellSize.y;
            for (int sx = 0; sx < gridN; sx++) {
                float uCoord = uvBase.x + ((float(sx) + 0.5f) / float(gridN)) * cellSize.x;
                float4 sampled = srcTex.sample(s, float2(uCoord, v));
                float3 rgb = clamp(sampled.rgb, 0.0f, 1.0f);
                float luma = dot(rgb, float3(0.2126f, 0.7152f, 0.0722f));
                if (mode == 3 || mode == 4) {
                    float veil = smoothstep(0.28f, 0.98f, luma) * pow(clamp(luma, 0.0f, 1.0f), 1.25f);
                    float3 mistTint = (mode == 4) ? float3(luma) : rgb;
                    accHalo += veil * mistTint;
                } else {
                    // Use pre-shoulder HDR linear peak energy packed in alpha so real light sources
                    // (4x..16x) radiate dramatically stronger halation than diffuse white walls (~0.85x)
                    float hdrPeak = max(sampled.a, srgbToLinearChannel(luma));
                    float threshLin = max(srgbToLinearChannel(thresh), 0.05f);
                    float ratio = hdrPeak / threshLin;
                    if (ratio > 1.0f) {
                        // Convolve linear irradiance excess (rather than pre-blur log2) so intense compact
                        // point lamps (8x..16x) radiate dramatically stronger halation than large windows (~3x);
                        // soft saturation happens post-blur via 1 - exp(-rawH) in halation_composite.
                        float linExcess = min(ratio - 1.0f, 28.0f);
                        float onset = smoothstep(0.0f, 0.32f, linExcess);
                        float excess = onset * (0.60f * linExcess);
                        float3 tint;
                        if (mode == 2) {
                            tint = float3(1.0f);
                        } else if (mode == 1) {
                            float peakCh = max(rgb.r, max(rgb.g, rgb.b));
                            tint = (peakCh > 1e-4f) ? (rgb / peakCh) : float3(1.0f);
                        } else {
                            // Physical film-base halation: reflected light hits red layer first (R >> G, B ~ 0)
                            tint = float3(1.0f, mix(0.18f, 0.28f, rgb.g), 0.015f);
                        }
                        accHalo += excess * tint;
                    }
                }
            }
        }
        haloTex.write(float4(accHalo / float(gridN * gridN), 1.0f), gid);
    }

    kernel void halation_blur(
        texture2d<float, access::sample> srcTex [[texture(0)]],
        texture2d<float, access::write> dstTex [[texture(1)]],
        constant float4& params [[buffer(0)]], // x: dirX, y: dirY, z: w, w: h
        uint2 gid [[thread_position_in_grid]]
    ) {
        uint w = uint(params.z);
        uint h = uint(params.w);
        if (gid.x >= w || gid.y >= h) return;

        constexpr sampler s(coord::normalized, address::clamp_to_edge, filter::linear);
        float2 texel = float2(1.0f / float(w), 1.0f / float(h));
        float2 dir = params.xy * texel;
        float2 uv = (float2(gid) + 0.5f) * texel;

        const float weights[5] = { 0.227027f, 0.1945946f, 0.1216216f, 0.054054f, 0.016216f };
        float4 sum = srcTex.sample(s, uv) * weights[0];
        for (int i = 1; i < 5; i++) {
            float2 off = dir * float(i);
            sum += srcTex.sample(s, uv + off) * weights[i];
            sum += srcTex.sample(s, uv - off) * weights[i];
        }
        dstTex.write(sum, gid);
    }

    kernel void halation_composite(
        texture2d<float, access::read> baseTex [[texture(0)]],
        texture2d<float, access::sample> haloTex [[texture(1)]],
        texture2d<float, access::write> dstTex [[texture(2)]],
        constant float4& params [[buffer(0)]], // x: intensity, y: outW, z: outH, w: preserveAlpha (0/1)
        uint2 gid [[thread_position_in_grid]]
    ) {
        uint w = uint(params.y);
        uint h = uint(params.z);
        if (gid.x >= w || gid.y >= h) return;

        constexpr sampler s(coord::normalized, address::clamp_to_edge, filter::linear);
        float2 uv = (float2(gid) + 0.5f) / float2(w, h);
        float4 base4 = baseTex.read(gid);
        float3 base = base4.rgb;
        // Exponential shoulder (1 - exp(-E)) prevents flat-top clipping on intense HDR lamps and
        // naturally shifts intense halation cores from deep red toward glowing orange-amber
        float3 rawH = max(haloTex.sample(s, uv).rgb * params.x, float3(0.0f));
        float3 halo = 1.0f - exp(-rawH);
        // Soft screen blend preserving extended-gamut negative excursions when halo -> 0
        float3 baseUpper = min(base, float3(1.0f));
        float3 out = 1.0f - (1.0f - baseUpper) * (1.0f - halo) + max(base - 1.0f, float3(0.0f)) * (1.0f - halo);
        float outA = (params.w > 0.5f) ? base4.a : 1.0f;
        dstTex.write(float4(clamp(out, -0.5f, 1.25f), outA), gid);
    }

    // MARK: - Guided Filter Clarity Kernels

    kernel void clarity_prepare(
        texture2d<float, access::sample> srcTex [[texture(0)]],
        texture2d<float, access::write> dstTex [[texture(1)]],
        constant float4& params [[buffer(0)]], // x: w, y: h
        uint2 gid [[thread_position_in_grid]]
    ) {
        uint w = uint(params.x);
        uint h = uint(params.y);
        if (gid.x >= w || gid.y >= h) return;

        constexpr sampler s(coord::normalized, address::clamp_to_edge, filter::linear);
        float ratio = max(float(srcTex.get_width()) / float(w), float(srcTex.get_height()) / float(h));
        int gridN = clamp(int(ceil(ratio * 0.5f)), 1, 8);
        float2 cellSize = float2(1.0f / float(w), 1.0f / float(h));
        float2 uvBase = float2(gid) * cellSize;

        float sumI = 0.0f;
        float sumII = 0.0f;
        for (int sy = 0; sy < gridN; sy++) {
            float v = uvBase.y + ((float(sy) + 0.5f) / float(gridN)) * cellSize.y;
            for (int sx = 0; sx < gridN; sx++) {
                float uCoord = uvBase.x + ((float(sx) + 0.5f) / float(gridN)) * cellSize.x;
                float3 rgb = clamp(srcTex.sample(s, float2(uCoord, v)).rgb, 0.0f, 1.0f);
                float luma = dot(rgb, float3(0.2126f, 0.7152f, 0.0722f));
                sumI += luma;
                sumII += luma * luma;
            }
        }
        float invCount = 1.0f / float(gridN * gridN);
        dstTex.write(float4(sumI * invCount, sumII * invCount, 0.0f, 1.0f), gid);
    }

    kernel void clarity_ab(
        texture2d<float, access::read> statsTex [[texture(0)]],
        texture2d<float, access::write> abTex [[texture(1)]],
        constant float4& params [[buffer(0)]], // x: eps, y: w, z: h
        uint2 gid [[thread_position_in_grid]]
    ) {
        uint w = uint(params.y);
        uint h = uint(params.z);
        if (gid.x >= w || gid.y >= h) return;

        float2 st = statsTex.read(gid).rg;
        float meanI = st.x;
        float meanII = st.y;
        float varI = max(0.0f, meanII - meanI * meanI);
        float eps = max(params.x, 1e-5f);
        // 2nd-order edge-preserving response: keeps 98% of strong edges (zero halo)
        // while capturing >85% of mid-frequency textures for both + and - clarity
        float v2 = varI * varI;
        float a = v2 / (v2 + eps * eps);
        float b = meanI - a * meanI;
        abTex.write(float4(a, b, 0.0f, 1.0f), gid);
    }

    kernel void clarity_composite(
        texture2d<float, access::sample> baseTex [[texture(0)]],
        texture2d<float, access::sample> abTex [[texture(1)]],
        texture2d<float, access::write> dstTex [[texture(2)]],
        constant float4& params [[buffer(0)]], // x: clarity (-1..1), y: outW, z: outH
        uint2 gid [[thread_position_in_grid]]
    ) {
        uint w = uint(params.y);
        uint h = uint(params.z);
        if (gid.x >= w || gid.y >= h) return;

        constexpr sampler s(coord::normalized, address::clamp_to_edge, filter::linear);
        float2 texel = float2(1.0f / float(w), 1.0f / float(h));
        float2 uv = (float2(gid) + 0.5f) * texel;

        float4 rawBase4 = baseTex.sample(s, uv);
        float3 rawBaseRGB = rawBase4.rgb;
        float3 baseRGB = clamp(rawBaseRGB, 0.0f, 1.0f);
        float3 gamutDelta = rawBaseRGB - baseRGB;
        const float3 lumaW = float3(0.2126f, 0.7152f, 0.0722f);
        float I = dot(baseRGB, lumaW);

        float2 ab = abTex.sample(s, uv).rg;
        float midMask = smoothstep(0.02f, 0.14f, I) * (1.0f - smoothstep(0.86f, 0.99f, I));
        float clarity = params.x;

        float lumaDelta;
        if (clarity > 0.0f) {
            // Positive clarity: band-pass out sensor micro-noise (resolution-normalized) while punching mid-frequency texture
            float resNorm = clamp(max(float(w), float(h)) / 2048.0f, 1.0f, 2.5f);
            float2 off = texel * (0.75f * resNorm);
            float n1 = dot(clamp(baseTex.sample(s, uv + float2( off.x,  off.y)).rgb, 0.0f, 1.0f), lumaW);
            float n2 = dot(clamp(baseTex.sample(s, uv + float2(-off.x,  off.y)).rgb, 0.0f, 1.0f), lumaW);
            float n3 = dot(clamp(baseTex.sample(s, uv + float2( off.x, -off.y)).rgb, 0.0f, 1.0f), lumaW);
            float n4 = dot(clamp(baseTex.sample(s, uv + float2(-off.x, -off.y)).rgb, 0.0f, 1.0f), lumaW);
            float ISmooth = (I * 2.0f + n1 + n2 + n3 + n4) / 6.0f;

            float baseLuma = clamp(ab.x * ISmooth + ab.y, 0.0f, 1.0f);
            float midDetail = ISmooth - baseLuma;
            float detailGate = smoothstep(0.0015f, 0.008f, abs(midDetail));
            lumaDelta = clamp(midDetail * clarity * midMask * detailGate * 1.65f, -0.40f, 0.40f);
        } else {
            // Negative clarity: smoothly melt fine-to-medium texture toward edge-preserving baseLuma
            float baseLuma = clamp(ab.x * I + ab.y, 0.0f, 1.0f);
            float detail = I - baseLuma;
            lumaDelta = clamp(detail * clarity * midMask * 0.95f, -0.40f, 0.40f);
        }

        float newLuma = clamp(I + lumaDelta, 0.0f, 1.0f);

        float3 outRGB;
        if (I > 0.02f) {
            float ratio = clamp(newLuma / I, 0.30f, 2.20f);
            outRGB = mix(baseRGB + float3(newLuma - I), baseRGB * ratio, 0.65f);
        } else {
            outRGB = baseRGB + float3(newLuma - I);
        }
        if (clarity < 0.0f) {
            // Subtle dreamy chroma softening on smoothed midtones
            float chromaSoft = (-clarity) * midMask * 0.14f;
            outRGB = mix(outRGB, float3(newLuma), chromaSoft);
            gamutDelta *= (1.0f - chromaSoft);
        }
        dstTex.write(float4(clamp(outRGB + gamutDelta, -0.5f, 1.25f), rawBase4.a), gid);
    }

    // MARK: - Blind Develop (One-of-One Analog Imperfections)

    inline float sdSegment(float2 p, float2 a, float2 b) {
        float2 pa = p - a;
        float2 ba = b - a;
        float h = clamp(dot(pa, ba) / max(dot(ba, ba), 1e-8f), 0.0f, 1.0f);
        return length(pa - ba * h);
    }

    inline float2 sdSegmentWithT(float2 p, float2 a, float2 b) {
        float2 pa = p - a;
        float2 ba = b - a;
        float h = clamp(dot(pa, ba) / max(dot(ba, ba), 1e-8f), 0.0f, 1.0f);
        return float2(length(pa - ba * h), h);
    }

    // MARK: - Physical 35mm Camera Light-Leak Field Kernels

    inline float invSmoothstep(float lo, float hi, float x) {
        float a = min(lo, hi);
        float b = max(lo, hi) + 1e-5f;
        return 1.0f - smoothstep(a, b, x);
    }

    inline float scratchRand(uint sSeed, uint salt) {
        return float(pcg32(sSeed ^ (salt * 1664525u + 1013904223u)) & 0x00FFFFFFu) / 16777216.0f;
    }

    inline float2 gradVec2(int2 ip, uint seed) {
        uint h = pcg32(uint(ip.x) * 374761393u ^ uint(ip.y) * 668265263u ^ pcg32(seed));
        float ang = float(h & 0x00FFFFFFu) * (6.2831853f / 16777216.0f);
        return float2(cos(ang), sin(ang));
    }

    // 2D Gradient (Perlin) Noise with quintic C2 fade
    inline float gradNoise2D(float2 p, uint seed) {
        float2 fl = floor(p);
        int2 ip = int2(fl);
        float2 f = p - fl;
        float2 u = f * f * f * (f * (f * 6.0f - 15.0f) + 10.0f);

        float a = dot(gradVec2(ip + int2(0, 0), seed), f - float2(0.0f, 0.0f));
        float b = dot(gradVec2(ip + int2(1, 0), seed), f - float2(1.0f, 0.0f));
        float c = dot(gradVec2(ip + int2(0, 1), seed), f - float2(0.0f, 1.0f));
        float d = dot(gradVec2(ip + int2(1, 1), seed), f - float2(1.0f, 1.0f));
        return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
    }

    // 4-octave rotated gradient FBM returning approximately [-1, 1]
    inline float gradFBM2D(float2 p, uint seed) {
        const float2x2 rot = float2x2(0.80f, -0.60f, 0.60f, 0.80f);
        float sum = 0.0f;
        float amp = 0.52f;
        float2 q = p;
        for (int i = 0; i < 4; i++) {
            sum += gradNoise2D(q, seed + uint(i) * 1013u) * amp;
            q = (rot * q) * 2.04f + float2(7.3f, 11.7f);
            amp *= 0.50f;
        }
        return clamp(sum * 1.45f, -1.0f, 1.0f);
    }

    // 1D gradient FBM for seal-gap opening widths along a door seam
    inline float gradFBM1D(float x, uint seed) {
        float sum = 0.0f;
        float amp = 0.55f;
        float q = x;
        for (int i = 0; i < 4; i++) {
            sum += gradNoise2D(float2(q, 0.37f * float(i + 1)), seed + uint(i) * 733u) * amp;
            q = q * 2.09f + 13.1f;
            amp *= 0.48f;
        }
        return clamp(0.5f + 0.72f * sum, 0.0f, 1.0f);
    }

    // High-contrast 1D FBM returning full [0, 1] dynamic range for intermittent physical contact pressure
    inline float scratchFBM1D(float x, uint seed) {
        float sum = 0.0f;
        float amp = 0.56f;
        float q = x;
        for (int i = 0; i < 4; i++) {
            sum += gradNoise2D(float2(q, 0.41f * float(i + 1)), seed + uint(i) * 733u) * amp;
            q = q * 2.11f + 13.7f;
            amp *= 0.48f;
        }
        return clamp(0.50f + 1.72f * sum, 0.0f, 1.0f);
    }

    inline constant LightLeakSourceGPU& getLightLeakSource(constant LightLeakFieldGPU& lf, int idx) {
        switch (idx) {
            case 0: return lf.s0;
            case 1: return lf.s1;
            case 2: return lf.s2;
            case 3: return lf.s3;
            case 4: return lf.s4;
            default: return lf.s5;
        }
    }

    inline float3 evalLightLeakSource(
        constant LightLeakSourceGPU& src,
        float2 uv,       // canonical (u, v) possibly shifted by film-strip dwell
        float stripU,    // continuous strip position for film-fixed features (sprockets, loading fog)
        float aspect,
        float transportSign,
        bool isBW
    ) {
        float intensity = src.p1.y;
        if (intensity <= 1e-5f) return float3(0.0f);

        int kind = int(round(src.p1.x));
        float lambda = max(src.p1.z, 0.015f);
        float fan = max(src.p1.w, 0.0f);
        float3 trans = max(src.p2.xyz, float3(0.0f));
        if (isBW) {
            float lum = dot(trans, float3(0.2126f, 0.7152f, 0.0722f));
            trans = float3(lum);
        }
        uint seed = uint(max(src.p2.w, 1.0f));
        float gapFreq = max(src.p3.x, 0.1f);
        float gapThresh = clamp(src.p3.y, 0.0f, 0.85f);
        float gapSharp = max(src.p3.z, 0.25f);
        float flicker = clamp(src.p3.w, 0.0f, 1.0f);

        float2 P = float2(uv.x * aspect, uv.y);
        float energy = 0.0f;

        if (kind == 0) {
            // SealGap: worn foam light-seal along a door hinge, latch, or rail channel.
            // 1D heavy-tail opening width + directional flame-warped penetration + lateral fan-out.
            float2 aP = float2(src.p0.x * aspect, src.p0.y);
            float2 bP = float2(src.p0.z * aspect, src.p0.w);
            float2 seg = bP - aP;
            float segLen = max(length(seg), 1e-4f);
            float2 segDir = seg / segLen;
            float2 segNorm = float2(-segDir.y, segDir.x);
            // Orient normal toward frame centre so light penetrates inward
            float2 toCenter = float2(0.5f * aspect, 0.5f) - 0.5f * (aP + bP);
            if (dot(segNorm, toCenter) < 0.0f) segNorm = -segNorm;

            float2 rel = P - aP;
            float along = dot(rel, segDir);
            float perp = dot(rel, segNorm);

            // Directional domain warp stretched along propagation to create organic flame tongues
            float2 warpCoord = float2(along * (1.8f + gapFreq * 0.25f), max(0.0f, perp) / max(lambda * 1.4f, 0.08f));
            float wAlong = gradFBM2D(warpCoord, seed + 17u) * (0.045f + 0.06f * flicker);
            float wPerp = gradFBM2D(warpCoord * 1.3f + float2(4.1f, 9.7f), seed + 53u) * (lambda * 0.28f * flicker);

            float alongW = along + wAlong;
            float clampedAlong = clamp(alongW, 0.0f, segLen);
            float endDist = abs(alongW - clampedAlong);
            float perpEff = max(0.0f, perp + wPerp);
            float backDist = max(0.0f, -perp);

            // Heavy-tail 1D opening width along the seam
            float rawGap = gradFBM1D(clampedAlong * gapFreq, seed + 97u);
            float normGap = max(0.0f, rawGap - gapThresh) / max(1.0f - gapThresh, 0.15f);
            float opening = pow(normGap, gapSharp);

            // Lateral fan-out: openings widen smoothly as light travels deeper into the chamber
            float fanSpread = 0.03f + perpEff * (0.14f + 0.12f * min(fan, 4.0f));
            float endFalloff = exp(-pow(endDist / max(fanSpread, 0.02f), 1.8f));

            // Neighbor-averaged opening at depth (approximates optical spreading from narrow cracks)
            float gL = gradFBM1D((clampedAlong - fanSpread * 0.65f) * gapFreq, seed + 97u);
            float gR = gradFBM1D((clampedAlong + fanSpread * 0.65f) * gapFreq, seed + 97u);
            float oL = pow(max(0.0f, gL - gapThresh) / max(1.0f - gapThresh, 0.15f), gapSharp);
            float oR = pow(max(0.0f, gR - gapThresh) / max(1.0f - gapThresh, 0.15f), gapSharp);
            float spreadOpening = mix(opening, 0.44f * opening + 0.28f * (oL + oR), clamp(perpEff / max(lambda * 1.2f, 0.08f), 0.0f, 1.0f));

            // Effective penetration depth scales with local opening size
            float effLambda = lambda * (0.45f + 0.95f * spreadOpening);
            float pen = exp(-perpEff / max(effLambda, 0.015f)) * exp(-backDist / 0.025f);
            float flameTex = mix(1.0f, 0.68f + 0.52f * (0.5f + 0.5f * gradFBM2D(float2(along * 2.4f, perpEff * 3.8f), seed + 131u)), flicker);
            energy = (0.08f + 0.92f * spreadOpening) * pen * endFalloff * flameTex;
        } else if (kind == 1) {
            // Pinhole: film-counter window, loose rivet, or screw hole -> bright core + grazing optical cone
            float2 cP = float2(src.p0.x * aspect, src.p0.y);
            float2 aimP = float2(src.p0.z * aspect, src.p0.w);
            float2 dir = aimP - cP;
            float dLen = length(dir);
            dir = (dLen > 1e-5f) ? (dir / dLen) : float2(1.0f, 0.0f);
            float2 perp = float2(-dir.y, dir.x);

            float2 rel = P - cP;
            float r = length(rel);
            float radius = max(src.p4.x, 0.012f);

            // Direct spot with subtle edge ring
            float spot = exp(-pow(r / radius, 2.2f));
            // Grazing fan cone
            float along = dot(rel, dir);
            float across = abs(dot(rel, perp));
            float wCone = radius * 0.85f + max(0.0f, along) * (0.22f + 0.55f * fan);
            float fwd = smoothstep(-radius, radius * 0.4f + 1e-4f, along);
            float cone = fwd * exp(-max(0.0f, along) / lambda) * exp(-pow(across / max(wCone, 0.015f), 2.0f));

            float tex = mix(1.0f, 0.72f + 0.48f * (0.5f + 0.5f * gradFBM2D(rel * 3.5f, seed + 211u)), flicker);
            energy = (spot * 1.15f + cone * 0.75f) * tex;
        } else if (kind == 2) {
            // MountFlare: emulsion-side lens-mount / mirror-box leak -> broad soft domain-warped glow
            float2 cP = float2(src.p0.x * aspect, src.p0.y);
            float2 axes = max(src.p0.zw, float2(0.04f, 0.04f));
            float rot = src.p4.y;
            float ca = cos(rot), sa = sin(rot);
            float2 rel = P - cP;
            float2 rRot = float2(rel.x * ca + rel.y * sa, -rel.x * sa + rel.y * ca);
            // Gentle domain warp
            float2 warp = float2(
                gradFBM2D(rRot * gapFreq, seed + 307u),
                gradFBM2D(rRot * gapFreq + float2(5.3f, 8.9f), seed + 353u)
            ) * (0.06f * flicker);
            float2 normP = (rRot + warp) / axes;
            float dist = length(normP);
            float cloud = mix(1.0f, 0.65f + 0.60f * (0.5f + 0.5f * gradFBM2D(rRot * (gapFreq * 1.2f), seed + 401u)), flicker);
            energy = exp(-pow(dist, 1.55f)) * cloud;
        } else if (kind == 3) {
            // Perforation: light trap along the top/bottom film rail modulated by 35mm sprocket holes
            // (8 perforations per 38mm frame pitch, anchored to the film strip!)
            float railV = 0.5f * (src.p0.y + src.p0.w);
            float distV = (railV < 0.5f) ? max(0.0f, uv.y - railV) : max(0.0f, railV - uv.y);

            float minU = min(src.p0.x, src.p0.z);
            float maxU = max(src.p0.x, src.p0.z);
            float clampedU = clamp(uv.x, minU, maxU);
            float endU = abs(uv.x - clampedU) * aspect;
            float segEnv = exp(-pow(endU / max(0.08f + distV * 0.4f, 0.03f), 1.8f));

            // 8 sprocket holes per 38mm pitch (pitch = 38/36 in u-units)
            float holePitch = (38.0f / 36.0f) / 8.0f;
            float holeIdx = floor(stripU / holePitch + 0.5f);
            float nearestHoleU = (holeIdx * holePitch - stripU); // signed delta in u-units
            float dx = nearestHoleU * aspect;

            // Each sprocket hole is ~1.98mm wide (~0.082 frame heights); per-hole PCG variation avoids uniform barcode teeth
            uint hHash = pcg32(uint(int(holeIdx) + 4096) ^ (seed * 7919u + 17u));
            float holeRand = float(hHash & 0xFFFFu) / 65535.0f;
            float holeAmp = 0.25f + 0.75f * pow(holeRand, 1.25f);
            float halfHole = 0.044f + distV * (0.22f + 0.38f * fan);
            float holeMask = exp(-pow(max(0.0f, abs(dx) - 0.020f) / max(halfHole, 0.015f), 2.0f)) * holeAmp;
            // Localized rail envelope underneath the scalloped sprocket peaks
            float macroGap = gradFBM1D(clampedU * aspect * gapFreq, seed + 503u);
            float macroOpen = pow(max(0.0f, macroGap - gapThresh) / max(1.0f - gapThresh, 0.15f), gapSharp);
            float depthDecay = exp(-distV / max(lambda * (0.65f + 0.75f * holeMask), 0.015f));
            float tex = mix(1.0f, 0.78f + 0.40f * (0.5f + 0.5f * gradFBM2D(P * 4.5f, seed + 547u)), flicker);
            energy = (0.08f + 0.92f * holeMask) * (0.10f + 0.90f * macroOpen) * depthDecay * segEnv * tex;
        } else {
            // LoadingFog (4): roll-end fog fixed to the film strip (leader exposed during loading)
            float s0 = src.p0.x;
            float edgeLambda = max(src.p0.y, 0.04f);
            float edgeBias = clamp(src.p4.z, 0.0f, 1.0f);
            // Organic wavy boundary along v
            float wave = gradFBM2D(float2(stripU * gapFreq, uv.y * 2.2f), seed + 601u) * (lambda * 0.35f * (0.5f + flicker));
            float edgeDist = min(uv.y, 1.0f - uv.y);
            float edgeCreep = exp(-max(0.0f, edgeDist) / edgeLambda) * edgeBias * 0.45f;
            float sEff = stripU - s0 + wave - edgeCreep * lambda;
            float decay = (sEff <= 0.0f) ? 1.0f : exp(-sEff / lambda);
            float tex = mix(1.0f, 0.75f + 0.42f * (0.5f + 0.5f * gradFBM2D(float2(stripU * 2.0f, uv.y * 3.0f), seed + 653u)), flicker);
            energy = decay * tex;
        }

        return trans * (max(0.0f, energy) * intensity);
    }

    kernel void light_leak_render(
        texture2d<float, access::write> dstTex [[texture(0)]],
        constant LightLeakFieldGPU& lf [[buffer(0)]],
        constant float4& dims [[buffer(1)]], // x: w, y: h, z: 0, w: 0
        uint2 gid [[thread_position_in_grid]]
    ) {
        uint w = uint(dims.x);
        uint h = uint(dims.y);
        if (gid.x >= w || gid.y >= h) return;

        int count = int(round(lf.h0.x));
        if (count <= 0 || lf.h4.z < 0.5f) {
            dstTex.write(float4(0.0f, 0.0f, 0.0f, 1.0f), gid);
            return;
        }

        float aspect = max(lf.h0.y, 1.0f);
        float margin = max(lf.h0.z, 0.0f);
        bool isBW = lf.h0.w > 0.5f;

        float2 tUV = (float2(gid) + 0.5f) / float2(w, h);
        float2 uv = tUV * (1.0f + 2.0f * margin) - margin;

        float pitch = lf.h1.w;
        float stripBase = lf.h2.x;
        float transportSign = (lf.h2.y >= 0.0f) ? 1.0f : -1.0f;
        float stripU = stripBase + ((transportSign > 0.0f) ? uv.x : (1.0f - uv.x));

        float dwellW[3] = { lf.h1.x, lf.h1.y, lf.h1.z };
        float dwellShift[3] = { -1.0f, 0.0f, 1.0f };

        float3 total = float3(0.0f);

        for (int i = 0; i < count && i < 6; i++) {
            constant LightLeakSourceGPU& src = getLightLeakSource(lf, i);
            int kind = int(round(src.p1.x));
            if (kind == 4) {
                // Loading fog is fixed to the film strip itself (not repeated across dwell positions)
                total += evalLightLeakSource(src, uv, stripU, aspect, transportSign, isBW);
            } else {
                // Camera-fixed leak: integrate exposure across frame k+1, k, k-1 dwell positions
                for (int d = 0; d < 3; d++) {
                    float dw = dwellW[d];
                    if (dw <= 1e-4f) continue;
                    float2 shiftedUV = float2(uv.x + dwellShift[d] * pitch * transportSign, uv.y);
                    total += evalLightLeakSource(src, shiftedUV, stripU, aspect, transportSign, isBW) * dw;
                }
            }
        }

        // Optional baffle / pressure-plate / shutter-curtain occluder shadow (applied pre-scatter)
        float occResidual = lf.h5.w;
        if (occResidual < 0.999f) {
            float occAng = lf.h5.x;
            float occOff = lf.h5.y;
            float occPen = max(lf.h5.z, 0.002f);
            float2 P = float2((uv.x - 0.5f) * aspect, uv.y - 0.5f);
            float2 nVec = float2(cos(occAng), sin(occAng));
            float2 tVec = float2(-nVec.y, nVec.x);
            float jitter = 0.0f;
            if (lf.h6.x > 1e-5f) {
                jitter = (gradFBM1D(dot(P, tVec) * max(lf.h6.y, 1.0f), uint(lf.h4.w) + 919u) - 0.5f) * 2.0f * lf.h6.x;
            }
            float sd = dot(P, nVec) - occOff + jitter;
            float shadow = mix(occResidual, 1.0f, smoothstep(-occPen, occPen, sd));
            total *= shadow;
        }

        total = max(total * lf.h4.y, float3(0.0f));
        dstTex.write(float4(total, 1.0f), gid);
    }

    // Directional 1D film-advance smear along the transport axis u
    kernel void light_leak_smear(
        texture2d<float, access::sample> srcTex [[texture(0)]],
        texture2d<float, access::write> dstTex [[texture(1)]],
        constant LightLeakFieldGPU& lf [[buffer(0)]],
        constant float4& dims [[buffer(1)]], // x: w, y: h
        uint2 gid [[thread_position_in_grid]]
    ) {
        uint w = uint(dims.x);
        uint h = uint(dims.y);
        if (gid.x >= w || gid.y >= h) return;

        constexpr sampler s(coord::normalized, address::clamp_to_edge, filter::linear);
        float2 uv = (float2(gid) + 0.5f) / float2(w, h);
        float3 base = srcTex.sample(s, uv).rgb;

        float smearLen = lf.h2.z;
        if (smearLen <= 1e-4f) {
            dstTex.write(float4(base, 1.0f), gid);
            return;
        }

        float margin = max(lf.h0.z, 0.0f);
        float uvSpan = 1.0f + 2.0f * margin;
        float dirSign = (lf.h2.y >= 0.0f) ? -1.0f : 1.0f;
        float decay = max(lf.h2.w, 0.0f);
        float stepSpan = (smearLen / uvSpan) * dirSign;

        float pxSpan = abs(stepSpan) * float(w);
        int taps = clamp(int(ceil(pxSpan * 0.5f)) + 8, 16, 64);
        float3 acc = float3(0.0f);
        float wSum = 0.0f;
        for (int i = 0; i < taps; i++) {
            float t = float(i) / float(taps - 1);
            float wt = exp(-t * (0.65f + decay));
            float2 sampleUV = float2(clamp(uv.x + t * stepSpan, 0.0f, 1.0f), uv.y);
            acc += srcTex.sample(s, sampleUV).rgb * wt;
            wSum += wt;
        }
        float3 smeared = acc / max(wSum, 1e-5f);
        // Preserve static dwell core + directional advance streak
        float3 out = max(base * 0.65f + smeared * 0.55f, float3(0.0f));
        dstTex.write(float4(out, 1.0f), gid);
    }

    // Weighted accumulation for multi-scale optical scattering PSF
    kernel void light_leak_accumulate(
        texture2d<float, access::read> accTex [[texture(0)]],
        texture2d<float, access::read> srcTex [[texture(1)]],
        texture2d<float, access::write> dstTex [[texture(2)]],
        constant float4& params [[buffer(0)]], // x: weight, y: clearAcc (0/1), z: w, w: h
        uint2 gid [[thread_position_in_grid]]
    ) {
        uint w = uint(params.z);
        uint h = uint(params.w);
        if (gid.x >= w || gid.y >= h) return;

        float3 prev = float3(0.0f);
        if (params.y <= 0.5f) {
            prev = accTex.read(gid).rgb;
        }
        float3 cur = srcTex.read(gid).rgb;
        dstTex.write(float4(prev + cur * params.x, 1.0f), gid);
    }

    kernel void blind_develop_apply(
        texture2d<float, access::read> baseTex [[texture(0)]],
        texture2d<float, access::write> dstTex [[texture(1)]],
        constant BlindUniforms& b [[buffer(0)]],
        uint2 gid [[thread_position_in_grid]]
    ) {
        uint w = uint(b.meta.y);
        uint h = uint(b.meta.z);
        if (gid.x >= w || gid.y >= h) return;

        float3 rgb = baseTex.read(gid).rgb;
        float2 uv = (float2(gid) + 0.5f) / float2(w, h);
        // Short-edge normalization ensures identical 35mm physical scale & density across landscape and portrait
        float shortEdge = max(float(min(w, h)), 1.0f);
        float2 scaleVec = float2(float(w) / shortEdge, float(h) / shortEdge);
        float2 pAspect = uv * scaleVec;
        float pxSize = 1.0f / shortEdge;
        float seed = b.meta.x;
        bool isBW = b.meta.w > 0.5f;
        int filmProcess = int(round(b.scratch0.z)); // 0=default/neg, 1=colorNeg, 2=bwNeg, 3=slide, 4=instant, 5=cinemaNeg/ECN-2
        bool isSlide = (filmProcess == 3);
        bool isInstant = (filmProcess == 4);
        bool isCinema = (filmProcess == 5) || (b.scratch0.w > 0.5f);

        // 1. Multi-Variant Uneven Development
        float unevenStrength = b.leakColor.w;
        if (unevenStrength > 1e-4f) {
            int unevenStyle = int(round(b.uneven0.x));
            float freq = b.uneven0.y;
            float angle = b.uneven0.z;
            float wave = 0.0f;

            if (unevenStyle == 1) {
                // Directional bath surge (pouring gradient + ripple)
                float ca = cos(angle);
                float sa = sin(angle);
                float proj = (uv.x - 0.5f) * ca + (uv.y - 0.5f) * sa;
                float ripple = valueNoise(uv * freq + float2(seed * 0.17f, seed * 0.31f)) * 0.45f;
                wave = clamp(proj * 1.4f + ripple, -1.0f, 1.0f);
            } else if (unevenStyle == 2) {
                // Off-center bath falloff
                float cx = mix(0.15f, 0.85f, hash21(float2(seed, 3.3f)));
                float cy = mix(0.15f, 0.85f, hash21(float2(seed, 7.7f)));
                float d = length((uv - float2(cx, cy)) * scaleVec);
                wave = (0.45f - d) * 1.4f + valueNoise(uv * freq * 0.8f + seed * 0.11f) * 0.35f;
            } else {
                // Cloud mottling (multi-octave rotated density clouds)
                float2 waveCoord = float2(
                    uv.x * 0.85f - uv.y * 0.52f,
                    uv.x * 0.52f + uv.y * 0.85f
                ) * freq + float2(hash21(float2(seed, 1.7f)) * 13.0f, hash21(float2(seed, 9.3f)) * 17.0f);
                wave = valueNoise(waveCoord) * 0.7f + valueNoise(waveCoord * 2.1f + 5.3f) * 0.3f;
            }
            float3 uClamped = clamp(rgb, 0.0f, 1.0f);
            float uLuma = dot(uClamped, float3(0.2126f, 0.7152f, 0.0722f));
            // Chemical bath unevenness modulates active mid-densities while keeping paper white (1.0)
            // and Dmax (0.0) anchored so highlights are never greyed or blown past post-optics grain.
            float toneEnv = 4.0f * uLuma * (1.0f - uLuma) * (1.0f - smoothstep(0.80f, 0.97f, uLuma));
            float mod = clamp(wave * unevenStrength * toneEnv * 1.20f, -0.35f, 0.35f);
            float3 gamutDeltaU = rgb - uClamped;
            rgb = clamp(uClamped * (1.0f + mod), 0.0f, 1.0f) + gamutDeltaU;
        }

        // 2. Microscopic Film Dust Specks (pinpoints & 2-3 sub-grain micro-clusters, Nyquist AA floor)
        //    Polarity follows analog process: negatives -> bright white dust (blocks printing light);
        //    slides -> dark dust (blocks projection/scan light); instant -> mixed surface debris.
        int dustCount = int(round(b.misc.x));
        float dustScale = b.leak1.z;
        float dustOpacity = b.leak1.w;
        float rawDustBrightRatio = clamp(b.leakColor2.w, 0.0f, 1.0f);
        float dustBrightRatio = isSlide
            ? mix(0.02f, 0.14f, rawDustBrightRatio)
            : (isInstant ? mix(0.35f, 0.65f, rawDustBrightRatio) : mix(0.84f, 0.98f, rawDustBrightRatio));
        float dustAAFloor = pxSize * 0.65f;
        for (int i = 0; i < dustCount; i++) {
            float fi = float(i) + 1.0f;
            float cx = mix(0.01f, 0.99f, hash21(float2(seed * 0.31f + fi * 13.7f, fi * 3.1f)));
            float cy = mix(0.01f, 0.99f, hash21(float2(fi * 7.3f, seed * 0.47f + fi * 19.3f)));
            float radius = mix(0.00032f, 0.00095f, hash21(float2(fi * 5.9f, seed * 0.19f))) * dustScale;
            bool isBright = hash21(float2(fi * 17.7f, seed * 0.83f)) < dustBrightRatio;
            int subCount = (hash21(float2(seed * 0.23f, fi * 29.1f)) < 0.45f) ? 3 : 1;

            float speck = 0.0f;
            float2 centerAspect = float2(cx, cy) * scaleVec;
            for (int sub = 0; sub < subCount; sub++) {
                float fs = float(sub) + 1.0f;
                float2 subOffset = float2(0.0f);
                float subRad = radius;
                if (sub > 0) {
                    float offAng = hash21(float2(fi * 11.3f + fs * 7.1f, seed * 0.37f)) * 6.28318f;
                    float offDist = radius * mix(0.45f, 1.05f, hash21(float2(seed * 0.59f, fi * 3.7f + fs)));
                    subOffset = float2(cos(offAng), sin(offAng)) * offDist;
                    subRad = radius * mix(0.45f, 0.80f, hash21(float2(fs * 13.1f, seed * 0.41f + fi)));
                }
                float angle = hash21(float2(fi * 2.3f + fs * 5.3f, seed * 0.61f)) * 6.28318f;
                float elong = mix(1.0f, 1.8f, hash21(float2(seed * 0.29f, fi * 11.1f + fs)));

                float2 d = pAspect - (centerAspect + subOffset);
                float ca = cos(angle);
                float sa = sin(angle);
                float2 dr = float2(d.x * ca - d.y * sa, (d.x * sa + d.y * ca) / elong);
                float dist = length(dr);
                float effSubRad = max(subRad, dustAAFloor);
                float energyScale = pow(clamp(subRad / max(effSubRad, 1e-6f), 0.25f, 1.0f), 1.25f);
                float sMask = (1.0f - smoothstep(effSubRad * 0.30f, effSubRad, dist)) * energyScale;
                speck = max(speck, sMask);
            }

            if (speck > 0.001f) {
                float op = speck * dustOpacity;
                if (isBright) {
                    float3 dustTint = isBW ? float3(0.93f) : float3(0.94f, 0.93f, 0.90f);
                    rgb = mix(rgb, dustTint, op * 0.78f);
                } else {
                    rgb = rgb * (1.0f - op * 0.75f);
                }
            }
        }

        // 4. Diverse Organic Micro Fibers (4 morphologies, tapered tips, Nyquist AA core + defocus halo)
        int fiberCount = int(round(b.misc.y));
        float fiberLengthScale = b.uneven0.w;
        float fiberOpacity = b.misc.z;
        float fiberAAFloor = pxSize * 0.55f;
        for (int i = 0; i < fiberCount; i++) {
            float fi = float(i) + 101.0f;
            int style = int(floor(hash21(float2(seed * 0.17f + fi * 3.1f, fi * 13.7f)) * 4.0f)) & 3;

            float sx = mix(0.02f, 0.98f, hash21(float2(seed * 0.41f + fi * 11.3f, fi * 5.7f)));
            float sy = mix(0.02f, 0.98f, hash21(float2(fi * 9.1f, seed * 0.53f + fi * 17.9f)));
            float2 p0 = float2(sx, sy) * scaleVec;

            float dirAngle = hash21(float2(fi * 4.7f, seed * 0.71f)) * 6.28318f;
            float2 dirVec = float2(cos(dirAngle), sin(dirAngle));
            float2 perpVec = float2(-dirVec.y, dirVec.x);

            float len;
            float2 p1, p2, p3;
            float baseWidth;
            float crimpAmp = 0.0f;
            float crimpFreq = 0.0f;

            if (style == 0) {
                // Short cotton lint / fuzz: compact C-hook
                len = mix(0.005f, 0.015f, hash21(float2(seed * 0.23f, fi * 8.3f))) * fiberLengthScale;
                p3 = p0 + dirVec * len;
                float sgn = (hash21(float2(fi * 2.9f, seed * 0.13f)) > 0.5f) ? 1.0f : -1.0f;
                float arc = len * mix(0.35f, 0.75f, hash21(float2(fi * 14.3f, seed * 0.37f))) * sgn;
                p1 = mix(p0, p3, 0.30f) + perpVec * arc;
                p2 = mix(p0, p3, 0.70f) + perpVec * (arc * mix(0.75f, 1.15f, hash21(float2(seed * 0.49f, fi * 19.1f))));
                baseWidth = mix(0.00024f, 0.00046f, hash21(float2(seed * 0.11f, fi * 21.1f)));
            } else if (style == 1) {
                // Long sweeping hair: graceful wide arc, ultra-fine core
                len = mix(0.020f, 0.052f, hash21(float2(seed * 0.23f, fi * 8.3f))) * fiberLengthScale;
                p3 = p0 + dirVec * len;
                float b1 = mix(-0.38f, 0.38f, hash21(float2(fi * 14.3f, seed * 0.37f))) * len;
                float b2 = mix(-0.38f, 0.38f, hash21(float2(seed * 0.49f, fi * 19.1f))) * len;
                p1 = mix(p0, p3, 0.33f) + perpVec * b1;
                p2 = mix(p0, p3, 0.66f) + perpVec * b2;
                baseWidth = mix(0.00018f, 0.00034f, hash21(float2(seed * 0.11f, fi * 21.1f)));
            } else if (style == 2) {
                // Curly / looped textile fiber: tight J-hook or loop
                len = mix(0.010f, 0.026f, hash21(float2(seed * 0.23f, fi * 8.3f))) * fiberLengthScale;
                float curlSign = (hash21(float2(fi * 7.7f, seed * 0.29f)) > 0.5f) ? 1.0f : -1.0f;
                p3 = p0 + dirVec * (len * 0.55f) + perpVec * (len * 0.45f * curlSign);
                float swing = len * mix(0.55f, 1.15f, hash21(float2(fi * 14.3f, seed * 0.37f))) * curlSign;
                p1 = p0 + dirVec * (len * 0.85f) - perpVec * (swing * 0.35f);
                p2 = p0 + dirVec * (len * 1.10f) + perpVec * swing;
                baseWidth = mix(0.00022f, 0.00042f, hash21(float2(seed * 0.11f, fi * 21.1f)));
            } else {
                // Crimped micro-thread: wavy organic micro-kinks
                len = mix(0.012f, 0.030f, hash21(float2(seed * 0.23f, fi * 8.3f))) * fiberLengthScale;
                p3 = p0 + dirVec * len;
                float b1 = mix(-0.28f, 0.28f, hash21(float2(fi * 14.3f, seed * 0.37f))) * len;
                float b2 = mix(-0.28f, 0.28f, hash21(float2(seed * 0.49f, fi * 19.1f))) * len;
                p1 = mix(p0, p3, 0.33f) + perpVec * b1;
                p2 = mix(p0, p3, 0.66f) + perpVec * b2;
                baseWidth = mix(0.00020f, 0.00038f, hash21(float2(seed * 0.11f, fi * 21.1f)));
                crimpAmp = len * mix(0.025f, 0.055f, hash21(float2(fi * 17.1f, seed * 0.43f)));
                crimpFreq = mix(18.0f, 34.0f, hash21(float2(seed * 0.61f, fi * 23.7f)));
            }

            // Tight AABB early rejection so >99% of pixels skip curve evaluation
            float pad = max(0.005f, pxSize * 3.5f) + crimpAmp;
            float2 minB = min(min(p0, p1), min(p2, p3)) - pad;
            float2 maxB = max(max(p0, p1), max(p2, p3)) + pad;
            if (pAspect.x < minB.x || pAspect.x > maxB.x || pAspect.y < minB.y || pAspect.y > maxB.y) {
                continue;
            }

            float minDist = 1.0f;
            float bestT = 0.0f;
            float2 prevPt = p0;
            const int numSegs = 20;
            for (int seg = 1; seg <= numSegs; seg++) {
                float t = float(seg) / float(numSegs);
                float it = 1.0f - t;
                float2 currPt = it*it*it*p0 + 3.0f*it*it*t*p1 + 3.0f*it*t*t*p2 + t*t*t*p3;
                if (crimpAmp > 0.0f) {
                    float env = sin(t * 3.14159f);
                    currPt += perpVec * (sin(t * crimpFreq + fi) * crimpAmp * env);
                }
                float2 sd = sdSegmentWithT(pAspect, prevPt, currPt);
                if (sd.x < minDist) {
                    minDist = sd.x;
                    bestT = (float(seg - 1) + sd.y) / float(numSegs);
                }
                prevPt = currPt;
            }

            // Tapered ends & organic thickness/focus variation along the strand
            float tipTaper = smoothstep(0.0f, 0.14f, bestT) * (1.0f - smoothstep(0.86f, 1.0f, bestT));
            float widthVar = mix(0.68f, 1.32f, clamp(0.5f + 0.5f * valueNoise(float2(bestT * 9.0f + fi, seed * 0.27f)), 0.0f, 1.0f));
            float focusMod = mix(0.70f, 1.45f, clamp(0.5f + 0.5f * valueNoise(float2(bestT * 4.5f + fi * 2.1f, seed * 0.63f)), 0.0f, 1.0f));

            float coreW = baseWidth * mix(0.45f, 1.0f, tipTaper) * widthVar;
            float effCoreW = max(coreW, fiberAAFloor);
            float fiberWidthEnergy = clamp(coreW / max(effCoreW, 1e-6f), 0.32f, 1.0f);
            float haloW = max(coreW * (2.6f * focusMod), effCoreW * 1.9f);

            float coreMask = 1.0f - smoothstep(effCoreW * 0.28f, effCoreW * 1.15f, minDist);
            float haloMask = (1.0f - smoothstep(effCoreW * 0.38f, haloW, minDist)) * 0.34f;
            float strandProfile = clamp(coreMask * 0.88f + haloMask, 0.0f, 1.0f) * fiberWidthEnergy;

            // Subtle micro-grain texture so the fiber doesn't look vector-smooth when zoomed in
            float microBreakup = mix(0.84f, 1.08f, clamp(0.5f + 0.5f * valueNoise(pAspect * 420.0f + fi), 0.0f, 1.0f));
            float op = clamp(strandProfile * fiberOpacity * microBreakup * (0.45f + 0.55f * tipTaper), 0.0f, 0.95f);

            if (op > 0.002f) {
                float fiberPolRoll = hash21(float2(fi * 23.3f, seed * 0.67f));
                bool isBrightFiber = isSlide
                    ? (fiberPolRoll > 0.88f)
                    : (isInstant ? (fiberPolRoll > 0.45f) : (fiberPolRoll > 0.10f));
                if (isBrightFiber) {
                    float3 fiberTint = isBW ? float3(0.95f) : float3(0.96f, 0.94f, 0.90f);
                    rgb = rgb + (1.0f - rgb) * fiberTint * (op * 0.85f);
                } else {
                    rgb = rgb * (1.0f - op * 0.72f);
                }
            }
        }

        // 5. Physical Transport Grit Tracks & Human Handling Micro-Scratches
        //    3 morphologies: (0) intermittent 35mm transport grit track with skip-and-catch gaps, snag burrs & companion striations;
        //    (1) curved off-axis human handling / squeegee / tong micro-scratch with asymmetric hand pressure;
        //    (2) localized sleeve / cutter hairline micro-abrasion cluster.
        int scratchCount = int(round(b.misc.w));
        float scratchInt = b.scratch0.x;
        bool preferTransportAxis = b.scratch0.y > 0.5f;
        for (int i = 0; i < scratchCount; i++) {
            uint sSeed = pcg32(uint(max(seed, 1.0f)) * 747796405u + uint(i + 1) * 2891336453u + 918273u);

            float morphRoll = scratchRand(sSeed, 1u);
            // Instant / peel-apart film has no 35mm transport rail -> handling slips & surface scuffs only
            // Cinema ECN-2 motion-picture film runs through precision metal gates & rollers -> favors transport gate tracks (68%)
            int morph;
            if (isInstant) {
                morph = (morphRoll < 0.55f) ? 1 : 2;
            } else if (isCinema) {
                morph = (morphRoll < 0.68f) ? 0 : ((morphRoll < 0.88f) ? 1 : 2);
            } else {
                morph = (morphRoll < 0.38f) ? 0 : ((morphRoll < 0.78f) ? 1 : 2);
            }

            float2 pStart;
            float2 dirVec;
            float len;
            float arcBend;
            float hookBend = 0.0f;
            bool hookAtEnd = scratchRand(sSeed, 14u) < 0.55f;
            float sInflect;
            float snagJog = 0.0f;
            float snagPos1 = mix(0.14f, 0.46f, scratchRand(sSeed, 15u));
            float snagPos2 = mix(0.54f, 0.88f, scratchRand(sSeed, 16u));
            float tremorAmp;
            float baseWidth;
            int strandCount;
            int pressureMode; // 0=skip-catch chatter, 1=dig-in & flick, 2=mid-wipe swell, 3=double-snag

            if (morph == 0) {
                // Morphology 0: Intermittent 35mm Film-Transport Grit Track (or precision cinema metal gate rail track)
                bool alongX = preferTransportAxis ? (w >= h) : (w < h);
                float baseAng = alongX ? 0.0f : 1.5707963f;
                // Guide-rail clearance drift (tighter precision gate alignment on cinema ECN-2 than manual 35mm lever)
                float driftSign = (scratchRand(sSeed, 17u) < 0.5f) ? -1.0f : 1.0f;
                float drift = driftSign * (isCinema
                    ? mix(0.0026f, 0.013f, scratchRand(sSeed, 2u))
                    : mix(0.007f, 0.042f, scratchRand(sSeed, 2u)));
                float ang = baseAng + drift;
                dirVec = float2(cos(ang), sin(ang));

                float axisSpan = alongX ? scaleVec.x : scaleVec.y;
                float crossSpan = alongX ? scaleVec.y : scaleVec.x;
                len = axisSpan * (isCinema
                    ? mix(0.42f, 0.98f, scratchRand(sSeed, 3u))
                    : mix(0.30f, 0.94f, scratchRand(sSeed, 3u)));
                float startAlong = mix(-0.03f * axisSpan, max(0.02f, axisSpan - len + 0.03f * axisSpan), scratchRand(sSeed, 4u));
                float crossRoll = scratchRand(sSeed, 5u);
                float crossFrac;
                if (isCinema && scratchRand(sSeed, 24u) < 0.70f) {
                    // Cinema gate pressure plate / roller flange contact favors outer rail zones (leaving frame center clean)
                    crossFrac = (crossRoll < 0.5f)
                        ? mix(0.035f, 0.22f, crossRoll * 2.0f)
                        : mix(0.78f, 0.965f, (crossRoll - 0.5f) * 2.0f);
                } else {
                    crossFrac = mix(0.08f, 0.92f, crossRoll);
                }
                float crossPos = crossSpan * crossFrac;
                pStart = alongX ? float2(startAlong, crossPos) : float2(crossPos, startAlong);

                arcBend = len * (isCinema
                    ? mix(-0.0045f, 0.0045f, scratchRand(sSeed, 6u))
                    : mix(-0.014f, 0.014f, scratchRand(sSeed, 6u)));
                sInflect = len * (isCinema
                    ? mix(-0.0025f, 0.0025f, scratchRand(sSeed, 7u))
                    : mix(-0.007f, 0.007f, scratchRand(sSeed, 7u)));
                // Lateral micro-jog when trapped grit hits a snag and pivots inside the gate/cassette felt
                snagJog = isCinema
                    ? mix(-0.0009f, 0.0009f, scratchRand(sSeed, 18u))
                    : mix(-0.0022f, 0.0022f, scratchRand(sSeed, 18u));
                tremorAmp = isCinema ? 0.00075f : 0.0016f;
                baseWidth = isCinema
                    ? mix(0.00024f, 0.00048f, scratchRand(sSeed, 8u))
                    : mix(0.00036f, 0.00070f, scratchRand(sSeed, 8u));
                float strandRoll0 = scratchRand(sSeed, 9u);
                strandCount = (strandRoll0 < 0.46f) ? 2 : ((strandRoll0 < 0.64f) ? 3 : 1);
                pressureMode = 0;
            } else if (morph == 1) {
                // Morphology 1: Human Handling / Tong / Squeegee / Reel-Load Slip Micro-Scratch
                len = mix(0.075f, 0.38f, pow(max(scratchRand(sSeed, 3u), 1e-5f), 0.80f));
                // Off-axis human hand/wrist slip angle
                float signAng = (scratchRand(sSeed, 2u) < 0.5f) ? -1.0f : 1.0f;
                float baseAxis = (scratchRand(sSeed, 4u) < 0.55f) ? 0.0f : 1.5707963f;
                float ang = baseAxis + signAng * mix(0.20f, 1.34f, scratchRand(sSeed, 5u));
                dirVec = float2(cos(ang), sin(ang));

                float2 center = float2(
                    mix(0.10f, 0.90f, scratchRand(sSeed, 6u)) * scaleVec.x,
                    mix(0.10f, 0.90f, scratchRand(sSeed, 7u)) * scaleVec.y
                );
                pStart = center - dirVec * (len * 0.5f);
                arcBend = len * mix(-0.16f, 0.16f, scratchRand(sSeed, 8u));
                // J-hook wrist pull-away flick at start or end of human slip
                hookBend = len * mix(-0.11f, 0.11f, scratchRand(sSeed, 18u));
                sInflect = len * mix(-0.036f, 0.036f, scratchRand(sSeed, 9u));
                snagJog = len * mix(-0.011f, 0.011f, scratchRand(sSeed, 19u));
                tremorAmp = len * 0.0095f;
                baseWidth = mix(0.00034f, 0.00068f, scratchRand(sSeed, 10u));
                strandCount = (scratchRand(sSeed, 11u) < 0.38f) ? 2 : 1;
                float pm = scratchRand(sSeed, 12u);
                pressureMode = (pm < 0.42f) ? 1 : ((pm < 0.74f) ? 2 : 3);
            } else {
                // Morphology 2: Sleeve / Film-Cutter / Reel-Lip Hairline Scuff Cluster (2..4 splayed hairlines)
                len = mix(0.055f, 0.21f, scratchRand(sSeed, 3u));
                float ang = scratchRand(sSeed, 2u) * 6.2831853f;
                dirVec = float2(cos(ang), sin(ang));
                float2 center = float2(
                    mix(0.10f, 0.90f, scratchRand(sSeed, 4u)) * scaleVec.x,
                    mix(0.10f, 0.90f, scratchRand(sSeed, 5u)) * scaleVec.y
                );
                pStart = center - dirVec * (len * 0.5f);
                arcBend = len * mix(-0.09f, 0.09f, scratchRand(sSeed, 6u));
                hookBend = len * mix(-0.05f, 0.05f, scratchRand(sSeed, 18u));
                sInflect = 0.0f;
                tremorAmp = len * 0.0075f;
                baseWidth = mix(0.00026f, 0.00050f, scratchRand(sSeed, 7u));
                strandCount = 2 + int(floor(scratchRand(sSeed, 8u) * 2.99f));
                pressureMode = (scratchRand(sSeed, 9u) < 0.52f) ? 1 : 2;
            }

            float2 perpVec = float2(-dirVec.y, dirVec.x);
            float2 pEnd = pStart + dirVec * len;

            // Tight AABB early rejection (includes arc, J-hook, snag jog, splay & tremor margins)
            float aabbPad = abs(arcBend) + abs(hookBend) + abs(sInflect) + abs(snagJog) + tremorAmp + max(0.018f, pxSize * 8.0f);
            float2 minB = min(pStart, pEnd) - aabbPad;
            float2 maxB = max(pStart, pEnd) + aabbPad;
            if (pAspect.x < minB.x || pAspect.x > maxB.x || pAspect.y < minB.y || pAspect.y > maxB.y) {
                continue;
            }

            float2 relBase = pAspect - pStart;
            float uBase = dot(relBase, dirVec);
            float vBase = dot(relBase, perpVec);
            if (uBase < -aabbPad || uBase > len + aabbPad) {
                continue;
            }

            // Determine emulsion scratch optical character by analog process (B&W stays strictly monochrome):
            // 0 = bright base-side refractive glint (or instant surface scuff)
            // 1 = slide E-6/K-14 positive dye-layer breach (bright cyan/amber -> cream)
            // 2 = dark emulsion / oxide groove (black on B&W negative, dark groove on color)
            // 3 = C-41 color-negative emulsion dye-layer gouge (dark amber/rust -> near-black after inversion)
            float colRoll = scratchRand(sSeed, 21u);
            int optKind;
            if (isSlide) {
                optKind = isBW ? ((colRoll < 0.68f) ? 0 : 2) : ((colRoll < 0.50f) ? 0 : ((colRoll < 0.82f) ? 1 : 2));
            } else if (isInstant) {
                optKind = (colRoll < 0.55f) ? 0 : 2;
            } else {
                // Negative film (color or B&W): emulsion gouges print dark; base-side scratches scatter bright
                optKind = isBW ? ((colRoll < 0.72f) ? 2 : 0) : ((colRoll < 0.55f) ? 3 : ((colRoll < 0.80f) ? 2 : 0));
            }
            bool cyanDyeScrape = scratchRand(sSeed, 22u) < 0.50f;
            float bevelSide = (scratchRand(sSeed, 23u) < 0.5f) ? -1.0f : 1.0f;

            // High-frequency gelatin tear grain along groove walls (prevents smooth Bezier vector look under 8x Loupe)
            float tearNoise = clamp(
                0.5f + 0.85f * gradNoise2D(pAspect * 580.0f + float2(float(i) * 11.3f, 4.7f), sSeed + 311u),
                0.0f,
                1.0f
            );
            float tearGrain = mix(0.68f, 1.28f, tearNoise);
            float edgeSerration = mix(0.76f, 1.26f, tearNoise);

            for (int st = 0; st < strandCount; st++) {
                uint stSalt = uint(st) * 37u + 40u;
                float stOffset = 0.0f;
                float stSplay = 0.0f;
                float stStart = 0.0f;
                float stEnd = 1.0f;
                float stWeight = 1.0f;
                float stWidthScale = 1.0f;

                if (st > 0) {
                    float side = (st % 2 == 1) ? 1.0f : -1.0f;
                    float spacing = (morph == 2)
                        ? mix(0.0018f, 0.0068f, scratchRand(sSeed, stSalt + 1u))
                        : mix(0.0011f, 0.0038f, scratchRand(sSeed, stSalt + 1u));
                    stOffset = side * spacing * float((st + 1) / 2);
                    stSplay = (morph == 2)
                        ? mix(-0.085f, 0.085f, scratchRand(sSeed, stSalt + 2u))
                        : mix(-0.016f, 0.016f, scratchRand(sSeed, stSalt + 2u));
                    stStart = mix(0.0f, 0.30f, scratchRand(sSeed, stSalt + 3u));
                    stEnd = mix(0.70f, 1.0f, scratchRand(sSeed, stSalt + 4u));
                    stWeight = (morph == 2) ? mix(0.60f, 0.96f, scratchRand(sSeed, stSalt + 5u)) : mix(0.36f, 0.68f, scratchRand(sSeed, stSalt + 5u));
                    stWidthScale = mix(0.58f, 0.88f, scratchRand(sSeed, stSalt + 6u));
                }

                float tNorm = uBase / max(len, 1e-4f);
                if (tNorm < stStart - 0.03f || tNorm > stEnd + 0.03f) {
                    continue;
                }
                float stSpan = max(stEnd - stStart, 0.10f);
                float t = clamp((tNorm - stStart) / stSpan, 0.0f, 1.0f);

                // Centerline lateral trajectory: wrist arc + J-hook flick + S-inflection + snag pivot jog + stiff tool tremor
                // NOTE: Never use tanh(x) for |x| > 44 on Apple Silicon Metal (exp(2x) overflows to inf/inf = NaN); smoothstep is overflow-free.
                float lowWander = (scratchFBM1D(t * 3.8f, sSeed + stSalt + 101u) - 0.5f) * tremorAmp;
                float hiChatter = (scratchFBM1D(t * 17.0f, sSeed + stSalt + 127u) - 0.5f) * (tremorAmp * 0.14f)
                                + gradNoise2D(float2(t * 68.0f, float(st) * 3.1f), sSeed + stSalt + 149u) * 0.00012f;
                float hookBasis = hookAtEnd ? (t * t * t) : ((1.0f - t) * (1.0f - t) * (1.0f - t));
                float hookSlope = hookAtEnd ? (3.0f * t * t) : (-3.0f * (1.0f - t) * (1.0f - t));
                float jogStep = (smoothstep(snagPos1 - 0.022f, snagPos1 + 0.022f, t) - 0.5f) * snagJog;
                float centerV = stOffset + (t - 0.5f) * len * stSplay
                              + 4.0f * t * (1.0f - t) * arcBend
                              + hookBasis * hookBend
                              + sin(t * 6.2831853f) * sInflect
                              + jogStep + lowWander + hiChatter;

                // Local derivative dV/dU for true perpendicular groove thickness along curved hooks
                float invLen = 1.0f / max(len, 1e-4f);
                float approxSlope = stSplay
                                  + (4.0f * (1.0f - 2.0f * t) * arcBend + hookSlope * hookBend + 6.2831853f * cos(t * 6.2831853f) * sInflect) * invLen;
                float perpNorm = rsqrt(1.0f + approxSlope * approxSlope);
                float signedDist = (vBase - centerV) * perpNorm;
                float axialOut = 0.0f;
                if (tNorm < stStart) axialOut = (stStart - tNorm) * len;
                else if (tNorm > stEnd) axialOut = (tNorm - stEnd) * len;
                float absDist = sqrt(signedDist * signedDist + axialOut * axialOut);

                // Full-range uneven physical contact force along stroke
                float pMacro = scratchFBM1D(t * mix(3.6f, 9.0f, scratchRand(sSeed, stSalt + 7u)), sSeed + stSalt + 173u);
                float pMicro = scratchFBM1D(t * mix(18.0f, 42.0f, scratchRand(sSeed, stSalt + 8u)), sSeed + stSalt + 197u);
                float rawForce = clamp(pMacro * 0.66f + pMicro * 0.34f, 0.0f, 1.0f);

                float pressure = 0.0f;
                if (pressureMode == 0) {
                    // Intermittent skip-and-catch grit chatter: clean lift-off gaps + uneven catches + localized snag burrs
                    float env = smoothstep(0.0f, 0.04f, t) * (1.0f - smoothstep(0.90f, 1.0f, t));
                    float skipThresh = mix(0.35f, 0.52f, scratchRand(sSeed, stSalt + 9u)) + (st > 0 ? 0.07f : 0.0f);
                    float activeForce = max(0.0f, rawForce - skipThresh) / max(1.0f - skipThresh, 0.15f);
                    float shaped = (activeForce > 1e-5f) ? pow(activeForce, mix(0.70f, 1.20f, scratchRand(sSeed, stSalt + 10u))) : 0.0f;
                    pressure = shaped * 1.18f * env;
                    // 1..2 sharp snag burrs where trapped grit digs in hard and flares the groove
                    float d1 = (t - snagPos1) / 0.014f;
                    float d2 = (t - snagPos2) / 0.011f;
                    float burr = 0.72f * exp(-min(d1 * d1, 30.0f))
                               + 0.56f * exp(-min(d2 * d2, 30.0f));
                    pressure = clamp(pressure + burr * env, 0.0f, 1.30f);
                } else if (pressureMode == 1) {
                    // Human catch-and-flick: sharp initial gouge head + trembling intermittent drag + razor whip tail
                    float attack = smoothstep(0.0f, 0.025f, t);
                    float dh = (t - 0.035f) / 0.022f;
                    float gougeHead = 0.45f * exp(-min(dh * dh, 30.0f));
                    float rem = max(1.0f - t, 0.0f);
                    float decay = (rem > 1e-5f) ? pow(rem, mix(0.95f, 1.85f, scratchRand(sSeed, stSalt + 9u))) : 0.0f;
                    float skipThresh = mix(0.16f, 0.32f, scratchRand(sSeed, stSalt + 10u));
                    float cf = max(0.0f, rawForce - skipThresh) / max(1.0f - skipThresh, 0.2f);
                    float chatter = (cf > 1e-5f) ? pow(cf, 0.80f) : 0.0f;
                    pressure = clamp(attack * (decay * (0.20f + 1.14f * chatter) + gougeHead), 0.0f, 1.28f);
                } else if (pressureMode == 2) {
                    // Mid-wipe squeegee/sleeve gouge: tapered entry/exit with dry-chatter skip notches
                    float sVal = max(0.0f, sin(t * 3.1415926f));
                    float swell = (sVal > 1e-5f) ? pow(sVal, 0.95f) : 0.0f;
                    float skipThresh = mix(0.22f, 0.40f, scratchRand(sSeed, stSalt + 9u));
                    float cf = max(0.0f, rawForce - skipThresh) / max(1.0f - skipThresh, 0.2f);
                    float chatter = (cf > 1e-5f) ? pow(cf, 0.85f) : 0.0f;
                    float db = (t - snagPos1) / 0.024f;
                    float burr = 0.42f * exp(-min(db * db, 30.0f));
                    pressure = clamp(swell * (chatter * 1.32f + burr), 0.0f, 1.28f);
                } else {
                    // Hesitant double-catch human slip: catches, reflexively lifts into a skip valley, catches a second time
                    float dc1 = (t - mix(0.15f, 0.28f, scratchRand(sSeed, stSalt + 9u))) / 0.13f;
                    float dc2 = (t - mix(0.68f, 0.84f, scratchRand(sSeed, stSalt + 10u))) / 0.14f;
                    float c1 = exp(-min(dc1 * dc1, 30.0f));
                    float c2 = exp(-min(dc2 * dc2, 30.0f)) * 0.90f;
                    float tipGuard = smoothstep(0.0f, 0.03f, t) * (1.0f - smoothstep(0.95f, 1.0f, t));
                    float cf = max(0.0f, rawForce - 0.20f) / 0.80f;
                    float chatter = (cf > 1e-5f) ? pow(cf, 0.82f) : 0.0f;
                    pressure = clamp((c1 + c2) * tipGuard * (0.28f + 1.08f * chatter), 0.0f, 1.28f);
                }

                pressure *= stWeight;
                if (!(pressure > 0.015f)) {
                    continue;
                }

                // Groove width physically breathes with contact force & gelatin tear serrations (3.6:1 dynamic width ratio)
                float physW = baseWidth * stWidthScale * edgeSerration * mix(0.42f, 1.52f, clamp(pressure, 0.0f, 1.20f));
                float effW = max(physW, pxSize * 0.58f);
                if (!(absDist < effW * 2.8f)) {
                    continue;
                }
                // Gamma-perceptual sub-pixel energy conservation so fine scratches stay visible at preview scale
                float widthEnergy = clamp(sqrt(physW / max(effW, 1e-6f)), 0.50f, 1.0f);

                float core = 1.0f - smoothstep(effW * 0.14f, effW * 1.05f, absDist);
                float scatter = (1.0f - smoothstep(effW * 0.35f, effW * 2.15f, absDist)) * 0.18f;
                float grooveMask = (core + scatter) * widthEnergy;

                // Asymmetric 3D V-groove refractive shadow bevel on one lip
                float lipDist = abs(signedDist - bevelSide * effW * 0.98f) + axialOut;
                float pressCurve = smoothstep(0.02f, 0.86f, pressure);
                float shadowLip = (1.0f - smoothstep(0.0f, effW * 1.30f, lipDist))
                                * widthEnergy * pressCurve * scratchInt;

                float op = clamp(grooveMask * pressCurve * scratchInt * tearGrain * 1.15f, 0.0f, 0.93f);
                if (op > 0.002f || shadowLip > 0.003f) {
                    float3 clampedBase = clamp(rgb, 0.0f, 1.0f);
                    float baseLuma = dot(clampedBase, float3(0.2126f, 0.7152f, 0.0722f));
                    // Over bright sky/skin/fur, V-groove scatter deflects direct collimated light, deepening 3D relief
                    float bevelShadow = mix(0.22f, 0.46f, smoothstep(0.42f, 0.88f, baseLuma));
                    float highlightScatter = smoothstep(0.68f, 0.96f, baseLuma) * 0.24f;

                    if (optKind == 0) {
                        // Base-side refractive V-groove (or matte print surface scuff on instant film)
                        float bevelMult = isInstant ? 0.45f : 1.0f;
                        float glintMult = isInstant ? 0.58f : 0.88f;
                        rgb *= (1.0f - shadowLip * bevelShadow * bevelMult - op * highlightScatter * bevelMult);
                        float3 glintTint = isBW ? float3(0.94f) : float3(0.96f, 0.93f, 0.87f);
                        rgb += (1.0f - clamp(rgb, 0.0f, 1.0f)) * glintTint * (op * glintMult);
                    } else if (optKind == 1) {
                        // Slide positive dye-layer breach: cyan-blue or amber-gold dye loss -> bright cream at deep core
                        rgb *= (1.0f - shadowLip * (bevelShadow * 0.85f) - op * (highlightScatter * 0.85f));
                        float3 shallowDye = cyanDyeScrape
                            ? float3(0.64f, 0.88f, 0.99f)
                            : float3(0.99f, 0.77f, 0.56f);
                        float deepBreach = smoothstep(0.55f, 0.98f, pressure);
                        float3 gougeTint = mix(shallowDye, float3(0.96f, 0.94f, 0.90f), deepBreach);
                        rgb += (1.0f - clamp(rgb, 0.0f, 1.0f)) * gougeTint * (op * 0.86f);
                    } else if (optKind == 3) {
                        // C-41 color-negative emulsion gouge: scraped yellow / yellow+magenta layers transmit more
                        // light through the negative -> inverted print darkens toward deep amber/rust, black at breach
                        float3 shallowDark = cyanDyeScrape
                            ? float3(0.56f, 0.36f, 0.12f)
                            : float3(0.46f, 0.16f, 0.12f);
                        float deepBreach = smoothstep(0.52f, 0.96f, pressure);
                        float3 negTarget = mix(shallowDark, float3(0.08f, 0.07f, 0.06f), deepBreach);
                        rgb *= mix(float3(1.0f), negTarget, op * 0.86f);
                        rgb *= (1.0f - shadowLip * (bevelShadow * 0.45f));
                        float3 rimTint = float3(0.92f, 0.89f, 0.84f);
                        rgb += (1.0f - clamp(rgb, 0.0f, 1.0f)) * rimTint * (shadowLip * 0.18f);
                    } else {
                        // Dark emulsion / embedded-oxide scratch (prints deep black on B&W negative)
                        float darkStrength = isBW ? 0.82f : 0.78f;
                        float3 darkTint = isBW ? float3(1.0f - op * darkStrength) : mix(float3(1.0f), float3(0.16f, 0.14f, 0.12f), op * darkStrength);
                        rgb *= darkTint;
                        float3 rimTint = isBW ? float3(0.93f) : float3(0.95f, 0.92f, 0.87f);
                        rgb += (1.0f - clamp(rgb, 0.0f, 1.0f)) * rimTint * (shadowLip * (isInstant ? 0.14f : 0.22f));
                    }
                }
            }
        }

        // 6. ECN-2 Cinema Film Edge Remjet Carbon Residue (rare, ultra-restrained outer-border wash wake)
        //    Physical optics: unwashed carbon backing slurry on the rear of an ECN-2 negative partially blocks
        //    scanner/enlarger light -> after negative inversion, appears strictly along one outer margin as
        //    delicate directional pale-ash / warm-chalk wipe streaks + scattered microscopic carbon specks.
        float remjetStrength = b.leak0.y;
        if (remjetStrength > 1e-4f) {
            uint rSeed = pcg32(uint(max(seed, 1.0f)) * 2246822519u + 3266489917u);
            int rEdge = int(round(b.leak0.z)) & 3; // 0=left, 1=right, 2=top, 3=bottom
            float rSpan = clamp(b.leak0.w, 0.18f, 0.58f);

            // Remap onto canonical (alongEdge in [0..edgeLen], inwardDist >= 0 in short-edge units)
            float alongCoord;
            float alongLen;
            float inwardDist;
            if (rEdge == 0) {
                alongCoord = pAspect.y;
                alongLen = scaleVec.y;
                inwardDist = pAspect.x;
            } else if (rEdge == 1) {
                alongCoord = pAspect.y;
                alongLen = scaleVec.y;
                inwardDist = scaleVec.x - pAspect.x;
            } else if (rEdge == 2) {
                alongCoord = pAspect.x;
                alongLen = scaleVec.x;
                inwardDist = pAspect.y;
            } else {
                alongCoord = pAspect.x;
                alongLen = scaleVec.x;
                inwardDist = scaleVec.y - pAspect.y;
            }

            // Tight outer-edge early exit (never penetrates beyond ~11.5% of short edge; center stays 100% clean)
            if (inwardDist < 0.115f) {
                float alongNorm = alongCoord / max(alongLen, 1e-4f);
                float segCenter = mix(0.18f, 0.82f, scratchRand(rSeed, 1u));
                float segHalf = rSpan * 0.5f;
                float segDist = abs(alongNorm - segCenter) / max(segHalf, 0.05f);

                if (segDist < 1.38f) {
                    // Organic asymmetric lengthwise taper with squeegee-dragged wispy tail
                    float asymWarp = (scratchRand(rSeed, 2u) < 0.5f ? 1.0f : -1.0f) * 0.22f * (alongNorm - segCenter);
                    float alongEnv = 1.0f - smoothstep(0.24f, 1.20f, segDist + asymWarp);

                    // Anisotropic noise stretched ~5.5:1 along the film-transport squeegee wipe axis
                    float2 wipeUV = float2(alongCoord * 7.5f, inwardDist * 42.0f)
                                  + float2(scratchRand(rSeed, 3u) * 19.0f, scratchRand(rSeed, 4u) * 11.0f);
                    float nMacro = clamp(0.5f + 0.62f * gradNoise2D(wipeUV * 0.42f, rSeed + 17u), 0.0f, 1.0f);
                    float nStreak = clamp(0.5f + 0.72f * gradNoise2D(float2(wipeUV.x * 0.65f, wipeUV.y * 2.1f), rSeed + 41u), 0.0f, 1.0f);
                    float nFine = clamp(0.5f + 0.65f * gradNoise2D(wipeUV * 3.4f, rSeed + 73u), 0.0f, 1.0f);

                    // Organic wavy inward edge reach: outer 3.4%..9.8% of short edge
                    float maxReach = mix(0.036f, 0.096f, nMacro) * mix(0.58f, 1.06f, alongEnv);
                    float edgeFalloff = 1.0f - smoothstep(maxReach * 0.10f, maxReach, inwardDist);
                    float streakRibbons = pow(clamp(nStreak * 0.70f + nFine * 0.30f, 0.0f, 1.0f), 1.15f);

                    // Layer 1: Translucent wiped carbon slurry & water-stain haze along the film-transport edge
                    float veilMask = alongEnv * edgeFalloff * (0.28f + 0.72f * streakRibbons);
                    float veilAlpha = clamp(veilMask * remjetStrength * 0.88f, 0.0f, 0.38f);

                    // Layer 2: Scattered microscopic redeposited carbon specks & elongated slurry flecks in the wake
                    float speckMask = 0.0f;
                    float darkFlakeMask = 0.0f;
                    float speckAAFloor = pxSize * 0.72f;
                    int speckCount = 20 + int(floor(scratchRand(rSeed, 5u) * 14.0f));
                    for (int sp = 0; sp < speckCount; sp++) {
                        uint spSalt = uint(sp) * 19u + 100u;
                        float sAlong = (segCenter + (scratchRand(rSeed, spSalt + 1u) - 0.5f) * rSpan * 1.18f) * alongLen;
                        float sInward = pow(max(scratchRand(rSeed, spSalt + 2u), 1e-4f), 1.45f) * 0.082f;
                        float2 spDelta = float2(alongCoord - sAlong, inwardDist - sInward);
                        float elong = mix(1.5f, 4.2f, scratchRand(rSeed, spSalt + 3u));
                        float sRad = mix(0.00055f, 0.0022f, pow(max(scratchRand(rSeed, spSalt + 4u), 1e-4f), 1.35f));
                        float sDist = length(float2(spDelta.x / elong, spDelta.y));
                        float effRad = max(sRad, speckAAFloor);
                        if (sDist < effRad * 2.4f) {
                            float eScale = pow(clamp(sRad / max(effRad, 1e-6f), 0.35f, 1.0f), 1.10f);
                            float pDot = (1.0f - smoothstep(effRad * 0.20f, effRad * 1.18f, sDist)) * eScale;
                            float pOp = mix(0.45f, 0.96f, scratchRand(rSeed, spSalt + 5u));
                            // ~72% inverted negative-blocked bright chalky specks, ~28% tiny dark-ash wetting flecks
                            if (scratchRand(rSeed, spSalt + 6u) < 0.72f) {
                                speckMask = max(speckMask, pDot * pOp);
                            } else {
                                darkFlakeMask = max(darkFlakeMask, pDot * pOp);
                            }
                        }
                    }
                    float speckAlpha = clamp(speckMask * remjetStrength * 1.45f, 0.0f, 0.62f);
                    float darkFlakeAlpha = clamp(darkFlakeMask * remjetStrength * 0.95f, 0.0f, 0.36f);

                    if (veilAlpha > 0.002f || speckAlpha > 0.002f || darkFlakeAlpha > 0.002f) {
                        float3 clampedR = clamp(rgb, 0.0f, 1.0f);
                        float3 gamutDeltaR = rgb - clampedR;
                        float rLuma = dot(clampedR, float3(0.2126f, 0.7152f, 0.0722f));

                        // On dark shadows/midtones: negative-blocked carbon slurry lifts toward smoky pale-ash ivory;
                        // on bright overcast skies/snow (>0.62): dried alkaline/carbon wash water leaves a whisper-subtle
                        // cool-slate/warm-ash meniscus patina so it remains naturally perceptible without ever looking harsh.
                        float brightScene = smoothstep(0.56f, 0.86f, rLuma);
                        float3 darkShadowVeil = isBW ? float3(0.76f) : float3(0.78f, 0.76f, 0.72f);
                        float3 brightSkyStain = isBW ? float3(0.54f) : float3(0.56f, 0.54f, 0.50f);
                        float3 veilTarget = mix(darkShadowVeil, brightSkyStain, brightScene);
                        float effVeil = veilAlpha * mix(1.0f, 0.58f, brightScene);

                        float3 outR = mix(clampedR, veilTarget, effVeil);
                        // Bright inverted carbon specks (negative light block)
                        float3 chalkSpeck = isBW ? float3(0.93f) : float3(0.94f, 0.92f, 0.88f);
                        outR = mix(outR, chalkSpeck, speckAlpha * mix(1.0f, 0.45f, brightScene));
                        // Sparse dark particulate soot flecks
                        float3 sootTint = isBW ? float3(0.18f) : float3(0.20f, 0.19f, 0.18f);
                        outR = mix(outR, sootTint, darkFlakeAlpha * mix(0.45f, 1.0f, brightScene));

                        rgb = outR + gamutDeltaR;
                    }
                }
            }
        }

        dstTex.write(float4(isBW ? clamp(rgb, 0.0f, 1.0f) : clamp(rgb, -0.5f, 1.25f), 1.0f), gid);
    }

    // MARK: - GPU Histogram Kernel

    kernel void darkroom_histogram(
        texture2d<float, access::sample> srcTex [[texture(0)]],
        device atomic_uint* histBuf [[buffer(0)]],
        constant uint4& gridInfo [[buffer(1)]],
        uint2 gid [[thread_position_in_grid]]
    ) {
        uint gridW = gridInfo.x;
        uint gridH = gridInfo.y;
        uint bins = gridInfo.z;
        if (gid.x >= gridW || gid.y >= gridH || bins < 2) return;

        constexpr sampler s(coord::normalized, address::clamp_to_edge, filter::nearest);
        float2 uv = (float2(gid) + 0.5f) / float2(gridW, gridH);
        float3 rgb = clamp(srcTex.sample(s, uv).rgb, 0.0f, 1.0f);
        float l = 0.2126f * rgb.x + 0.7152f * rgb.y + 0.0722f * rgb.z;

        uint maxIdx = bins - 1;
        uint rBin = min(maxIdx, uint(rgb.x * float(bins)));
        uint gBin = min(maxIdx, uint(rgb.y * float(bins)));
        uint bBin = min(maxIdx, uint(rgb.z * float(bins)));
        uint lBin = min(maxIdx, uint(l * float(bins)));

        atomic_fetch_add_explicit(&histBuf[rBin], 1u, memory_order_relaxed);
        atomic_fetch_add_explicit(&histBuf[bins + gBin], 1u, memory_order_relaxed);
        atomic_fetch_add_explicit(&histBuf[bins * 2u + bBin], 1u, memory_order_relaxed);
        atomic_fetch_add_explicit(&histBuf[bins * 3u + lBin], 1u, memory_order_relaxed);

        if (l <= 0.005f) {
            atomic_fetch_add_explicit(&histBuf[bins * 4u], 1u, memory_order_relaxed);
        }
        if (l >= 0.995f) {
            atomic_fetch_add_explicit(&histBuf[bins * 4u + 1u], 1u, memory_order_relaxed);
        }
    }

    // MARK: - Display Shaders for MTKView

    struct VertexOut {
        float4 position [[position]];
        float2 texCoord;
    };

    vertex VertexOut display_vertex(
        uint vid [[vertex_id]],
        constant DisplayUniforms& u [[buffer(0)]]
    ) {
        const float2 positions[4] = {
            float2(-1.0f, -1.0f),
            float2( 1.0f, -1.0f),
            float2(-1.0f,  1.0f),
            float2( 1.0f,  1.0f)
        };
        const float2 texCoords[4] = {
            float2(0.0f, 1.0f),
            float2(1.0f, 1.0f),
            float2(0.0f, 0.0f),
            float2(1.0f, 0.0f)
        };

        // Fullscreen quad so optical loupe & shadow remain unclipped at photo edges
        VertexOut out;
        out.position = float4(positions[vid], 0.0f, 1.0f);
        out.texCoord = texCoords[vid];
        return out;
    }

    inline float2 ndcToPhotoUV(float2 ndc, float4 vt) {
        float2 photoNDC = (ndc - vt.zw) / max(vt.xy, float2(1e-5f));
        return float2(photoNDC.x * 0.5f + 0.5f, 0.5f - photoNDC.y * 0.5f);
    }

    inline float3 sampleDisplayPhoto(
        texture2d<float, access::sample> tex,
        sampler s,
        float2 uv,
        float2 ddx,
        float2 ddy,
        bool isLinear
    ) {
        if (uv.x < 0.0f || uv.x > 1.0f || uv.y < 0.0f || uv.y > 1.0f) {
            return float3(0.043f, 0.043f, 0.047f); // #0B0B0C canvas
        }
        float3 c = tex.sample(s, uv, gradient2d(ddx, ddy)).rgb;
        if (isLinear) {
            c = linearToSRGB(applyFilmicToneMap(c, 1.38f, 1.45f, 5.5f, 0.86f));
        }
        return clamp(c, 0.0f, 1.0f);
    }

    fragment float4 display_fragment(
        VertexOut in [[stage_in]],
        texture2d<float, access::sample> tex [[texture(0)]],
        constant DisplayFragmentUniforms& u [[buffer(0)]]
    ) {
        constexpr sampler s(coord::normalized, address::clamp_to_edge, filter::linear, mip_filter::linear);
        bool isLinear = u.flags.x > 0.5f;
        float2 drawSize = max(u.loupe1.yz, float2(1.0f));
        float2 fragPx = in.position.xy;
        float2 ndc = float2(
            (fragPx.x / drawSize.x) * 2.0f - 1.0f,
            1.0f - (fragPx.y / drawSize.y) * 2.0f
        );

        float2 photoUV = ndcToPhotoUV(ndc, u.viewTransform);
        float2 dUVdx = dfdx(photoUV);
        float2 dUVdy = dfdy(photoUV);
        float3 baseCol = sampleDisplayPhoto(tex, s, photoUV, dUVdx, dUVdy, isLinear);

        if (u.loupe1.x > 0.5f) {
            float2 centerPx = u.loupe0.xy;
            float outerR = u.loupe0.z;
            float mag = max(u.loupe0.w, 1.0f);
            float bezelW = max(8.0f, outerR * 0.055f);
            float lensR = outerR - bezelW;
            float shadowW = max(24.0f, outerR * 0.16f);

            float dist = length(fragPx - centerPx);

            // Soft drop shadow outside the loupe barrel
            if (dist > outerR && dist < outerR + shadowW) {
                float t = (dist - outerR) / shadowW;
                float shadowAlpha = pow(1.0f - t, 2.2f) * 0.62f;
                baseCol *= (1.0f - shadowAlpha);
            }

            // Matte anodized black-aluminum barrel ring
            if (dist <= outerR && dist > lensR) {
                float3 barrelCol = float3(0.078f, 0.078f, 0.090f); // #141417
                float outerRim = smoothstep(outerR - 2.2f, outerR - 0.6f, dist) * (1.0f - smoothstep(outerR - 0.6f, outerR + 0.5f, dist));
                barrelCol += float3(0.14f, 0.135f, 0.125f) * outerRim;
                float innerRim = (1.0f - smoothstep(lensR, lensR + 2.0f, dist));
                barrelCol += float3(0.18f, 0.14f, 0.09f) * innerRim;
                float aa = 1.0f - smoothstep(outerR - 1.0f, outerR + 0.8f, dist);
                return float4(mix(baseCol, barrelCol, aa), 1.0f);
            }

            // Optical glass interior
            if (dist <= lensR) {
                float2 centerNDC = float2(
                    (centerPx.x / drawSize.x) * 2.0f - 1.0f,
                    1.0f - (centerPx.y / drawSize.y) * 2.0f
                );
                float2 loupePhotoUV = ndcToPhotoUV(centerNDC, u.viewTransform);
                float2 sampleUV = loupePhotoUV + (photoUV - loupePhotoUV) / mag;
                float3 lensCol = sampleDisplayPhoto(tex, s, sampleUV, dUVdx / mag, dUVdy / mag, isLinear);

                // Subtle optical edge vignette inside lens
                float rNorm = clamp(dist / max(lensR, 1.0f), 0.0f, 1.0f);
                lensCol *= (1.0f - 0.10f * pow(rNorm, 3.0f));
                return float4(lensCol, 1.0f);
            }
        }

        return float4(baseCol, 1.0f);
    }
    """
}
