#include <metal_stdlib>
using namespace metal;

// MARK: - Uniform Structs (Byte-for-Byte Aligned with Swift)

struct LuminaOklabStyleUniforms {
    // 2D Pad & Palette controls
    float styleTone;          // -1.0 ... +1.0 (UI -50...+50)
    float styleColor;         // -1.0 ... +1.0 (UI -50...+50, 0 when monochrome)
    float stylePalette;       //  0.0 ... +1.0 (UI 0...100)
    float monochrome;         //  0.0 color, 1.0 monochrome

    // Style taxonomy: 0 = standard, 1 = undertone (skin-focused), 2 = mood (environment-focused)
    int styleFamily;
    int hasExternalSkinMask;

    // Calibrated Oklab (D65) style profile
    float skinShiftA;
    float skinShiftB;
    float skinLumaBias;
    float envShiftA;

    float envShiftB;
    float chromaScale;
    float midtoneContrast;
    float blackLift;

    float highlightRoll;
    float shadowTintA;
    float shadowTintB;
    float highlightTintA;

    float highlightTintB;
    float skinProtection;
    float skyShiftA;          // sky-only Oklab a/b cast (Apple moods recolor the sky: Dramático cyan, Luminoso lilac)
    float skyShiftB;

    // Per-input offsets (output region vs. each input region, Metal y-down): Core Image may hand
    // a processor kernel inputs larger than the ROI, so reading at `gid` misaligns tiles.
    float inOffsetX;
    float inOffsetY;
    float skinOffsetX;
    float skinOffsetY;

    float midLift;
    float skyLift;            // sky-only lightness lift
};

struct LuminaTextureGrainUniforms {
    int textureMode;          // 0: standard, 1: softSkin, 2: glow (handled in linear CI), 3: film
    float textureIntensity;   // 0.0 ... 1.0
    float grainAmount;        // 0.0 ... 1.0
    float grainSize;          // 0.0 ... 1.0

    float vignette;           // -1.0 ... +1.0
    float seed;               // deterministic photo seed
    int hasExternalSkinMask;

    // Full-image & tile geometry for seamless tiled 48MP export
    float fullWidth;
    float fullHeight;
    float tileOriginX;
    float tileOriginY;

    float inputOffsetX;       // output.region.origin.x - input.region.origin.x
    float inputOffsetY;       // output.region.origin.y - input.region.origin.y
    float resStep;            // resolution-proportional filter radius scale

    float skinOffsetX;
    float skinOffsetY;
    float bloomOffsetX;
    float bloomOffsetY;

    // Additive linear-light bloom (BRILHO) / halation (FILME); replaces the old Screen blend,
    // which inverts (solarizes) once HDR values exceed 1.0.
    float bloomStrength;
    float bloomTintR;
    float bloomTintG;
    float bloomTintB;
};

static inline uint2 offsetCoord(uint2 gid, float offX, float offY, uint w, uint h) {
    return uint2(
        uint(clamp(int(gid.x) + int(round(offX)), 0, int(w) - 1)),
        uint(clamp(int(gid.y) + int(round(offY)), 0, int(h) - 1))
    );
}

// Core Image hands kernels premultiplied pixels and expects premultiplied output.
static inline float3 unpremultiplied(float4 c) {
    return c.a > 1e-4f ? c.rgb / c.a : float3(0.0f);
}

// MARK: - Perceptual Oklab (D65) Color Space Conversions (HDR & Extended Display P3 Safe)

static inline float signedCbrt(float x) {
    return copysign(pow(abs(x), 1.0f / 3.0f), x);
}

static inline float3 linearSRGBToOklab(float3 c) {
    float l = 0.4122214708f * c.r + 0.5363325363f * c.g + 0.0514459929f * c.b;
    float m = 0.2119034982f * c.r + 0.6806995451f * c.g + 0.1073969566f * c.b;
    float s = 0.0883024619f * c.r + 0.2817188376f * c.g + 0.6299787005f * c.b;

    float l_ = signedCbrt(l);
    float m_ = signedCbrt(m);
    float s_ = signedCbrt(s);

    return float3(
        0.2104542553f * l_ + 0.7936177850f * m_ - 0.0040720468f * s_,
        1.9779984951f * l_ - 2.4285922050f * m_ + 0.4505937099f * s_,
        0.0259040371f * l_ + 0.7827717662f * m_ - 0.8086757660f * s_
    );
}

