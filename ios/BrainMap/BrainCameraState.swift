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

    var yaw: Float
    var pitch: Float
    var scale: Float
    var dragYaw: Float = 0
    var dragPitch: Float = 0
    var magnifyScale: Float = 1.0

    init(preset: CameraPreset = .reset) {
        self.yaw = preset.yaw
        self.pitch = Self.clampPitch(preset.pitch)
        self.scale = Self.clampScale(preset.scale)
    }

    var effectiveYaw: Float {
        yaw + dragYaw
    }

    var effectivePitch: Float {
        Self.clampPitch(pitch + dragPitch)
    }

    var effectiveScale: Float {
        Self.clampScale(scale * magnifyScale)
    }

    var rotation: simd_quatf {
        let qYaw = simd_quatf(angle: effectiveYaw, axis: SIMD3<Float>(0, 1, 0))
        let qPitch = simd_quatf(angle: effectivePitch, axis: SIMD3<Float>(1, 0, 0))
        return qYaw * qPitch
    }

    mutating func apply(_ preset: CameraPreset) {
        yaw = preset.yaw
        pitch = Self.clampPitch(preset.pitch)
        scale = Self.clampScale(preset.scale)
        dragYaw = 0
        dragPitch = 0
        magnifyScale = 1.0
    }

    mutating func updateDrag(translationWidth: Float, translationHeight: Float, sensitivity: Float = 0.012) {
        dragYaw = translationWidth * sensitivity
        dragPitch = translationHeight * sensitivity
    }

    mutating func commitDrag() {
        yaw += dragYaw
        pitch = Self.clampPitch(pitch + dragPitch)
        dragYaw = 0
        dragPitch = 0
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
