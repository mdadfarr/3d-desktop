/// Runs on the graphics chip, once for every pixel.
///
/// Follow the line from your eye through the pixel, further and further back,
/// until it hits something in the photo. That is the color of the pixel.
let wallpaperShader = """
#include <metal_stdlib>
using namespace metal;

struct Uniforms {
    float4 head;     // x, y, distance, normal distance (cm)
    float2 screenCm;
    float2 photoCm;
    float2 range;    // the nearest and furthest place: 0 = the glass, 1 = endless
    float2 texel;    // the size of one depth pixel
    float2 pixels;
};

struct Corner { float4 position [[position]]; };

vertex Corner wallpaperVertex(uint i [[vertex_id]]) {
    float2 v = float2(float((i << 1) & 2), float(i & 2));
    Corner corner;
    corner.position = float4(v * 2.0 - 1.0, 0.0, 1.0);
    return corner;
}

constexpr sampler soft(filter::linear, mip_filter::linear, address::mirrored_repeat);
constexpr sampler exact(filter::nearest, address::mirrored_repeat);

// Where the line is in the photo, after going this far back.
static float2 spot(float2 p, float back, constant Uniforms &u) {
    float2 q = p + back * ((p - u.head.xy) * (u.head.w / u.head.z) - p);
    return q / u.photoCm + 0.5;
}

// How far back the photo is at this place.
static float surface(float2 uv, texture2d<float> depth, constant Uniforms &u) {
    return u.range.y - depth.sample(soft, uv, level(0.0)).r * (u.range.y - u.range.x);
}

fragment float4 wallpaperFragment(Corner in [[stage_in]],
                                  constant Uniforms &u [[buffer(0)]],
                                  texture2d<float> photo [[texture(0)]],
                                  texture2d<float> depth [[texture(1)]]) {
    float2 p = (in.position.xy / u.pixels - 0.5) * u.screenCm;
    float2 dx = float2(u.screenCm.x / u.pixels.x / u.photoCm.x, 0.0);
    float2 dy = float2(0.0, u.screenCm.y / u.pixels.y / u.photoCm.y);
    float size = u.range.y - u.range.x;

    // Big steps until we are behind something, then small steps to find the exact place.
    float a = u.range.x;
    float b = u.range.x;
    bool hit = false;
    for (int i = 1; i <= 32; i++) {
        b = mix(u.range.x, u.range.y, float(i) / 32.0);
        if (b >= surface(spot(p, b, u), depth, u)) { hit = true; break; }
        a = b;
    }
    if (!hit) { a = u.range.y; b = u.range.y; }
    for (int i = 0; i < 6; i++) {
        float m = 0.5 * (a + b);
        if (m >= surface(spot(p, m, u), depth, u)) { b = m; } else { a = m; }
    }
    float2 uv = spot(p, b, u);

    // Did the line slip behind the edge of something near?
    float2 way = spot(p, u.range.y, u) - spot(p, u.range.x, u);
    float far = length(way);
    if (far > 0.00001) {
        float2 next = way / far * u.texel.x * 1.5;
        if (surface(uv - next, depth, u) - surface(uv + next, depth, u) > 0.02) {
            // Then show what is behind it: the far things next to it, mirrored.
            float back = u.range.y;
            for (int i = 0; i < 4; i++) {
                back = u.range.y - depth.sample(exact, spot(p, back, u), level(0.0)).g * size;
            }
            float2 q = spot(p, back, u);
            float2 jump = depth.sample(exact, q, level(0.0)).ba;
            float beside = surface(uv - next * 2.0, depth, u);
            uv = abs(back - beside) < 0.25 * size ? q + 2.0 * jump : uv - next * 2.5;
        }
    }
    return float4(photo.sample(soft, uv, gradient2d(dx, dy)).rgb, 1.0);
}
"""
