import Foundation
import RealityKit
import XCTest
import simd
@testable import BrainMap

final class ScreenOrbitTests: XCTestCase {
    private typealias Point = SIMD2<Float>
    private typealias Vector = SIMD3<Float>
    private let near = Vector(0, 0, 1)
    // Sine and cosine of 20 pt at 0.012 rad/pt.
    private let s: Float = 0.23770263
    private let c: Float = 0.97133797

    func testStraightDragsFollowTheFingerAndReverseWithinOrAcrossTouches() {
        let strokes: [(Point, Vector)] = [
            (Point(0, 20), Vector(0, -s, c)),
            (Point(0, -20), Vector(0, s, c)),
            (Point(20, 0), Vector(s, 0, c)),
            (Point(-20, 0), Vector(-s, 0, c))
        ]

        forEachStart { start, view in
            let landmark = start.rotation.inverse.act(near)
            for (delta, expected) in strokes {
                let context = "\(view), drag \(delta)"
                var live = start
                drag(&live, to: delta)
                assertLandmark(live, landmark, expected, start.scale, "\(context) live")

                // The screen axis of rotation stays fixed, ruling out extra roll.
                let axis = delta.x == 0 ? Vector(1, 0, 0) : Vector(0, 1, 0)
                assertVector(live.rotation.act(start.rotation.inverse.act(axis)), axis, context)

                var split = live
                release(&split, context)
                assertLandmark(split, landmark, expected, start.scale, "\(context) released")

                drag(&live, to: .zero)
                assertPose(live, matches: start, "\(context) retraced")
                release(&live, "\(context) retraced")
                assertPose(live, matches: start, "\(context) retraced and released")

                drag(&split, to: -delta)
                assertPose(split, matches: start, "\(context) reversed on new touch")
                release(&split, "\(context) reversed")
                assertPose(split, matches: start, "\(context) reversed and released")
            }
        }
    }

    func testCumulativeTurnsMatchSeparateGesturesInEachOrderAndRetrace() {
        let right = Point(20, 0)
        let down = Point(0, 20)
        // Right then down yields (s, -s*c, c*c). Down then right yields (s*c, -s, c*c).
        let turns: [(Point, Point, Vector, Vector)] = [
            (right, down, Vector(s, 0, c), Vector(s, -0.23088959, 0.94349746)),
            (down, right, Vector(0, -s, c), Vector(0.23088959, -s, 0.94349746))
        ]

        forEachStart { start, view in
            let landmark = start.rotation.inverse.act(near)
            for (first, second, corner, end) in turns {
                let context = "\(view), \(first) then \(second)"
                var live = start
                drag(&live, to: first)
                assertLandmark(live, landmark, corner, start.scale, "\(context) corner")
                let atCorner = live

                drag(&live, to: first + second)
                assertLandmark(live, landmark, end, start.scale, "\(context) live")
                let atEnd = live
                drag(&live, to: first + second)
                assertPose(live, matches: atEnd, "\(context) repeated sample")
                assertLandmark(live, landmark, end, start.scale, "\(context) repeated sample")
                release(&live, context)
                assertLandmark(live, landmark, end, start.scale, "\(context) released")

                var split = atCorner
                release(&split, "\(context) corner")
                assertLandmark(split, landmark, corner, start.scale, "\(context) first release")
                drag(&split, to: second)
                assertPose(split, matches: live, "\(context) second touch")
                assertLandmark(split, landmark, end, start.scale, "\(context) second touch")
                release(&split, "\(context) second touch")
                assertPose(split, matches: live, "\(context) two releases")
                assertLandmark(split, landmark, end, start.scale, "\(context) two releases")

                var retraced = atEnd
                drag(&retraced, to: first)
                assertPose(retraced, matches: atCorner, "\(context) back to corner")
                drag(&retraced, to: .zero)
                assertPose(retraced, matches: start, "\(context) back to start")
                release(&retraced, "\(context) retraced")
                assertPose(retraced, matches: start, "\(context) retraced and released")
            }
        }
    }

    func testBlockedTravelIsDiscardedBeforeReversingWithinOrAcrossTouches() {
        forEachLimitStart { start, sign, view in
            var live = start
            checkSample(&live, at: Point(0, sign * 20), from: start, turn: pitchTurn(0),
                        pitch: sign * 1.35, view)
            var lifted = checkSample(&live, at: Point(0, sign * 40), from: start, turn: pitchTurn(0),
                                     pitch: sign * 1.35, view)
            let inward = pitchTurn(-sign * 0.012)
            checkSample(&live, at: Point(0, sign * 39), from: start, turn: inward,
                        pitch: sign * 1.338, "\(view) same touch")
            checkSample(&lifted, at: Point(0, -sign), from: start, turn: inward,
                        pitch: sign * 1.338, "\(view) new touch")
            assertPose(lifted, matches: live, "\(view) one point inward")
        }
    }

