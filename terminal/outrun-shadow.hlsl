// Text shadow only, so text stays readable over bright background art, in the outrun theme's colours. See neon.hlsli.
// Generated from themes/outrun.json by tools/Build-Themes.ps1: edit that, not this file.
#define SHADOW_COLOR   float3(0.019608, 0.011765, 0.070588) // #050312
#define SHADOW_OPACITY 0.8
#include "neon.hlsli"

float4 main(float4 pos : SV_POSITION, float2 tex : TEXCOORD) : SV_TARGET
{
    return Neon(tex, false);
}
