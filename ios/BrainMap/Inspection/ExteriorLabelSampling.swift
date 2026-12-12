import CoreGraphics
import simd

@MainActor
enum ExteriorLabelSampling {
    /// Scene handoff for each record: project the barycentre of each nondegenerate
    /// retained triangle fragment in front of the camera into workspace points.
    /// Among points inside the viewport, choose the one nearest the centre of
    /// their bounding rectangle, then the distinct point farthest from the first
    /// if available. Break distance ties by mesh, part, triangle and fragment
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
