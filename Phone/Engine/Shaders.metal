#include <metal_stdlib>
using namespace metal;

struct LuminaPostUniforms {
    float styleTone;          // -1.0 ... +1.0
    float styleColor;         // -1.0 ... +1.0 (0 when monochrome)
    float stylePalette;       // 0.0 ... 1.0
    float vignette;           // -1.0 ... +1.0
    float grainAmount;        // 0.0 ... 1.0 (combined independent Grain toggle + detail slider)
    float grainSize;          // 0.0 ... 1.0
    int textureMode;          // 0: standard, 1: softSkin, 2: glow, 3: film
    float textureIntensity;   // 0.0 ... 1.0
    float seed;               // deterministic photo seed
    float shadowWarmth;       // split-tone shadow shift
    float highlightWarmth;    // split-tone highlight shift
    float monochrome;         // 0.0 color, 1.0 monochrome
};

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

/// Smooth YCbCr skin-tone probability in [0, 1] used for both skin-color protection and Soft Skin smoothing.
static inline float skinToneMask(float3 rgb) {
    float y  =  0.299f * rgb.r + 0.587f * rgb.g + 0.114f * rgb.b;
    float cb = -0.168736f * rgb.r - 0.331264f * rgb.g + 0.5f * rgb.b + 0.5f;
    float cr =  0.5f * rgb.r - 0.418688f * rgb.g - 0.081312f * rgb.b + 0.5f;

    float cbMask = smoothstep(0.28f, 0.36f, cb) * (1.0f - smoothstep(0.45f, 0.52f, cb));
    float crMask = smoothstep(0.51f, 0.56f, cr) * (1.0f - smoothstep(0.67f, 0.74f, cr));
    float yMask  = smoothstep(0.08f, 0.20f, y)  * (1.0f - smoothstep(0.88f, 0.97f, y));
    return clamp(cbMask * crMask * yMask, 0.0f, 1.0f);
}

/// Edge-preserving bilateral micro-smoothing preserving eyelashes, brows, beard, and fine contrast edges.
static inline float3 edgePreservingSmooth(
    texture2d<float, access::read> tex,
    int2 coord,
    int width,
    int height,
    float3 centerRGB,
    float stepPx,
    float rangeSigma
) {
    const int2 offsets[8] = {
        int2(-1,  0), int2( 1,  0), int2( 0, -1), int2( 0,  1),
        int2(-1, -1), int2( 1, -1), int2(-1,  1), int2( 1,  1)
    };
    const float spatialWeights[8] = {
        0.85f, 0.85f, 0.85f, 0.85f,
        0.58f, 0.58f, 0.58f, 0.58f
    };

    float3 accum = centerRGB * 1.4f;
    float totalWeight = 1.4f;
    float invTwoSigmaSq = 1.0f / max(2.0f * rangeSigma * rangeSigma, 1e-5f);

    for (int i = 0; i < 8; ++i) {
        int2 sampleCoord = int2(
            clamp(coord.x + int(round(float(offsets[i].x) * stepPx)), 0, width - 1),
            clamp(coord.y + int(round(float(offsets[i].y) * stepPx)), 0, height - 1)
        );
        float3 sampleRGB = clamp(tex.read(uint2(sampleCoord)).rgb, 0.0f, 1.0f);
        float3 diff = sampleRGB - centerRGB;
        float distSq = dot(diff, diff);
        float w = spatialWeights[i] * exp(-distSq * invTwoSigmaSq);
        accum += sampleRGB * w;
        totalWeight += w;
    }

    return accum / max(totalWeight, 1e-5f);
}