    func testCrossingALimitUsesOnlyTheRemainingTravel() {
        forEachLimitStart(magnitude: 1.30) { start, sign, view in
            var live = start
            checkSample(&live, at: Point(0, sign * 20), from: start, turn: pitchTurn(sign * 0.05),
                        pitch: sign * 1.35, view)
            checkSample(&live, at: Point(0, sign * 19), from: start, turn: pitchTurn(sign * 0.038),
                        pitch: sign * 1.338, "\(view) one point inward")
        }
    }

    func testBlockedVerticalPartOfDiagonalLeavesFullHorizontalTurn() {
        forEachLimitStart { start, sign, view in
            for direction in [Float(-1), Float(1)] {
                let x = direction * 20
                let turn = yawTurn(direction * 0.24)
                var horizontal = start
                var diagonal = start
                let straightEnd = checkSample(&horizontal, at: Point(x, 0), from: start, turn: turn,
                                              pitch: sign * 1.35, view)
                let diagonalEnd = checkSample(&diagonal, at: Point(x, sign * 20), from: start, turn: turn,
                                              pitch: sign * 1.35, view)
                assertPose(diagonal, matches: horizontal, "\(view) horizontal \(x) live")
                assertPose(diagonalEnd, matches: straightEnd, "\(view) horizontal \(x) released")
            }
        }
    }

    func testPresetsRestoreTheirOriginalPosesAndClearPendingMotion() {
        let presets: [(CameraPreset, Float, Float)] = [
            (.front, 0, 0), (.left, -Float.pi / 2, 0), (.top, 0, 1.35), (.reset, 0.45, -0.18)
        ]
        let basis = [Vector(1, 0, 0), Vector(0, 1, 0), near]
        for (preset, yaw, pitch) in presets {
            let expected = yawTurn(yaw) * pitchTurn(pitch)
            var changed = BrainCameraState(preset: .left)
            drag(&changed, to: Point(0, 20))
            changed.commitDrag()
            drag(&changed, to: Point(15, -10))
            changed.updateMagnification(1.5)
            changed.apply(preset)

            for start in [BrainCameraState(preset: preset), changed] {
                let view = preset.rawValue
                for axis in basis {
                    assertVector(start.rotation.act(axis), expected * axis, "\(view) axis \(axis)")
                }
                XCTAssertEqual(start.effectivePitch, pitch, accuracy: 1e-5, view)
                XCTAssertEqual(start.effectiveScale, 1, accuracy: 1e-5, view)
                var live = start
                checkSample(&live, at: Point(20, 0), from: start, turn: yawTurn(0.24), pitch: pitch, view)
            }
        }
    }

    func testFitRejectsNonfiniteDragAndOrbitResumesFromLastValidSample() {
        var first = BrainCameraState(preset: .left)
        drag(&first, to: Point(20, 0))
        var uninterrupted = first
        drag(&uninterrupted, to: Point(20, 20))

        for invalid in [Point(.infinity, 5), Point(10, .infinity)] {
            var interrupted = first
            drag(&interrupted, to: invalid)
            XCTAssertNil(InspectionFit(center: near, extents: Vector(repeating: 0.04), camera: interrupted))
            drag(&interrupted, to: Point(20, 20))
            assertPose(interrupted, matches: uninterrupted, "resuming after \(invalid)")
            XCTAssertNotNil(InspectionFit(center: near, extents: Vector(repeating: 0.04), camera: interrupted))
        }
    }

