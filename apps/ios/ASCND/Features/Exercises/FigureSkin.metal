// The ASCND figure (artifacts/exercise-visual-system/figure). A pose is a weighted sum of a few stored
// shapes, added up here on the GPU; the surface shader tints the working muscles.
// Người mẫu ASCND: mỗi tư thế là tổng có trọng số của vài hình đã lưu, cộng trên GPU.
#include <metal_stdlib>
#include <RealityKit/RealityKit.h>
using namespace metal;

struct FigureVertex {
    packed_float3 position;
    packed_float3 normal;
};

struct FigureShape {
    float position;  // weight × scale of the int16 positions
    float normal;    // weight × scale of the int8 normals
};

kernel void ascndFigurePose(device FigureVertex *out [[buffer(0)]],
                            const device short *positions [[buffer(1)]],
                            const device packed_char4 *normals [[buffer(2)]],
                            constant FigureShape *shapes [[buffer(3)]],
                            constant uint2 &size [[buffer(4)]],  // vertices, shapes
                            uint v [[thread_position_in_grid]])
{
    float3 p = 0, n = 0;
    for (uint k = 0; k < size.y; k++) {
        uint i = k * size.x + v;
        p += float3(positions[i * 3], positions[i * 3 + 1], positions[i * 3 + 2]) * shapes[k].position;
        n += float3(char4(normals[i]).xyz) * shapes[k].normal;
    }
    out[v].position = p;
    out[v].normal = normalize(n);
}

// The fine line where two muscles meet (Kiệt 30/12). Neighbouring muscles sit in different channels of the vertex colour, so the border is where the
// two strongest values are equal. The width is counted in pixels: it stays as thin when the viewer zooms in.
// Nét mảnh giữa hai nhóm cơ: chỗ hai kênh mạnh nhất bằng nhau; bề rộng tính theo điểm ảnh nên zoom vẫn mảnh.
static half figureBorder(float4 muscles)
{
    float none = saturate(1.0 - (muscles.x + muscles.y + muscles.z + muscles.w));
    float2 a = float2(max(muscles.x, muscles.y), min(muscles.x, muscles.y));
    float2 b = float2(max(muscles.z, muscles.w), min(muscles.z, muscles.w));
    float top = max(a.x, b.x);
    float next = max(min(a.x, b.x), max(a.y, b.y));
    float gap = none > top ? none - top : top - max(next, none);
    // the slope of the channels themselves: the slope of `gap` drops to nothing right on the border and would break the line into dashes
    float4 slope = fwidth(muscles);
    float pixels = gap / max(2.0 * max(max(slope.x, slope.y), max(slope.z, slope.w)), 1e-4);
    return half((1.0 - smoothstep(0.6, 1.8, pixels)) * smoothstep(0.22, 0.34, top));
}

// uv0 = (primary, secondary) muscle, colour = the same muscles by neighbour, uv1 = logo; custom_parameter = (secondary shown 0…1, cloth 0/1, –, –)
[[visible]]
void ascndFigureSurface(realitykit::surface_parameters params)
{
    constexpr sampler smooth(coord::normalized, address::clamp_to_zero, filter::linear, mip_filter::linear);
    float2 muscle = params.geometry().uv0();
    float2 logo = params.geometry().uv1();
    float4 look = params.uniforms().custom_parameter();
    half cloth = half(look.y);
    half first = half(smoothstep(0.36, 0.66, muscle.x));
    half second = half(smoothstep(0.36, 0.66, muscle.y) * look.x) * (1.0h - first);
    half dim = 1.0h - 0.45h * cloth;

    half3 color = half3(params.material_constants().base_color_tint());
    color = mix(color, half3(0.80h, 0.17h, 0.045h) * dim, first);
    color = mix(color, half3(0.78h, 0.42h, 0.10h) * dim, second);
    half shown = half(max(smoothstep(0.22, 0.34, muscle.x), smoothstep(0.22, 0.34, muscle.y) * look.x));
    half border = figureBorder(params.geometry().color()) * shown;
    color = mix(color, half3(0.035h, 0.025h, 0.022h), border * 0.8h);
    if (cloth > 0.5h && all(logo > 0.0) && all(logo < 1.0)) {
        half a = params.textures().custom().sample(smooth, float2(logo.x, 1.0 - logo.y)).a;
        color = mix(color, half3(0.75h), a);
    }
    auto surface = params.surface();
    surface.set_base_color(color);
    surface.set_emissive_color((half3(1.0h, 0.26h, 0.07h) * first + half3(0.9h, 0.42h, 0.05h) * second) * 0.05h * dim * (1.0h - border));
    surface.set_roughness(half(params.material_constants().roughness_scale()));
    surface.set_metallic(0.0h);
}
