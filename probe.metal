#include <metal_stdlib>
using namespace metal;
vertex float4 vs(uint i [[vertex_id]], constant float2 *p [[buffer(0)]]) {
    return float4(p[i], 0, 1);
}
fragment float4 fs(constant float4 &color [[buffer(0)]]) {
    return color;
}