static inline float3 oklabToLinearSRGB(float3 lab) {
    float l_ = lab.x + 0.3963377774f * lab.y + 0.2158037573f * lab.z;
    float m_ = lab.x - 0.1055613458f * lab.y - 0.0638541728f * lab.z;
    float s_ = lab.x - 0.0894841775f * lab.y - 1.2914855480f * lab.z;

    float l = l_ * l_ * l_;
    float m = m_ * m_ * m_;
    float s = s_ * s_ * s_;

    return float3(
        +4.0767416621f * l - 3.3077115913f * m + 0.2309699292f * s,
        -1.2684380046f * l + 2.6097574011f * m - 0.3413193965f * s,
        -0.0041960863f * l - 0.7034186147f * m + 1.7076147010f * s
    );
}

/// Blue-sky prior in Oklab (blue/cyan hue, light, not white/HDR), used for the sky-only style casts.
static inline float oklabSkyPrior(float3 lab) {
    float chroma = sqrt(lab.y * lab.y + lab.z * lab.z);
    float hue = atan2(lab.z, lab.y);
    float hueMask = smoothstep(-2.75f, -2.45f, hue) * (1.0f - smoothstep(-1.35f, -1.05f, hue));
    return hueMask * smoothstep(0.012f, 0.03f, chroma) * smoothstep(0.5f, 0.65f, lab.x) * (1.0f - smoothstep(0.97f, 1.05f, lab.x));
}

// MARK: - Layer 3: Perceptual Oklab Selective Color & 16-Style Engine

