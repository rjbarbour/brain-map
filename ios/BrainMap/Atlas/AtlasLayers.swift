import RealityKit
import UIKit
import simd

struct AtlasLayers: Equatable {
    static let outerTiers = AtlasManifest.outerTiers
    private(set) var opacity: [String: Float] = [:]
    fileprivate private(set) var hiddenByExteriorToggle = false

    var exteriorHidden: Bool {
        Self.outerTiers.allSatisfy { opacity[$0] == 0 }
    }

    mutating func toggleExterior() {
        let value: Float = exteriorHidden ? 1 : 0
        for tier in Self.outerTiers {
            setOpacity(value, for: tier)
        }
        hiddenByExteriorToggle = value == 0
    }

    mutating func setOpacity(_ value: Float, for tier: String) {
        if Self.outerTiers.contains(tier) { hiddenByExteriorToggle = false }
        opacity[tier] = min(1, max(0, value))
    }

    mutating func reveal(_ record: AtlasStructureRecord) {
        if !Self.outerTiers.contains(record.tier) {
            for tier in Self.outerTiers where (opacity[tier] ?? 1) > 0.14 {
                setOpacity(0.14, for: tier)
            }
        }
        setOpacity(1, for: record.tier)
    }
}

struct AtlasNetworkVisibility: Equatable {
    let participantIDs: Set<String>
    let surroundings: Float
}

enum NetworkRecordAvailability: Equatable {
    case missing, hidden, clipped, visible
}

/// Always start with the current layer settings, never the previous slider output.
private struct AtlasVisibility: Equatable {
    let layers: AtlasLayers
    let selectedID: String?
    let surroundings: Float?
    let isolatedID: String?
    let network: AtlasNetworkVisibility?

