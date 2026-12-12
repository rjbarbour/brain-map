import RealityKit
import simd

/// The atlas exports one mesh per named structure with model-space vertices in meters.
/// Read triangle buffers only on a tap, after rejecting meshes by their bounding box.
@MainActor
final class AtlasPicker {
    private let targets: [(Entity, AtlasStructureRecord)]

    init(nodes: [String: Entity], manifest: AtlasManifest) {
        // Keep manifest order so exact ties consistently select the first record.
        targets = manifest.structures.compactMap { record in
            guard let entity = nodes[record.entityName] else { return nil }
            return (entity, record)
        }
    }

    func pick(
        origin: SIMD3<Float>, direction: SIMD3<Float>,
        clip: ClipPlaneState, opacity: [String: Float]
    ) -> AtlasStructureRecord? {
        guard origin.x.isFinite, origin.y.isFinite, origin.z.isFinite,
              direction.x.isFinite, direction.y.isFinite, direction.z.isFinite,
              direction != .zero else { return nil }

        typealias Hit = (distance: Float, record: AtlasStructureRecord)
        var solid: Hit?
        var ghost: Hit?
        let uniform = clip.shaderUniform
        for (entity, record) in targets {
            let alpha = opacity[record.tier] ?? 1
            guard alpha > 0, entity.isEnabledInHierarchy,
                  let mesh = entity.components[ModelComponent.self]?.mesh else { continue }
            if alpha < 1, solid != nil { continue }

            // Transform both endpoints so ray parameters remain comparable after zoom.
            let start = entity.convert(position: origin, from: nil)
            let end = entity.convert(position: origin + direction, from: nil)
            let ray = AtlasRay(origin: start, direction: end - start)
            guard ray.intersects(mesh.bounds) else { continue }
            let limit = (alpha < 1 ? ghost : solid)?.distance ?? .infinity
            if let distance = ray.nearestHit(mesh, before: limit, clip: uniform) {
                if alpha < 1 {
                    ghost = (distance, record)
                } else {
                    solid = (distance, record)
                }
            }
        }
        return (solid ?? ghost)?.record
    }
}

struct AtlasRay {
    let origin: SIMD3<Float>
    let direction: SIMD3<Float>

    func intersects(_ bounds: BoundingBox) -> Bool {
        var near: Float = 0
        var far: Float = .infinity
        for axis in 0..<3 {
            let lower = bounds.min[axis] - origin[axis]
            let upper = bounds.max[axis] - origin[axis]
            let d = direction[axis]
            if d == 0 {
                if lower > 0 || upper < 0 { return false }
                continue
            }
            near = max(near, min(lower / d, upper / d))
            far = min(far, max(lower / d, upper / d))
            if near > far { return false }
        }
        return true
    }

    @MainActor
    fileprivate func nearestHit(_ mesh: MeshResource, before limit: Float, clip: SIMD4<Float>) -> Float? {
        var best = limit
        for model in mesh.contents.models {
            for part in model.parts {
                if let hit = nearestHit(positions: part.positions, indices: part.triangleIndices,
                                        before: best, clip: clip) {
                    best = hit
                }
            }
        }
        return best < limit ? best : nil
    }

    func nearestHit(
        positions: MeshBuffers.Positions, indices: MeshBuffers.TriangleIndices?,
        before limit: Float, clip: SIMD4<Float>
    ) -> Float? {
        var best = limit
        func visit(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ c: SIMD3<Float>) {
            if let t = intersection(a, b, c, clip: clip), t < best { best = t }
        }
        if let indices {
            let vertices = positions.elements
            indices.forEach { a, b, c in
                visit(vertices[Int(a)], vertices[Int(b)], vertices[Int(c)])
            }
        } else {
            positions.forEach(visit)
        }
        return best < limit ? best : nil
    }

    /// Double-sided Möller–Trumbore intersection. Discard fragments exactly as
    /// brainClipSurface does so a cut can expose the back wall or a deeper mesh.
    func intersection(
        _ a: SIMD3<Float>, _ b: SIMD3<Float>, _ c: SIMD3<Float>, clip: SIMD4<Float>
    ) -> Float? {
        let ab = b - a, ac = c - a
        let h = simd_cross(direction, ac)
        let det = simd_dot(ab, h)
        guard det != 0 else { return nil }
        let s = origin - a
        let u = simd_dot(s, h) / det
        guard u >= 0, u <= 1 else { return nil }
        let q = simd_cross(s, ab)
        let v = simd_dot(direction, q) / det
        guard v >= 0, u + v <= 1 else { return nil }
        let t = simd_dot(ac, q) / det
        guard t > 0, t.isFinite else { return nil }

        let point = a + ab * u + ac * v
        for axis in 0..<3 {
            let mode = (Int(clip.w) >> (2 * axis)) & 3
            if mode == 1 && point[axis] > clip[axis] { return nil }
            if mode == 2 && point[axis] < clip[axis] { return nil }
        }
        return t
    }
}
