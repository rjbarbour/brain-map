import Metal
import RealityKit
import UIKit
import simd

@MainActor
enum ClipMaterialController {
    #if targetEnvironment(simulator) && arch(x86_64)
    private static let shaderName = "brainClipPreview"
    private static let lighting: CustomMaterial.LightingModel = .unlit
    #else
    private static let shaderName = "brainClipSurface"
    private static let lighting: CustomMaterial.LightingModel = .lit
    #endif

    private static var template: CustomMaterial?

    private static func materialTemplate() -> CustomMaterial? {
        if let cached = template {
            return cached
        }
        guard let device = MTLCreateSystemDefaultDevice(),
              let library = device.makeDefaultLibrary()
        else {
            return nil
        }
        let shader = CustomMaterial.SurfaceShader(named: shaderName, in: library)
        template = try? CustomMaterial(surfaceShader: shader, lightingModel: lighting)
        return template
    }

    /// Replaces materials on all descendant `ModelEntity` nodes with clipping-enabled `CustomMaterial`
    /// while preserving each structure's base color and roughness.
    @discardableResult
    static func applyClipMaterials(
        to root: Entity,
        manifest: AtlasManifest?,
        uniform: SIMD4<Float>
    ) -> Bool {
        guard let material = materialTemplate() else { return false }
        let manifestByName: [String: AtlasStructureRecord] = Dictionary(
            uniqueKeysWithValues: (manifest?.structures ?? []).map { ($0.entityName, $0) }
        )
        applyRecursive(entity: root, material: material, manifestByName: manifestByName, uniform: uniform)
        return true
    }

    /// Updates the clipping uniform in place on all descendant `CustomMaterial` instances
    /// without rebuilding shader pipelines during slider drags.
    static func updateUniform(_ uniform: SIMD4<Float>, on root: Entity) {
        if var modelComponent = root.components[ModelComponent.self] {
            var changed = false
            for idx in modelComponent.materials.indices {
                if var customMat = modelComponent.materials[idx] as? CustomMaterial {
                    if customMat.custom.value != uniform {
                        customMat.custom.value = uniform
                        modelComponent.materials[idx] = customMat
                        changed = true
                    }
                }
            }
            if changed {
                root.components.set(modelComponent)
            }
        }
        for child in root.children {
            updateUniform(uniform, on: child)
        }
    }

    private static func applyRecursive(
        entity: Entity,
        material: CustomMaterial,
        manifestByName: [String: AtlasStructureRecord],
        uniform: SIMD4<Float>
    ) {
        if var modelComponent = entity.components[ModelComponent.self] {
            let record = manifestByName[entity.name]
            let existingPBR = modelComponent.materials.first as? PhysicallyBasedMaterial

            let tint: UIColor
            if let hex = record?.colorHex, let parsed = UIColor.brainMapColor(hex: hex) {
                tint = parsed
            } else if let pbrTint = existingPBR?.baseColor.tint {
                tint = pbrTint
            } else {
                tint = UIColor(red: 0.90, green: 0.72, blue: 0.70, alpha: 1.0)
            }

            let roughnessValue: Float
            if let pbrRoughness = existingPBR?.roughness.scale {
                roughnessValue = pbrRoughness
            } else if record?.tier == "cerebellum" {
                roughnessValue = 0.68
            } else if record?.tier == "brainstem_shell" {
                roughnessValue = 0.70
            } else {
                roughnessValue = 0.62
            }

            var customMaterial = material
            customMaterial.baseColor = .init(tint: tint)
            customMaterial.roughness = .init(floatLiteral: roughnessValue)
            customMaterial.metallic = .init(floatLiteral: 0.0)
            customMaterial.faceCulling = .none
            customMaterial.custom.value = uniform
            modelComponent.materials = [customMaterial]
            entity.components.set(modelComponent)
        }

        for child in entity.children {
            applyRecursive(entity: child, material: material, manifestByName: manifestByName, uniform: uniform)
        }
    }
}

extension UIColor {
    static func brainMapColor(hex: String) -> UIColor? {
        let trimmed = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        guard trimmed.count == 6, let rgb = UInt64(trimmed, radix: 16) else {
            return nil
        }
        let r = CGFloat((rgb >> 16) & 0xFF) / 255.0
        let g = CGFloat((rgb >> 8) & 0xFF) / 255.0
        let b = CGFloat(rgb & 0xFF) / 255.0
        return UIColor(red: r, green: g, blue: b, alpha: 1.0)
    }
}
