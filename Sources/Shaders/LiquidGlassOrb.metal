//
// LiquidGlassOrb.metal
//
// Siri-style liquid-glass shutter orb.
// Adapted from:
// - LiquidGlassOrbShader.metal by 1binary0100
//   https://gist.github.com/1binary0100/5ad413d0bf216973d1a998cc04a89eac
//   coherent swell, asymmetric glass rim, sphere wobble, tap ripple
// - CosmicOrb.metal by ismnoiet (MIT)
//   https://github.com/ismnoiet/cosmic-orb-ios
//   sphere direction lookup, back-face sample, per-channel edge refraction
// - AuroraGlow.metal by tornikegomareli (MIT)
//   https://github.com/tornikegomareli/Aurora
//   anchored metaballs and noise-warped field
//

#include <metal_stdlib>
using namespace metal;

struct OrbUniforms {
    float4 rotation;
    float2 size;
    float2 lightDir;
    float time;
    float sunIntensity;
    float warmth;
    float rippleAge;
    float4 lightColor;
};

static inline float hash31(float3 p) {
    p = fract(p * 0.1031);
    p += dot(p, p.yzx + 33.33);
    return fract((p.x + p.y) * p.z);
}

static inline float noise3(float3 p) {
    float3 i = floor(p);
    float3 f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    float n000 = hash31(i);
    float n100 = hash31(i + float3(1, 0, 0));
    float n010 = hash31(i + float3(0, 1, 0));
    float n110 = hash31(i + float3(1, 1, 0));
    float n001 = hash31(i + float3(0, 0, 1));
    float n101 = hash31(i + float3(1, 0, 1));
    float n011 = hash31(i + float3(0, 1, 1));
    float n111 = hash31(i + float3(1, 1, 1));
    float nx00 = mix(n000, n100, f.x);
    float nx10 = mix(n010, n110, f.x);
    float nx01 = mix(n001, n101, f.x);
    float nx11 = mix(n011, n111, f.x);
    return mix(mix(nx00, nx10, f.y), mix(nx01, nx11, f.y), f.z);
}

static inline float3 rotateByQuat(float3 v, float4 q) {
    float3 t = 2.0 * cross(q.xyz, v);
    return v + q.w * t + cross(q.xyz, t);
}

static inline float3 sunPalette(float warmth, float4 lightColor, float coolMix) {
    float3 warm = float3(1.00, 0.62, 0.28);
    float3 noon = float3(0.96, 0.97, 1.00);
    float3 night = float3(0.38, 0.58, 1.00);
    float3 base = mix(night, noon, smoothstep(-0.20, 0.05, warmth));
    base = mix(base, warm, smoothstep(0.35, 0.90, warmth));
    float3 cool = mix(float3(0.25, 0.72, 1.00), float3(0.55, 0.42, 1.00), coolMix);
    return mix(cool, base, 0.62) * mix(float3(1.0), lightColor.rgb, 0.35);
}

