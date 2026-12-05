// Embertide: a living gradient from Construct Design (fluted glass · ember and teal), ported from its WebGL
// fragment shader to a SwiftUI colour effect. Ember orange, rust, slate teal and a pale cream light folding
// through each other in a navy dark, seen through narrow fluted glass. Leave the numbers: they're the design's.
// Used by `EmbertideGradient` (EmbertideGradient.swift).

#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

namespace embertide {

float hg(float2 p) {
    float3 p3 = fract(float3(p.x, p.y, p.x) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

float vn(float2 p) {
    float2 i = floor(p), f = fract(p);
    float2 u = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
    return mix(mix(hg(i), hg(i + float2(1.0, 0.0)), u.x), mix(hg(i + float2(0.0, 1.0)), hg(i + float2(1.0, 1.0)), u.x), u.y);
}

// GLSL's mat2(0.80, 0.60, -0.60, 0.80): columns (0.8, 0.6) and (-0.6, 0.8).
constant float2x2 RM = float2x2(float2(0.80, 0.60), float2(-0.60, 0.80));

float fbm(float2 p) {
    float v = 0.0, a = 0.5;
    for (int i = 0; i < 5; i++) { v += a * vn(p); p = RM * p * 2.03 + float2(1.7, 9.2); a *= 0.5; }
    return v / 0.97;
}

float fbm3(float2 p) {
    float v = 0.0, a = 0.5;
    for (int i = 0; i < 3; i++) { v += a * vn(p); p = RM * p * 2.03 + float2(1.7, 9.2); a *= 0.5; }
    return v / 0.875;
}

/* A slow wander in [-1, 1]: how a shape breathes (noise, never sin, so it never comes back). */
float wob(float t, float s) { return vn(float2(t, s * 7.31)) * 2.0 - 1.0; }

/* The flow: three warps, each on its own clocks. x: the dye; yz: the last warp. */
float3 flow(float2 p, float t, float k) {
    float2 q = float2(fbm3(p + t * float2(0.0371, 0.0123)), fbm3(p + float2(5.2, 1.3) - t * float2(0.0157, 0.0291)));
    float2 r = float2(fbm3(p + k * q + float2(1.7, 9.2) + t * float2(-0.0213, 0.0613)), fbm3(p + k * q + float2(8.3, 2.8) + t * float2(0.0519, -0.0097)));
    return float3(fbm(p + k * r + t * float2(0.0459, -0.0221)), r);
}

/* A Gaussian band: the design's exp(-pow(x, 2.0)), written as x * x so a negative x stays defined. */
float band(float x) { return exp(-(x * x)); }

constant float3 C0 = float3(0.0118, 0.0353, 0.0588);
constant float3 C1 = float3(0.0314, 0.0784, 0.1137);
constant float3 C2 = float3(0.0902, 0.1882, 0.2235);
constant float3 C3 = float3(0.2471, 0.4000, 0.4392);
constant float3 C4 = float3(0.8510, 0.8196, 0.7451);
constant float3 C5 = float3(0.3686, 0.1216, 0.0235);
constant float3 C6 = float3(0.7255, 0.3137, 0.1020);
constant float3 C7 = float3(0.9490, 0.5804, 0.2706);
constant float3 C8 = float3(0.4784, 0.1647, 0.2667);
constant float GRAIN = 0.090;

float3 scene(float2 p, float t) {
    t *= 7.5;
    float3 w = flow(p * 0.9 + 3.0, t, 2.2);
    float3 v = flow(p * 1.6 - 7.0, t * 1.3, 1.6);
    float2 pp = p + (w.yz - 0.5) * 0.55 + (v.xy - 0.5) * 0.18;
    float2 nrm = normalize(float2(0.52 + 0.12 * wob(t * 0.0291, 1.0), 0.86));
    float n = dot(pp, nrm);
    float along = dot(pp, float2(nrm.y, -nrm.x));
    float run = fbm3(float2(along * 2.4 - t * 0.069, t * 0.023));
    float oc = 0.18 + 0.12 * wob(t * 0.0371, 2.0) + 0.1 * along * wob(t * 0.0459, 3.0);
    float ow = 0.13 + 0.05 * wob(t * 0.0613, 4.0) + 0.05 * run;
    float ob = band((n - oc) / ow) * (0.5 + 0.7 * run);
    float o2 = band((n - oc + 0.42 + 0.08 * wob(t * 0.0517, 9.0)) / (0.07 + 0.03 * v.z)) * smoothstep(0.35, 0.75, v.x);
    float tc = -0.3 + 0.1 * wob(t * 0.0337, 5.0);
    float tb = band((n - tc) / (0.2 + 0.06 * wob(t * 0.0519, 6.0))) * (0.4 + 0.6 * w.x);
    float2 g = float2(-0.72 + 0.14 * wob(t * 0.0251, 7.0), -0.7 + 0.1 * wob(t * 0.0419, 8.0));
    float2 dg = (pp - g) * float2(0.85, 1.0);
    float cream = exp(-dot(dg, dg) / 0.17);
    float3 col = mix(C0, C1, 0.3 + 0.7 * w.x);
    col = mix(col, mix(C2, C3, tb), clamp(tb * 1.15, 0.0, 1.0));
    col = mix(col, C8, smoothstep(0.55, 0.85, v.y) * 0.45 * (1.0 - tb));
    col = mix(col, C4, clamp(cream * 0.95, 0.0, 1.0));
    float heat = clamp(ob + 0.6 * o2, 0.0, 1.2);
    float3 ember = mix(C5, mix(C6, C7, smoothstep(0.5, 1.0, heat + 0.25 * (v.z - 0.5))), smoothstep(0.05, 0.55, heat));
    ember = mix(ember, C3, smoothstep(0.62, 0.9, w.z) * 0.35);
    col = mix(col, ember, smoothstep(0.03, 0.4, heat));
    col *= 0.86 + 0.22 * w.z;
    return col;
}

} // namespace embertide

using namespace embertide;

/// position: in points from the top left (the design's at() measures y downward from the middle too).
[[ stitchable ]] half4 embertideGradient(float2 position, half4 current, float2 size, float time, float frame, float grain, float scale, float density, float lift) {
    float2 p = float2(position.x - 0.5 * size.x, position.y - 0.5 * size.y) / min(size.x, size.y) / scale;
    float n = 44.00;
    float xr = p.x * n;
    float id = floor(xr);
    float fx = fract(xr) - 0.5;
    float lens = 3.400 * (1.0 + 0.25 * (hg(float2(id, 3.7)) - 0.5));
    float bend = fx - lens * fx * (1.0 - 0.45 * 4.0 * fx * fx);
    float2 sp = float2((id + 0.5 + bend) / n, p.y);
    float3 col = scene(sp, time);
    float edge = abs(fx) * 2.0;
    col *= 1.0 - 0.400 * smoothstep(0.7, 1.0, edge);
    col += 0.220 * smoothstep(0.55, 0.92, fx * 2.0) * (col + 0.04);
    // Grain on device pixels, as the design's gl_FragCoord.
    float2 fc = floor(position * density);
    float fr = fmod(frame, 997.0);
    float gr = hg(fc + fr * float2(17.31, 7.77)) + hg(fc.yx * 1.31 + fr * float2(3.37, 11.9)) - 1.0;
    col += gr * grain * GRAIN;
    // Veya: lighter on request (5 Dec). Lifts the darks most (a gamma of 1 / (1 + lift)), then a little of the
    // cream light over everything, so the navy opens to slate and the embers glow; 0 is the design as it is.
    col = pow(clamp(col, 0.0, 1.0), float3(1.0 / (1.0 + lift)));
    col = mix(col, C4, 0.12 * lift);
    return half4(half3(clamp(col, 0.0, 1.0)), 1.0h);
}
