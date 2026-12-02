// Shared code for the kit's Windows Terminal pixel shaders.
//
//   shadow.hlsl  text shadow only. Used whenever a background image is on.
//   glow.hlsl    text shadow plus the neon glow. Used when glow is on.
//
// Terminal loads one of them through a profile's
// "experimental.pixelShaderPath", which Set-TerminalTheme sets. The shader
// runs over every rendered frame of the text layer. It does not read Time,
// so Terminal only redraws when the content changes: there is no idle GPU
// cost. The background image is not part of that layer. Terminal draws it
// underneath, and the text layer is transparent (alpha 0) wherever there is
// no text, so the shader can cover parts of the image by raising alpha.
//
// THE SHADOW lets the background art be bright. Behind each line of text the
// shader lays a soft dark band, so every text colour stays readable even
// over the sun, while the art shows at full strength everywhere else. The
// band's sampling area is wider than it is tall, so it follows lines of
// text and bridges the gaps between words instead of outlining each letter.
// tools/Test-Contrast.ps1 reads SHADOW_OPACITY and SHADOW_COLOR from this
// file and checks every colour over the shadowed art.
//
// THE GLOW is like the Vaporwave '95 VS Code glow: only coloured text glows.
// Plain text in the foreground colour stays crisp, because a halo around
// every character smears it. So each pixel's glow is weighted by
// saturation: neon pink, aqua or mint glow fully, while near-white and greys
// barely do. The halo is two Gaussian-weighted Vogel disks (golden-angle
// spirals): a tight one for the bright rim and a wide one for the soft
// bloom, the same layering as the VS Code text-shadows (2px, 6px, 12px).
// The halo is only added around glyphs, never on them, so letters, icons and
// the dark text inside prompt segments stay as sharp as without the shader.
//
// Must compile as ps_4_0, so loops have constant bounds and are unrolled.
// tests/Repo.Tests.ps1 checks both shaders with tools/Test-Shader.ps1.

Texture2D shaderTexture;
SamplerState samplerState;

cbuffer PixelShaderSettings {
    float  Time;        // seconds since the shader loaded (unused)
    float  Scale;       // DPI scale: 1.0 at 96 DPI
    float2 Resolution;  // swap chain size in pixels
    float4 Background;  // profile background colour, premultiplied (all 0 with a background image)
};

// ---- tunables --------------------------------------------------------------

#define SHADOW_OPACITY 0.75                        // darkness of the band behind text
#define SHADOW_COLOR   float3(0.035, 0.020, 0.070) // near-black violet
#define SHADOW_REACH   float2(20.0, 9.0)  // how far the band reaches past text, in DIPs: across, up/down
#define SHADOW_FILL    0.14   // weighted share of the area that is text at which the band is full

#define GLOW_STRENGTH  1.15   // overall brightness of the halo
#define RIM_RADIUS     3.0    // tight halo radius, in DIPs
#define BLOOM_RADIUS   11.0   // wide halo radius, in DIPs
#define RIM_WEIGHT     0.35
#define GLOW_GAP       1.5    // no glow this close to a glyph, in DIPs: keeps edges and counters clean
#define BLOOM_WEIGHT   0.75
#define SAT_LOW        0.20   // saturation below this: no glow
#define SAT_HIGH       0.55   // saturation above this: full glow
#define FILL_LOW       0.45   // neighbourhood this full of colour: start fading the glow
#define FILL_HIGH      0.80   // this full (inside a filled block): no glow

// ---------------------------------------------------------------------------

static const int   SHADOW_TAPS  = 48;
static const int   RIM_TAPS     = 16;
static const int   BLOOM_TAPS   = 32;
static const float GOLDEN_ANGLE = 2.39996323;

// Tap i of n on a Vogel disk (golden-angle spiral) of radius 1, and its
// Gaussian weight. Stretch the offset to get an ellipse.
float2 VogelTap(int i, const int n, out float weight)
{
    float r = sqrt((i + 0.5) / n);
    float a = i * GOLDEN_ANGLE;
    weight = exp(-2.0 * r * r);    // sigma = half the radius
    return float2(cos(a), sin(a)) * r;
}

// How much of the elliptical area around uv is text (or any cell with a
// colour of its own, like a prompt segment), Gaussian-weighted so the band
// fades out smoothly instead of showing the sampling pattern: 0 to 1.
float TextCoverage(float2 uv, float2 reachPx)
{
    float sum = 0.0, total = 0.0, w;
    [unroll]
    for (int i = 0; i < SHADOW_TAPS; i++)
    {
        float2 o = VogelTap(i, SHADOW_TAPS, w) * reachPx / Resolution;
        sum   += shaderTexture.Sample(samplerState, uv + o).a * w;
        total += w;
    }
    return sum / total;
}