// Interior light bands looked up by a 3D direction on the sphere.
static inline float3 sampleInterior(float3 direction, float time, float warmth, float4 lightColor) {
    float longitude = atan2(direction.z, direction.x);
    float latitude = direction.y;
    float swell = sin(longitude * 1.35 + time * 0.85) + 0.18 * sin(longitude * 2.6 - time * 0.4);
    float warp = (noise3(direction * 2.4 + float3(0.0, time * 0.15, 0.0)) - 0.5) * 0.22;
    float3 color = float3(0.0);
    float density = 0.0;

    for (int i = 0; i < 5; i++) {
        float fi = float(i);
        float baseline = -0.28 + fi * 0.14;
        float path = baseline + 0.16 * swell + warp;
        float dy = latitude - path;
        float width = 0.055 + 0.02 * fi;
        float band = exp(-dy * dy / (width * width));
        float body = smoothstep(0.16, -0.02, dy) * exp(-max(-dy, 0.0) * 4.5);
        float intensity = band * 0.85 + body * 0.45;
        float3 tint = sunPalette(warmth, lightColor, fi / 4.0);
        if (i == 2) {
            tint = mix(tint, float3(1.0), 0.45);
        }
        color += tint * intensity;
        density += intensity;
    }

    // Anchored metaballs, slowly drifting in direction space.
    for (int i = 0; i < 6; i++) {
        float fi = float(i);
        float3 anchor = normalize(float3(
            sin(time * (0.31 + fi * 0.04) + fi * 1.7),
            cos(time * (0.23 + fi * 0.03) + fi * 0.9) * 0.7,
            cos(time * (0.27 + fi * 0.05) + fi * 1.1)
        ));
        float d = length(direction - anchor);
        float fall = saturate(1.0 - d / 0.85);
        float blob = fall * fall * (3.0 - 2.0 * fall);
        color = mix(color, sunPalette(warmth, lightColor, fract(fi * 0.37)), blob * 0.28);
        density += blob * 0.2;
    }

    float hot = smoothstep(1.1, 2.4, density);
    color += float3(1.0, 0.96, 0.90) * hot * 0.18;
    return color / (1.0 + color * 0.35);
}

static inline float3 shadeOrb(float2 point, OrbUniforms u, float radiusLimit) {
    float radius = length(point);
    float clamped = min(radius, 0.999);
    float depth = sqrt(max(0.0, 1.0 - clamped * clamped));
    float3 normal = float3(point.x, point.y, depth);

    float3 refracted = refract(float3(0.0, 0.0, -1.0), normal, 0.75);
    float backDistance = -2.0 * dot(normal, refracted);
    float3 backDirection = normalize(normal + refracted * backDistance);

    float4 q = u.rotation;
    float qLen = length(q);
    q = qLen > 0.0001 ? q / qLen : float4(0.0, 0.0, 0.0, 1.0);

    float3 frontDir = rotateByQuat(normal, q);
    float3 backDir = rotateByQuat(backDirection, q);
    float3 front = sampleInterior(frontDir, u.time, u.warmth, u.lightColor);
    float3 back = sampleInterior(backDir, u.time * 0.85 + 1.7, u.warmth, u.lightColor);

    float rim = pow(1.0 - depth, 2.3);
    float3 glass = mix(float3(0.04, 0.05, 0.07), float3(0.10, 0.12, 0.16), rim);
    float3 color = mix(glass, back, 0.22);
    color = mix(color, front, 0.78);

    float2 sun = u.lightDir;
    float sunLen = length(sun);
    sun = sunLen > 0.0001 ? sun / sunLen : float2(0.35, 0.75);
    float3 sunDir = normalize(float3(sun.x, sun.y, 0.72));

    // Brightest interior side faces the sun; this lighting stays in view space.
    float sunFacing = saturate(dot(normal, sunDir));
    color *= 0.55 + 0.70 * sunFacing * (0.45 + 0.55 * u.sunIntensity);
    color += u.lightColor.rgb * sunFacing * 0.10 * u.sunIntensity;

    // Sharp specular stays fixed to the sun.
    float spec = pow(saturate(dot(normal, sunDir)), 90.0) * (0.55 + 0.45 * u.sunIntensity);
    color += u.lightColor.rgb * spec * 1.35;

    // Asymmetric rim: wider chromatic edge on the sides, thinner at the caps.
    float sideArc = smoothstep(0.28, 0.92, fabs(point.x) / max(radius, 1e-4));
    float rimWidth = mix(0.018, 0.055, sideArc);
    float rimLine = exp(-pow((radius - 0.96) / rimWidth, 2.0));
    float3 rimTint = mix(float3(0.75), u.lightColor.rgb, 0.35 + 0.4 * sunFacing);
    color += rimTint * rimLine * (0.35 + 0.55 * sideArc);

    if (radius > radiusLimit) {
        return float3(0.0);
    }
    return color;
}

