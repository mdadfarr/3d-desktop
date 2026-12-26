/// Runs on the graphics chip, once for every pixel of the screen.
///
/// Follow the line from your eye through the pixel, from near to far, and stop at the
/// first thing that it hits. So every pixel is painted once, however many windows there are.
let sceneShader = """
#include <metal_stdlib>
using namespace metal;

// All sizes are in cm, measured from the middle of the screen. x goes right, y goes down.
struct Scene {
    float4 eye;    // x, y, distance to the screen, and how much you still see of the old wallpaper
    float4 size;   // half the width and height of the screen, then its pixels
    uint4 count;   // windows, wallpaper pictures, which wallpapers are a room (1 new, 2 old), old wallpaper pictures
};
struct Window {
    float4 place;  // x, y, depth, how round the corners are
    float4 turn;   // cos and sin of the turn, half the width, half the height
    float4 look;   // 1 when you see it, how dark, how bright the edge is, how dark its shadow is
    float4 shadow; // x, y, depth, how soft
    float4 box;    // left, top, right, bottom: it is nowhere else on the screen
};
struct Corner { float4 position [[position]]; };

vertex Corner sceneVertex(uint i [[vertex_id]]) {
    Corner corner;
    corner.position = float4(i == 1 ? 3.0 : -1.0, i == 2 ? 3.0 : -1.0, 0.0, 1.0);
    return corner;
}

// Where the line from the eye hits a flat thing: x and y on that thing, and how far away it is.
static float3 hit(float2 glass, float3 eye, float3 middle, float2 turn) {
    float a = glass.x - eye.x;
    float e = middle.x - eye.x;
    float f = middle.z + eye.z;
    float d = turn.x * eye.z - a * turn.y;
    float away = (turn.x * f - e * turn.y) / d;
    return float3((a * f - eye.z * e) / d, eye.y + (glass.y - eye.y) * away - middle.y, away);
}

// A room behind the glass, made from one flat picture. The picture hangs on the back wall,
// and the other 4 walls get a soft reflection of it.
// room: how deep it is, half the width and height of the back wall, how open it is (0...1)
static half3 paintRoom(float2 glass, float3 eye, float2 size, float4 room, float pixel,
                       texture2d<half> sharp, texture2d<half> blurred) {
    constexpr sampler soft(filter::linear, address::clamp_to_edge);
    float2 go = (glass - eye.xy) / eye.z; // how far the line moves sideways for every cm deeper
    float2 atBack = glass + go * room.x;
    float inside = min(room.y - abs(atBack.x), room.z - abs(atBack.y));
    float isBack = saturate(0.51 + inside / (pixel * (1.0 + room.x / eye.z)));

    half3 back = half3(0.0);
    if (isBack > 0.0) {
        back = sharp.sample(soft, atBack / room.yz * 0.5 + 0.5).rgb;
        // A bit darker in the corners, like in a real room.
        back = back * half(1.0 - 0.32 * room.w * exp(-max(inside, 0.0) / 1.6));
        if (isBack == 1.0) { return back; }
    }

    // How deep is the line when it hits the wall next to it, and the floor or ceiling?
    float2 grow = (room.yz - size) / max(room.x, 0.01);
    float2 side = float2(go.x < 0.0 ? -1.0 : 1.0, go.y < 0.0 ? -1.0 : 1.0);
    float2 toward = max(abs(go) - grow, float2(0.00001));
    float2 reach = (size - side * glass) / toward;
    bool isSide = reach.x < reach.y;
    float deep = min(reach.x, reach.y);
    float2 spot = (glass + go * deep) / (size + grow * deep) * 0.5 + 0.5;
    float part = saturate(1.0 - deep / max(room.x, 0.01)); // 0 at the back wall, 1 at the glass
    float shade = 0.72;
    if (isSide) {
        spot.x = side.x > 0.0 ? 1.0 - part * 0.35 : part * 0.35;
    } else {
        spot.y = side.y > 0.0 ? 1.0 - part * 0.35 : part * 0.35;
        shade = side.y > 0.0 ? 0.86 : 0.58; // the floor gets more light than the ceiling
    }
    // The picture is like a big lamp: near it, the walls are brighter.
    shade *= (0.66 + 0.34 * exp(-part * 2.0)) * (1.0 - 0.28 * exp(-part * 16.0));
    // Like a polished wall: the reflection is clear where it touches the picture, and then blurs.
    half3 wall = mix(blurred.sample(soft, spot).rgb, sharp.sample(soft, spot).rgb, half(0.55 * exp(-part * 5.0)));
    wall = wall * half(shade);
    return mix(wall, back, half(isBack));
}

fragment half4 sceneFragment(Corner corner [[stage_in]],
                             constant Scene &scene [[buffer(0)]],
                             constant Window *windows [[buffer(1)]],
                             constant float4 *walls [[buffer(2)]],
                             array<texture2d<half>, 12> pictures [[texture(0)]],
                             array<texture2d<half>, 20> layers [[texture(12)]]) {
    constexpr sampler soft(filter::linear, address::clamp_to_edge);
    float2 glass = (corner.position.xy / scene.size.zw * 2.0 - 1.0) * scene.size.xy;
    float pixel = 2.0 * scene.size.x / scene.size.z;
    float3 eye = scene.eye.xyz;
    half3 color = half3(0.0);
    float left = 1.0;  // how much of this pixel is still open
    float light = 1.0; // gets darker behind every shadow

    for (uint i = 0; i < scene.count.x; i++) {
        constant Window &window = windows[i];
        if (glass.x < window.box.x || glass.y < window.box.y || glass.x > window.box.z || glass.y > window.box.w) { continue; }
        if (window.look.x > 0.0) {
            float3 spot = hit(glass, eye, window.place.xyz, window.turn.xy);
            float2 from = abs(spot.xy) - window.turn.zw;
            float width = pixel * spot.z;
            if (max(from.x, from.y) < width) {
                // The distance to the rounded edge. Negative is inside.
                float2 q = from + window.place.w;
                float edge = length(max(q, float2(0.0))) + min(max(q.x, q.y), 0.0) - window.place.w;
                float inside = saturate(0.5 - edge / width) * window.look.x;
                half4 paint = pictures[i].sample(soft, spot.xy / window.turn.zw * 0.5 + 0.5);
                half3 dark = half3(0.03, 0.04, 0.08) * paint.a;
                half3 seen = mix(paint.rgb, dark, half(window.look.y));
                // The edge is a thin line. It gets thick and bright when you can grab it.
                float line = 1.0 + 1.5 * saturate(window.look.z * 2.0 - 1.0);
                seen += half(saturate(line + 0.5 - abs(edge + line * width) / width) * window.look.z) * (half3(1.0) - seen);
                color += half(left * light * inside) * seen;
                left *= 1.0 - inside * float(paint.a);
                if (left < 0.004) { return half4(color, 1.0); }
            }
        }
        if (window.look.w > 0.0) {
            float3 spot = hit(glass, eye, window.shadow.xyz, window.turn.xy);
            float2 from = window.turn.zw - abs(spot.xy);
            float reach = window.shadow.w;
            if (min(from.x, from.y) > -reach) {
                float2 fall = smoothstep(float2(-reach), float2(reach), from);
                light *= 1.0 - window.look.w * fall.x * fall.y;
            }
        }
    }

    // The wallpaper. While it changes there are two, and the old one fades into the new one.
    half3 back = half3(0.0);
    float old = scene.eye.w;
    for (uint which = 0; which < 2; which++) {
        float part = which == 0 ? 1.0 - old : old;
        if (part <= 0.0) { continue; }
        uint first = which * 10;
        if (((scene.count.z >> which) & 1) != 0) {
            back += half(part) * paintRoom(glass, eye, scene.size.xy, walls[first], pixel, layers[first], layers[first + 1]);
            continue;
        }
        // Also from near to far.
        uint last = first + (which == 0 ? scene.count.y : scene.count.w);
        float open = part;
        for (uint i = first; i < last; i++) {
            float2 spot = glass * walls[i].xy + walls[i].zw;
            if (spot.y < 0.0) { continue; } // above this picture there is nothing
            half4 paint = layers[i].sample(soft, spot);
            back += half(open) * paint.rgb;
            open *= 1.0 - float(paint.a);
            if (open < 0.004) { break; }
        }
    }
    color += half(left * light) * back;
    return half4(color, 1.0);
}
"""
