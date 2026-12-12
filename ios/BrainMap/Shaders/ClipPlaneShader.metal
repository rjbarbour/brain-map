#include <metal_stdlib>
#include <RealityKit/RealityKit.h>

using namespace metal;

/// Orthogonal 3-axis clipping surface shader operating in unified MNI152-derived model space.
///
/// `params.uniforms().custom_parameter()` packs:
/// - x: Sagittal threshold in RealityKit model meters (-MNI_x * 0.001)
/// - y: Axial threshold in RealityKit model meters (+MNI_z * 0.001)
/// - z: Coronal threshold in RealityKit model meters (+MNI_y * 0.001)
/// - w: Bit-packed axis modes (0..63), 2 bits per axis:
///      bits 0..1 -> X mode (0 = off, 1 = discard pos.x > x, 2 = discard pos.x < x)
///      bits 2..3 -> Y mode (0 = off, 1 = discard pos.y > y, 2 = discard pos.y < y)
///      bits 4..5 -> Z mode (0 = off, 1 = discard pos.z > z, 2 = discard pos.z < z)
inline void clipBrain(realitykit::surface_parameters params)
{
    float4 clip = params.uniforms().custom_parameter();
    int flags = int(round(clip.w));

    if (flags != 0) {
        float3 pos = params.geometry().model_position();

        int modeX = flags & 3;
        int modeY = (flags >> 2) & 3;
        int modeZ = (flags >> 4) & 3;

        if ((modeX == 1 && pos.x > clip.x) || (modeX == 2 && pos.x < clip.x)) {
            discard_fragment();
        }
        if ((modeY == 1 && pos.y > clip.y) || (modeY == 2 && pos.y < clip.y)) {
            discard_fragment();
        }
        if ((modeZ == 1 && pos.z > clip.z) || (modeZ == 2 && pos.z < clip.z)) {
            discard_fragment();
        }
    }
}

[[visible]]
void brainClipSurface(realitykit::surface_parameters params)
{
    clipBrain(params);
    half3 baseColor = half3(params.material_constants().base_color_tint().rgb);
    half roughness = half(params.material_constants().roughness_scale());
    half metallic = half(params.material_constants().metallic_scale());

    // Shade interior back-faces slightly darker and more matte so sliced shells read clearly.
    float3 worldNormal = params.geometry().normal();
    float3 viewDir = params.geometry().view_direction();
    if (dot(worldNormal, viewDir) < 0.0f) {
        baseColor *= half3(0.58h, 0.46h, 0.45h);
        roughness = 0.88h;
    }

    params.surface().set_base_color(baseColor);
    params.surface().set_roughness(roughness);
    params.surface().set_metallic(metallic);
}

// Intel simulators cannot bind all buffers required by RealityKit's lit surface.
// Keep exactly the same cuts, with a key light computed directly in world space.
[[visible]]
void brainClipPreview(realitykit::surface_parameters params)
{
    clipBrain(params);
    float3 normal = normalize(params.geometry().normal());
    bool inside = dot(normal, params.geometry().view_direction()) < 0;
    float3 light = normalize(float3(-0.5, 0.8, 1.0));
    float diffuse = saturate(dot(inside ? -normal : normal, light));
    half3 color = half3(params.material_constants().base_color_tint().rgb);
    half shade = half(0.31f + 0.78f * diffuse);
    params.surface().set_emissive_color(color * shade * (inside ? 0.55h : 1.0h));
}
