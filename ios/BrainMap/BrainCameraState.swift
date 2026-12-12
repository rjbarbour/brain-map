import simd

enum CameraPreset: String, CaseIterable, Identifiable, Equatable, Sendable {
    case front = "Front"
    case left = "Left"
    case top = "Top"
    case reset = "Reset"

    var id: String { rawValue }

    var yaw: Float {
        switch self {
        case .front: return 0.0
        case .left: return -Float.pi / 2.0  // MNI left maps to RealityKit +X.
        case .top: return 0.0
        case .reset: return 0.45
        }
    }

    var pitch: Float {
        switch self {
        case .front: return 0.0
        case .left: return 0.0
        case .top: return 1.35
        case .reset: return -0.18
        }
    }

    var scale: Float {
        1.0
    }
}

struct BrainCameraState: Equatable, Sendable {
    static let pitchRange: ClosedRange<Float> = -1.35...1.35
    static let scaleRange: ClosedRange<Float> = 0.5...2.5

    // Direct angle assignments seed an absolute pose. After orbiting, these
    // angles track travel while the quaternion retains the order of turns.
    var yaw: Float { didSet { orbitVector = nil } }
    var pitch: Float { didSet { orbitVector = nil } }
    var scale: Float
    var dragYaw: Float = 0 { didSet { orbitVector = nil } }
    var dragPitch: Float = 0 { didSet { orbitVector = nil } }
    var magnifyScale: Float = 1.0

    private var orbitVector: SIMD4<Float>?
    private var previousTranslation = SIMD2<Float>.zero
    private var invalidDragSample = false

    init(preset: CameraPreset = .reset) {
        self.yaw = preset.yaw
        self.pitch = Self.clampPitch(preset.pitch)
        self.scale = Self.clampScale(preset.scale)
    }

    var effectiveYaw: Float {
        // InspectionFit rejects nonfinite live input. Keep the last valid
        // angles and orientation intact for rendering and the next sample.
        invalidDragSample ? .nan : yaw + dragYaw
    }

    var effectivePitch: Float {
        Self.clampPitch(pitch + dragPitch)
    }

    var effectiveScale: Float {
        Self.clampScale(scale * magnifyScale)
    }

    var rotation: simd_quatf {
        if let orbitVector { return simd_quatf(vector: orbitVector) }
        let qYaw = simd_quatf(angle: yaw + dragYaw, axis: SIMD3<Float>(0, 1, 0))
        let qPitch = simd_quatf(angle: effectivePitch, axis: SIMD3<Float>(1, 0, 0))
        return qYaw * qPitch
    }

    mutating func apply(_ preset: CameraPreset) {
        self = Self(preset: preset)
    }

    mutating func updateDrag(translationWidth: Float, translationHeight: Float, sensitivity: Float = 0.012) {
        // SwiftUI supplies cumulative points. Consume even blocked movement
        // so the first inward sample at a tilt limit immediately reverses.
        let translation = SIMD2(translationWidth, translationHeight)
        let delta = (translation - previousTranslation) * sensitivity
        guard delta.x.isFinite, delta.y.isFinite else {
            invalidDragSample = true
            return
        }

        let currentPitch = effectivePitch
        let nextPitch = Self.clampPitch(currentPitch + delta.y)
        let turn = SIMD3<Float>(nextPitch - currentPitch, delta.x, 0)
        let angle = simd_length(turn)
        invalidDragSample = !angle.isFinite
        guard !invalidDragSample else { return }
        previousTranslation = translation
        guard angle > 0 else { return }

        // Pre-multiply in screen space. A diagonal sample is one turn about
        // the combined screen axes, so retracing it also inverts the turn.
        let increment = simd_quatf(angle: angle, axis: turn / angle)
        let updated = simd_normalize(increment * rotation)
        dragYaw += delta.x
        dragPitch = nextPitch - pitch
        orbitVector = updated.vector
    }

    mutating func commitDrag() {
        let pose = orbitVector
        invalidDragSample = false
        yaw = effectiveYaw
        pitch = effectivePitch
        dragYaw = 0
        dragPitch = 0
        previousTranslation = .zero
        orbitVector = pose
    }

    mutating func updateMagnification(_ magnification: Float) {
        magnifyScale = magnification
    }

    mutating func commitMagnification() {
        scale = effectiveScale
        magnifyScale = 1.0
    }

    static func clampPitch(_ value: Float) -> Float {
        min(max(value, pitchRange.lowerBound), pitchRange.upperBound)
    }

    static func clampScale(_ value: Float) -> Float {
        min(max(value, scaleRange.lowerBound), scaleRange.upperBound)
    }
}
