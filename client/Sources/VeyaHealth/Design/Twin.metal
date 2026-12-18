#include <metal_stdlib>
using namespace metal;

// The digital twin (Design/TwinStage.swift, DESIGN.md › Digital twin): the figure as a cloud of dots, its organs and
// joints as denser groups inside it. The skin's dots add up, so its outline glows; the parts lie over it in flat
// colour, solid on their near side and faint on their far side, so each reads as a volume and never burns to white.

struct TwinUniforms {
    float4 rot0, rot1, rot2;   // the turn, as columns
    float4 center;             // what the view is centred on (m)
    float4 fit;                // x, y: metres to clip space; z: lift; w: zoom
    float4 misc;               // x: seconds; y: something is picked (0...1); z: dot scale (pixels); w: gathering (0...1)
    float4 more;               // x: half the figure's height (m)
    float4 colors[24];         // each part's colour; a: its strength (fainter with nothing connected)
    float4 pick[24];           // x: how far each part is picked (0...1)
};

struct TwinDot {
    float4 position [[position]];
    float size [[point_size]];
    float3 color [[user(twin_color)]];
    float alpha [[user(twin_alpha)]];
    float core [[user(twin_core)]];
    float halo [[user(twin_halo)]];
};

struct TwinDotIn {
    float3 color [[user(twin_color)]];
    float alpha [[user(twin_alpha)]];
    float core [[user(twin_core)]];
    float halo [[user(twin_halo)]];
};

static float twinHash(float3 p) { return fract(sin(dot(p, float3(12.9898, 78.233, 37.719))) * 43758.5453); }

vertex TwinDot twinVertex(uint vid [[vertex_id]],
                          const device packed_float3 *positions [[buffer(0)]],
                          const device packed_float3 *normals [[buffer(1)]],
                          const device uchar *parts [[buffer(2)]],
                          const device uchar *randoms [[buffer(3)]],
                          constant TwinUniforms &u [[buffer(4)]]) {
    float3 p = float3(positions[vid]);
    float3 n0 = float3(normals[vid]);
    int id = int(parts[vid]);
    float rnd = float(randoms[vid]) / 255.0;
    float any = u.misc.y, zoom = u.fit.w;

    // The figure gathers from the feet up: each dot settles onto the surface from just outside it.
    float h = (p.y + u.more.x) / (2.0 * u.more.x);
    float t = clamp(u.misc.w * 1.7 - h * 0.7, 0.0, 1.0);
    float e = 1.0 - pow(1.0 - t, 3.0);
    p += n0 * (1.0 - e) * 0.09 + (float3(twinHash(p), twinHash(p.yzx), twinHash(p.zxy)) - 0.5) * (1.0 - e) * 0.05;

    float3x3 rot = float3x3(u.rot0.xyz, u.rot1.xyz, u.rot2.xyz);
    float3 q = rot * (p - u.center.xyz);
    float3 n = rot * n0;
    float persp = 4.6 / (4.6 - q.z);

    TwinDot out;
    out.position = float4(q.xy * persp * zoom * u.fit.xy + float2(0.0, u.fit.z), 0.0, 1.0);
    float size, a;
    out.halo = 0.0;
    out.core = 0.5;
    float pick = u.pick[id].x;
    if (id == 0) {
        float rim = 1.0 - abs(n.z);                       // skin seen edge-on is brightest, so the outline reads
        a = mix(0.10, 0.72, pow(rim, 1.8)) * (n.z < 0.0 ? 0.45 : 1.0);
        size = 1.45 + rnd * 0.3;
        if (rnd > 0.986) {                                // a few brighter ones, breathing slowly
            size *= 1.7;
            a = max(a, 0.5) * (0.86 + 0.14 * sin(u.misc.x * (0.5 + rnd) + rnd * 40.0));
        }
        a *= mix(1.0, mix(0.64, 1.25, pick), any);
    } else {
        float facing = smoothstep(-0.7, 0.5, n.z);        // the near side solid, the far side faint
        a = mix(0.14, 0.92, facing) * mix(u.colors[id].a, 1.0, pick * any);
        size = 1.9;
        a *= mix(1.0, mix(0.22, 1.1, pick), any);
        size *= 1.0 + 0.12 * pick * any;
        out.halo = 0.10 * pick * any * facing;
        if (out.halo > 0.002) { size *= 2.6; out.core = 0.5 / 2.6; }
    }
    out.size = max(1.0, size * u.misc.z * persp * (0.7 + 0.3 * zoom));
    out.color = u.colors[id].rgb;
    out.alpha = min(a, 1.0) * e;
    return out;
}

fragment float4 twinFragment(TwinDotIn in [[stage_in]], float2 coord [[point_coord]]) {
    float d = length(coord - 0.5);
    float core = smoothstep(in.core, in.core * 0.62, d) * in.alpha;
    float halo = (1.0 - smoothstep(0.0, 0.5, d)) * in.halo;
    return float4(in.color, max(core, halo));
}
