import Foundation
import XCTest
@testable import BrainMap

final class NearestSliceFaceTests: XCTestCase {
    private let clip = ClipPlaneState(boundsMniMm: AtlasBoundsMniMm(
        min: [-72, -113, -64], max: [90, 83, 92]
    ))

    private func camera(yaw: Float = 0, pitch: Float = 0) -> BrainCameraState {
        var camera = BrainCameraState(preset: .front)
        camera.yaw = yaw
        camera.pitch = pitch
        return camera
    }

    func testExteriorCutsRemoveOnlyTheNearEndpointAfterOneMillimetre() throws {
        try checkCut(camera(), .coronal, near: 83, far: -113, flip: false,
                     flags: 16, rkAxis: 2, exterior: 0.083, inward: 0.082)
        try checkCut(camera(yaw: .pi), .coronal, near: -113, far: 83, flip: true,
                     flags: 32, rkAxis: 2, exterior: -0.113, inward: -0.112)
        try checkCut(camera(yaw: -.pi / 2), .sagittal, near: -72, far: 90, flip: true,
                     flags: 1, rkAxis: 0, exterior: 0.072, inward: 0.071)
        try checkCut(camera(yaw: .pi / 2), .sagittal, near: 90, far: -72, flip: false,
                     flags: 2, rkAxis: 0, exterior: -0.090, inward: -0.089)
        try checkCut(camera(pitch: 1.35), .axial, near: 92, far: -64, flip: false,
                     flags: 4, rkAxis: 1, exterior: 0.092, inward: 0.091)
        try checkCut(camera(pitch: -1.35), .axial, near: -64, far: 92, flip: true,
                     flags: 8, rkAxis: 1, exterior: -0.064, inward: -0.063)
    }

    private func checkCut(
        _ camera: BrainCameraState, _ axis: ClipAxis, near: Float, far: Float, flip: Bool,
        flags: Float, rkAxis: Int, exterior: Float, inward: Float,
        file: StaticString = #filePath, line: UInt = #line
    ) throws {
        let result = try XCTUnwrap(NearestSliceFace.resolve(camera: camera, clip: clip), file: file, line: line)
        XCTAssertEqual(result.axis, axis, file: file, line: line)
        XCTAssertTrue(result.state.isEnabled, file: file, line: line)
        XCTAssertEqual(result.state.positionMm, near, file: file, line: line)
        XCTAssertEqual(result.state.flipDirection, flip, file: file, line: line)

        var copy = clip
        let plane: WritableKeyPath<ClipPlaneState, ClipAxisState>
        switch result.axis {
        case .sagittal: plane = \.sagittal
        case .coronal: plane = \.coronal
        case .axial: plane = \.axial
        }
        copy[keyPath: plane] = result.state
        let initial = copy.shaderUniform
        XCTAssertEqual(initial.w, flags, file: file, line: line)
        XCTAssertEqual(initial[rkAxis], exterior, accuracy: 1e-7, file: file, line: line)

        let moved = near + (flip ? 1 : -1)
        copy[keyPath: plane].positionMm = moved
        let shifted = copy.shaderUniform
        XCTAssertEqual(shifted.w, flags, file: file, line: line)
        XCTAssertEqual(shifted[rkAxis], inward, accuracy: 1e-7, file: file, line: line)

        // Compare the existing picker's packed clipping decisions with the literal MNI half-space.
        for point in [near, moved, far] {
            let keptInitially = flip ? point >= near : point <= near
            let keptAfterMove = flip ? point >= moved : point <= moved
            let meters = (rkAxis == 0 ? -point : point) * 0.001
            XCTAssertEqual(visible(meters, on: rkAxis, clip: initial), keptInitially, file: file, line: line)
            XCTAssertEqual(visible(meters, on: rkAxis, clip: shifted), keptAfterMove, file: file, line: line)
        }
    }

    // A triangle parallel to the plane keeps its tested coordinate exact at equality.
    private func visible(_ meters: Float, on axis: Int, clip: SIMD4<Float>) -> Bool {
        var center = SIMD3<Float>.zero
        center[axis] = meters
        var normal = SIMD3<Float>.zero
        normal[axis] = 1
        var u = SIMD3<Float>.zero
        var v = SIMD3<Float>.zero
        u[(axis + 1) % 3] = 0.001
        v[(axis + 2) % 3] = 0.001
        let ray = AtlasRay(origin: center + normal, direction: -normal)
        return ray.intersection(center - u - v, center + u - v, center + v, clip: clip) != nil
    }