kernel void lumina_oklab_style_kernel(
    texture2d<float, access::read> inTexture [[texture(0)]],
    texture2d<float, access::read> skinMaskTex [[texture(1)]],
    texture2d<float, access::write> outTexture [[texture(2)]],
    constant LuminaOklabStyleUniforms& u [[buffer(0)]],
    uint2 gid [[thread_position_in_grid]]
) {
    uint width = outTexture.get_width();
    uint height = outTexture.get_height();
    if (gid.x >= width || gid.y >= height) {
        return;
    }

    float4 src = inTexture.read(offsetCoord(gid, u.inOffsetX, u.inOffsetY, inTexture.get_width(), inTexture.get_height()));

    // Split the HDR gain out so every curve below only sees 0...1, and multiply it back at the end:
    // the result stays strictly increasing above SDR white and speculars keep their hue.
    float3 straightRGB = unpremultiplied(src);
    float hdrScale = max(1.0f, max(max(straightRGB.r, straightRGB.g), straightRGB.b));
    float3 linRGB = straightRGB / hdrScale;

    float3 origLab = linearSRGBToOklab(linRGB);
    float3 lab = origLab;

    // Skin comes only from the semantic mask: guessing it from color tinted sand, wood and walls
    float skinMask = 0.0f;
    if (u.hasExternalSkinMask != 0) {
        skinMask = clamp(skinMaskTex.read(offsetCoord(gid, u.skinOffsetX, u.skinOffsetY, skinMaskTex.get_width(), skinMaskTex.get_height())).r, 0.0f, 1.0f);
    }

    float L = lab.x;
    float sdrL = clamp(L, 0.0f, 1.0f);
    float midtoneBell = clamp(4.0f * sdrL * (1.0f - sdrL), 0.0f, 1.0f);
    // Zero at pure black and pure white, so no style can tint or move the endpoints.
    // (MSL leaves smoothstep undefined when edge0 >= edge1, hence 1 - smoothstep(0.85, 1.0).)
    float shadowGuard = smoothstep(0.0f, 0.15f, sdrL);
    float highlightGuard = 1.0f - smoothstep(0.85f, 1.0f, sdrL);
    float midtoneWeight = shadowGuard * highlightGuard;

    // 1. Style Profile Luma Curve (black toe lift, midtone S-curve contrast, midtone lift)
    float styledL = L;
    if (abs(u.midtoneContrast) > 0.001f) {
        float sCurve = sdrL * sdrL * (3.0f - 2.0f * sdrL);
        float contrastMask = mix(1.0f, 1.0f - u.skinProtection * 0.45f, skinMask);
        float delta = (sCurve - sdrL) * u.midtoneContrast * 0.85f * contrastMask;
        styledL += delta;
    }

    if (abs(u.blackLift) > 0.001f) {
        float toeWeight = pow(1.0f - sdrL, 2.4f) * shadowGuard;
        styledL += u.blackLift * toeWeight;
    }

    styledL += u.midLift * midtoneBell;

    float skyMask = oklabSkyPrior(origLab);
    styledL += u.skyLift * skyMask;

    // 2. 2D Pad Y-Axis (Tone: -1...+1) perceptual Oklab lightness shaping without clipping highlights
    if (abs(u.styleTone) > 0.001f) {
        // Shadow/lower-midtone lift (+) or depth (-); zero at black and at white so highlights never clip
        float oneMinus = 1.0f - sdrL;
        styledL += u.styleTone * 0.10f * 6.75f * sdrL * oneMinus * oneMinus;
    }

    // Highlight rolloff + skin luma bias. Pulling down fades out before white; pushing up is squeezed into the headroom left
    // below white, which keeps the curve increasing (a plain faded lift inverted P&B INTENSO near L = 0.9).
    float rollDelta = u.highlightRoll * 0.35f * pow(sdrL, 2.2f)
        + u.skinLumaBias * skinMask * shadowGuard * (0.45f + 0.55f * midtoneBell);
    if (rollDelta > 0.0f) {
        float headroom = max(1.0f - styledL, 1e-4f);
        styledL += headroom * (1.0f - exp(-rollDelta / headroom));
    } else {
        styledL += rollDelta * highlightGuard;
    }

    // Saturated colors keep their lightness (Apple lifts neutrals, not the red dress)
    float origChroma = sqrt(origLab.y * origLab.y + origLab.z * origLab.z);
    if (u.monochrome < 0.5f) {
        styledL = L + (styledL - L) * (1.0f - 0.75f * smoothstep(0.08f, 0.20f, origChroma));
    }
    styledL = max(styledL, 0.0f);
    lab.x = styledL;

    // 3. Color & Monochrome Shaping in Oklab (a, b)
    if (u.monochrome > 0.5f) {
        // Perceptual monochrome using Oklab L with subtle red/skin spectral response for facial legibility
        // Orange-filter response: warm colors (skin, reds) render brighter
        float warmLift = clamp(origLab.y * 0.20f + origLab.z * 0.05f, -0.03f, 0.06f);
        lab.x = max(styledL + warmLift, 0.0f);
        // Palette 0...0.25 fades color back in; 0.25...0.5 ramps the tone curve; Apple default 0.5 = full B&W
        float monoTone = clamp(u.stylePalette * 2.0f, 0.0f, 1.0f);
        float colorKeep = 1.0f - clamp(u.stylePalette * 4.0f, 0.0f, 1.0f);
        float3 monoLab = float3(mix(origLab.x, lab.x, monoTone), origLab.y * colorKeep, origLab.z * colorKeep);
        float3 monoRGB = oklabToLinearSRGB(monoLab);
        monoRGB = select(float3(0.0f), monoRGB * hdrScale, isfinite(monoRGB));
        outTexture.write(float4(monoRGB * src.a, src.a), gid);
        return;
    } else {
        float chromaGuard = smoothstep(0.006f, 0.032f, origChroma);
        // Casts land on neutrals and muted colors; saturated colors keep their hue
        float satGuard = 1.0f - smoothstep(0.07f, 0.17f, origChroma);

        // Family-aware selective Oklab (a, b) shifts:
        // - Undertones (1): prioritize skinMask, leave neutral background/walls clean
        // - Moods (2): stylize environment & background while skinProtection keeps faces natural
        float skinWeight = (u.styleFamily == 1)
            ? mix(0.18f * chromaGuard, 1.0f, skinMask)
            : skinMask;
        float envWeight = satGuard * ((u.styleFamily == 2)
            ? mix(1.0f, 1.0f - u.skinProtection * 0.65f, skinMask)
            : 1.0f);

        skinWeight *= midtoneWeight;
        envWeight *= midtoneWeight;
        lab.y += u.skinShiftA * skinWeight * (0.45f + 0.55f * midtoneBell);
        lab.z += u.skinShiftB * skinWeight * (0.45f + 0.55f * midtoneBell);

        lab.y += u.envShiftA * envWeight * (0.35f + 0.65f * midtoneBell);
        lab.z += u.envShiftB * envWeight * (0.35f + 0.65f * midtoneBell);

        lab.y += u.skyShiftA * skyMask;
        lab.z += u.skyShiftB * skyMask;

        // Split-toning (shadows vs highlights) attenuated on skin by skinProtection
        float shadowWeight = midtoneWeight * satGuard * pow(1.0f - sdrL, 2.1f) * mix(1.0f, 1.0f - u.skinProtection * 0.55f, skinMask);
        float highWeight = midtoneWeight * satGuard * pow(sdrL, 1.9f) * mix(1.0f, 1.0f - u.skinProtection * 0.45f, skinMask);
        lab.y += u.shadowTintA * shadowWeight + u.highlightTintA * highWeight;
        lab.z += u.shadowTintB * shadowWeight + u.highlightTintB * highWeight;

        // Perceptual chroma scaling (style base + 2D Pad X-axis `styleColor`) preserving hue h & lightness L
        float baseChromaMult = mix(u.chromaScale, 1.0f + (u.chromaScale - 1.0f) * (1.0f - u.skinProtection * 0.60f), skinMask);
        float padSkinDamp = mix(1.0f, 0.52f, skinMask);
        float padChromaMult = clamp(1.0f + u.styleColor * 0.52f * padSkinDamp, 0.15f, 1.75f);
        float totalChromaMult = clamp(baseChromaMult * padChromaMult, 0.0f, 1.85f);

        lab.y *= totalChromaMult;
        lab.z *= totalChromaMult;
    }

    // 4. Palette Intensity (0...1): smooth perceptual Oklab interpolation between neutral and styled result
    float paletteMix = clamp(u.stylePalette, 0.0f, 1.0f);
    float3 finalLab = mix(origLab, lab, paletteMix);
    float3 outRGB = oklabToLinearSRGB(finalLab);

    // Prevent negative NaN artifacts while preserving wide-gamut & HDR headroom
    outRGB = select(float3(0.0f), outRGB * hdrScale, isfinite(outRGB));
    outTexture.write(float4(outRGB * src.a, src.a), gid);
}

