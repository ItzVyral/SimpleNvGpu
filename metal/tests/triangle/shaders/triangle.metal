// SimpleNvGpu — Copyright (c) 2026 ItzVyral. Licence non commerciale : voir LICENSE.md.
// Référence Metal (exécutée par Metal d'Apple). Équivalent GLSL : triangle.vert / triangle.frag.
#include <metal_stdlib>
using namespace metal;

struct VOut { float4 position [[position]]; };

vertex VOut vertex_main(uint vid [[vertex_id]], const device float2 *pos [[buffer(0)]]) {
    VOut o;
    o.position = float4(pos[vid], 0.0, 1.0);
    return o;
}

fragment float4 fragment_main() {
    return float4(1.0, 0.0, 0.0, 1.0);
}
