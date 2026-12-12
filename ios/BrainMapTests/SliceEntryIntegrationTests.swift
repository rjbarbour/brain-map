import Foundation
import RealityKit
import XCTest
@testable import BrainMap

final class SliceEntryIntegrationTests: XCTestCase {
    @MainActor
    private func fixture() throws -> (InspectionState, AtlasScene, AtlasStructureRecord) {
        let manifest = try AtlasManifest.decode(from: Data("""
        {
          "schemaVersion":"1.0.0",
          "dataset":{"name":"Fixture","doi":"test","license":"CC0-1.0","archiveSha256":"fixture"},
          "boundsMniMm":{"min":[-72,-113,-64],"max":[90,83,92]},
          "totalTriangles":12,
          "structures":[
            {"id":"target","entityName":"Box","displayName":"Box","tier":"cortex","hemisphere":"left","triangleCount":12,"colorHex":"#DDDDDD","license":"CC0-1.0"}
          ]
        }
        """.utf8))
        let root = Entity()
        let box = ModelEntity(mesh: .generateBox(size: 0.02), materials: [SimpleMaterial()])
        box.name = "Box"
        root.addChild(box)
        var state = InspectionState()
        let scene = state.load(.loaded(root: root, manifest: manifest))
        state.camera.apply(.front)
        state.clip.reset()
        return (state, scene, try XCTUnwrap(manifest.structures.first))
    }

    @MainActor
    private func assertPreview(_ state: InspectionState, _ axis: ClipAxis, _ mm: Float,
                               flipped: Bool, original: ClipPlaneState, line: UInt = #line) {
        XCTAssertEqual(state.panel, .slice, line: line)
        XCTAssertNotNil(state.sliceSession, line: line)
        XCTAssertEqual(state.sliceEntry.proposal?.axis, axis, line: line)
        XCTAssertEqual(state.sliceEntry.proposal?.state,
                       ClipAxisState(isEnabled: true, positionMm: mm, flipDirection: flipped), line: line)
        XCTAssertEqual(state.clip, original, line: line)
        XCTAssertFalse(state.clip.hasActiveClip, line: line)
        XCTAssertEqual(state.clip.shaderUniform.w, 0, line: line)
        XCTAssertTrue(state.canResetSlices, line: line)
    }

    @MainActor
    func testIsolatedPreviewUsesDisplayedLeftUntilDismissalAndRejectsOldSession() async throws {
        let (initial, scene, target) = try fixture()
        var state = initial
        state.select(target, in: scene)
        state.setIsolation(true, in: scene)
        state.camera.apply(.left)
        state.togglePanel(.slice)
        let first = try XCTUnwrap(state.sliceSession)
        assertPreview(state, .sagittal, -72, flipped: true, original: initial.clip)
        XCTAssertEqual(state.selection, target)
        XCTAssertTrue(state.isolated)
        state.camera.apply(.front)
        for viewport in [CGSize(width: 430, height: 380), CGSize(width: 782, height: 900)] {
            scene.update(camera: state.camera, clip: state.clip, layers: state.layers,
                         selected: state.selection, isolated: state.isolated, viewport: viewport)
            assertPreview(state, .sagittal, -72, flipped: true, original: initial.clip)
            XCTAssertEqual(state.sliceSession, first)
        }
        state.togglePanel(.slice)
        XCTAssertNil(state.sliceEntry.proposal)
        XCTAssertNil(state.sliceSession)
        XCTAssertEqual(state.clip, initial.clip)
        state.togglePanel(.slice)
        XCTAssertNotEqual(state.sliceSession, first)
        XCTAssertFalse(state.advanceSlice(positionMm: -71, session: first))
        assertPreview(state, .coronal, 83, flipped: false, original: initial.clip)
        XCTAssertTrue(state.isolated)
        XCTAssertEqual(state.selection, target)
    }

