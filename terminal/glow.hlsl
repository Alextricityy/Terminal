// Neon glow for Windows Terminal.
//
// Loaded through a profile's "experimental.pixelShaderPath", which
// Set-TerminalTheme -Glow On/Off adds and removes. Terminal runs this over
// every rendered frame. It does not read Time, so Terminal only redraws
// when the content changes: there is no idle GPU cost.
//
// Like the Vaporwave '95 VS Code glow, only coloured text glows. Plain text
// in the foreground colour stays crisp, because a halo around every
// character smears it. So each pixel's glow is weighted by saturation:
// neon pink, aqua or mint glow fully, while near-white and greys barely do.
// The background colour is subtracted first, so the background itself
// never glows.
//
// The halo is two Gaussian-weighted Vogel disks (golden-angle spirals): a
// tight one for the bright rim, and a wide one for the soft bloom. That is
// the same layering as the VS Code text-shadows (2px, 6px, 12px).
//
// Must compile as ps_4_0, so loops have constant bounds and are unrolled.
// tests/Shader.Tests.ps1 checks this with D3DCompile.

Texture2D shaderTexture;
SamplerState samplerState;

cbuffer PixelShaderSettings {
    float  Time;        // seconds since the shader loaded (unused)
    float  Scale;       // DPI scale: 1.0 at 96 DPI
    float2 Resolution;  // swap chain size in pixels
    float4 Background;  // profile background colour, premultiplied
};

// ---- tunables --------------------------------------------------------------

#define GLOW_STRENGTH  1.15   // overall brightness of the halo
#define RIM_RADIUS     3.0    // tight halo radius, in DIPs (scaled by Scale)
#define BLOOM_RADIUS   11.0   // wide halo radius, in DIPs
#define RIM_WEIGHT     0.55
#define BLOOM_WEIGHT   0.75
#define SAT_LOW        0.20   // saturation below this: no glow
#define SAT_HIGH       0.55   // saturation above this: full glow

// ---------------------------------------------------------------------------

static const int   RIM_TAPS     = 16;
static const int   BLOOM_TAPS   = 32;
static const float GOLDEN_ANGLE = 2.39996323;

// How much light a pixel contributes to the glow, premultiplied.
float3 GlowSource(float4 c)
{
    // What the pixel adds over the background. With a background image the
    // swap chain is transparent outside text, so c.a weights the background.
    float3 lifted = max(c.rgb - Background.rgb * c.a, 0.0);

    float hi  = max(lifted.r, max(lifted.g, lifted.b));
    float lo  = min(lifted.r, min(lifted.g, lifted.b));
    float sat = hi > 0.001 ? (hi - lo) / hi : 0.0;

    return lifted * smoothstep(SAT_LOW, SAT_HIGH, sat);
}

float3 Halo(float2 uv, float radiusPx, const int taps)
{
    float2 texel  = 1.0 / Resolution;
    float  sigma  = radiusPx * 0.5;
    float3 sum    = 0.0;
    float  weight = 0.0;

    [unroll]
    for (int i = 0; i < taps; i++)
    {
        float  r = radiusPx * sqrt((i + 0.5) / taps);
        float  a = i * GOLDEN_ANGLE;
        float2 o = float2(cos(a), sin(a)) * r * texel;
        float  w = exp(-(r * r) / (2.0 * sigma * sigma));
        sum    += GlowSource(shaderTexture.Sample(samplerState, uv + o)) * w;
        weight += w;
    }
    return sum / weight;
}

float4 main(float4 pos : SV_POSITION, float2 tex : TEXCOORD) : SV_TARGET
{
    float4 color = shaderTexture.Sample(samplerState, tex);
    float  scale = max(Scale, 1.0);

    float3 glow = Halo(tex, RIM_RADIUS * scale, RIM_TAPS) * RIM_WEIGHT
                + Halo(tex, BLOOM_RADIUS * scale, BLOOM_TAPS) * BLOOM_WEIGHT;
    glow *= GLOW_STRENGTH;

    // Screen blend, so glow over a glyph brightens it without clipping to
    // white. Alpha rises with the glow, so the halo also shows over a
    // background image (the output stays valid premultiplied colour).
    float3 rgb   = color.rgb + glow * (1.0 - color.rgb);
    float  alpha = saturate(color.a + max(glow.r, max(glow.g, glow.b)));
    return float4(rgb, alpha);
}
