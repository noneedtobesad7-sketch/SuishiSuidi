#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

[[ stitchable ]] float2 glassBeadDistort(float2 position, float2 size) {
    float2 uv = (position / max(size, float2(1.0))) * 2.0 - 1.0;
    float r2 = dot(uv, uv);
    if (r2 >= 1.0) {
        return position;
    }
    float z = sqrt(max(0.0, 1.0 - r2));
    float2 nxy = uv;
    float magnify = 0.78;
    float bend = (1.0 - z) * 0.42;
    float2 sampleUV = uv * magnify - nxy * bend;
    return (sampleUV * 0.5 + 0.5) * size;
}

[[ stitchable ]] half4 glassBeadShade(
    float2 position,
    half4 color,
    float2 size,
    float2 light,
    float intensity,
    float warmth,
    float moon
) {
    float2 uv = (position / max(size, float2(1.0))) * 2.0 - 1.0;
    float r2 = dot(uv, uv);
    if (r2 > 1.02) {
        return half4(0.0);
    }

    float r = sqrt(max(r2, 0.0001));
    float z = sqrt(max(0.0, 1.0 - min(r2, 1.0)));
    float3 n = normalize(float3(uv.x, uv.y, z));
    float3 l = normalize(float3(light.x, light.y, 0.72));
    float3 v = float3(0.0, 0.0, 1.0);
    float3 h = normalize(l + v);

    float ndotl = saturate(dot(n, l));
    float spec = pow(saturate(dot(n, h)), moon > 0.5 ? 28.0 : 64.0);
    float fresnel = pow(1.0 - saturate(z), 2.4);
    float rim = smoothstep(0.72, 1.0, r);
    float caustic = pow(saturate(dot(n, float3(-l.x, -l.y, 0.35))), 3.0) * (1.0 - r);

    half3 lightTint = half3(
        1.0 + warmth * 0.18,
        1.0 + warmth * 0.02,
        1.0 - warmth * 0.22
    );
    if (moon > 0.5) {
        lightTint = half3(0.74, 0.82, 1.0);
    }

    half3 base = color.rgb;
    half3 shaded = base * half(0.55 + 0.45 * ndotl);
    shaded += lightTint * half(spec * intensity * (moon > 0.5 ? 0.55 : 0.95));
    shaded += lightTint * half(fresnel * 0.42 * intensity);
    shaded += half3(1.0) * half(rim * 0.18);
    shaded += lightTint * half(caustic * 0.22 * intensity);

    float alpha = smoothstep(1.02, 0.92, r);
    return half4(shaded, color.a * half(alpha));
}