    @MainActor
    func testFitAndPickingFollowTheDisplayedLandmarkFromLeft() async throws {
        let manifest = try AtlasManifest.decode(from: Data("""
        {
          "schemaVersion":"1.0.0",
          "dataset":{"name":"Test","doi":"test","license":"CC0-1.0","archiveSha256":"fixture"},
          "boundsMniMm":{"min":[-50,-50,-50],"max":[50,50,50]},
          "totalTriangles":12,
          "structures":[{"id":"target","entityName":"Box","displayName":"Box","tier":"cortex",
                         "hemisphere":"left","triangleCount":12,"colorHex":"#FFFFFF","license":"CC0-1.0"}]
        }
        """.utf8))
        let pivot = Vector(0.01, -0.02, 0.03)
        let root = Entity()
        let box = ModelEntity(mesh: .generateBox(size: 0.002))
        box.position = pivot + Vector(0.015, 0, 0)
        root.addChild(box)
        let picker = AtlasPicker(nodes: ["Box": box], manifest: manifest)

        var live = BrainCameraState(preset: .left)
        live.updateMagnification(1.5)
        drag(&live, to: Point(0, 20))
        var released = live
        released.commitDrag()
        let expected = pitchTurn(0.24) * yawTurn(-Float.pi / 2)
        // Left puts the box on +Z relative to the pivot. Predict both rays without entity conversion.
        let distance: Float = 0.015 * 5.25
        let displayed = Vector(0, -s, c) * distance
        for (phase, camera) in [("live", live), ("released", released)] {
            let fit = try XCTUnwrap(InspectionFit(center: pivot, extents: Vector(repeating: 0.04), camera: camera))
            XCTAssertEqual(fit.scale, 5.25, accuracy: 1e-5, phase)
            assertVector(expected * (pivot * fit.scale) + fit.translation, .zero, phase)
            root.orientation = camera.rotation
            root.scale = Vector(repeating: fit.scale)
            root.position = fit.translation
            let hit = picker.pick(origin: displayed + near * 0.3, direction: -near, clip: .init(), opacity: [:])
            XCTAssertEqual(hit?.id, "target", phase)
            XCTAssertNil(picker.pick(origin: near * 0.3, direction: -near, clip: .init(), opacity: [:]), phase)
        }
    }

    func testViewerDirectionInMNIFollowsTurnOrderBeforeAndAfterRelease() throws {
        var cuts = ClipPlaneState(boundsMniMm: AtlasBoundsMniMm(
            min: [-72, -113, -64], max: [90, 83, 92]
        ))
        cuts.coronal = ClipAxisState(isEnabled: true, positionMm: 12, flipDirection: true)
        cuts.sagittal = ClipAxisState(isEnabled: true, positionMm: 20)
        let original = cuts
        let cases: [(CameraPreset, [Point], Vector, ClipAxis, Float, Bool)] = [
            (.left, [Point(0, 20)], Vector(-c, 0, s), .sagittal, -72, true),
            (.front, [Point(62.5, 0), Point(62.5, 62.5)],
             Vector(0.49874749, 0.53536860, 0.68163876), .axial, 92, false),
            (.front, [Point(0, 62.5), Point(62.5, 62.5)],
             Vector(0.68163876, 0.53536860, 0.49874749), .sagittal, 90, false)
        ]
        for (preset, samples, expected, axis, position, flip) in cases {
            var live = BrainCameraState(preset: preset)
            for sample in samples { drag(&live, to: sample) }
            var released = live
            released.commitDrag()
            for (phase, camera) in [("live", live), ("released", released)] {
                let context = "\(preset) \(samples) \(phase)"
                let u = camera.rotation.inverse.act(near)
                assertVector(Vector(-u.x, u.z, u.y), expected, context)
                let face = try XCTUnwrap(NearestSliceFace.resolve(camera: camera, clip: cuts), context)
                XCTAssertEqual(face.axis, axis, context)
                XCTAssertTrue(face.state.isEnabled, context)
                XCTAssertEqual(face.state.positionMm, position, context)
                XCTAssertEqual(face.state.flipDirection, flip, context)
                XCTAssertEqual(cuts, original, context)
            }
        }
    }

    private func forEachLimitStart(
        magnitude: Float = 1.35, _ check: (BrainCameraState, Float, String) -> Void
    ) {
        let sideTurns: [Float] = [0, -Float.pi / 2, Float.pi / 2]
        for sign in [Float(-1), Float(1)] {
            for side in sideTurns {
                for zoom in [Float(1), Float(1.5)] {
                    var start = BrainCameraState(preset: .top)
                    if sign * magnitude != 1.35 { start.pitch = sign * magnitude }
                    start.updateMagnification(zoom)
                    start.commitMagnification()
                    let view = "pitch \(sign * magnitude), side turn \(side), zoom \(zoom)"
                    if side != 0 {
                        var live = start
                        start = checkSample(&live, at: Point(side / 0.012, 0), from: start,
                                            turn: yawTurn(side), pitch: sign * magnitude, view)
                    }
                    XCTAssertEqual(start.effectivePitch, sign * magnitude, accuracy: 1e-5, view)
                    XCTAssertEqual(start.effectiveScale, zoom, accuracy: 1e-5, view)
                    check(start, sign, view)
                }
            }
        }
    }

