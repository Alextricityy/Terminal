// Text shadow only, so text stays readable over bright background art, in the cyberpunk theme's colours. See neon.hlsli.
// Generated from themes/cyberpunk.json by tools/Build-Themes.ps1: edit that, not this file.
#define SHADOW_COLOR   float3(0.011765, 0.023529, 0.039216) // #03060A
#define SHADOW_OPACITY 0.85
#include "neon.hlsli"

float4 main(float4 pos : SV_POSITION, float2 tex : TEXCOORD) : SV_TARGET
{
    return Neon(tex, false);
}
