import CoreGraphics
import RealityKit
import simd

@MainActor
enum ExteriorLabelSampling {
    nonisolated static let entityNames: Set<String> = [
        "LeftHemisphere", "RightHemisphere", "Cerebellum", "BrainstemShell"
    ]

    typealias Anchor = (point: CGPoint, world: SIMD3<Float>)

    private struct Candidate {
        let anchor: Anchor
        let depth: Float
    }

    static func anchors(
        mesh: MeshResource, clip: SIMD4<Float>, eye: SIMD3<Float>, doubleSided: Bool, viewport: CGRect,
        project: (SIMD3<Float>) -> Anchor?
    ) -> [Anchor] {
        var candidates: [Candidate] = []
        var bounds: CGRect = .null
        let modes = Int(clip.w)
        func visit(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ c: SIMD3<Float>) {
            let normal = simd_cross(b - a, c - a)
            guard simd_length_squared(normal) > 0,
                  doubleSided || simd_dot(normal, eye - a) > 0 else { return }
            func append(_ centre: SIMD3<Float>) {
                guard let anchor = project(centre), viewport.contains(anchor.point) else { return }
                candidates.append(Candidate(anchor: anchor, depth: simd_distance_squared(eye, centre)))
                bounds = bounds.union(CGRect(origin: anchor.point, size: .zero))
            }
            if modes == 0 {
                append((a + b + c) / 3)
                return
            }
            let polygon = retainedPolygon([a, b, c], clip: clip)
            guard polygon.count >= 3 else { return }
            for i in 1..<(polygon.count - 1) {
                let u = polygon[0], v = polygon[i], w = polygon[i + 1]
                guard simd_length_squared(simd_cross(v - u, w - u)) > 0 else { continue }
                append((u + v + w) / 3)
            }
        }
        for model in mesh.contents.models {
            for part in model.parts {
                if let indices = part.triangleIndices {
                    let vertices = part.positions.elements
                    indices.forEach { a, b, c in
                        visit(vertices[Int(a)], vertices[Int(b)], vertices[Int(c)])
                    }
                } else {
                    part.positions.forEach(visit)
                }
            }
        }
        func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat {
            let dx = a.x - b.x, dy = a.y - b.y
            return dx * dx + dy * dy
        }
        guard !candidates.isEmpty else { return [] }
        let centre = CGPoint(x: bounds.midX, y: bounds.midY)
        func ranked(around point: CGPoint, farthest: Bool, among choices: [Candidate]) -> Candidate? {
            choices.min { a, b in
                let da = distance(a.anchor.point, point), db = distance(b.anchor.point, point)
                if da == db { return a.depth < b.depth }
                return farthest ? da > db : da < db
            }
        }
        guard let primary = ranked(around: centre, farthest: false, among: candidates) else { return [] }
        let point = primary.anchor.point
        if let alternate = ranked(around: point, farthest: true, among: candidates),
           alternate.anchor.point != point {
            return [primary.anchor, alternate.anchor]
        }
        return [primary.anchor]
    }

    /// Intersect a triangle with the same retained half-spaces as the clip shader.
    static func retainedPolygon(_ triangle: [SIMD3<Float>], clip: SIMD4<Float>) -> [SIMD3<Float>] {
        var polygon = triangle
        for axis in 0..<3 {
            let mode = (Int(clip.w) >> (2 * axis)) & 3
            guard mode == 1 || mode == 2 else { continue }
            guard var previous = polygon.last else { return [] }
            var retained: [SIMD3<Float>] = []
            func distance(_ point: SIMD3<Float>) -> Float {
                mode == 1 ? clip[axis] - point[axis] : point[axis] - clip[axis]
            }
            var previousDistance = distance(previous)
            for point in polygon {
                let nextDistance = distance(point)
                if (previousDistance >= 0) != (nextDistance >= 0) {
                    let t = previousDistance / (previousDistance - nextDistance)
                    var boundary = previous + t * (point - previous)
                    boundary[axis] = clip[axis]
                    retained.append(boundary)
                }
                if nextDistance >= 0 { retained.append(point) }
                previous = point
                previousDistance = nextDistance
            }
            polygon = retained
        }
        return polygon
    }

    /// Scene handoff for each record: project the barycentre of each nondegenerate
    /// rendered, retained triangle fragment in front of the camera into workspace points.
    /// Among points inside the viewport, choose the one nearest the centre of
    /// their bounding rectangle, then the distinct point farthest from the first
    /// if available. Prefer the nearer surface when projected distances tie,
    /// then break ties by mesh, part, triangle and fragment
    /// order. The rectangle centre itself is never treated as a surface hit.
    /// Call this separately for primary then alternate, preserving that order.
    ///
    /// Use one displayed update for the projected point, shifted tap ray, clipped
    /// evidence and effective record opacity. The scene must independently confirm
    /// that the candidate is rendered at this point and discard stale updates.
    static func sample(
        point: CGPoint, worldPoint: SIMD3<Float>, ray: AtlasRay,
        evidence: AtlasPicker.SurfaceEvidence?, effectiveOpacity: Float,
        visible: Bool, retained: Bool, inIsolationScope: Bool
    ) -> ExteriorLabelPlacement.Sample {
        // Keep rejected candidates in place so the alternate retains index 1.
        // Placement compares both original IDs with the candidate record.
        let enabled = effectiveOpacity > 0 && effectiveOpacity <= 1
        var surfaceID: String?
        if enabled, visible, retained, inIsolationScope,
           point.x.isFinite, point.y.isFinite, ray.direction != .zero,
           let evidence, evidence.t.isFinite, evidence.t > 0 {
            // Keep the ray's original scale. Allow one micrometre of Float
            // roundoff in world space, including lateral and depth error.
            let hit = ray.origin + ray.direction * evidence.t
            let error = simd_distance(hit, worldPoint)
            if error.isFinite, error <= 1e-6 {
                surfaceID = evidence.frontmost.id
            }
        }
        return .init(point: point, enabled: enabled, retained: retained,
                     inIsolationScope: inIsolationScope, visibleSurfaceID: surfaceID,
                     pickerID: evidence?.picked.id)
    }
}
