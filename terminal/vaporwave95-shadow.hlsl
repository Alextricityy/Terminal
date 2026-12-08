// Text shadow only, so text stays readable over bright background art, in the vaporwave95 theme's colours. See neon.hlsli.
// Generated from themes/vaporwave95.json by tools/Build-Themes.ps1: edit that, not this file.
#define SHADOW_COLOR   float3(0.054902, 0.039216, 0.094118) // #0E0A18
#define SHADOW_OPACITY 0.85
#include "neon.hlsli"

float4 main(float4 pos : SV_POSITION, float2 tex : TEXCOORD) : SV_TARGET
{
    return Neon(tex, false);
}