    @MainActor
    func testFirstAdvanceSurvivesOrbitReopeningAndShowContext() async throws {
        let (initial, scene, target) = try fixture()
        var state = initial
        state.select(target, in: scene)
        state.position.moveDown()
        let contextPosition = state.position
        state.setIsolation(true, in: scene)
        state.position.moveUp()
        state.camera.updateDrag(translationWidth: -.pi / 2, translationHeight: 0, sensitivity: 1)
        state.togglePanel(.slice)
        assertPreview(state, .sagittal, -72, flipped: true, original: initial.clip)
        let session = try XCTUnwrap(state.sliceSession)
        XCTAssertFalse(state.advanceSlice(positionMm: -72, session: session))
        assertPreview(state, .sagittal, -72, flipped: true, original: initial.clip)
        XCTAssertTrue(state.advanceSlice(positionMm: -71, session: session))
        var expected = initial.clip
        expected.sagittal = ClipAxisState(isEnabled: true, positionMm: -71, flipDirection: true)
        XCTAssertEqual(state.clip, expected)
        XCTAssertEqual(state.clip.shaderUniform.w, 1)
        XCTAssertEqual(ClipAxis.sagittal.retainedSide(for: state.clip.sagittal), "Keeps right of plane")
        XCTAssertNil(state.sliceEntry.proposal)
        XCTAssertFalse(state.advanceSlice(positionMm: -70, session: session))
        state.camera.apply(.front)
        XCTAssertEqual(state.clip, expected)
        state.togglePanel(.slice)
        XCTAssertEqual(state.clip, expected)
        state.togglePanel(.slice)
        XCTAssertNil(state.sliceEntry.proposal)
        XCTAssertEqual(state.clip, expected)
        XCTAssertTrue(state.isolated)
        XCTAssertEqual(state.selection, target)
        state.togglePanel(.slice)
        state.setIsolation(false, in: scene)
        XCTAssertFalse(state.isolated)
        XCTAssertEqual(state.selection, target)
        XCTAssertEqual(state.camera, initial.camera)
        XCTAssertEqual(state.position, contextPosition)
        XCTAssertEqual(state.clip, expected)
        state.reset()
        state.camera.apply(.top)
        state.togglePanel(.slice)
        assertPreview(state, .axial, 92, flipped: false, original: initial.clip)
    }

    @MainActor
    func testEachSliceExitInvalidatesOldCallbackEvenAfterReopening() async throws {
        enum Exit: CaseIterable { case close, tap, search, layers, exterior, reset, replacement }
        for exit in Exit.allCases {
            let (initial, scene, target) = try fixture()
            var state = initial
            state.camera.apply(.left)
            state.togglePanel(.slice)
            let old = try XCTUnwrap(state.sliceSession)
            assertPreview(state, .sagittal, -72, flipped: true, original: initial.clip)
            switch exit {
            case .close:
                state.togglePanel(.slice)
            case .tap:
                state.select(target, in: scene)
                XCTAssertEqual(state.selection, target)
                XCTAssertEqual(state.camera, BrainCameraState(preset: .left))
            case .search:
                state.select(target, in: scene, reveal: true)
                XCTAssertEqual(state.selection, target)
                XCTAssertEqual(state.camera, BrainCameraState())
            case .layers:
                state.togglePanel(.layers)
                XCTAssertEqual(state.panel, .layers)
            case .exterior:
                state.toggleExterior()
                XCTAssertTrue(state.layers.exteriorHidden)
            case .reset:
                state.reset()
            case .replacement:
                _ = state.load(.fallbackProcedural(root: Entity(), reason: "Replacement"))
            }
            XCTAssertNotEqual(state.panel, .slice, "\(exit)")
            XCTAssertNil(state.sliceEntry.proposal, "\(exit)")
            XCTAssertNil(state.sliceSession, "\(exit)")
            let afterExit = state.clip
            XCTAssertFalse(state.advanceSlice(positionMm: -71, session: old), "\(exit)")
            state.camera.apply(.front)
            state.togglePanel(.slice)
            XCTAssertNotEqual(state.sliceSession, old)
            // -71 is valid for both faces, so range validation alone cannot reject it.
            XCTAssertFalse(state.advanceSlice(positionMm: -71, session: old), "\(exit)")
            assertPreview(state, .coronal, afterExit.coronalRangeMm.upperBound,
                          flipped: false, original: afterExit)
        }
    }

