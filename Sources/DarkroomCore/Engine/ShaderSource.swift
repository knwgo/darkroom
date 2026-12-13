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
        float4 lutMin;      // domainMin.xyz, hasLUT (0 or 1)
        float4 lutMax;      // domainMax.xyz, rotationSteps90 (0..3)
        float4 grain0;      // intensity, size, roughness, chromaAmount
        float4 cropRect;    // x, y, width, height
        float4 dimensions;  // srcW, srcH, outW, outH
        float4 wbGain;      // linear RGB white balance / CMY filter gain
        float4 grainPhysics; // multiLayerNPS, crowdedEmulsions, emulsionMTF, exposureCoupling
        float4 optics0;     // fade, vignette, mist, clarity
        float4 optics1;     // sharpness, 0, 0, 0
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
        float4 leak0;      // leakIntensity, leakEdge, leakPos, leakSpread
        float4 leak1;      // leakStyle, leakAngle, dustScale, dustOpacity
        float4 leakColor;  // r, g, b, unevenStrength
        float4 leakColor2; // r2, g2, b2, dustBrightRatio
        float4 uneven0;    // unevenStyle, unevenFreq, unevenAngle, fiberLengthScale
        float4 misc;       // dustCount, fiberCount, fiberOpacity, scratchCount
        float4 scratch0;   // scratchIntensity, scratchHorizontal, 0, 0
    };

    // MARK: - Color Space Helpers

    inline float linearToSRGBChannel(float c) {
        c = max(0.0f, c);
        if (c <= 0.0031308f) {
            return 12.92f * c;
        }
        return 1.055f * pow(c, 1.0f / 2.4f) - 0.055f;
    }

    inline float3 linearToSRGB(float3 c) {
        return float3(
            linearToSRGBChannel(c.x),
            linearToSRGBChannel(c.y),
            linearToSRGBChannel(c.z)
        );
    }

    inline float srgbToLinearChannel(float c) {
        c = max(0.0f, c);
        if (c <= 0.04045f) {
            return c / 12.92f;
        }
        return pow((c + 0.055f) / 1.055f, 2.4f);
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
        float polarity = gaussianHash(bestCell + float2(5.3f, 17.9f));
        float rad = mix(0.36f, 0.62f, hash21(bestCell + float2(83.7f, 11.3f)));
        // Crisp, slightly sharp crystal edge controlled by roughness
        float edgeSoftness = mix(0.55f, 0.15f, roughness);
        float profile = smoothstep(rad, rad * edgeSoftness, dist);
        return polarity * profile;
    }

    inline float filmNoise(float2 p, float roughness) {
        // Rotated octaves eliminate axis-aligned grid/linen artifacts
        const float2x2 rot1 = float2x2(0.80f, -0.60f, 0.60f, 0.80f);
        const float2x2 rot2 = float2x2(0.36f, -0.933f, 0.933f, 0.36f);
        const float2x2 rot3 = float2x2(0.928f, -0.371f, 0.371f, 0.928f);

        float n1 = valueNoise(p);
        float n2 = valueNoise((rot1 * p) * 2.07f + float2(17.3f, 31.7f));
        float n3 = valueNoise((rot2 * p) * 4.19f + float2(43.1f, 11.9f));

        float fineWeight = mix(0.20f, 0.60f, roughness);
        float organic = (n1 * 0.48f + n2 * 0.34f + n3 * fineWeight) / (0.82f + fineWeight);

        // Discrete silver halide crystal clusters with slight acutance edge
        float c1 = silverCrystalNoise((rot2 * p) * 1.35f + float2(9.2f, 27.4f), roughness);
        float c2 = silverCrystalNoise((rot3 * p) * 2.65f + float2(51.8f, 14.6f), roughness);
        float crystal = c1 * 0.62f + c2 * mix(0.28f, 0.55f, roughness);

        // Blend organic clumping + crisp silver crystals and normalize amplitude (~2.6x)
        float crystalMix = mix(0.38f, 0.56f, roughness);
        return mix(organic, crystal, crystalMix) * 2.60f;
    }

    // MARK: - Main Compute Kernel

    kernel void darkroom_process(
        texture2d<float, access::sample> srcTex [[texture(0)]],
        texture2d<float, access::write> dstTex [[texture(1)]],
        texture1d<float, access::sample> curveTex [[texture(2)]],
        texture3d<float, access::read> lutTex [[texture(3)]],
        constant ProcessUniforms& u [[buffer(0)]],
        uint2 gid [[thread_position_in_grid]]
    ) {
        uint outW = uint(u.dimensions.z);
        uint outH = uint(u.dimensions.w);
        if (gid.x >= outW || gid.y >= outH) return;

        constexpr sampler linearSampler(coord::normalized, address::clamp_to_edge, filter::linear);

        // 1. Geometry Transform (Crop + Straighten + 90-degree rotation)
        float2 uvOut = (float2(gid) + 0.5f) / float2(outW, outH);
        float2 uvRot = u.cropRect.xy + uvOut * u.cropRect.zw;

        int rotSteps = int(round(u.lutMax.w)) & 3;
        float srcW = u.dimensions.x;
        float srcH = u.dimensions.y;
        float rotW = (rotSteps % 2 == 0) ? srcW : srcH;
        float rotH = (rotSteps % 2 == 0) ? srcH : srcW;
        float rotAspect = rotW / max(rotH, 1.0f);

        // Straighten around (0.5, 0.5)
        float theta = -u.basic1.w;
        if (abs(theta) > 1e-5f) {
            float c = cos(theta);
            float s = sin(theta);
            float2 p = (uvRot - 0.5f) * float2(rotAspect, 1.0f);
            float2 pr = float2(p.x * c - p.y * s, p.x * s + p.y * c);
            uvRot = pr / float2(rotAspect, 1.0f) + 0.5f;
        }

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

        // Out-of-bounds after straighten -> black border
        if (uvSrc.x < 0.0f || uvSrc.x > 1.0f || uvSrc.y < 0.0f || uvSrc.y > 1.0f) {
            dstTex.write(float4(0.0f, 0.0f, 0.0f, 1.0f), gid);
            return;
        }

        float3 rgb = srcTex.sample(linearSampler, uvSrc).rgb;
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

        // Contrast around 0.18 middle gray (HDR-safe filmic S-curve)
        float contrast = u.basic0.y;
        if (abs(contrast) > 1e-4f) {
            rgb = max(rgb, 0.0f);
            float cLuma = max(dot(rgb, float3(0.2126f, 0.7152f, 0.0722f)), 1e-5f);
            float t = cLuma / (cLuma + 0.18f);
            float k = exp2(contrast * 0.75f);
            float tC = (t < 0.5f)
                ? (0.5f * pow(2.0f * t, k))
                : (1.0f - 0.5f * pow(2.0f * (1.0f - t), k));
            float newLuma = 0.18f * tC / max(1.0f - tC, 1e-4f);
            rgb *= (newLuma / cLuma);
            // Gentle filmic chroma coupling without neon oversaturation
            float cSat = 1.0f + contrast * 0.10f;
            rgb = max(float3(newLuma) + (rgb - float3(newLuma)) * cSat, 0.0f);
        }

        // Hue-preserving HDR highlight shoulder (leaves 0..0.92 linear whites untouched)
        float maxRGB = max(rgb.r, max(rgb.g, rgb.b));
        if (maxRGB > 0.92f) {
            float excess = maxRGB - 0.92f;
            float rolled = 0.92f + 0.08f * (excess / (excess + 0.08f));
            rgb *= (rolled / maxRGB);
        }

        // Saturation in linear space (soft-shoulder gamut-aware)
        float sat = 1.0f + u.basic1.x;
        if (abs(u.basic1.x) > 1e-4f) {
            float lumaSat = dot(rgb, float3(0.2126f, 0.7152f, 0.0722f));
            float effSat = sat;
            if (sat > 1.0f) {
                float maxCh = max(rgb.r, max(rgb.g, rgb.b));
                float minCh = min(rgb.r, min(rgb.g, rgb.b));
                float curSat = (maxCh > 1e-4f) ? (maxCh - minCh) / maxCh : 0.0f;
                effSat = 1.0f + (sat - 1.0f) * (1.0f - 0.55f * curSat * curSat);
            }
            float3 boosted = float3(lumaSat) + (rgb - float3(lumaSat)) * effSat;
            float minB = min(boosted.r, min(boosted.g, boosted.b));
            if (minB < 0.0f && lumaSat > 1e-5f) {
                float safeScale = lumaSat / max(lumaSat - minB, 1e-5f);
                boosted = float3(lumaSat) + (boosted - float3(lumaSat)) * safeScale;
            }
            rgb = max(boosted, 0.0f);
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
            rgb *= mix(1.0f, vFalloff, vignette);
        }

        // 3. Perceptual Space (sRGB) for Curves & Split Toning
        float3 srgb = clamp(linearToSRGB(rgb), 0.0f, 1.0f);

        // Curves (1D LUT: R, G, B, Master with half-texel center alignment)
        float mR = curveTex.sample(linearSampler, (clamp(srgb.r, 0.0f, 1.0f) * 1023.0f + 0.5f) / 1024.0f).a;
        float mG = curveTex.sample(linearSampler, (clamp(srgb.g, 0.0f, 1.0f) * 1023.0f + 0.5f) / 1024.0f).a;
        float mB = curveTex.sample(linearSampler, (clamp(srgb.b, 0.0f, 1.0f) * 1023.0f + 0.5f) / 1024.0f).a;
        srgb = float3(
            curveTex.sample(linearSampler, (clamp(mR, 0.0f, 1.0f) * 1023.0f + 0.5f) / 1024.0f).r,
            curveTex.sample(linearSampler, (clamp(mG, 0.0f, 1.0f) * 1023.0f + 0.5f) / 1024.0f).g,
            curveTex.sample(linearSampler, (clamp(mB, 0.0f, 1.0f) * 1023.0f + 0.5f) / 1024.0f).b
        );

        // 4. Film 3D LUT with Tetrahedral Interpolation
        float hasLUT = u.lutMin.w;
        float lutIntensity = u.split1.y;
        if (hasLUT > 0.5f && lutIntensity > 1e-4f) {
            int inputSpace = int(round(u.split1.w));
            float3 lutIn = srgb;
            if (inputSpace == 1) {
                // Rec.709
                lutIn = linearToRec709(srgbToLinear(srgb));
            } else if (inputSpace == 2) {
                // Cineon Log
                lutIn = linearToCineonLog(srgbToLinear(srgb));
            } else if (inputSpace == 3) {
                // Linear
                lutIn = srgbToLinear(srgb);
            }

            float3 lutOut = sampleLUTTetrahedral(
                lutTex,
                lutIn,
                u.split1.z,
                u.lutMin.xyz,
                u.lutMax.xyz
            );
            srgb = mix(srgb, clamp(lutOut, 0.0f, 1.0f), lutIntensity);
        }

        // Split Toning (applied after Film LUT so B&W stocks can be toned & color LUTs don't shift hue)
        float shSat = u.split0.y;
        float hiSat = u.split0.w;
        if (shSat > 1e-4f || hiSat > 1e-4f) {
            float pLuma = dot(srgb, float3(0.2126f, 0.7152f, 0.0722f));
            float pivot = clamp(0.5f + u.split1.x * 0.35f, 0.1f, 0.9f);
            float shWeight = clamp((pivot - pLuma) / pivot, 0.0f, 1.0f);
            float hiWeight = clamp((pLuma - pivot) / (1.0f - pivot), 0.0f, 1.0f);

            float blackGuard = smoothstep(0.0f, 0.10f, pLuma);
            float whiteGuard = smoothstep(1.0f, 0.90f, pLuma);
            float3 shColor = hslToRGB(u.split0.x, 1.0f, 0.5f) - 0.5f;
            float3 hiColor = hslToRGB(u.split0.z, 1.0f, 0.5f) - 0.5f;
            shColor -= dot(shColor, float3(0.2126f, 0.7152f, 0.0722f));
            hiColor -= dot(hiColor, float3(0.2126f, 0.7152f, 0.0722f));

            srgb += shColor * (shSat * 0.42f * shWeight * shWeight * blackGuard);
            srgb += hiColor * (hiSat * 0.42f * hiWeight * hiWeight * whiteGuard);
            srgb = clamp(srgb, 0.0f, 1.0f);
        }

        // Film Fade / Matte Black (luminance-unified toe lift without shadow color cast)
        float fade = u.optics0.x;
        if (fade > 1e-4f) {
            float fLuma = dot(srgb, float3(0.2126f, 0.7152f, 0.0722f));
            float lift = fade * 0.14f;
            float toe = max(1.0f - fLuma / 0.48f, 0.0f);
            float toe2 = toe * toe;
            float3 matteRGB = mix(srgb, float3(fLuma), fade * toe2 * 0.28f);
            srgb = clamp(matteRGB + float3(lift * toe2), 0.0f, 1.0f);
        }

        // 5. Resolution-Independent Physical Silver Halide Grain (Kodak PGI / NPS / Crowded Emulsions)
        float grainIntensity = u.grain0.x;
        if (grainIntensity > 1e-4f) {
            float grainSize = max(u.grain0.y, 0.25f);
            float grainRoughness = u.grain0.z;
            float grainChroma = u.grain0.w;

            float longEdge = max(float(outW), float(outH));
            // 35mm silver halide crystal scale normalized to output long edge
            float2 grainCoord = (float2(gid) / longEdge) * (2200.0f / grainSize);

            float gLuma = filmNoise(grainCoord, grainRoughness);

            float3 chromaDelta = float3(0.0f);
            if (grainChroma > 0.001f) {
                if (u.grainPhysics.x > 0.5f) {
                    // Multi-Layer Dye Cloud NPS: G finest (1.08x), R medium (0.94x), B coarsest (0.72x)
                    float nG = filmNoise(grainCoord * 1.08f + float2(5.3f, 11.7f), grainRoughness);
                    float nR = filmNoise(grainCoord * 0.94f + float2(19.7f, 7.3f), grainRoughness * 0.80f);
                    float nB = filmNoise(grainCoord * 0.72f + float2(41.1f, 23.9f), grainRoughness * 0.55f);
                    chromaDelta = float3(nR - gLuma, nG - gLuma, nB - gLuma) * grainChroma;
                } else {
                    float2 chromaCoord = grainCoord * 0.70f;
                    float cWarmCool = filmNoise(chromaCoord + float2(19.7f, 7.3f), grainRoughness * 0.5f);
                    float cGreenMag = filmNoise(chromaCoord + float2(41.1f, 23.9f), grainRoughness * 0.5f);
                    chromaDelta = float3(
                        0.70f * cWarmCool - 0.35f * cGreenMag,
                        0.60f * cGreenMag,
                        -0.70f * cWarmCool - 0.35f * cGreenMag
                    ) * (grainChroma * 0.55f);
                }
            }

            float pLuma = dot(srgb, float3(0.2126f, 0.7152f, 0.0722f));
            float densityResponse;
            if (u.grainPhysics.y > 0.5f) {
                // Crowded Emulsions: peaks in upper shadows/midtones, compacts in highlights
                densityResponse = smoothstep(0.0f, 0.22f, pLuma) * pow(clamp(1.0f - pLuma, 0.0f, 1.0f), 1.45f) * 2.15f;
            } else {
                densityResponse = pow(clamp(4.0f * pLuma * (1.0f - pLuma), 0.0f, 1.0f), 0.85f) * (1.15f - 0.35f * pLuma);
            }

            // Exposure / Push Coupling: pushing exposure or lifting shadows amplifies shadow grain
            float pushBoost = 1.0f;
            if (u.grainPhysics.w > 0.5f) {
                pushBoost += (max(0.0f, u.basic0.x) * 0.22f + max(0.0f, u.basic0.w) * 0.35f) * pow(clamp(1.0f - pLuma, 0.0f, 1.0f), 2.0f);
            }

            float3 softLightWeight = 0.35f + 1.30f * (1.0f - abs(2.0f * srgb - 1.0f));
            float3 grainDelta = (float3(gLuma) + chromaDelta) * softLightWeight * (grainIntensity * 0.135f * densityResponse * pushBoost);
            srgb = clamp(srgb + grainDelta, 0.0f, 1.0f);
        }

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
        float2 uv = (float2(gid) + 0.5f) / float2(w, h);
        float3 rgb = srcTex.sample(s, uv).rgb;
        float luma = dot(rgb, float3(0.2126f, 0.7152f, 0.0722f));
        int mode = int(round(params.w));
        if (mode == 3 || mode == 4) {
            // Broad, smooth Black Mist optical veil (no hard threshold edge)
            float veil = smoothstep(0.28f, 0.98f, luma) * pow(clamp(luma, 0.0f, 1.0f), 1.25f);
            float3 mistTint = (mode == 4) ? float3(luma) : rgb;
            haloTex.write(float4(veil * mistTint, 1.0f), gid);
            return;
        }
        float thresh = params.x;
        float excess = smoothstep(thresh, min(1.0f, thresh + 0.18f), luma);

        float3 tint;
        if (mode == 2) {
            // Monochrome silver-white halo for B&W film
            tint = float3(luma);
        } else if (mode == 1) {
            // Source-colored optical bloom
            tint = rgb;
        } else {
            // Classic red-orange film base reflection with subtle source-color fidelity
            tint = mix(rgb, float3(1.0f, 0.26f, 0.06f), 0.78f);
        }
        haloTex.write(float4(excess * tint, 1.0f), gid);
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
        float3 sum = srcTex.sample(s, uv).rgb * weights[0];
        for (int i = 1; i < 5; i++) {
            float2 off = dir * float(i);
            sum += srcTex.sample(s, uv + off).rgb * weights[i];
            sum += srcTex.sample(s, uv - off).rgb * weights[i];
        }
        dstTex.write(float4(sum, 1.0f), gid);
    }

    kernel void halation_composite(
        texture2d<float, access::read> baseTex [[texture(0)]],
        texture2d<float, access::sample> haloTex [[texture(1)]],
        texture2d<float, access::write> dstTex [[texture(2)]],
        constant float4& params [[buffer(0)]], // x: intensity, y: outW, z: outH
        uint2 gid [[thread_position_in_grid]]
    ) {
        uint w = uint(params.y);
        uint h = uint(params.z);
        if (gid.x >= w || gid.y >= h) return;

        constexpr sampler s(coord::normalized, address::clamp_to_edge, filter::linear);
        float2 uv = (float2(gid) + 0.5f) / float2(w, h);
        float3 base = baseTex.read(gid).rgb;
        float3 halo = haloTex.sample(s, uv).rgb * params.x;
        // Soft screen blend for organic highlight glow
        float3 out = 1.0f - (1.0f - clamp(base, 0.0f, 1.0f)) * (1.0f - clamp(halo, 0.0f, 1.0f));
        dstTex.write(float4(out, 1.0f), gid);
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
        float2 uv = (float2(gid) + 0.5f) / float2(w, h);
        float3 rgb = clamp(srcTex.sample(s, uv).rgb, 0.0f, 1.0f);
        float luma = dot(rgb, float3(0.2126f, 0.7152f, 0.0722f));
        dstTex.write(float4(luma, luma * luma, 0.0f, 1.0f), gid);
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

        float3 baseRGB = clamp(baseTex.sample(s, uv).rgb, 0.0f, 1.0f);
        const float3 lumaW = float3(0.2126f, 0.7152f, 0.0722f);
        float I = dot(baseRGB, lumaW);

        float2 ab = abTex.sample(s, uv).rg;
        float midMask = smoothstep(0.02f, 0.14f, I) * (1.0f - smoothstep(0.86f, 0.99f, I));
        float clarity = params.x;

        float lumaDelta;
        if (clarity > 0.0f) {
            // Positive clarity: band-pass out 1px film grain & sensor noise while punching 5-30px mid-frequency texture
            float2 off = texel * 0.75f;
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
        }
        dstTex.write(float4(clamp(outRGB, 0.0f, 1.0f), 1.0f), gid);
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
        float aspect = float(w) / max(float(h), 1.0f);
        float2 pAspect = float2(uv.x * aspect, uv.y);
        float seed = b.meta.x;
        bool isBW = b.meta.w > 0.5f;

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
                float d = length((uv - float2(cx, cy)) * float2(aspect, 1.0f));
                wave = (0.45f - d) * 1.4f + valueNoise(uv * freq * 0.8f + seed * 0.11f) * 0.35f;
            } else {
                // Cloud mottling (multi-octave rotated density clouds)
                float2 waveCoord = float2(
                    uv.x * 0.85f - uv.y * 0.52f,
                    uv.x * 0.52f + uv.y * 0.85f
                ) * freq + float2(hash21(float2(seed, 1.7f)) * 13.0f, hash21(float2(seed, 9.3f)) * 17.0f);
                wave = valueNoise(waveCoord) * 0.7f + valueNoise(waveCoord * 2.1f + 5.3f) * 0.3f;
            }
            rgb = clamp(rgb * (1.0f + wave * unevenStrength), 0.0f, 1.0f);
        }

        // 2. Physical Two-Layer Linear-Light Film Leak (zero polar-ray artifacts)
        float leakIntensity = b.leak0.x;
        if (leakIntensity > 1e-4f) {
            int leakStyle = int(round(b.leak1.x));
            int edge = int(round(b.leak0.y));
            float pos = b.leak0.z;
            float spread = max(b.leak0.w, 0.05f);
            float leakAngle = b.leak1.y;

            // Smooth Cartesian 2D domain warp for organic, velvety light-seal silhouettes
            float2 warp = float2(
                valueNoise(uv * 2.1f + float2(seed * 0.13f, 3.7f)),
                valueNoise(uv * 2.1f + float2(9.1f, seed * 0.19f))
            ) * 0.065f;
            float2 uvW = uv + warp;

            float3 cOuter = b.leakColor.rgb;
            float3 cInner = mix(cOuter, float3(1.0f, 0.86f, 0.62f), 0.55f);
            float3 cOuter2 = b.leakColor2.rgb;
            float3 cInner2 = mix(cOuter2, float3(1.0f, 0.86f, 0.62f), 0.55f);

            if (isBW) {
                float lum1 = dot(cOuter, float3(0.2126f, 0.7152f, 0.0722f));
                float lum2 = dot(cOuter2, float3(0.2126f, 0.7152f, 0.0722f));
                cOuter = float3(lum1);
                cInner = float3(min(1.0f, lum1 * 1.25f));
                cOuter2 = float3(lum2);
                cInner2 = float3(min(1.0f, lum2 * 1.25f));
            }

            float mask1 = 0.0f;
            float mask2 = 0.0f;

            if (leakStyle == 1) {
                // Asymmetric Elliptical Corner Flare (smooth Gaussian, zero atan2 spokes)
                float2 corner = float2((edge % 2 == 0) ? -0.04f : 1.04f, (edge < 2) ? -0.04f : 1.04f);
                float2 dc = (uvW - corner) * float2(aspect, 1.0f);
                // Stretch naturally along one edge depending on seed
                float2 stretch = (hash21(float2(seed, 5.1f)) > 0.5f) ? float2(1.45f, 0.88f) : float2(0.88f, 1.45f);
                float dist = length(dc / stretch);
                mask1 = exp(-pow(dist / (spread * 1.55f), 2.0f));
            } else if (leakStyle == 2) {
                // Film-Gate Band (velvety light-seal streak across frame)
                float ca = cos(leakAngle);
                float sa = sin(leakAngle);
                float bandCoord = (uvW.x - pos) * ca + (uvW.y - 0.5f) * sa;
                mask1 = exp(-pow(bandCoord / (spread * 0.65f), 2.0f)) * 0.85f;
            } else if (leakStyle == 3) {
                // Localized asymmetric dual-tone hinge/seal leak along one edge
                float d1 = (edge == 0) ? uvW.x : ((edge == 1) ? (1.0f - uvW.x) : ((edge == 2) ? uvW.y : (1.0f - uvW.y)));
                float a1 = (edge < 2) ? uvW.y : uvW.x;
                mask1 = exp(-pow(max(0.0f, d1) / (spread * 0.78f), 2.0f)) * exp(-pow((a1 - pos) / 0.26f, 2.0f)) * 0.85f;

                float shiftDir = (pos < 0.5f) ? 1.0f : -1.0f;
                float pos2 = clamp(pos + shiftDir * mix(0.14f, 0.26f, hash21(float2(seed, 8.3f))), 0.08f, 0.92f);
                mask2 = exp(-pow(max(0.0f, d1) / (spread * 0.62f), 2.0f)) * exp(-pow((a1 - pos2) / 0.22f, 2.0f)) * 0.60f;
            } else {
                // Edge Bleed
                float d1 = (edge == 0) ? uvW.x : ((edge == 1) ? (1.0f - uvW.x) : ((edge == 2) ? uvW.y : (1.0f - uvW.y)));
                float along = (edge < 2) ? uvW.y : uvW.x;
                mask1 = exp(-pow(max(0.0f, d1) / (spread * 1.15f), 2.0f)) * exp(-pow((along - pos) / 0.48f, 2.0f));
            }

            // Outer velvet halo + luminous warm inner core in linear light
            float m1Outer = clamp(pow(clamp(mask1, 0.0f, 1.0f), 0.72f) * leakIntensity, 0.0f, 1.0f);
            float m1Inner = clamp(pow(clamp(mask1, 0.0f, 1.0f), 2.20f) * leakIntensity, 0.0f, 1.0f);
            float m2Outer = clamp(pow(clamp(mask2, 0.0f, 1.0f), 0.72f) * leakIntensity, 0.0f, 1.0f);
            float m2Inner = clamp(pow(clamp(mask2, 0.0f, 1.0f), 2.20f) * leakIntensity, 0.0f, 1.0f);

            float3 leakEnergy =
                srgbToLinear(cOuter) * (m1Outer * 0.75f) +
                srgbToLinear(cInner) * (m1Inner * 1.35f) +
                srgbToLinear(cOuter2) * (m2Outer * 0.65f) +
                srgbToLinear(cInner2) * (m2Inner * 1.15f);

            float3 linRGB = srgbToLinear(rgb) + leakEnergy;
            // Soft filmic highlight roll-off so bright leaks bloom warmly without clipping
            linRGB = linRGB / (1.0f + max(linRGB - 0.82f, 0.0f) * 0.45f);
            rgb = clamp(linearToSRGB(linRGB), 0.0f, 1.0f);
        }

        // 3. Microscopic Film Dust Specks (pinpoints & 2-3 sub-grain micro-clusters)
        int dustCount = int(round(b.misc.x));
        float dustScale = b.leak1.z;
        float dustOpacity = b.leak1.w;
        float dustBrightRatio = b.leakColor2.w;
        for (int i = 0; i < dustCount; i++) {
            float fi = float(i) + 1.0f;
            float cx = mix(0.01f, 0.99f, hash21(float2(seed * 0.31f + fi * 13.7f, fi * 3.1f)));
            float cy = mix(0.01f, 0.99f, hash21(float2(fi * 7.3f, seed * 0.47f + fi * 19.3f)));
            float radius = mix(0.00032f, 0.00095f, hash21(float2(fi * 5.9f, seed * 0.19f))) * dustScale;
            bool isBright = hash21(float2(fi * 17.7f, seed * 0.83f)) < dustBrightRatio;
            int subCount = (hash21(float2(seed * 0.23f, fi * 29.1f)) < 0.45f) ? 3 : 1;

            float speck = 0.0f;
            float2 centerAspect = float2(cx * aspect, cy);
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
                float sMask = 1.0f - smoothstep(subRad * 0.35f, subRad, dist);
                speck = max(speck, sMask);
            }

            if (speck > 0.001f) {
                float op = speck * dustOpacity;
                if (isBright) {
                    rgb = mix(rgb, float3(0.94f, 0.93f, 0.90f), op * 0.78f);
                } else {
                    rgb = rgb * (1.0f - op * 0.75f);
                }
            }
        }

        // 4. Diverse Organic Micro Fibers (4 morphologies, tapered tips, optical core + defocus halo)
        int fiberCount = int(round(b.misc.y));
        float fiberLengthScale = b.uneven0.w;
        float fiberOpacity = b.misc.z;
        for (int i = 0; i < fiberCount; i++) {
            float fi = float(i) + 101.0f;
            int style = int(floor(hash21(float2(seed * 0.17f + fi * 3.1f, fi * 13.7f)) * 4.0f)) & 3;

            float sx = mix(0.02f, 0.98f, hash21(float2(seed * 0.41f + fi * 11.3f, fi * 5.7f)));
            float sy = mix(0.02f, 0.98f, hash21(float2(fi * 9.1f, seed * 0.53f + fi * 17.9f)));
            float2 p0 = float2(sx * aspect, sy);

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
            float pad = 0.005f + crimpAmp;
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
            float tipTaper = smoothstep(0.0f, 0.14f, bestT) * smoothstep(1.0f, 0.86f, bestT);
            float widthVar = mix(0.68f, 1.32f, valueNoise(float2(bestT * 9.0f + fi, seed * 0.27f)));
            float focusMod = mix(0.70f, 1.45f, valueNoise(float2(bestT * 4.5f + fi * 2.1f, seed * 0.63f)));

            float coreW = baseWidth * mix(0.45f, 1.0f, tipTaper) * widthVar;
            float haloW = coreW * (2.6f * focusMod);

            float coreMask = 1.0f - smoothstep(coreW * 0.30f, coreW * 1.15f, minDist);
            float haloMask = (1.0f - smoothstep(coreW * 0.40f, haloW, minDist)) * 0.34f;
            float strandProfile = clamp(coreMask * 0.88f + haloMask, 0.0f, 1.0f);

            // Subtle micro-grain texture so the fiber doesn't look vector-smooth when zoomed in
            float microBreakup = mix(0.84f, 1.08f, valueNoise(pAspect * 420.0f + fi));
            float op = clamp(strandProfile * fiberOpacity * microBreakup * (0.45f + 0.55f * tipTaper), 0.0f, 0.95f);

            if (op > 0.002f) {
                bool isBrightFiber = hash21(float2(fi * 23.3f, seed * 0.67f)) > 0.30f;
                if (isBrightFiber) {
                    float3 fiberTint = isBW ? float3(0.95f) : float3(0.96f, 0.94f, 0.90f);
                    rgb = rgb + (1.0f - rgb) * fiberTint * (op * 0.85f);
                } else {
                    rgb = rgb * (1.0f - op * 0.72f);
                }
            }
        }

        // 5. Intermittent Film Transport Scratches
        int scratchCount = int(round(b.misc.w));
        float scratchInt = b.scratch0.x;
        bool scratchHoriz = b.scratch0.y > 0.5f;
        for (int i = 0; i < scratchCount; i++) {
            float fi = float(i) + 201.0f;
            float pos = mix(0.08f, 0.92f, hash21(float2(seed * 0.29f + fi, fi * 7.1f)));
            float mainCoord = scratchHoriz ? uv.y : uv.x;
            float runCoord = scratchHoriz ? uv.x : uv.y;

            float segStart = mix(0.0f, 0.45f, hash21(float2(fi * 3.7f, seed * 0.41f)));
            float segEnd = mix(segStart + 0.25f, 1.0f, hash21(float2(seed * 0.53f, fi * 9.3f)));
            float segFade = smoothstep(segStart, segStart + 0.06f, runCoord) * (1.0f - smoothstep(segEnd - 0.06f, segEnd, runCoord));

            float wobble = valueNoise(float2(runCoord * 14.0f, seed * 0.19f + fi)) * 0.0007f;
            float dist = abs(mainCoord - (pos + wobble));
            float scratchWidth = 0.00042f;
            float mask = (1.0f - smoothstep(scratchWidth * 0.3f, scratchWidth, dist)) * scratchInt * segFade;
            if (mask > 0.001f) {
                bool brightScratch = hash21(float2(fi * 11.7f, seed * 0.61f)) > 0.35f;
                float3 scCol = brightScratch ? float3(0.94f, 0.92f, 0.88f) : float3(0.06f, 0.06f, 0.06f);
                rgb = mix(rgb, scCol, mask);
            }
        }

        dstTex.write(float4(clamp(rgb, 0.0f, 1.0f), 1.0f), gid);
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
        uint rBin = min(maxIdx, uint(rgb.x * float(maxIdx)));
        uint gBin = min(maxIdx, uint(rgb.y * float(maxIdx)));
        uint bBin = min(maxIdx, uint(rgb.z * float(maxIdx)));
        uint lBin = min(maxIdx, uint(l * float(maxIdx)));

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

    inline float3 sampleDisplayPhoto(texture2d<float, access::sample> tex, sampler s, float2 uv, bool isLinear) {
        if (uv.x < 0.0f || uv.x > 1.0f || uv.y < 0.0f || uv.y > 1.0f) {
            return float3(0.043f, 0.043f, 0.047f); // #0B0B0C canvas
        }
        float3 c = tex.sample(s, uv).rgb;
        if (isLinear) {
            c = clamp(linearToSRGB(c), 0.0f, 1.0f);
        }
        return c;
    }

    fragment float4 display_fragment(
        VertexOut in [[stage_in]],
        texture2d<float, access::sample> tex [[texture(0)]],
        constant DisplayFragmentUniforms& u [[buffer(0)]]
    ) {
        constexpr sampler s(coord::normalized, address::clamp_to_edge, filter::linear);
        bool isLinear = u.flags.x > 0.5f;
        float2 drawSize = max(u.loupe1.yz, float2(1.0f));
        float2 fragPx = in.position.xy;
        float2 ndc = float2(
            (fragPx.x / drawSize.x) * 2.0f - 1.0f,
            1.0f - (fragPx.y / drawSize.y) * 2.0f
        );

        float2 photoUV = ndcToPhotoUV(ndc, u.viewTransform);
        float3 baseCol = sampleDisplayPhoto(tex, s, photoUV, isLinear);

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
                float3 lensCol = sampleDisplayPhoto(tex, s, sampleUV, isLinear);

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
