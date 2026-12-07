// Text shadow only, so text stays readable over bright background art, in the vaporwave theme's colours. See neon.hlsli.
// Generated from themes/vaporwave.json by tools/Build-Themes.ps1: edit that, not this file.
#define SHADOW_COLOR   float3(0.015686, 0.015686, 0.058824) // #04040F
#define SHADOW_OPACITY 0.85
#include "neon.hlsli"

float4 main(float4 pos : SV_POSITION, float2 tex : TEXCOORD) : SV_TARGET
{
    return Neon(tex, false);
}
