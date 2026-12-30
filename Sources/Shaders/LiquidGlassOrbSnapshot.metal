#include <metal_stdlib>
using namespace metal;

struct SnapshotUniforms {
    float2 size;
    float2 orbCenter;
    float orbRadius;
    float4 rotation;
    float2 lightDir;
    float time;
    float sunIntensity;
    float warmth;
    float rippleAge;
    float4 lightColor;
};

static inline float3 rotateByQuat(float3 v, float4 q) {
    float qLen = length(q);
    q = qLen > 0.0001 ? q / qLen : float4(0.0, 0.0, 0.0, 1.0);
    float3 t = 2.0 * cross(q.xyz, v);
    return v + q.w * t + cross(q.xyz, t);
}

static inline float3 bandTint(float warmth, float3 lightColor, float lane) {
    float3 warm = float3(1.00, 0.74, 0.46);
    float3 noon = float3(1.00, 0.98, 0.94);
    float3 night = float3(0.62, 0.78, 1.00);
    float3 base = mix(night, noon, smoothstep(-0.20, 0.05, warmth));
    base = mix(base, warm, smoothstep(0.35, 0.90, warmth));
    float3 cool = mix(float3(0.55, 0.82, 1.00), float3(0.78, 0.70, 1.00), lane);
    return mix(cool, base, 0.72) * mix(float3(1.0), lightColor, 0.28);
}

static inline float3 luminousBands(float3 direction, float time, float warmth, float3 lightColor) {
    float3 color = float3(0.0);
    for (int i = 0; i < 3; i++) {
        float fi = float(i);
        float wave = sin(direction.x * (2.1 + fi * 0.35) + direction.z * 1.4 + time * (0.55 + fi * 0.08) + fi);
        float path = -0.18 + fi * 0.18 + 0.10 * wave;
        float dy = direction.y - path;
        float band = exp(-dy * dy * (38.0 - fi * 4.0));
        color += bandTint(warmth, lightColor, fi / 2.0) * band;
    }
    return color;
}

struct SnapVertexOut {
    float4 position [[position]];
    float2 uv;
};

vertex SnapVertexOut snap_vertex(uint vid [[vertex_id]]) {
    const float2 positions[4] = {
        float2(-1.0, -1.0), float2(1.0, -1.0), float2(-1.0, 1.0), float2(1.0, 1.0)
    };
    const float2 uvs[4] = {
        float2(0.0, 1.0), float2(1.0, 1.0), float2(0.0, 0.0), float2(1.0, 0.0)
    };
    SnapVertexOut out;
    out.position = float4(positions[vid], 0.0, 1.0);
    out.uv = uvs[vid];
    return out;
}

fragment float4 snap_fragment(
    SnapVertexOut in [[stage_in]],
    texture2d<float> background [[texture(0)]],
    constant SnapshotUniforms &u [[buffer(0)]]
) {
    constexpr sampler textureSampler(coord::pixel, filter::linear, address::clamp_to_edge);
    float2 position = in.uv * u.size;
    float4 base = background.sample(textureSampler, position);
    float2 delta = position - u.orbCenter;
    float radius = length(delta) / max(u.orbRadius, 1.0);
    if (radius > 1.04) {
        return base;
    }

    float ripple = 0.0;
    if (u.rippleAge >= 0.0 && u.rippleAge < 0.55) {
        float prog = u.rippleAge / 0.55;
        float waveR = 0.10 + 1.05 * prog;
        ripple = exp(-pow(radius - waveR, 2.0) * 42.0) * exp(-prog * 2.2);
    }

    float edge = smoothstep(1.04, 0.96, radius);
    float rr = min(radius, 0.999);
    float z = sqrt(max(0.0, 1.0 - rr * rr));
    float2 uv = delta / max(u.orbRadius, 1.0);
    float3 normal = float3(uv.x, uv.y, z);

    float2 sun = u.lightDir;
    float sunLen = length(sun);
    sun = sunLen > 0.0001 ? sun / sunLen : float2(0.25, -0.85);
    float3 sunDir = normalize(float3(sun.x, sun.y, 0.62));

    float magnify = 0.78 + 0.10 * z;
    float2 samplePos = u.orbCenter + uv * u.orbRadius * magnify + uv * u.orbRadius * 0.04;
    samplePos += normal.xy * ripple * u.orbRadius * 0.08;
    float3 scene = background.sample(textureSampler, samplePos).rgb;
    float3 color = scene * 1.10 + float3(0.035);

    float3 rolled = rotateByQuat(normal, u.rotation);
    color += luminousBands(rolled, u.time, u.warmth, u.lightColor.rgb) * 0.28 * edge;

    float facing = saturate(dot(normal, sunDir));
    color += u.lightColor.rgb * facing * 0.10 * u.sunIntensity * edge;
    float spec = pow(saturate(dot(normal, sunDir)), 72.0) * (0.65 + 0.35 * u.sunIntensity);
    color += u.lightColor.rgb * spec * edge;

    float rim = smoothstep(0.78, 0.94, radius) * (1.0 - smoothstep(0.97, 1.04, radius));
    float3 rimTint = mix(float3(0.92), u.lightColor.rgb, 0.35 + 0.45 * facing);
    color += rimTint * rim * (0.28 + 0.42 * facing);
    color += u.lightColor.rgb * ripple * 0.25;
    color = min(clamp(color, float3(0.0), float3(1.35)), float3(1.0));
    return float4(mix(base.rgb, color, edge), 1.0);
}
