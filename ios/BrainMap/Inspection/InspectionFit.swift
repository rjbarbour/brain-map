import simd

/// Scale and translation for the root, applied with the camera's current rotation.
struct InspectionFit: Sendable {
    let scale: Float
    let translation: SIMD3<Float>

    /// Bounds are root-relative, in metres. Return nil to keep the context view.
    init?(center: SIMD3<Float>, extents: SIMD3<Float>, camera: BrainCameraState) {
        guard Self.isFinite(center), Self.isFinite(extents), extents.min() >= 0 else {
            return nil
        }

        // Clamping pitch and zoom can conceal nonfinite input.
        guard camera.yaw.isFinite, camera.pitch.isFinite, camera.scale.isFinite,
              camera.dragYaw.isFinite, camera.dragPitch.isFinite, camera.magnifyScale.isFinite,
              camera.effectiveYaw.isFinite else {
            return nil
        }

        let longestSide = extents.max()
        guard longestSide > 0 else { return nil }

        // Frame the longest side at 14 cm before zoom, limiting enlargement below 0.1 mm.
        let scale = camera.effectiveScale * 0.14 / max(0.0001, longestSide)
        let translation = -camera.rotation.act(center * scale)
        guard scale.isFinite, scale > 0, Self.isFinite(translation) else { return nil }

        self.scale = scale
        self.translation = translation
    }

    private static func isFinite(_ vector: SIMD3<Float>) -> Bool {
        vector.x.isFinite && vector.y.isFinite && vector.z.isFinite
    }
}
