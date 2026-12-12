import Foundation
import simd

struct ClipAxisState: Equatable, Sendable {
    var isEnabled: Bool = false
    var positionMm: Float = 0.0
    var flipDirection: Bool = false
}

struct ClipPlaneState: Equatable, Sendable {
    static let defaultBounds = AtlasBoundsMniMm(
        min: [-85.0, -120.0, -75.0],
        max: [85.0, 85.0, 90.0]
    )

    var boundsMniMm: AtlasBoundsMniMm = ClipPlaneState.defaultBounds
    var sagittal = ClipAxisState() // MNI X (Left - / Right +)
    var coronal = ClipAxisState()  // MNI Y (Posterior - / Anterior +)
    var axial = ClipAxisState()    // MNI Z (Inferior - / Superior +)

    var hasActiveClip: Bool {
        sagittal.isEnabled || coronal.isEnabled || axial.isEnabled
    }

    var sagittalRangeMm: ClosedRange<Float> {
        axisRange(index: 0, fallback: -85.0...85.0)
    }

    var coronalRangeMm: ClosedRange<Float> {
        axisRange(index: 1, fallback: -120.0...85.0)
    }

    var axialRangeMm: ClosedRange<Float> {
        axisRange(index: 2, fallback: -75.0...90.0)
    }

    mutating func updateBounds(_ newBounds: AtlasBoundsMniMm) {
        guard newBounds.isValid else { return }
        boundsMniMm = newBounds
        sagittal.positionMm = Self.clamp(sagittal.positionMm, to: sagittalRangeMm)
        coronal.positionMm = Self.clamp(coronal.positionMm, to: coronalRangeMm)
        axial.positionMm = Self.clamp(axial.positionMm, to: axialRangeMm)
    }

    mutating func reset() {
        let center = boundsMniMm.centerMniMm
        sagittal = ClipAxisState(isEnabled: false, positionMm: center.x, flipDirection: false)
        coronal = ClipAxisState(isEnabled: false, positionMm: center.y, flipDirection: false)
        axial = ClipAxisState(isEnabled: false, positionMm: center.z, flipDirection: false)
    }

    /// Packed uniform for `brainClipSurface` Metal shader:
    /// - x/y/z: thresholds in RealityKit model meters (using det = +1 MNI -> RK transform)
    /// - w: bit-packed 2-bit axis modes (bits 0..1 = RK X, bits 2..3 = RK Y, bits 4..5 = RK Z)
    var shaderUniform: SIMD4<Float> {
        let clampedMni = SIMD3<Float>(
            Self.clamp(sagittal.positionMm, to: sagittalRangeMm),
            Self.clamp(coronal.positionMm, to: coronalRangeMm),
            Self.clamp(axial.positionMm, to: axialRangeMm)
        )
        let rkThreshold = AtlasManifest.mniMmToRealityKitMeters(clampedMni)

        // Because RK.x = -MNI.x * 0.001 reverses sign, keeping MNI_x <= thresh means RK_x >= rkThreshold.x (mode 2).
        let modeX: Int
        if !sagittal.isEnabled {
            modeX = 0
        } else {
            modeX = sagittal.flipDirection ? 1 : 2
        }

        // RK.y = +MNI.z * 0.001 (Axial): keeping MNI_z <= thresh means RK_y <= rkThreshold.y (mode 1).
        let modeY: Int
        if !axial.isEnabled {
            modeY = 0
        } else {
            modeY = axial.flipDirection ? 2 : 1
        }

        // RK.z = +MNI.y * 0.001 (Coronal): keeping MNI_y <= thresh means RK_z <= rkThreshold.z (mode 1).
        let modeZ: Int
        if !coronal.isEnabled {
            modeZ = 0
        } else {
            modeZ = coronal.flipDirection ? 2 : 1
        }

        let packedFlags = modeX | (modeY << 2) | (modeZ << 4)
        return SIMD4<Float>(rkThreshold.x, rkThreshold.y, rkThreshold.z, Float(packedFlags))
    }

    private func axisRange(index: Int, fallback: ClosedRange<Float>) -> ClosedRange<Float> {
        guard boundsMniMm.isValid else { return fallback }
        let lo = boundsMniMm.min[index]
        let hi = boundsMniMm.max[index]
        return lo < hi ? lo...hi : fallback
    }

    static func clamp(_ value: Float, to range: ClosedRange<Float>) -> Float {
        min(max(value, range.lowerBound), range.upperBound)
    }
}