    private func checkFace(
        _ camera: BrainCameraState, _ axis: ClipAxis, _ mm: Float, flip: Bool = false,
        file: StaticString = #filePath, line: UInt = #line
    ) throws {
        let result = try XCTUnwrap(NearestSliceFace.resolve(camera: camera, clip: clip), file: file, line: line)
        XCTAssertEqual(result.axis, axis, file: file, line: line)
        XCTAssertEqual(result.state, ClipAxisState(isEnabled: true, positionMm: mm, flipDirection: flip),
                       file: file, line: line)
    }

    func testTiesPreferAnatomicalXThenYThenZ() throws {
        try checkFace(camera(yaw: .pi / 4), .sagittal, 90)
        try checkFace(camera(yaw: -.pi / 4), .sagittal, -72, flip: true)
        try checkFace(camera(pitch: .pi / 4), .coronal, 83)
        try checkFace(camera(pitch: -.pi / 4), .coronal, 83)
        let yaw = asin(1 / sqrt(Float(3)))
        try checkFace(camera(yaw: yaw, pitch: .pi / 4), .sagittal, 90)
        try checkFace(camera(yaw: -yaw, pitch: .pi / 4), .sagittal, -72, flip: true)
    }

    func testNearTiesUseToleranceRelativeToGlobalMaximum() throws {
        try checkFace(camera(yaw: .pi / 4 - 0.001), .coronal, 83)
        try checkFace(camera(yaw: .pi / 4 + 0.001), .sagittal, 90)
        try checkFace(camera(yaw: .pi / 4 - 0.0000003), .sagittal, 90)
        try checkFace(camera(yaw: .pi / 4 - 0.000001), .coronal, 83)
        // X < Y < Z with adjacent gaps around 0.7e-6. Only Y is within 1e-6 of Z.
        try checkFace(camera(yaw: 0.6154789, pitch: 0.7853988), .coronal, 83)
    }

    func testPresetsCombinedRotationAndWrapping() throws {
        try checkFace(BrainCameraState(preset: .top), .axial, 92)
        try checkFace(camera(yaw: .pi / 6, pitch: .pi / 6), .coronal, 83)
        try checkFace(camera(yaw: 2 * .pi), .coronal, 83)
        try checkFace(camera(yaw: -2 * .pi), .coronal, 83)
    }

    func testLiveDragUsesClampedPitchAndMatchesCommittedOrientation() throws {
        var view = camera()
        view.updateDrag(translationWidth: -.pi / 2, translationHeight: 0, sensitivity: 1)
        try checkFace(view, .sagittal, -72, flip: true)
        view.commitDrag()
        try checkFace(view, .sagittal, -72, flip: true)

        view.apply(.front)
        view.updateDrag(translationWidth: 0, translationHeight: .pi, sensitivity: 1)
        try checkFace(view, .axial, 92)
        view.commitDrag()
        try checkFace(view, .axial, 92)
    }

    func testZoomExtremesDoNotChangeTheFace() throws {
        var view = camera(yaw: .pi / 2)
        for scale in [BrainCameraState.scaleRange.lowerBound, BrainCameraState.scaleRange.upperBound] {
            view.scale = scale
            try checkFace(view, .sagittal, 90)
        }
    }

    func testFractionalBoundsAndExistingCutsLeaveInputsUntouched() throws {
        var cuts = ClipPlaneState(boundsMniMm: AtlasBoundsMniMm(
            min: [-72.25, -113.75, -64.5], max: [90.75, 83.5, 92.25]
        ))
        cuts.coronal = ClipAxisState(isEnabled: true, positionMm: 12, flipDirection: true)
        cuts.sagittal = ClipAxisState(isEnabled: true, positionMm: 20)
        let original = cuts
        let view = camera(yaw: -.pi / 2)
        let originalCamera = view
        let result = try XCTUnwrap(NearestSliceFace.resolve(camera: view, clip: cuts))
        XCTAssertEqual(result.axis, .sagittal)
        XCTAssertEqual(result.state, ClipAxisState(isEnabled: true, positionMm: -72.25, flipDirection: true))
        let front = try XCTUnwrap(NearestSliceFace.resolve(camera: camera(), clip: cuts))
        XCTAssertEqual(front.axis, .coronal)
        XCTAssertEqual(front.state, ClipAxisState(isEnabled: true, positionMm: 83.5, flipDirection: false))
        XCTAssertEqual(cuts, original)
        XCTAssertEqual(view, originalCamera)
    }

    func testNonfiniteYawHasNoRecommendation() {
        for yaw in [Float.nan, .infinity, -.infinity] {
            XCTAssertNil(NearestSliceFace.resolve(camera: camera(yaw: yaw), clip: clip))
        }
    }
}
