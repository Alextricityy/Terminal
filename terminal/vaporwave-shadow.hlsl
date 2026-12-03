// Text shadow only, so text stays readable over bright background art, in the vaporwave theme's colours. See neon.hlsli.
// Generated from themes/vaporwave.json by tools/Build-Themes.ps1: edit that, not this file.
#define SHADOW_COLOR   float3(0.035294, 0.019608, 0.070588) // #090512
#define SHADOW_OPACITY 0.75
#include "neon.hlsli"

float4 main(float4 pos : SV_POSITION, float2 tex : TEXCOORD) : SV_TARGET
{
    return Neon(tex, false);
}
