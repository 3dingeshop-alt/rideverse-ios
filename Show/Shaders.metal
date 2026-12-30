#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

// Schlag beim Szenenwechsel: Farbversatz, waagerechte Risse und Zoom zur Mitte.
[[ stitchable ]] half4 hit(float2 position, SwiftUI::Layer layer, float2 size, float amount, float time) {
    float2 center = size * 0.5;
    float2 p = center + (position - center) * (1.0 - 0.10 * amount);
    float band = floor(p.y / 38.0);
    float noise = fract(sin(band * 91.7 + floor(time * 30.0) * 13.1) * 43758.5);
    p.x += (noise - 0.5) * 90.0 * amount * step(0.55, noise);
    float2 shift = float2(26.0 * amount, 0.0);
    half4 r = layer.sample(p + shift);
    half4 g = layer.sample(p);
    half4 b = layer.sample(p - shift);
    return half4(r.r, g.g, b.b, max(max(r.a, g.a), b.a));
}
