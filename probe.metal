#include <metal_stdlib>
using namespace metal;
struct Vertex { float4 position; float4 color; };
struct Varying { float4 position [[position]]; float4 color; };
vertex Varying vs(uint index [[vertex_id]], const device Vertex *vertices [[buffer(0)]]) {
    return {vertices[index].position, vertices[index].color};
}
fragment float4 fs(Varying in [[stage_in]]) { return in.color; }
