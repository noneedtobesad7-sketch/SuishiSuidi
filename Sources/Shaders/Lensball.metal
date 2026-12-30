#include <metal_stdlib>
using namespace metal;

struct LensballVertexOut {
    float4 position [[position]];
    float2 uv;
};

struct LensballUniforms {
    float4x4 rotation;
    float2 lightDir;
    float sunIntensity;
    float hasFrame;
    float4 lightColor;
};

vertex LensballVertexOut lensball_vertex(uint vid [[vertex_id]]) {
    const float2 positions[4] = {
        float2(-1.0, -1.0),
        float2( 1.0, -1.0),
        float2(-1.0,  1.0),
        float2( 1.0,  1.0)
    };
    const float2 uvs[4] = {
        float2(0.0, 1.0),
        float2(1.0, 1.0),
        float2(0.0, 0.0),
        float2(1.0, 0.0)
    };
    LensballVertexOut out;
    out.position = float4(positions[vid], 0.0, 1.0);
    out.uv = uvs[vid];
    return out;
}

fragment float4 lensball_fragment(
    LensballVertexOut in [[stage_in]],
    texture2d<float> camera [[texture(0)]],
    constant LensballUniforms &u [[buffer(0)]]
) {
    constexpr sampler cameraSampler(coord::normalized, filter::linear, address::clamp_to_edge);

    float2 p = float2(in.uv.x * 2.0 - 1.0, 1.0 - in.uv.y * 2.0);
    float radius2 = dot(p, p);
    if (radius2 > 1.0) {
        return float4(0.0);
    }

    float z = sqrt(max(0.0, 1.0 - radius2));
    float3 normal = normalize(float3(p, z));
    float3 viewDir = float3(0.0, 0.0, 1.0);
    float3 refracted = refract(-viewDir, normal, 1.0 / 1.5);
    float3x3 rot = float3x3(u.rotation[0].xyz, u.rotation[1].xyz, u.rotation[2].xyz);
    float3 sampleDir = rot * refracted;

    float2 uv = sampleDir.xy * 0.42 + 0.5;
    float2 centered = uv - 0.5;
    uv = 0.5 + centered * (1.0 + 1.05 * radius2);
    uv = clamp(float2(1.0 - uv.x, 1.0 - uv.y), 0.001, 0.999);

    float3 scene;
    float bodyAlpha;
    if (u.hasFrame > 0.5) {
        scene = camera.sample(cameraSampler, uv).rgb;
        bodyAlpha = 1.0;
    } else {
        float shade = 0.10 + 0.16 * z;
        scene = float3(shade * 0.72, shade * 0.82, shade);
        bodyAlpha = 0.42 + 0.28 * (1.0 - z);
    }

    float fresnel = pow(1.0 - saturate(normal.z), 2.6);
    float rim = smoothstep(0.62, 0.96, fresnel);
    float darkRim = smoothstep(0.38, 0.70, fresnel) * (1.0 - rim);
    float3 rimColor = mix(scene * 0.28, float3(0.96), rim);
    float3 lit = mix(scene, rimColor, rim);
    lit *= 1.0 - 0.45 * darkRim;

    float2 sun = u.lightDir;
    float sunLen = length(sun);
    sun = sunLen > 0.0001 ? sun / sunLen : float2(0.35, 0.75);
    float spec = pow(saturate(dot(normal.xy, sun)), 64.0) * (0.45 + 0.55 * u.sunIntensity);
    lit += u.lightColor.rgb * spec;

    float3 opposite = rot * float3(-sun.x, -sun.y, -0.35);
    float2 causticCenter = opposite.xy * 0.34;
    float caustic = exp(-dot(p - causticCenter, p - causticCenter) * 42.0);
    lit += u.lightColor.rgb * caustic * (0.35 + 0.65 * u.sunIntensity) * z;

    float edge = smoothstep(1.0, 0.965, radius2);
    float alpha = bodyAlpha * edge;
    return float4(lit, alpha);
}