/// Applies Photographic Styles 3 2D Tone x Color shaping with skin protection, Soft Skin bilateral smoothing,
/// Film analog micro-softening & shoulder rolloff, resolution-normalized Grain, and optical Vignette.
kernel void lumina_post_process(
    texture2d<float, access::read> inTexture [[texture(0)]],
    texture2d<float, access::write> outTexture [[texture(1)]],
    constant LuminaPostUniforms& u [[buffer(0)]],
    uint2 gid [[thread_position_in_grid]]
) {
    uint width = outTexture.get_width();
    uint height = outTexture.get_height();
    if (gid.x >= width || gid.y >= height) {
        return;
    }

    float4 src = inTexture.read(gid);
    float3 rgb = clamp(src.rgb, 0.0f, 1.0f);
    float2 uv = float2(float(gid.x) / max(float(width - 1), 1.0f),
                       float(gid.y) / max(float(height - 1), 1.0f));
    float minDim = float(min(width, height));
    float resStep = clamp(minDim / 720.0f, 1.0f, 6.0f);

    // 1. Soft Skin (Pele Suave): YCbCr skin-tone mask + edge-preserving bilateral smoothing
    if (u.textureMode == 1 && u.textureIntensity > 0.005f) {
        float skin = skinToneMask(rgb);
        if (skin > 0.01f) {
            float3 smoothNear = edgePreservingSmooth(inTexture, int2(gid), int(width), int(height), rgb, resStep * 1.4f, 0.075f);
            float3 smoothWide = edgePreservingSmooth(inTexture, int2(gid), int(width), int(height), rgb, resStep * 2.8f, 0.065f);
            float3 softSkinRGB = mix(smoothNear, smoothWide, 0.45f);
            // Restrained, natural intensity curve so skin texture never looks plastic
            float blend = clamp(skin * u.textureIntensity * 0.62f, 0.0f, 0.62f);
            rgb = mix(rgb, softSkinRGB, blend);
        }
    }

    // 2. Film (Filme): subtle analog micro-softening & organic negative shoulder rolloff
    if (u.textureMode == 3 && u.textureIntensity > 0.005f) {
        float3 analogSoft = edgePreservingSmooth(inTexture, int2(gid), int(width), int(height), rgb, resStep * 1.1f, 0.055f);
        rgb = mix(rgb, analogSoft, clamp(u.textureIntensity * 0.20f, 0.0f, 0.22f));

        // Filmic black toe lift + gentle warm highlight shoulder rolloff
        float filmAmt = clamp(u.textureIntensity, 0.0f, 1.0f);
        float3 toe = float3(0.018f, 0.016f, 0.015f) * filmAmt;
        float3 shoulder = float3(1.0f - 0.025f * filmAmt, 1.0f - 0.032f * filmAmt, 1.0f - 0.048f * filmAmt);
        rgb = clamp(mix(toe, shoulder, rgb), 0.0f, 1.0f);
    }

    // 3. Photographic Styles 3 — 2D Tone (Y) curve
    float luma = dot(rgb, float3(0.2126f, 0.7152f, 0.0722f));
    float paletteScale = clamp(u.stylePalette, 0.0f, 1.0f);

    if (abs(u.styleTone) > 0.001f) {
        float toneFactor = u.styleTone * (0.45f + 0.55f * paletteScale);
        float gamma = pow(2.0f, -toneFactor * 0.52f);
        float3 curved = pow(max(rgb, float3(1e-5f)), float3(gamma));

        if (toneFactor < 0.0f) {
            float sAmount = clamp(-toneFactor * 0.42f, 0.0f, 0.45f);
            float3 sCurve = curved * curved * (3.0f - 2.0f * curved);
            curved = mix(curved, sCurve, sAmount);
        }
        rgb = clamp(curved, 0.0f, 1.0f);
        luma = dot(rgb, float3(0.2126f, 0.7152f, 0.0722f));
    }

    // Subtle split-tone nuance from style profile
    if (u.monochrome < 0.5f && (abs(u.shadowWarmth) > 0.001f || abs(u.highlightWarmth) > 0.001f)) {
        float shadowMask = pow(1.0f - luma, 2.0f) * paletteScale;
        float highMask = pow(luma, 1.8f) * paletteScale;
        float3 shadowTint = float3(u.shadowWarmth * 0.065f, -abs(u.shadowWarmth) * 0.014f, -u.shadowWarmth * 0.065f);
        float3 highTint = float3(u.highlightWarmth * 0.055f, u.highlightWarmth * 0.018f, -u.highlightWarmth * 0.050f);
        rgb = clamp(rgb + shadowTint * shadowMask + highTint * highMask, 0.0f, 1.0f);
    }

    // 4. Photographic Styles 3 — 2D Color (X) modulation with YCbCr skin-tone protection
    if (u.monochrome < 0.5f && abs(u.styleColor) > 0.001f) {
        float skin = skinToneMask(rgb);
        // Protect skin tones from oversaturation/harsh color casts while letting environment colors sing
        float skinDamping = mix(1.0f, 0.48f, skin);
        float cAmount = u.styleColor * (0.5f + 0.5f * paletteScale) * skinDamping;
        float currentLuma = dot(rgb, float3(0.2126f, 0.7152f, 0.0722f));
        float satBoost = clamp(1.0f + cAmount * 0.45f, 0.2f, 1.65f);
        rgb = mix(float3(currentLuma), rgb, satBoost);

        float3 axisTint = float3(cAmount * 0.042f, cAmount * 0.006f, -cAmount * 0.042f);
        rgb = clamp(rgb + axisTint * (0.35f + 0.65f * currentLuma), 0.0f, 1.0f);
    }

    // 5. Resolution-Normalized Procedural Grain (identical appearance on preview and 48MP export)
    if (u.grainAmount > 0.002f) {
        float currentLuma = dot(rgb, float3(0.2126f, 0.7152f, 0.0722f));
        // Midtone bell weight: rich in midtones, gentle in pure blacks and bright highlights
        float midtoneWeight = clamp(4.0f * currentLuma * (1.0f - currentLuma), 0.06f, 1.0f);
        float aspect = float(width) / max(float(height), 1.0f);
        float refFreq = mix(1750.0f, 680.0f, clamp(u.grainSize, 0.0f, 1.0f));
        float2 sampleCoord = uv * float2(refFreq * aspect, refFreq) + float2(u.seed * 73.1f, u.seed * 41.7f);

        float fine = valueNoise(sampleCoord) - 0.5f;
        float micro = hash12(floor(sampleCoord * 1.65f)) - 0.5f;
        float grainSignal = (fine * 0.62f + micro * 0.38f);

        float strength = clamp(u.grainAmount, 0.0f, 1.0f) * 0.21f * midtoneWeight;
        if (u.monochrome > 0.5f) {
            rgb = clamp(rgb + float3(grainSignal * strength), 0.0f, 1.0f);
        } else {
            float gChroma = (hash12(floor(sampleCoord) + float2(19.3f, 7.1f)) - 0.5f) * 0.16f;
            float bChroma = (hash12(floor(sampleCoord) + float2(3.7f, 29.5f)) - 0.5f) * 0.20f;
            rgb.r = clamp(rgb.r + grainSignal * strength, 0.0f, 1.0f);
            rgb.g = clamp(rgb.g + (grainSignal + gChroma * 0.22f) * strength, 0.0f, 1.0f);
            rgb.b = clamp(rgb.b + (grainSignal + bChroma * 0.22f) * strength, 0.0f, 1.0f);
        }
    }

    // 6. Smooth Optical Radial Vignette
    if (abs(u.vignette) > 0.002f) {
        float2 centered = (uv - float2(0.5f)) * 2.0f;
        float distSq = dot(centered, centered);
        float falloff = smoothstep(0.32f, 1.92f, distSq);
        if (u.vignette < 0.0f) {
            float darken = 1.0f - (-u.vignette * 0.72f * falloff);
            rgb *= clamp(darken, 0.18f, 1.0f);
        } else {
            rgb = mix(rgb, float3(1.0f), u.vignette * 0.45f * falloff);
        }
    }

    outTexture.write(float4(clamp(rgb, 0.0f, 1.0f), src.a), gid);
}
