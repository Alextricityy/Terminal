// Shared code for the kit's Windows Terminal pixel shaders.
//
//   <theme>-shadow.hlsl  text shadow only. Used whenever a background image is on.
//   <theme>-glow.hlsl    text shadow plus the neon glow. Used when glow is on.
//   <theme>-dim.hlsl     text shadow, dimmed. Used for panes without focus
//                        (a profile's unfocusedAppearance) when dim is on.
//
// tools/Build-Themes.ps1 generates those from themes/<theme>.json: each
// defines the theme's SHADOW_COLOR and SHADOW_OPACITY, then includes this
// file. Terminal loads one of them through a profile's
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
// Its colour and strength are the theme's "shadow", which
// tools/Test-Contrast.ps1 also reads to check every colour over the
// shadowed art.
//
// THE GLOW is neon light around coloured text. Only coloured text glows:
// plain text in the foreground colour stays crisp, because a halo around
// every character smears it. So each pixel's glow is weighted by
// saturation: neon pink, aqua or mint glow fully, while near-white and greys
// barely do. It has two layers, each a Gaussian halo sampled on a Vogel
// disk (a golden-angle spiral): a tight core that hugs the strokes and a
// wide, faint bloom around it. Its colour is pushed towards the pure hue, so
// it reads as coloured light rather than a pale wash, and light hues (yellow,
// mint) are toned down so they glow as brightly as magenta, not brighter.
// It is kept off glyphs and out of a thin gap around them (GLOW_GAP): a halo
// laid inside the holes of letters (the counters of a, e, o) or between
// strokes turns text to mush. Letters, icons and the dark text inside prompt
// segments stay as sharp as without the shader.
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

// From the theme (see the top of this file): the band's colour and darkness.
#if !defined(SHADOW_COLOR) || !defined(SHADOW_OPACITY)
#error Define SHADOW_COLOR and SHADOW_OPACITY before including neon.hlsli: compile a generated <theme>-*.hlsl, not this file.
#endif

#define SHADOW_REACH   float2(20.0, 9.0)  // how far the band reaches past text, in DIPs: across, up/down
#define SHADOW_EDGE    0.03   // below this share there is no band: cuts the sparse, ragged tail of the sampling
#define SHADOW_FILL    0.16   // weighted share of the area that is text at which the band is full

#define CORE_STRENGTH  2.1    // the tight halo that hugs the strokes, like the light right around a neon tube
#define CORE_RADIUS    2.5    // its reach, in DIPs (scaled by Scale)
#define BLOOM_STRENGTH 1.6    // the wide, soft bloom around it
#define BLOOM_RADIUS   10.0   // its reach, in DIPs
#define GLOW_GAP       0.9    // no glow within this distance of a glyph, in DIPs: keeps the holes in letters dark
#define GLOW_VIVID     0.7    // 0 to 1: how far the glow's colour is pushed towards its pure hue
#define GLOW_LUMA      0.38   // hues brighter than this (yellow, mint, cyan) glow only as bright as it, not like a highlighter
#define SAT_LOW        0.20   // saturation below this: no glow
#define SAT_HIGH       0.55   // saturation above this: full glow
#define FILL_LOW       0.45   // neighbourhood this full of colour: start fading the glow
#define FILL_HIGH      0.80   // this full (inside a filled block): no glow

#define DIM_LEVEL      0.6    // a pane without focus: every colour at this share of its brightness

// ---------------------------------------------------------------------------

static const int   SHADOW_TAPS  = 48;
static const int   CORE_TAPS    = 16;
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
    float2 reachUV = reachPx / Resolution;    // once, not per tap
    float  sum = 0.0, total = 0.0, w;
    [unroll]
    for (int i = 0; i < SHADOW_TAPS; i++)
    {
        float2 o = VogelTap(i, SHADOW_TAPS, w) * reachUV;
        sum   += shaderTexture.SampleLevel(samplerState, uv + o, 0).a * w;   // Level: called in a branch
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
    float2 radiusUV = radiusPx / Resolution;  // once, not per tap
    float4 sum = 0.0;
    float  total = 0.0, w;
    [unroll]
    for (int i = 0; i < taps; i++)
    {
        float2 o = VogelTap(i, taps, w) * radiusUV;
        sum   += GlowSource(shaderTexture.SampleLevel(samplerState, uv + o, 0)) * w;   // Level: called in a branch
        total += w;
    }
    return sum / total;
}

