#include <metal_stdlib>
using namespace metal;

struct LuminaPostUniforms {
    float styleTone;          // -1.0 ... +1.0
    float styleColor;         // -1.0 ... +1.0
    float stylePalette;       // 0.0 ... 1.0
    float vignette;           // -1.0 ... +1.0 (negative darkens corners, positive brightens)
    float grainAmount;        // 0.0 ... 1.0
    float grainSize;          // 0.0 ... 1.0
    int textureMode;          // 0: none, 1: fineFilm, 2: silverHalide, 3: organicPaper, 4: softGlow
    float seed;               // deterministic frame/photo seed
    float shadowWarmth;       // split-tone shadow shift (-1 cool teal .. +1 warm amber)
    float highlightWarmth;    // split-tone highlight shift (-1 cool .. +1 warm gold)
    float monochrome;         // 0.0 color, 1.0 monochrome
    float padding;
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

/// Applies Photographic Styles 3 2D Tone x Color shaping, midtone-weighted Smart Grain,
/// analog texture response (matte toe / halation lift), and smooth optical vignette.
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

    // 1. Photographic Styles 2D Tone & Color curve
    float luma = dot(rgb, float3(0.2126f, 0.7152f, 0.0722f));
    float paletteScale = clamp(u.stylePalette, 0.0f, 1.0f);

    if (abs(u.styleTone) > 0.001f) {
        // Filmic gamma/shoulder bend: positive lifts midtones softly, negative deepens moody contrast
        float toneFactor = u.styleTone * (0.45f + 0.55f * paletteScale);
        float gamma = pow(2.0f, -toneFactor * 0.52f);
        float3 curved = pow(max(rgb, float3(1e-5f)), float3(gamma));

        // Gentle filmic S-curve when tone is negative for dramatic depth
        if (toneFactor < 0.0f) {
            float sAmount = clamp(-toneFactor * 0.42f, 0.0f, 0.45f);
            float3 sCurve = curved * curved * (3.0f - 2.0f * curved);
            curved = mix(curved, sCurve, sAmount);
        }
        rgb = clamp(curved, 0.0f, 1.0f);
        luma = dot(rgb, float3(0.2126f, 0.7152f, 0.0722f));
    }

    // Subtle split-tone nuance from style profile (e.g. Cinema teal shadows / amber highlights)
    if (u.monochrome < 0.5f && (abs(u.shadowWarmth) > 0.001f || abs(u.highlightWarmth) > 0.001f)) {
        float shadowMask = pow(1.0f - luma, 2.0f) * paletteScale;
        float highMask = pow(luma, 1.8f) * paletteScale;
        float3 shadowTint = float3(u.shadowWarmth * 0.07f, -abs(u.shadowWarmth) * 0.015f, -u.shadowWarmth * 0.07f);
        float3 highTint = float3(u.highlightWarmth * 0.06f, u.highlightWarmth * 0.02f, -u.highlightWarmth * 0.055f);
        rgb = clamp(rgb + shadowTint * shadowMask + highTint * highMask, 0.0f, 1.0f);
    }

    // 2D Color axis modulation (perceptual saturation + subtle warmth/coolness balance)
    if (u.monochrome < 0.5f && abs(u.styleColor) > 0.001f) {
        float cAmount = u.styleColor * (0.5f + 0.5f * paletteScale);
        float currentLuma = dot(rgb, float3(0.2126f, 0.7152f, 0.0722f));
        float satBoost = clamp(1.0f + cAmount * 0.45f, 0.2f, 1.65f);
        rgb = mix(float3(currentLuma), rgb, satBoost);

        // Subtle warm/cool color axis bias
        float3 axisTint = float3(cAmount * 0.045f, cAmount * 0.008f, -cAmount * 0.045f);
        rgb = clamp(rgb + axisTint * (0.35f + 0.65f * currentLuma), 0.0f, 1.0f);
    }

    // 2. Texture Mode analog character (Matte paper toe / Soft Glow halation)
    if (u.textureMode == 3) {
        // Organic Paper: gentle matte black floor lift + soft highlight roll-off
        rgb = mix(float3(0.032f, 0.030f, 0.028f), float3(0.965f, 0.960f, 0.948f), rgb);
    } else if (u.textureMode == 4) {
        // Soft Glow / Halation: warm highlight bloom approximation
        float highLuma = smoothstep(0.68f, 1.0f, dot(rgb, float3(0.299f, 0.587f, 0.114f)));
        float3 halation = float3(1.0f, 0.72f, 0.52f) * highLuma * 0.085f;
        rgb = clamp(rgb + halation, 0.0f, 1.0f);
    }

    // 3. Smart Grain concentrated in midtones (4 * L * (1 - L))
    float effectiveGrain = u.grainAmount;
    if (u.textureMode == 1) {
        effectiveGrain = max(effectiveGrain, 0.14f);
    } else if (u.textureMode == 2) {
        effectiveGrain = max(effectiveGrain, 0.26f);
    } else if (u.textureMode == 3) {
        effectiveGrain = max(effectiveGrain, 0.10f);
    }

    if (effectiveGrain > 0.002f) {
        float currentLuma = dot(rgb, float3(0.2126f, 0.7152f, 0.0722f));
        // Midtone bell weight: preserves pure blacks and bright specular highlights
        float midtoneWeight = clamp(4.0f * currentLuma * (1.0f - currentLuma), 0.08f, 1.0f);
        float grainScale = mix(1.0f, 0.28f, clamp(u.grainSize, 0.0f, 1.0f));
        float2 sampleCoord = float2(gid) * grainScale + float2(u.seed * 73.1f, u.seed * 41.7f);

        float fine = valueNoise(sampleCoord) - 0.5f;
        float micro = hash12(sampleCoord * 1.73f) - 0.5f;
        float grainSignal = (fine * 0.65f + micro * 0.35f);

        float strength = effectiveGrain * (u.textureMode == 2 ? 0.24f : 0.18f) * midtoneWeight;
        if (u.monochrome > 0.5f || u.textureMode == 2) {
            rgb = clamp(rgb + float3(grainSignal * strength), 0.0f, 1.0f);
        } else {
            // Subtle organic chroma micro-variation like 35mm color negative film
            float gChroma = (hash12(sampleCoord + float2(19.3f, 7.1f)) - 0.5f) * 0.18f;
            float bChroma = (hash12(sampleCoord + float2(3.7f, 29.5f)) - 0.5f) * 0.22f;
            rgb.r = clamp(rgb.r + grainSignal * strength, 0.0f, 1.0f);
            rgb.g = clamp(rgb.g + (grainSignal + gChroma * 0.25f) * strength, 0.0f, 1.0f);
            rgb.b = clamp(rgb.b + (grainSignal + bChroma * 0.25f) * strength, 0.0f, 1.0f);
        }
    }

    // 4. Smooth Optical Radial Vignette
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
