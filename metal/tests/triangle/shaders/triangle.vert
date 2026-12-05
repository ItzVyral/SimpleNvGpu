// SimpleNvGpu — Copyright (c) 2026 ItzVyral. Licence non commerciale : voir LICENSE.md.
#version 450
// Équivalent de vertex_main : [[buffer(0)]] -> set 0, binding 0 (convention reflect.rs).
layout(set = 0, binding = 0, std430) readonly buffer Positions { vec2 pos[]; };

void main() {
    gl_Position = vec4(pos[gl_VertexIndex], 0.0, 1.0);
}