    // Keep the touch live. Probe duplicate input and an immediate lift independently.
    @discardableResult
    private func checkSample(
        _ live: inout BrainCameraState, at point: Point, from start: BrainCameraState,
        turn: simd_float3x3, pitch: Float, _ view: String
    ) -> BrainCameraState {
        let landmark = start.rotation.inverse.act(near)
        func check(_ camera: BrainCameraState, _ phase: String) {
            let context = "\(view), cumulative \(point), \(phase)"
            XCTAssertEqual(camera.effectivePitch, pitch, accuracy: 1e-5, context)
            assertLandmark(camera, landmark, turn.columns.2, start.effectiveScale, context)
            for axis in [Vector(1, 0, 0), Vector(0, 1, 0), near] {
                let expected = turn * start.rotation.act(axis)
                assertVector(camera.rotation.act(axis), expected, "\(context) axis \(axis)")
            }
        }
        drag(&live, to: point)
        check(live, "live")
        var duplicate = live
        drag(&duplicate, to: point)
        check(duplicate, "duplicate")
        var lifted = live
        lifted.commitDrag()
        check(lifted, "released")
        var newTouch = lifted
        drag(&newTouch, to: .zero)
        check(newTouch, "zero on new touch")
        return lifted
    }

    // Independent view-space basis vectors for a single accepted turn.
    private func pitchTurn(_ angle: Float) -> simd_float3x3 {
        let sine = sin(angle), cosine = cos(angle)
        return simd_float3x3(columns: (
            Vector(1, 0, 0), Vector(0, cosine, sine), Vector(0, -sine, cosine)
        ))
    }

    private func yawTurn(_ angle: Float) -> simd_float3x3 {
        let sine = sin(angle), cosine = cos(angle)
        return simd_float3x3(columns: (
            Vector(cosine, 0, -sine), Vector(0, 1, 0), Vector(sine, 0, cosine)
        ))
    }

    private func forEachStart(_ check: (BrainCameraState, String) -> Void) {
        // Angles seed fixtures only. All expectations use the action of the displayed rotation.
        let yaws: [Float] = [0, -Float.pi / 2, Float.pi / 2, Float.pi]
        let tilts: [Float] = [0, -0.30, 0.30]
        let zooms: [Float] = [1, 1.5]
        for yaw in yaws {
            for tilt in tilts {
                for zoom in zooms {
                    var start = BrainCameraState(preset: .front)
                    start.yaw = yaw
                    start.pitch = tilt
                    start.updateMagnification(zoom)
                    start.commitMagnification()
                    let view = "yaw \(yaw), tilt \(tilt), zoom \(zoom)"
                    XCTAssertEqual(start.effectiveScale, zoom, accuracy: 1e-5, view)
                    check(start, view)
                }
            }
        }
    }

    private func drag(_ camera: inout BrainCameraState, to point: Point) {
        camera.updateDrag(translationWidth: point.x, translationHeight: point.y)
    }

    private func release(_ camera: inout BrainCameraState, _ context: String) {
        let live = camera
        camera.commitDrag()
        assertPose(camera, matches: live, "\(context) release")
        // Probe a copy so the next gesture also works without an initial zero sample.
        var newTouch = camera
        drag(&newTouch, to: .zero)
        assertPose(newTouch, matches: camera, "\(context) zero on new touch")
    }

    private func assertLandmark(
        _ camera: BrainCameraState, _ point: Vector, _ expected: Vector, _ scale: Float, _ context: String
    ) {
        assertVector(camera.rotation.act(point), expected, context)
        XCTAssertEqual(camera.effectiveScale, scale, accuracy: 1e-5, context)
    }

    private func assertPose(_ camera: BrainCameraState, matches expected: BrainCameraState, _ context: String) {
        for axis in [Vector(1, 0, 0), Vector(0, 1, 0), near] {
            assertVector(camera.rotation.act(axis), expected.rotation.act(axis), "\(context), axis \(axis)")
        }
        XCTAssertEqual(camera.effectiveScale, expected.effectiveScale, accuracy: 1e-5, context)
    }

    private func assertVector(_ actual: Vector, _ expected: Vector, _ context: String) {
        XCTAssertLessThanOrEqual(simd_distance(actual, expected), 1e-5, "\(context) got \(actual), expected \(expected)")
    }
}
