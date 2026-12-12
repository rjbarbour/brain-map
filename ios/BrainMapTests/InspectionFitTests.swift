import XCTest
import simd
@testable import BrainMap

final class InspectionFitTests: XCTestCase {
    private let front = BrainCameraState(preset: .front)
    private let center = SIMD3<Float>(0.01, -0.02, 0.03)
    private let extents = SIMD3<Float>(0.04, 0.02, 0.01)

    func testFrontFitUsesFullExtentsInMetres() throws {
        let fit = try XCTUnwrap(InspectionFit(center: center, extents: extents, camera: front))

        XCTAssertEqual(fit.scale, 3.5, accuracy: 1e-5)
        XCTAssertEqual(fit.translation.x, -0.035, accuracy: 1e-5)
        XCTAssertEqual(fit.translation.y, 0.070, accuracy: 1e-5)
        XCTAssertEqual(fit.translation.z, -0.105, accuracy: 1e-5)
    }

    func testLiveOrbitAndZoomCenterSelectionWithoutChangingCamera() throws {
        var camera = BrainCameraState()
        camera.updateDrag(translationWidth: 50, translationHeight: -25)
        camera.updateMagnification(2)
        let original = camera
        let bounds = SIMD3<Float>(0.01, 0.04, 0.02)

        let fit = try XCTUnwrap(InspectionFit(center: center, extents: bounds, camera: camera))

        let transformedCenter = original.rotation.act(center * fit.scale) + fit.translation
        XCTAssertEqual(simd_length(transformedCenter), 0, accuracy: 1e-5)
        XCTAssertEqual(bounds.y * fit.scale, 0.28, accuracy: 1e-5)
        XCTAssertEqual(camera, original)
    }

    func testPlanarBoxUsesLongestNonzeroExtent() throws {
        let bounds = SIMD3<Float>(0, 0.01, 0.07)
        let fit = try XCTUnwrap(InspectionFit(center: .zero, extents: bounds, camera: front))

        XCTAssertEqual(fit.scale, 2, accuracy: 1e-5)
        XCTAssertEqual(fit.translation, .zero)
    }

    func testTinyBoxUsesMinimumFramingExtent() throws {
        let bounds = SIMD3<Float>(repeating: 0.00001)
        let fit = try XCTUnwrap(InspectionFit(center: center, extents: bounds, camera: front))

        XCTAssertEqual(fit.scale, 1400, accuracy: 1e-3)
        XCTAssertTrue(simd_length(fit.translation).isFinite)
    }

    func testRejectsEmptyReversedAndNonfiniteBounds() {
        XCTAssertNil(InspectionFit(center: center, extents: .zero, camera: front))

        for axis in 0..<3 {
            var bounds = extents
            bounds[axis] = -0.01
            XCTAssertNil(InspectionFit(center: center, extents: bounds, camera: front))

            for invalid in [Float.nan, .infinity, -.infinity] {
                var point = center
                point[axis] = invalid
                bounds[axis] = invalid
                XCTAssertNil(InspectionFit(center: point, extents: extents, camera: front))
                XCTAssertNil(InspectionFit(center: center, extents: bounds, camera: front))
            }
        }
    }

    func testRejectsNonfiniteCameraInputsBeforeClamping() {
        var camera = front
        camera.updateMagnification(.infinity)
        XCTAssertNil(InspectionFit(center: center, extents: extents, camera: camera))

        camera = front
        camera.pitch = -.infinity
        XCTAssertNil(InspectionFit(center: center, extents: extents, camera: camera))

        camera = front
        camera.yaw = .nan
        XCTAssertNil(InspectionFit(center: center, extents: extents, camera: camera))
    }

    func testRejectsOverflowingTranslationFromFiniteBounds() {
        let distantCenter = SIMD3<Float>(.greatestFiniteMagnitude, 0, 0)
        XCTAssertNil(InspectionFit(center: distantCenter, extents: extents, camera: front))
    }
}