    func opacity(for record: AtlasStructureRecord) -> Float {
        let base = layers.opacity[record.tier] ?? 1
        guard base > 0 else { return 0 }
        if let network {
            return network.participantIDs.contains(record.id) ? base
                : base * min(1, max(0, network.surroundings))
        }
        if let isolatedID { return record.id == isolatedID ? 1 : 0 }
        guard let selectedID, let surroundings else { return base }
        return record.id == selectedID ? 1 : base * surroundings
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
    let canClip: Bool
    private let picker: AtlasPicker?
    private var displayedClip: ClipPlaneState
    private var visibility: AtlasVisibility?
    private var opacityByID: [String: Float] = [:]
    private var networkClipCache: (uniform: SIMD4<Float>, retained: [String: Bool])?
    private lazy var referenceVertices: [SIMD3<Float>] = {
        // Both the atlas and procedural preview use static geometry. Cache the
        // entire uncut shape in root space, independent of visibility and zoom.
        var points = [SIMD3<Float>]()
        var pending = [root]
        while let node = pending.popLast() {
            pending.append(contentsOf: node.children)
            guard let mesh = node.components[ModelComponent.self]?.mesh else { continue }
            let transform = node.transformMatrix(relativeTo: root)
            for model in mesh.contents.models {
                for part in model.parts {
                    for vertex in part.positions.elements {
                        let p = transform * SIMD4<Float>(vertex, 1)
                        points.append([p.x, p.y, p.z])
                    }
                }
            }
        }
        return points
    }()
    private var projection: (rotation: SIMD4<Float>, low: SIMD2<Float>, high: SIMD2<Float>)?
    private var highlight: (id: String, node: Entity, materials: [any RealityKit.Material])?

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
            picker = AtlasPicker(nodes: nodes, manifest: data)
        } else {
            manifest = nil
            nodes = [:]
            picker = nil
        }
        canClip = ClipMaterialController.applyClipMaterials(to: root, manifest: manifest, uniform: clip.shaderUniform)
        displayedClip = canClip ? clip : ClipPlaneState()
        for record in manifest?.structures ?? [] where nodes[record.entityName] != nil {
            opacityByID[record.id] = 1
        }
    }

    func pick(origin: SIMD3<Float>, direction: SIMD3<Float>) -> AtlasStructureRecord? {
        picker?.pick(origin: origin, direction: direction, clip: displayedClip, opacityByID: opacityByID)
    }

    func surfaceEvidence(origin: SIMD3<Float>, direction: SIMD3<Float>) -> AtlasPicker.SurfaceEvidence? {
        picker?.surfaceEvidence(origin: origin, direction: direction, clip: displayedClip, opacityByID: opacityByID)
    }

    /// Opacity before the shader clips individual fragments.
    func effectiveOpacity(for record: AtlasStructureRecord) -> Float {
        opacityByID[record.id] ?? 0
    }

    func networkAvailability(for id: String, layers: AtlasLayers, clip: ClipPlaneState) -> NetworkRecordAvailability {
        guard let record = selectableRecord(id: id),
              let mesh = nodes[record.entityName]?.components[ModelComponent.self]?.mesh else { return .missing }
        guard (effectiveLayers(layers).opacity[record.tier] ?? 1) > 0 else { return .hidden }
        guard canClip, clip.hasActiveClip else { return .visible }
        let uniform = clip.shaderUniform
        if networkClipCache?.uniform != uniform { networkClipCache = (uniform, [:]) }
        if let retained = networkClipCache?.retained[id] { return retained ? .visible : .clipped }
        let retained = Self.hasRetainedSurface(mesh, uniform: uniform)
        networkClipCache?.retained[id] = retained
        return retained ? .visible : .clipped
    }

    private func effectiveLayers(_ layers: AtlasLayers) -> AtlasLayers {
        // Surface-only atlases ignore the bulk shortcut, but still allow explicit edits.
        if layers.hiddenByExteriorToggle && manifest?.hasInterior == false { return AtlasLayers() }
        return layers
    }

    private static func hasRetainedSurface(_ mesh: MeshResource, uniform: SIMD4<Float>) -> Bool {
        let modes = Int(uniform.w)
        let bounds = mesh.bounds
        var intersectsCut = false
        for axis in 0..<3 {
            switch (modes >> (axis * 2)) & 3 {
            case 1:
                if bounds.min[axis] > uniform[axis] { return false }
                intersectsCut = intersectsCut || bounds.max[axis] > uniform[axis]
            case 2:
                if bounds.max[axis] < uniform[axis] { return false }
                intersectsCut = intersectsCut || bounds.min[axis] < uniform[axis]
            default:
                break
            }
        }
        guard intersectsCut else { return true }
        var retained = false
        func visit(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ c: SIMD3<Float>) {
            guard !retained else { return }
            let polygon = ExteriorLabelSampling.retainedPolygon([a, b, c], clip: uniform)
            guard polygon.count >= 3 else { return }
            for i in 1..<(polygon.count - 1) {
                if simd_length_squared(simd_cross(polygon[i] - polygon[0], polygon[i + 1] - polygon[0])) > 0 {
                    retained = true
                    return
                }
            }
        }
        for model in mesh.contents.models {
            for part in model.parts {
                if let indices = part.triangleIndices {
                    let vertices = part.positions.elements
                    indices.forEach { a, b, c in visit(vertices[Int(a)], vertices[Int(b)], vertices[Int(c)]) }
                } else {
                    part.positions.forEach(visit)
                }
                if retained { return true }
            }
        }
        return false
    }

    func selectableRecord(id: String) -> AtlasStructureRecord? {
        guard let record = manifest?.structures.first(where: { $0.id == id }),
              nodes[record.entityName] != nil else { return nil }
        return record
    }

    func selectedInnerLabelRecord(_ record: AtlasStructureRecord?) -> AtlasStructureRecord? {
        guard let record, let current = selectableRecord(id: record.id),
              !AtlasManifest.outerTiers.contains(current.tier),
              AnatomyCardAdapter.selected(recordID: current.id, isPreview: false) != nil else { return nil }
        return current
    }

    func exteriorLabelSamples(
        in viewport: CGRect, selectedInner: AtlasStructureRecord? = nil,
        project: (SIMD3<Float>) -> CGPoint?, ray: (CGPoint) -> AtlasRay?
    ) -> [String: [ExteriorLabelPlacement.Sample]] {
        guard let manifest, viewport.width > 0, viewport.height > 0 else { return [:] }
        var samples: [String: [ExteriorLabelPlacement.Sample]] = [:]
        let innerID = selectedInnerLabelRecord(selectedInner)?.id
        for record in manifest.structures
        where ExteriorLabelSampling.entityNames.contains(record.entityName) || record.id == innerID {
            let alpha = effectiveOpacity(for: record)
            guard alpha > 0, let node = nodes[record.entityName], node.isEnabledInHierarchy,
                  let mesh = node.components[ModelComponent.self]?.mesh else { continue }
            let transform = node.transformMatrix(relativeTo: nil)
            let eye = node.convert(position: lens.position(relativeTo: nil), from: nil)
            let anchors = ExteriorLabelSampling.anchors(
                mesh: mesh, clip: displayedClip.shaderUniform, eye: eye, doubleSided: canClip, viewport: viewport
            ) { local in
                let p = transform * SIMD4<Float>(local, 1)
                let world = SIMD3<Float>(p.x, p.y, p.z)
                guard world.z < lens.position.z, let point = project(world) else { return nil }
                return (point, world)
            }
            samples[record.id] = anchors.map { anchor in
                guard let tap = ray(anchor.point) else {
                    return .init(point: anchor.point, enabled: false, retained: true,
                                 inIsolationScope: true, visibleSurfaceID: nil, pickerID: nil)
                }
                return ExteriorLabelSampling.sample(
                    point: anchor.point, worldPoint: anchor.world, ray: tap,
                    evidence: surfaceEvidence(origin: tap.origin, direction: tap.direction),
                    effectiveOpacity: alpha, visible: true, retained: true, inIsolationScope: true
                )
            }
        }
        return samples
    }

    func canIsolate(_ record: AtlasStructureRecord, camera: BrainCameraState) -> Bool {
        guard let node = node(for: record.id) else { return false }
        return fit(node, camera: camera) != nil
    }

    func update(camera: BrainCameraState, clip: ClipPlaneState, layers: AtlasLayers,
                selected: AtlasStructureRecord? = nil, isolated: Bool = false, viewport: CGSize = .zero,
                surroundings: Float? = nil, network: AtlasNetworkVisibility? = nil) {
        if highlight?.id != selected?.id {
            setHighlight(selected?.id)
        }

        let framing = isolated && surroundings == nil && network == nil
            ? highlight.flatMap { fit($0.node, camera: camera) } : nil
        root.orientation = camera.rotation
        root.scale = .init(repeating: framing?.scale ?? camera.effectiveScale)
        root.position = framing?.translation ?? .zero
        updateLens(viewport: viewport, rotation: camera.rotation, isolated: framing != nil)
        if canClip, displayedClip != clip {
            displayedClip = clip
            ClipMaterialController.updateUniform(clip.shaderUniform, on: root)
        }

        guard let manifest else { return }
        let next = AtlasVisibility(
            layers: effectiveLayers(layers),
            selectedID: highlight?.id,
            surroundings: surroundings.map { min(1, max(0, $0)) },
            isolatedID: framing == nil ? nil : highlight?.id,
            network: network
        )
        guard visibility != next else { return }
        visibility = next
        for record in manifest.structures {
            let alpha = next.opacity(for: record)
            guard opacityByID[record.id] != alpha, let node = nodes[record.entityName] else { continue }
            opacityByID[record.id] = alpha
            node.isEnabled = alpha > 0
            if alpha > 0 && alpha < 1 {
                node.components.set(OpacityComponent(opacity: alpha))
            } else {
                node.components.remove(OpacityComponent.self)
            }
        }
    }

    private func updateLens(viewport: CGSize, rotation: simd_quatf, isolated: Bool) {
        let width = Double(viewport.width), height = Double(viewport.height)
        guard width > 0, height > 0, width.isFinite, height.isFinite else { return }
        // Adjust focal length, not model depth. This scales every projected
        // point equally and keeps deliberate pinch and isolation independent.
        let focal = min(width, height) / (2 * tan(11 * Double.pi / 180))
        var multiplier = 1.0
        if !isolated {
            if projection?.rotation != rotation.vector {
                let matrix = simd_float3x3(rotation)
                let distance = lens.position.z
                var low = SIMD2<Float>(repeating: .infinity)
                var high = -low
                for vertex in referenceVertices {
                    let p = matrix * vertex
                    let point = SIMD2<Float>(p.x, -p.y) / (distance - p.z)
                    low = simd_min(low, point)
                    high = simd_max(high, point)
                }
                projection = (rotation.vector, low, high)
            }
            if let projection {
                multiplier = WholeBrainFraming.resolve(
                    width: width, height: height,
                    minX: Double(projection.low.x) * focal, maxX: Double(projection.high.x) * focal,
                    minY: Double(projection.low.y) * focal, maxY: Double(projection.high.y) * focal,
                    margin: 12
                )?.multiplier ?? 1
            }
        }
        // The render surface can extend vertically beyond the gesture area.
        // Width is unchanged, so a horizontal angle preserves the desired scale.
        lens.camera.fieldOfViewOrientation = .horizontal
        lens.camera.fieldOfViewInDegrees = Float(360 / Double.pi * atan(width / (2 * focal * multiplier)))
    }

    private func node(for id: String) -> Entity? {
        guard let record = manifest?.structures.first(where: { $0.id == id }) else { return nil }
        return nodes[record.entityName]
    }

    private func fit(_ node: Entity, camera: BrainCameraState) -> InspectionFit? {
        let bounds = node.visualBounds(relativeTo: root)
        return InspectionFit(center: bounds.center, extents: bounds.extents, camera: camera)
    }

    private func setHighlight(_ id: String?) {
        if let previous = highlight, var model = previous.node.components[ModelComponent.self] {
            model.materials = previous.materials
            previous.node.components.set(model)
            // The cut may have moved while this node was highlighted.
            if canClip {
                ClipMaterialController.updateUniform(displayedClip.shaderUniform, on: previous.node)
            }
        }
        highlight = nil
        guard let id, let node = node(for: id), var model = node.components[ModelComponent.self] else { return }
        highlight = (id, node, model.materials)
        if var material = model.materials.first as? CustomMaterial {
            material.baseColor = .init(tint: .systemYellow)
            model.materials[0] = material
        } else {
            var material = model.materials.first as? PhysicallyBasedMaterial ?? PhysicallyBasedMaterial()
            material.baseColor = .init(tint: .systemYellow)
            model.materials = [material]
        }
        node.components.set(model)
    }
}
