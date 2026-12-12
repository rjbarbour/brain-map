import RealityKit
import XCTest
@testable import BrainMap

final class BrainMapTests: XCTestCase {
    func testVersionLabelMatchesRelease() {
        XCTAssertEqual(BrainMapScene.headerTitle, "Brain Map")
        XCTAssertEqual(BrainMapScene.versionLabel, "v0.2.3")
    }

    @MainActor
    func testBrainEntityContainsCoreParts() {
        let brain = BrainMapScene.makeBrainEntity()
        let childNames = Set(brain.children.map(\.name))
        XCTAssertTrue(childNames.contains("LeftHemisphere"))
        XCTAssertTrue(childNames.contains("RightHemisphere"))
        XCTAssertTrue(childNames.contains("Cerebellum"))
        XCTAssertTrue(childNames.contains("Brainstem"))
    }

    func testCameraPresetsAndClamping() {
        var state = BrainCameraState()

        for preset in CameraPreset.allCases {
            state.apply(preset)
            XCTAssertTrue(state.effectiveYaw.isFinite)
            XCTAssertTrue(state.effectivePitch.isFinite)
            XCTAssertTrue(state.effectiveScale.isFinite)
            XCTAssertEqual(state.effectiveYaw, preset.yaw, accuracy: 1e-5)
            XCTAssertEqual(state.effectivePitch, preset.pitch, accuracy: 1e-5)
            XCTAssertEqual(state.effectiveScale, preset.scale, accuracy: 1e-5)
        }

        XCTAssertEqual(BrainCameraState.clampPitch(5.0), 1.35, accuracy: 1e-5)
        XCTAssertEqual(BrainCameraState.clampPitch(-5.0), -1.35, accuracy: 1e-5)
        XCTAssertEqual(BrainCameraState.clampScale(0.1), 0.5, accuracy: 1e-5)
        XCTAssertEqual(BrainCameraState.clampScale(10.0), 2.5, accuracy: 1e-5)
    }

    func testDragAndMagnifyCommitSmoothlyFromPreset() {
        var state = BrainCameraState(preset: .front)
        state.updateDrag(translationWidth: 50, translationHeight: -25)
        state.commitDrag()

        XCTAssertEqual(state.yaw, 0.6, accuracy: 1e-5)
        XCTAssertEqual(state.pitch, -0.3, accuracy: 1e-5)
        XCTAssertEqual(state.dragYaw, 0, accuracy: 1e-5)
        XCTAssertEqual(state.dragPitch, 0, accuracy: 1e-5)

        state.updateMagnification(1.5)
        state.commitMagnification()
        XCTAssertEqual(state.scale, 1.5, accuracy: 1e-5)
        XCTAssertEqual(state.magnifyScale, 1.0, accuracy: 1e-5)

        state.apply(.reset)
        XCTAssertEqual(state.yaw, CameraPreset.reset.yaw, accuracy: 1e-5)
        XCTAssertEqual(state.pitch, CameraPreset.reset.pitch, accuracy: 1e-5)
        XCTAssertEqual(state.scale, 1.0, accuracy: 1e-5)
    }
}