static inline half4 renderOrb(float2 position, OrbUniforms u) {
    float2 size = max(u.size, float2(1.0));
    float surfaceR = min(size.x, size.y) * 0.5;
    float breath = 0.018 * sin(u.time * 0.72);
    float orbR = surfaceR * 0.92 * (1.0 + breath);
    float2 uv = (position - size * 0.5) / orbR;
    // SwiftUI y grows downward; sphere math uses y up.
    uv.y = -uv.y;

    float rippleRing = 0.0;
    float2 rippleDir = float2(0.0);
    if (u.rippleAge >= 0.0 && u.rippleAge < 0.55) {
        float prog = u.rippleAge / 0.55;
        float waveR = 0.08 + 1.15 * prog;
        float2 rv = uv;
        float rd = length(rv);
        rippleRing = exp(-pow(rd - waveR, 2.0) * 46.0) * exp(-prog * 2.4);
        rippleDir = rv / max(rd, 0.001);
    }

    float stretch = 1.0 + 0.018 * sin(u.time * 0.78);
    float2 shape = float2(uv.x / stretch, uv.y * stretch);
    float angle = atan2(shape.y, shape.x);
    float wobble = 0.012 * (
        sin(u.time * 0.72 + angle * 3.0) * 0.55 +
        sin(u.time * 0.46 - angle * 2.0 + 1.3) * 0.33
    );
    float radius = length(shape) + wobble - rippleRing * 0.05;
    shape += rippleDir * rippleRing * 0.08;

    if (radius > 1.08) {
        return half4(0.0h);
    }

    float edge = exp(2.0 * 1.7724539 * (radius - 0.88) / 0.16);
    float edgeFalloff = 0.5 + 0.5 * (edge - 1.0) / (edge + 1.0);
    float3 result;
    if (edgeFalloff > 0.01) {
        float displacement = 0.045 * edgeFalloff;
        result = float3(
            shadeOrb(shape * (1.0 - displacement * 1.35), u, 1.08).r,
            shadeOrb(shape * (1.0 - displacement * 1.15), u, 1.08).g,
            shadeOrb(shape * (1.0 - displacement * 1.00), u, 1.08).b
        );
    } else {
        result = shadeOrb(shape, u, 1.08);
    }

    result += float3(0.55, 0.78, 1.0) * rippleRing * 0.35;
    float alpha = clamp((1.08 - radius) * 8.0, 0.0, 1.0);
    // Keep the body glassy rather than a solid disc.
    alpha *= 0.90;
    result = clamp(result, float3(0.0), float3(1.0));
    return half4(half3(result) * half(alpha), half(alpha));
}

[[ stitchable ]] half4 liquidGlassOrb(
    float2 position,
    half4 currentColor,
    float2 size,
    float4 rotation,
    float2 lightDir,
    float time,
    float sunIntensity,
    float warmth,
    float rippleAge,
    float3 lightColor
) {
    OrbUniforms u;
    u.rotation = rotation;
    u.size = size;
    u.lightDir = lightDir;
    u.time = time;
    u.sunIntensity = sunIntensity;
    u.warmth = warmth;
    u.rippleAge = rippleAge;
    u.lightColor = float4(lightColor, 1.0);
    return renderOrb(position, u);
}

struct OrbVertexOut {
    float4 position [[position]];
    float2 uv;
};

vertex OrbVertexOut orb_vertex(uint vid [[vertex_id]]) {
    const float2 positions[4] = {
        float2(-1.0, -1.0), float2(1.0, -1.0), float2(-1.0, 1.0), float2(1.0, 1.0)
    };
    const float2 uvs[4] = {
        float2(0.0, 1.0), float2(1.0, 1.0), float2(0.0, 0.0), float2(1.0, 0.0)
    };
    OrbVertexOut out;
    out.position = float4(positions[vid], 0.0, 1.0);
    out.uv = uvs[vid];
    return out;
}

fragment float4 orb_fragment(OrbVertexOut in [[stage_in]], constant OrbUniforms &u [[buffer(0)]]) {
    OrbUniforms local = u;
    half4 shaded = renderOrb(in.uv * local.size, local);
    return float4(shaded);
}