// How much light a pixel contributes to the glow (rgb, premultiplied), and
// whether it is a glowing colour at all (a: 0 or 1, softened).
float4 GlowSource(float4 c)
{
    // What the pixel adds over the background. With a background image the
    // text layer is transparent outside text, so c.a weights the background.
    float3 lifted = max(c.rgb - Background.rgb * c.a, 0.0);

    float hi  = max(lifted.r, max(lifted.g, lifted.b));
    float lo  = min(lifted.r, min(lifted.g, lifted.b));
    float sat = hi > 0.001 ? (hi - lo) / hi : 0.0;
    float w   = smoothstep(SAT_LOW, SAT_HIGH, sat);

    return float4(lifted * w, w * smoothstep(0.08, 0.25, hi));
}

// Gaussian-weighted average of GlowSource around uv. In the result, a is
// the share of the neighbourhood that glows.
float4 Halo(float2 uv, float radiusPx, const int taps)
{
    float4 sum = 0.0;
    float  total = 0.0, w;
    [unroll]
    for (int i = 0; i < taps; i++)
    {
        float2 o = VogelTap(i, taps, w) * radiusPx / Resolution;
        sum   += GlowSource(shaderTexture.Sample(samplerState, uv + o)) * w;
        total += w;
    }
    return sum / total;
}

// How much of this pixel is a glyph or a coloured cell, 0 to 1. With a
// background image that is simply the text layer's alpha. Without one the
// layer is opaque everywhere, so use the distance from the background colour.
float Ink(float4 c)
{
    if (Background.a < 0.01)
        return c.a;
    float3 d = abs(c.rgb - Background.rgb);
    return saturate(max(d.r, max(d.g, d.b)) * 6.0);
}

// The most ink within radiusPx of uv: the pixel itself and a ring of 8 around it.
float NearInk(float2 uv, float radiusPx)
{
    float ink = Ink(shaderTexture.Sample(samplerState, uv));
    [unroll]
    for (int i = 0; i < 8; i++)
    {
        float  a = i * 0.785398163;    // 45 degrees
        float2 o = float2(cos(a), sin(a)) * radiusPx / Resolution;
        ink = max(ink, Ink(shaderTexture.Sample(samplerState, uv + o)));
    }
    return ink;
}

float4 Neon(float2 tex, const bool glowOn)
{
    float4 color = shaderTexture.Sample(samplerState, tex);
    float  scale = max(Scale, 1.0);

    // Shadow: a premultiplied dark band, with the text composited over it.
    float  cover  = TextCoverage(tex, SHADOW_REACH * scale);
    float  shadow = SHADOW_OPACITY * smoothstep(0.0, SHADOW_FILL, cover);
    color.rgb += SHADOW_COLOR * shadow * (1.0 - color.a);
    color.a   += shadow * (1.0 - color.a);

    if (!glowOn)
        return color;

    float4 rim   = Halo(tex, RIM_RADIUS * scale, RIM_TAPS);
    float4 bloom = Halo(tex, BLOOM_RADIUS * scale, BLOOM_TAPS);
    float3 glow  = (rim.rgb * RIM_WEIGHT + bloom.rgb * BLOOM_WEIGHT) * GLOW_STRENGTH;

    // Inside a filled coloured block (a prompt segment, a selection) nearly
    // the whole neighbourhood glows; fade the glow out there.
    glow *= 1.0 - smoothstep(FILL_LOW, FILL_HIGH, rim.a);

    // Only around glyphs, never on them or right next to them. At 10-pixel
    // glyphs, a halo on a stroke's edge pixels or inside a letter's counters
    // (the holes in A, D, e) blurs the letter. So the glow starts a little
    // way out, leaving a thin dark gap that keeps every edge's contrast.
    glow *= 1.0 - NearInk(tex, GLOW_GAP * scale);

    // Screen blend. Alpha rises with the glow, so the halo also shows over a
    // background image (the output stays valid premultiplied colour).
    float3 rgb   = color.rgb + glow * (1.0 - color.rgb);
    float  alpha = saturate(color.a + max(glow.r, max(glow.g, glow.b)));
    return float4(rgb, alpha);
}
