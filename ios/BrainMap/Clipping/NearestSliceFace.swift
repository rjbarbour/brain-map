import simd

enum NearestSliceFace {
    /// Proposes an exterior plane that keeps the far side as the cut advances.
    static func resolve(
        camera: BrainCameraState, clip: ClipPlaneState
    ) -> (axis: ClipAxis, state: ClipAxisState)? {
        // The lens is on +Z. Undo the model rotation, then express the direction in MNI axes.
        let viewer = camera.rotation.inverse.act(SIMD3<Float>(0, 0, 1))
        let mni = SIMD3<Float>(-viewer.x, viewer.z, viewer.y)
        guard mni.x.isFinite, mni.y.isFinite, mni.z.isFinite else { return nil }

        let largest = max(abs(mni.x), abs(mni.y), abs(mni.z))
        guard largest > 0 else { return nil }

        // Break ties in X, Y, Z order against one maximum to avoid chained near-ties.
        let tolerance: Float = 1e-6
        let axis: ClipAxis
        let component: Float
        let range: ClosedRange<Float>
        if largest - abs(mni.x) <= tolerance {
            (axis, component, range) = (.sagittal, mni.x, clip.sagittalRangeMm)
        } else if largest - abs(mni.y) <= tolerance {
            (axis, component, range) = (.coronal, mni.y, clip.coronalRangeMm)
        } else {
            (axis, component, range) = (.axial, mni.z, clip.axialRangeMm)
        }

        let startAtLowerBound = component < 0
        return (axis, ClipAxisState(
            isEnabled: true,
            positionMm: startAtLowerBound ? range.lowerBound : range.upperBound,
            flipDirection: startAtLowerBound
        ))
    }
}
