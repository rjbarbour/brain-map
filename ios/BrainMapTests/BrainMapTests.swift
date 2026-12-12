import Foundation
import RealityKit
import XCTest
import simd
@testable import BrainMap

final class BrainMapTests: XCTestCase {
    func testVersionLabelMatchesRelease() {
        XCTAssertEqual(BrainMapScene.headerTitle, "Brain Map")
        XCTAssertEqual(BrainMapScene.versionLabel, "v0.3.0")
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

    func testAtlasManifestDecodingAndValidation() throws {
        let validJSON = """
        {
          "schemaVersion": "1.0.0",
          "dataset": {
            "name": "NextBrain CC0 Surface",
            "doi": "10.5522/04/24243835",
            "license": "CC0-1.0",
            "archiveSha256": "abc123"
          },
          "boundsMniMm": { "min": [-80, -110, -70], "max": [80, 90, 90] },
          "totalTriangles": 24000,
          "structures": [
            {
              "id": "LeftHemisphere",
              "entityName": "LeftHemisphere",
              "displayName": "Left Cerebral Hemisphere",
              "tier": "cortex",
              "hemisphere": "left",
              "triangleCount": 9000,
              "colorHex": "#E6B8B3",
              "license": "CC0-1.0"
            }
          ]
        }
        """
        let manifest = try AtlasManifest.decode(from: Data(validJSON.utf8))
        XCTAssertEqual(manifest.schemaVersion, "1.0.0")
        XCTAssertEqual(manifest.structures.count, 1)

        // MNI center is (0, -10, 10) mm -> RK meters = (0, 0.010, -0.010)
        let centerRK = manifest.boundsMniMm.visualCenterRealityKitMeters
        XCTAssertEqual(centerRK.x, 0.0, accuracy: 1e-6)
        XCTAssertEqual(centerRK.y, 0.010, accuracy: 1e-6)
        XCTAssertEqual(centerRK.z, -0.010, accuracy: 1e-6)

        // Direct coordinate transform check: MNI (10, 20, 30) mm -> RK (-0.010, 0.030, 0.020) m
        let rk = AtlasManifest.mniMmToRealityKitMeters(SIMD3<Float>(10, 20, 30))
        XCTAssertEqual(rk.x, -0.010, accuracy: 1e-6)
        XCTAssertEqual(rk.y, 0.030, accuracy: 1e-6)
        XCTAssertEqual(rk.z, 0.020, accuracy: 1e-6)

        // Reject unsupported schemaVersion
        let badSchemaJSON = validJSON.replacingOccurrences(of: "\"1.0.0\"", with: "\"2.0.0\"")
        XCTAssertThrowsError(try AtlasManifest.decode(from: Data(badSchemaJSON.utf8))) { err in
            XCTAssertEqual(err as? AtlasManifestError, .unsupportedSchema("2.0.0"))
        }

        // Reject non-CC0 license
        let badLicenseJSON = validJSON.replacingOccurrences(of: "\"CC0-1.0\"", with: "\"CC-BY-NC-4.0\"")
        XCTAssertThrowsError(try AtlasManifest.decode(from: Data(badLicenseJSON.utf8))) { err in
            XCTAssertEqual(err as? AtlasManifestError, .unsupportedLicense("CC-BY-NC-4.0"))
        }
    }

    @MainActor
    func testAtlasLoaderFallsBackGracefullyWhenUnstaged() async {
        // Test bundle contains no staged USDZ; loader must return procedural fallback safely.
        let result = await AtlasLoader.load(from: Bundle(for: BrainMapTests.self))
        XCTAssertFalse(result.isRealAtlas)
        XCTAssertEqual(result.sourceBadge, "Procedural Preview")
        XCTAssertEqual(result.rootEntity.name, "BrainRoot")
        XCTAssertFalse(result.rootEntity.children.isEmpty)
    }

    func testClipPlaneStateUniformPackingClampingAndReset() {
        var clip = ClipPlaneState()
        XCTAssertFalse(clip.hasActiveClip)
        XCTAssertEqual(Int(round(clip.shaderUniform.w)), 0)

        // Out-of-bounds MNI inputs must clamp to boundsMniMm
        clip.sagittal = ClipAxisState(isEnabled: true, positionMm: 999.0, flipDirection: false)
        clip.coronal = ClipAxisState(isEnabled: true, positionMm: -999.0, flipDirection: false)
        clip.axial = ClipAxisState(isEnabled: true, positionMm: 25.0, flipDirection: false)
        XCTAssertTrue(clip.hasActiveClip)

        let u = clip.shaderUniform
        // Clamped MNI = (85, -120, 25) -> RK = (-0.085, +0.025, -0.120)
        XCTAssertEqual(u.x, -0.085, accuracy: 1e-6)
        XCTAssertEqual(u.y, 0.025, accuracy: 1e-6)
        XCTAssertEqual(u.z, -0.120, accuracy: 1e-6)
        // Flags: modeX=2 (unflipped sagittal), modeY=1 (unflipped axial), modeZ=1 (unflipped coronal)
        // Packed = 2 | (1 << 2) | (1 << 4) = 2 + 4 + 16 = 22
        XCTAssertEqual(Int(round(u.w)), 22)

        // Flip sagittal: modeX becomes 1 -> 1 + 4 + 16 = 21
        clip.sagittal.flipDirection = true
        XCTAssertEqual(Int(round(clip.shaderUniform.w)), 21)

        // Reset disables all 3 axes and clears flags to 0
        clip.reset()
        XCTAssertFalse(clip.hasActiveClip)
        XCTAssertEqual(Int(round(clip.shaderUniform.w)), 0)
    }
}