// MARK: - Layer 4: Optical Texture (Soft Skin Frequency Separation, Film Micro-Soft/Curve) + Grain + Vignette

static inline float hash12(float2 p) {
    float3 p3 = fract(float3(p.xyx) * 0.1031f);
    p3 += dot(p3, p3.yzx + 33.33f);
    return fract((p3.x + p3.y) * p3.z);
}

static inline float valueNoise(float2 p) {
    float2 i = floor(p);
    float2 f = fract(p);
    float2 u = f * f * (3.0f - 2.0f * f);
    float a = hash12(i + float2(0.0f, 0.0f));
    float b = hash12(i + float2(1.0f, 0.0f));
    float c = hash12(i + float2(0.0f, 1.0f));
    float d = hash12(i + float2(1.0f, 1.0f));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

static inline float3 edgePreservingBilateral(
    texture2d<float, access::read> tex,
    int2 centerCoord,
    int inWidth,
    int inHeight,
    float3 centerRGB,
    float stepPx,
    float rangeSigma
) {
    const int2 offsets[12] = {
        int2(-1,  0), int2( 1,  0), int2( 0, -1), int2( 0,  1),
        int2(-1, -1), int2( 1, -1), int2(-1,  1), int2( 1,  1),
        int2(-2,  0), int2( 2,  0), int2( 0, -2), int2( 0,  2)
    };
    const float spatialWeights[12] = {
        0.92f, 0.92f, 0.92f, 0.92f,
        0.64f, 0.64f, 0.64f, 0.64f,
        0.38f, 0.38f, 0.38f, 0.38f
    };

    float3 accum = centerRGB * 1.45f;
    float totalW = 1.45f;
    float invTwoSigmaSq = 1.0f / max(2.0f * rangeSigma * rangeSigma, 1e-5f);

    for (int i = 0; i < 12; ++i) {
        int2 sampleCoord = int2(
            clamp(centerCoord.x + int(round(float(offsets[i].x) * stepPx)), 0, inWidth - 1),
            clamp(centerCoord.y + int(round(float(offsets[i].y) * stepPx)), 0, inHeight - 1)
        );
        float3 s = unpremultiplied(tex.read(uint2(sampleCoord)));
        float3 diff = s - centerRGB;
        float distSq = dot(diff, diff);
        float w = spatialWeights[i] * exp(-distSq * invTwoSigmaSq);
        accum += s * w;
        totalW += w;
    }

    return accum / max(totalW, 1e-5f);
}

kernel void lumina_texture_grain_kernel(
    texture2d<float, access::read> inTexture [[texture(0)]],
    texture2d<float, access::read> skinMaskTex [[texture(1)]],
    texture2d<float, access::write> outTexture [[texture(2)]],
    texture2d<float, access::read> bloomTex [[texture(3)]],
    constant LuminaTextureGrainUniforms& u [[buffer(0)]],
    uint2 gid [[thread_position_in_grid]]
) {
    uint outW = outTexture.get_width();
    uint outH = outTexture.get_height();
    if (gid.x >= outW || gid.y >= outH) {
        return;
    }

    // Normalized full-image UV coordinates so tiled 48MP exports match live preview seamlessly
    float globalX = u.tileOriginX + float(gid.x);
    float globalY = u.tileOriginY + float(gid.y);
    if (globalX < 0.0f || globalX >= u.fullWidth || globalY < 0.0f || globalY >= u.fullHeight) {
        outTexture.write(float4(0.0f), gid);
        return;
    }

    int inW = int(inTexture.get_width());
    int inH = int(inTexture.get_height());
    int2 inCoord = int2(
        clamp(int(gid.x) + int(round(u.inputOffsetX)), 0, inW - 1),
        clamp(int(gid.y) + int(round(u.inputOffsetY)), 0, inH - 1)
    );

    float4 src = inTexture.read(uint2(inCoord));
    float3 rgb = unpremultiplied(src);

    float2 uv = float2(
        globalX / max(u.fullWidth - 1.0f, 1.0f),
        globalY / max(u.fullHeight - 1.0f, 1.0f)
    );

    // 1. PELE SUAVE (Soft Skin): Mid-frequency separation / edge-preserving bilateral strictly masked to skinMask
    if (u.textureMode == 1 && u.textureIntensity > 0.005f) {
        float skin = 0.0f;
        if (u.hasExternalSkinMask != 0) {
            skin = clamp(skinMaskTex.read(offsetCoord(gid, u.skinOffsetX, u.skinOffsetY, skinMaskTex.get_width(), skinMaskTex.get_height())).r, 0.0f, 1.0f);
        }

        if (skin > 0.01f) {
            // Frequency separation: preserve ultra-fine pore texture (low-step detail) while softening mid-band blemishes
            float3 fineBand = edgePreservingBilateral(inTexture, inCoord, inW, inH, rgb, u.resStep * 0.9f, 0.055f);
            float3 midBand = edgePreservingBilateral(inTexture, inCoord, inW, inH, rgb, u.resStep * 2.4f, 0.068f);
            float3 highFreqDetail = rgb - fineBand;
            // Re-inject 35% of micro-texture so skin looks editorial, never waxy or plastic
            float3 softSkinRGB = midBand + highFreqDetail * 0.35f;

            // Restrained curve so 15–35 intensity delivers natural editorial smoothness
            float t = clamp(u.textureIntensity, 0.0f, 1.0f);
            float restrainedStrength = (t * 0.52f) / (0.65f + 0.35f * t);
            float blend = clamp(skin * restrainedStrength, 0.0f, 0.54f);
            rgb = mix(rgb, softSkinRGB, blend);
        }
    }

    // 2. FILME (Film): Subtle digital sharpness attenuation + analog toe black lift + shoulder highlight compression
    if (u.textureMode == 3 && u.textureIntensity > 0.005f) {
        float t = clamp(u.textureIntensity, 0.0f, 1.0f);
        float3 microSoft = edgePreservingBilateral(inTexture, inCoord, inW, inH, rgb, u.resStep * 0.95f, 0.048f);
        rgb = mix(rgb, microSoft, clamp(t * 0.20f, 0.0f, 0.22f));

        // Analog toe lift (linear light) + smooth highlight shoulder compression preserving HDR > 1.0 gently
        // Neutral toe that vanishes at pure black: a constant offset tinted and washed the shadows.
        float toe = 0.0074f * t * smoothstep(0.0f, 0.004f, dot(rgb, float3(0.2126f, 0.7152f, 0.0722f)));
        float shoulderK = 0.09f * t;
        float3 compressed = rgb / (1.0f + max(rgb - 0.65f, 0.0f) * shoulderK);
        rgb = toe + compressed * (1.0f - 0.02f * t);
    }

    // 2b. BRILHO / FILME light: additive in linear light (monotonic, never inverts HDR > 1.0).
    // The 1/(1+luma) rolloff keeps already-bright areas from blowing out; with bloom < 1 the
    // result stays strictly increasing in the base value.
    if (u.bloomStrength > 0.0005f) {
        float3 bloom = max(bloomTex.read(offsetCoord(gid, u.bloomOffsetX, u.bloomOffsetY, bloomTex.get_width(), bloomTex.get_height())).rgb, float3(0.0f));
        float3 light = min(bloom * u.bloomStrength * float3(u.bloomTintR, u.bloomTintG, u.bloomTintB), float3(0.9f));
        float baseLuma = max(dot(rgb, float3(0.2126f, 0.7152f, 0.0722f)), 0.0f);
        // FILME halation glows around speculars; the core itself stays neutral white
        float ring = (u.textureMode == 3) ? 1.0f - smoothstep(0.2f, 1.0f, baseLuma) : 1.0f;
        rgb += light * ring / (1.0f + baseLuma);
    }

    // 3. GRANULAR (Procedural Organic Monochrome Film Grain — resolution-normalized & luminance-weighted)
    if (u.grainAmount > 0.002f) {
        float luma = max(dot(rgb, float3(0.2126f, 0.7152f, 0.0722f)), 0.0f);
        float sdrLuma = clamp(luma, 0.0f, 1.0f);
        // Peak in midtones, attenuated smoothly in deep blacks & bright highlights
        float perceptualLuma = pow(sdrLuma, 0.45f);
        float midtoneWeight = clamp(4.0f * perceptualLuma * (1.0f - perceptualLuma), 0.04f, 1.0f);
        float hdrAtten = 1.0f / (1.0f + max(luma - 1.0f, 0.0f) * 4.0f);

        float aspect = u.fullWidth / max(u.fullHeight, 1.0f);
        // Cell counts across the image height matched to iPhone FILME+GRANULAR captures (visible at phone-screen scale)
        float refFreq = mix(620.0f, 300.0f, clamp(u.grainSize, 0.0f, 1.0f));
        float2 sampleCoord = uv * float2(refFreq * aspect, refFreq) + float2(u.seed * 73.1f, u.seed * 41.7f);

        float organic = valueNoise(sampleCoord) - 0.5f;
        float micro = hash12(floor(sampleCoord * 1.65f)) - 0.5f;
        float grainSignal = organic * 0.64f + micro * 0.36f;

        // Shaped in perceptual (sqrt) space on luminance: linear-light grain swamps shadows, where there is
        // almost no signal. The resulting neutral offset is added in linear light so wide-gamut (Display P3)
        // colors, whose extended-sRGB channels can be negative, keep their saturation instead of being clipped.
        float strength = clamp(u.grainAmount, 0.0f, 1.0f) * 0.11f * midtoneWeight * hdrAtten;
        float grainedRoot = max(sqrt(luma) + grainSignal * strength, 0.0f);
        float grainDelta = grainedRoot * grainedRoot - luma;
        rgb += float3(grainDelta);
    }

    // 4. Smooth Optical Radial Vignette
    if (abs(u.vignette) > 0.002f) {
        float2 centered = (uv - float2(0.5f)) * 2.0f;
        float distSq = dot(centered, centered);
        float falloff = smoothstep(0.32f, 1.92f, distSq);
        if (u.vignette < 0.0f) {
            float darken = 1.0f - (-u.vignette * 0.72f * falloff);
            rgb *= clamp(darken, 0.16f, 1.0f);
        } else {
            rgb = mix(rgb, float3(1.0f), u.vignette * 0.38f * falloff);
        }
    }

    rgb = select(float3(0.0f), rgb, isfinite(rgb));
    outTexture.write(float4(rgb * src.a, src.a), gid);
}
