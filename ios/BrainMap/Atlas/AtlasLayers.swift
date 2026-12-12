import RealityKit

struct AtlasLayers: Equatable {
    static let outerTiers = ["cortex", "cerebellum", "brainstem_shell"]
    private(set) var opacity: [String: Float] = [:]

    var exteriorHidden: Bool {
        Self.outerTiers.allSatisfy { opacity[$0] == 0 }
    }

    mutating func toggleExterior() {
        let value: Float = exteriorHidden ? 1 : 0
        for tier in Self.outerTiers {
            setOpacity(value, for: tier)
        }
    }

    mutating func setOpacity(_ value: Float, for tier: String) {
        opacity[tier] = min(1, max(0, value))
    }

    @MainActor
    func apply(to nodes: [String: Entity], manifest: AtlasManifest) {
        for record in manifest.structures {
            guard let node = nodes[record.entityName] else { continue }
            let alpha = opacity[record.tier] ?? 1
            node.isEnabled = alpha > 0
            if alpha > 0 && alpha < 1 {
                node.components.set(OpacityComponent(opacity: alpha))
            } else {
                node.components.remove(OpacityComponent.self)
            }
        }
    }
}

/// Keep GPU material updates independent of orbit and zoom gestures.
@MainActor
final class AtlasScene {
    let lens = PerspectiveCamera()
    let root: Entity
    let sourceBadge: String
    let manifest: AtlasManifest?
    let nodes: [String: Entity]
    private var layers = AtlasLayers()
    private var uniform: SIMD4<Float>

    init(result: AtlasLoadResult, clip: ClipPlaneState) {
        // A 22° angle at 60 cm frames a 23 cm field on the shorter viewport axis.
        // Keep the camera outside the mesh even at maximum magnification.
        lens.camera = PerspectiveCameraComponent(near: 0.01, far: 2, fieldOfViewInDegrees: 22)
        lens.position = [0, 0, 0.60]
        root = result.rootEntity
        sourceBadge = result.sourceBadge
        if case let .loaded(_, data) = result {
            manifest = data
            nodes = AtlasLoader.meshIndex(in: root) ?? [:]
        } else {
            manifest = nil
            nodes = [:]
        }
        uniform = clip.shaderUniform
        ClipMaterialController.applyClipMaterials(to: root, manifest: manifest, uniform: uniform)
    }

    func update(camera: BrainCameraState, clip: ClipPlaneState, layers: AtlasLayers) {
        root.orientation = camera.rotation
        root.scale = .init(repeating: camera.effectiveScale)
        if uniform != clip.shaderUniform {
            uniform = clip.shaderUniform
            ClipMaterialController.updateUniform(uniform, on: root)
        }
        if self.layers != layers, let manifest, manifest.hasInterior {
            self.layers = layers
            layers.apply(to: nodes, manifest: manifest)
        }
    }
}