// The glow's colour pushed towards its pure hue, so a pastel glows as the
// colour it hints at instead of a greyish wash, with light hues toned down.
float3 Vivid(float3 c)
{
    float hi = max(c.r, max(c.g, c.b));
    float lo = min(c.r, min(c.g, c.b));
    float3 pure = (c - lo) * (hi / max(hi - lo, 0.0001));
    float3 v    = lerp(c, pure, GLOW_VIVID);

    // A light hue at full strength floods the gaps between letters, while a
    // dark one (magenta, red) barely shows. Judge the hue at full brightness
    // (v / hi) and scale the light ones down to GLOW_LUMA.
    float luma = dot(v / max(hi, 0.0001), float3(0.2126, 0.7152, 0.0722));
    return v * min(1.0, GLOW_LUMA / max(luma, 0.0001));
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
    float2 radiusUV = radiusPx / Resolution;
    float  ink = Ink(shaderTexture.Sample(samplerState, uv));
    [unroll]
    for (int i = 0; i < 8; i++)
    {
        float  a = i * 0.785398163;    // 45 degrees
        float2 o = float2(cos(a), sin(a)) * radiusUV;
        ink = max(ink, Ink(shaderTexture.Sample(samplerState, uv + o)));
    }
    return ink;
}

float4 Neon(float2 tex, const bool glowOn)
{
    float4 color = shaderTexture.Sample(samplerState, tex);
    float  scale = max(Scale, 1.0);

    // Shadow: a premultiplied dark band, with the text composited over it.
    // It goes *under* the pixel (scaled by 1 - color.a), so where the layer
    // is already opaque it can't show: on text, on coloured cells, and on
    // every pixel of a profile without a background image. Skipping it there
    // saves its 48 samples and changes the result by less than half an 8-bit
    // step (at most SHADOW_OPACITY * 0.001).
    [branch]
    if (color.a < 0.999)
    {
        float cover  = TextCoverage(tex, SHADOW_REACH * scale);
        float shadow = SHADOW_OPACITY * smoothstep(SHADOW_EDGE, SHADOW_FILL, cover);
        color.rgb += SHADOW_COLOR * shadow * (1.0 - color.a);
        color.a   += shadow * (1.0 - color.a);
    }

    if (!glowOn)
        return color;

    // Only around glyphs, never on them or within GLOW_GAP of them: a halo
    // laid over a letter, or inside its counters (the holes in A, D, e),
    // blurs it. There the two halos' 48 samples are skipped: what's left out
    // is at most (CORE_STRENGTH + BLOOM_STRENGTH) * 0.0005, under half an
    // 8-bit step.
    float  outside = 1.0 - NearInk(tex, GLOW_GAP * scale);
    float3 glow    = 0.0;
    [branch]
    if (outside >= 0.0005)
    {
        float4 core  = Halo(tex, CORE_RADIUS * scale, CORE_TAPS);
        float4 bloom = Halo(tex, BLOOM_RADIUS * scale, BLOOM_TAPS);
        glow = Vivid(core.rgb * CORE_STRENGTH + bloom.rgb * BLOOM_STRENGTH) * outside;

        // Inside a filled coloured block (a prompt segment, a selection) nearly
        // the whole neighbourhood glows; fade the glow out there.
        glow *= 1.0 - smoothstep(FILL_LOW, FILL_HIGH, core.a);
    }

    // Screen blend. Alpha rises with the glow, so the halo also shows over a
    // background image (the output stays valid premultiplied colour).
    float3 rgb   = color.rgb + glow * (1.0 - color.rgb);
    float  alpha = saturate(color.a + max(glow.r, max(glow.g, glow.b)));
    return float4(rgb, alpha);
}

// A pane without focus: the colours darkened, coverage unchanged. The colour
// is premultiplied, so scaling rgb alone keeps it valid, and text over a
// background image dims while the image (drawn underneath) doesn't: the
// profile's unfocusedAppearance lowers the image's opacity for that.
float4 Dim(float4 color)
{
    return float4(color.rgb * DIM_LEVEL, color.a);
}
