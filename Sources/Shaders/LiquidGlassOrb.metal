//
// LiquidGlassOrb.metal
//
// See-through liquid-glass shutter. The camera preview is sampled through
// the sphere, then lightly brightened. Soft light bands stay luminous.
// Specular and rim stay in screen space and do not rotate with the drag.
//
// Adapted from:
// - LiquidGlassOrbShader.metal by 1binary0100
//   https://gist.github.com/1binary0100/5ad413d0bf216973d1a998cc04a89eac
// - CosmicOrb.metal by ismnoiet (MIT)
//   https://github.com/ismnoiet/cosmic-orb-ios
// - AuroraGlow.metal by tornikegomareli (MIT)
//   https://github.com/tornikegomareli/Aurora
//

#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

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

// Smooth 3D bands. Uses direction components directly so there is no atan seam.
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

static inline half4 shadeGlass(
    float2 position,
    half4 background,
    float2 orbCenter,
    float orbRadius,
    float4 rotation,
    float2 lightDir,
    float time,
    float sunIntensity,
    float warmth,
    float rippleAge,
    float3 lightColor
) {
    float2 delta = position - orbCenter;
    float2 uv = delta / max(orbRadius, 1.0);
    float radius = length(uv);
    if (radius > 1.04) {
        return background;
    }

    float ripple = 0.0;
    if (rippleAge >= 0.0 && rippleAge < 0.55) {
        float prog = rippleAge / 0.55;
        float waveR = 0.10 + 1.05 * prog;
        ripple = exp(-pow(radius - waveR, 2.0) * 42.0) * exp(-prog * 2.2);
    }

    float edge = smoothstep(1.04, 0.96, radius);
    float rr = min(radius, 0.999);
    float z = sqrt(max(0.0, 1.0 - rr * rr));
    float3 normal = float3(uv.x, uv.y, z);

    float2 sun = lightDir;
    float sunLen = length(sun);
    sun = sunLen > 0.0001 ? sun / sunLen : float2(0.25, -0.85);
    float3 sunDir = normalize(float3(sun.x, sun.y, 0.62));

    float3 scene = float3(background.rgb);
    // Slightly brighten the refracted preview. Never replace it with a dark body.
    float3 color = scene * 1.10 + float3(0.035);

    float3 rolled = rotateByQuat(normal, rotation);
    float3 bands = luminousBands(rolled, time, warmth, lightColor);
    color += bands * 0.28 * edge;

    float facing = saturate(dot(normal, sunDir));
    color += lightColor * facing * 0.10 * sunIntensity * edge;

    float spec = pow(saturate(dot(normal, sunDir)), 48.0) * (0.85 + 0.35 * sunIntensity);
    color += lightColor * spec * edge;

    float rim = smoothstep(0.78, 0.94, radius) * (1.0 - smoothstep(0.97, 1.04, radius));
    float3 rimTint = mix(float3(0.92), lightColor, 0.35 + 0.45 * facing);
    color += rimTint * rim * (0.28 + 0.42 * facing);

    color += lightColor * ripple * 0.25;
    color = clamp(color, float3(0.0), float3(1.35));
    color = min(color, float3(1.0));

    half3 outRGB = half3(mix(scene, color, edge));
    return half4(outRGB, background.a);
}

[[ stitchable ]] half4 liquidGlassOrb(
    float2 position,
    SwiftUI::Layer layer,
    float2 orbCenter,
    float orbRadius,
    float4 rotation,
    float2 lightDir,
    float time,
    float sunIntensity,
    float warmth,
    float rippleAge,
    float3 lightColor
) {
    float2 delta = position - orbCenter;
    float radius = length(delta) / max(orbRadius, 1.0);
    half4 background = layer.sample(position);
    if (radius > 1.04) {
        return background;
    }

    float rr = min(radius, 0.999);
    float z = sqrt(max(0.0, 1.0 - rr * rr));
    float2 uv = delta / max(orbRadius, 1.0);
    float magnify = 0.78 + 0.10 * z;
    float2 samplePos = orbCenter + uv * orbRadius * magnify + float2(uv.x, uv.y) * orbRadius * 0.04;
    half4 refracted = layer.sample(samplePos);

    return shadeGlass(
        position,
        refracted,
        orbCenter,
        orbRadius,
        rotation,
        lightDir,
        time,
        sunIntensity,
        warmth,
        rippleAge,
        lightColor
    );
}
