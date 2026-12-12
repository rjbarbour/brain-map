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
