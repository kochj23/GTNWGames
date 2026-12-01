//
//  PostFX.metal
//  GTNW Chess — the full-screen post-process pass used by PostFX (SCNTechnique "gtnw_post"):
//  shockwave refraction ring, heat shimmer around fires, and the arcade's CRT scanlines.
//

#include <metal_stdlib>
using namespace metal;
#include <SceneKit/scn_metal>

struct gtnw_vin { float4 position [[attribute(SCNVertexSemanticPosition)]]; };
struct gtnw_vout { float4 position [[position]]; float2 uv; };

vertex gtnw_vout gtnw_post_vertex(gtnw_vin in [[stage_in]]) {
    gtnw_vout o;
    o.position = in.position;
    o.uv = float2((in.position.x + 1.0) * 0.5, 1.0 - (in.position.y + 1.0) * 0.5);
    return o;
}

/// shock: xy centre (uv, y up), z radius, w strength. heat: xy centre, z radius, w strength. look: x time, y scanlines.
fragment half4 gtnw_post_fragment(gtnw_vout vert [[stage_in]],
                                  texture2d<float, access::sample> colorSampler [[texture(0)]],
                                  constant float4& shock [[buffer(0)]],
                                  constant float4& heat [[buffer(1)]],
                                  constant float4& look [[buffer(2)]]) {
    constexpr sampler s(coord::normalized, address::clamp_to_edge, filter::linear);
    float2 uv = vert.uv;
    float2 aspect = float2(colorSampler.get_width() / max(1.0, float(colorSampler.get_height())), 1.0);
    float2 ycorr = float2(uv.x, 1.0 - uv.y);   // y up, to match the CPU-side projection

    // Shockwave: a refracting ring.
    if (shock.w > 0.0) {
        float2 d = (ycorr - shock.xy) * aspect;
        float r = length(d);
        float band = 1.0 - smoothstep(0.0, 0.06, abs(r - shock.z));
        if (r > 0.0001) {
            float2 dir = d / r / aspect;
            uv -= float2(dir.x, -dir.y) * band * shock.w;
        }
    }
    // Heat shimmer: a wobble that fades with distance from the fire and rises.
    if (heat.w > 0.0) {
        float2 d = (ycorr - heat.xy) * aspect;
        float fall = 1.0 - smoothstep(0.0, heat.z, length(d));
        float t = look.x;
        uv.x += sin(uv.y * 160.0 + t * 9.0) * heat.w * fall;
        uv.y += cos(uv.x * 140.0 + t * 7.0) * heat.w * 0.6 * fall;
    }
    float4 c = colorSampler.sample(s, uv);
    if (shock.w > 0.0) {
        float2 d = (ycorr - shock.xy) * aspect;
        float band = 1.0 - smoothstep(0.0, 0.03, abs(length(d) - shock.z));
        c.rgb += float3(1.0, 0.7, 0.4) * band * shock.w * 4.0;
    }
    if (look.y > 0.0) {
        float line = 0.93 + 0.07 * sin(vert.position.y * 3.14159 * 0.5);
        c.rgb *= line;
    }
    return half4(c);
}