    @MainActor
    func testManualAxisDiscardsPreviewAndPreservesDormantChoiceUntilReset() async throws {
        let (initial, _, _) = try fixture()
        var state = initial
        state.togglePanel(.slice)
        let session = try XCTUnwrap(state.sliceSession)
        var manual = initial.clip
        manual.axial = ClipAxisState(isEnabled: true, positionMm: 7.8, flipDirection: true)
        state.overrideSlices(manual)
        XCTAssertEqual(state.panel, .slice)
        XCTAssertNil(state.sliceEntry.proposal)
        XCTAssertFalse(state.advanceSlice(positionMm: 82, session: session))
        XCTAssertEqual(state.clip, manual)
        manual.axial.isEnabled = false
        state.overrideSlices(manual)
        state.camera.apply(.left)
        XCTAssertNil(state.sliceEntry.proposal)
        XCTAssertFalse(state.advanceSlice(positionMm: 82, session: session))
        XCTAssertEqual(state.clip, manual)
        state.togglePanel(.slice)
        state.togglePanel(.slice)
        assertPreview(state, .sagittal, -72, flipped: true, original: manual)
        state.resetSlices()
        XCTAssertEqual(state.clip, initial.clip)
        XCTAssertFalse(state.canResetSlices)
    }

    @MainActor
    func testUnresolvedPoseAllowsManualChoiceWithoutRecapturing() async throws {
        let (initial, _, _) = try fixture()
        var state = initial
        state.camera.yaw = .nan
        state.togglePanel(.slice)
        let session = try XCTUnwrap(state.sliceSession)
        XCTAssertNil(state.sliceEntry.proposal)
        XCTAssertFalse(state.canResetSlices)
        state.camera.apply(.front)
        XCTAssertFalse(state.advanceSlice(positionMm: 82, session: session))
        var manual = initial.clip
        manual.sagittal = ClipAxisState(isEnabled: true, positionMm: 9)
        state.overrideSlices(manual)
        XCTAssertEqual(state.clip, manual)
        XCTAssertNil(state.sliceEntry.proposal)
        XCTAssertTrue(state.canResetSlices)
    }

    @MainActor
    func testResetGateRecognisesDisabledAxisPositionOrFlipAlone() async throws {
        let (atlas, _, _) = try fixture()
        for initial in [InspectionState(), atlas] {
            var state = initial
            state.togglePanel(.slice)
            state.resetSlices()
            let reset = state.clip
            XCTAssertFalse(state.canResetSlices)
            XCTAssertEqual(reset.coronal.positionMm, reset.boundsMniMm == ClipPlaneState.defaultBounds ? -17.5 : -15)
            for (moved, flipped) in [(true, true), (true, false), (false, true)] {
                var manual = reset
                manual.coronal.isEnabled = true
                state.overrideSlices(manual)
                if moved { manual.coronal.positionMm = 7.8 }
                manual.coronal.flipDirection = flipped
                state.overrideSlices(manual)
                manual.coronal.isEnabled = false
                state.overrideSlices(manual)
                XCTAssertEqual(state.clip, manual)
                XCTAssertFalse(state.clip.hasActiveClip)
                XCTAssertTrue(state.canResetSlices)
                state.resetSlices()
                XCTAssertEqual(state.clip, reset)
                XCTAssertFalse(state.canResetSlices)
                state.resetSlices()
                XCTAssertEqual(state.clip, reset)
            }
        }
    }

