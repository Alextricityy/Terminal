// Text shadow only, so text stays readable over bright background art. See neon.hlsli.
#include "neon.hlsli"

float4 main(float4 pos : SV_POSITION, float2 tex : TEXCOORD) : SV_TARGET
{
    return Neon(tex, false);
}