    @MainActor
    func testResetSlicesClearsPendingOrCommittedPlaneOnly() async throws {
        let (initial, scene, target) = try fixture()
        for commit in [false, true] {
            var state = initial
            state.layers.setOpacity(0.75, for: "cortex")
            state.select(target, in: scene)
            state.setIsolation(true, in: scene)
            state.position.moveUp()
            state.camera.apply(.left)
            state.camera.scale = 1.25
            let saved = state
            state.togglePanel(.slice)
            let session = try XCTUnwrap(state.sliceSession)
            if commit { XCTAssertTrue(state.advanceSlice(positionMm: -71, session: session)) }
            XCTAssertTrue(state.canResetSlices)
            state.resetSlices()
            XCTAssertFalse(state.advanceSlice(positionMm: -70, session: session))
            XCTAssertEqual(state.panel, .slice)
            XCTAssertNil(state.sliceEntry.proposal)
            XCTAssertFalse(state.canResetSlices)
            XCTAssertEqual(state.clip, initial.clip)
            XCTAssertEqual(state.clip.shaderUniform.w, 0)
            XCTAssertEqual(state.selection, target)
            XCTAssertTrue(state.isolated)
            XCTAssertEqual(state.camera, saved.camera)
            XCTAssertEqual(state.position, saved.position)
            XCTAssertEqual(state.layers, saved.layers)
            state.camera.apply(.top)
            XCTAssertNil(state.sliceEntry.proposal)
            state.togglePanel(.slice)
            state.togglePanel(.slice)
            assertPreview(state, .axial, 92, flipped: false, original: initial.clip)
        }
    }

    @MainActor
    func testFirstAdvanceThenFlipAndSecondAxisDriveThePickerAndSpokenLabels() async throws {
        let (initial, _, _) = try fixture()
        var state = initial
        state.togglePanel(.slice)
        assertPreview(state, .coronal, 83, flipped: false, original: initial.clip)
        let session = try XCTUnwrap(state.sliceSession)
        XCTAssertTrue(state.advanceSlice(positionMm: 82, session: session))

        // Sample actual uniforms after each UI transition at front, equality and back.
        func hits(_ clip: ClipPlaneState, x: Float) -> [Bool] {
            let depths: [Float] = [82.5, 82, 81]
            return depths.map { depth in
                let q = AtlasManifest.mniMmToRealityKitMeters([x, depth, 0])
                let ray = AtlasRay(origin: q + SIMD3<Float>(0, 0, 1), direction: [0, 0, -1])
                let d: Float = 1 / 128
                return ray.intersection([-d, -d, q.z], [d, -d, q.z], [0, d, q.z],
                                        clip: clip.shaderUniform) != nil
            }
        }
        XCTAssertEqual(state.clip.shaderUniform.w, 16)
        XCTAssertEqual(ClipAxis.coronal.retainedSide(for: state.clip.coronal), "Keeps back of plane")
        XCTAssertEqual(hits(state.clip, x: 0), [false, true, true])
        var manual = state.clip
        manual.coronal.flipDirection.toggle()
        state.overrideSlices(manual)
        let flipped = state.clip.coronal
        XCTAssertEqual(flipped.positionMm, 82)
        XCTAssertEqual(state.clip.shaderUniform.w, 32)
        XCTAssertEqual(ClipAxis.coronal.retainedSide(for: flipped), "Keeps front of plane")
        let text = ClipPositionText(positionMm: flipped.positionMm)
        XCTAssertEqual(text.visible, "+82 mm")
        XCTAssertEqual(text.spoken, "plus 82 millimetres")
        XCTAssertEqual(hits(state.clip, x: 0), [true, true, false])
        manual.sagittal = ClipAxisState(isEnabled: true, positionMm: 0)
        state.overrideSlices(manual)
        XCTAssertEqual(state.clip.coronal, flipped)
        XCTAssertNil(state.sliceEntry.proposal)
        XCTAssertEqual(state.clip.shaderUniform.w, 34)
        XCTAssertEqual(ClipAxis.sagittal.retainedSide(for: state.clip.sagittal), "Keeps left of plane")
        XCTAssertEqual(hits(state.clip, x: -1), [true, true, false])
        XCTAssertEqual(hits(state.clip, x: 1), [false, false, false])
        manual.sagittal.isEnabled = false
        state.overrideSlices(manual)
        XCTAssertEqual(state.clip.coronal, flipped)
        XCTAssertEqual(state.clip.shaderUniform.w, 32)
        XCTAssertEqual(ClipAxis.sagittal.retainedSide(for: state.clip.sagittal), "Off")
        XCTAssertEqual(hits(state.clip, x: -1), [true, true, false])
        XCTAssertEqual(hits(state.clip, x: 1), [true, true, false])
    }
}
