import XCTest
@testable import BrainMap

final class RelatedAreaHistoryTests: XCTestCase {
    private typealias Destination = RelatedAreaDestination
    private typealias History = RelatedAreaHistory<Snapshot>

    private enum Context: Equatable {
        case surroundings(Double)
        case legacyIsolation
    }

    private struct Snapshot: Equatable {
        let selectedRecordID: String
        var orientation = SIMD3<Double>(15, -30, 7)
        var position = SIMD3<Double>(3, -2, 9)
        var zoom = 1.75
        var cut = 0.35
        var layerOpacities = [0.15, 0.45, 0.85]
        var context: Context
    }

    private struct Route {
        let h: Destination
        let s: Destination
        let d: Destination
        let l: Destination

        init(_ side: Destination.Side) {
            let prefix = side == .left ? "Left" : "Right"
            let record = prefix + "Hypothalamus"
            h = Destination(conceptID: "H", side: side, recordID: record, role: .direct)
            s = Destination(conceptID: "S", side: side, recordID: record, role: .containing)
            d = Destination(conceptID: "D", side: side, recordID: record, role: .containing)
            l = Destination(conceptID: "L", side: side, recordID: prefix + "ROI589", role: .direct)
        }
    }

    private func assertVisit(
        _ history: History, _ destination: Destination, _ snapshot: Snapshot,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        XCTAssertEqual(history.current.destination, destination, file: file, line: line)
        XCTAssertEqual(history.current.snapshot, snapshot, file: file, line: line)
    }

    func testRevisitingRootKeepsIntermediateVisitOnBothSides() {
        for route in [Route(.left), Route(.right)] {
            for opacity in [0.2, 0.0] {
                let view = Snapshot(selectedRecordID: route.h.recordID, context: .surroundings(opacity))
                var history = History(root: route.h, snapshot: view)
                XCTAssertFalse(history.canGoBack)
                XCTAssertTrue(history.follow(route.s, snapshot: view))
                XCTAssertTrue(history.follow(route.h, snapshot: view))
                assertVisit(history, route.h, view)
                XCTAssertTrue(history.canGoBack)
                XCTAssertTrue(history.back())
                assertVisit(history, route.s, view)
                XCTAssertTrue(history.canGoBack)
                XCTAssertTrue(history.back())
                assertVisit(history, route.h, view)
                XCTAssertFalse(history.canGoBack)
                XCTAssertFalse(history.back())
                assertVisit(history, route.h, view)
            }
        }
    }

    func testBackDependsOnRouteAndNewReadingLeavesSelectionAlone() {
        for route in [Route(.left), Route(.right)] {
            for opacity in [0.2, 0.0] {
                let view = Snapshot(selectedRecordID: route.h.recordID, context: .surroundings(opacity))
                var viaS = History(root: route.h, snapshot: view)
                XCTAssertTrue(viaS.follow(route.s, snapshot: view))
                XCTAssertTrue(viaS.follow(route.d, snapshot: view))
                assertVisit(viaS, route.d, view)

                var direct = History(root: route.h, snapshot: view)
                XCTAssertFalse(direct.canGoBack)
                XCTAssertTrue(direct.follow(route.d, snapshot: view))
                assertVisit(direct, route.d, view)
                XCTAssertTrue(direct.back())
                assertVisit(direct, route.h, view)
                XCTAssertFalse(direct.canGoBack)

                XCTAssertTrue(viaS.back())
                assertVisit(viaS, route.s, view)
                XCTAssertTrue(viaS.follow(route.l, snapshot: view))
                assertVisit(viaS, route.l, view)
                XCTAssertTrue(viaS.back())
                assertVisit(viaS, route.s, view)
                XCTAssertTrue(viaS.back())
                assertVisit(viaS, route.h, view)
                XCTAssertFalse(viaS.canGoBack)
            }
        }
    }

    func testMissingAndOppositeSideNamesakesPreserveEntireRoute() {
        let left = Route(.left)
        let right = Route(.right)
        for (route, opposite) in [(left, right), (right, left)] {
            for opacity in [0.2, 0.0] {
                let view = Snapshot(selectedRecordID: route.h.recordID, context: .surroundings(opacity))
                let otherView = Snapshot(selectedRecordID: opposite.h.recordID, context: .surroundings(opacity))
                for rejected: Destination? in [nil, opposite.s, opposite.l] {
                    var history = History(root: route.h, snapshot: view)
                    XCTAssertTrue(history.follow(route.s, snapshot: view))
                    XCTAssertTrue(history.follow(route.d, snapshot: view))
                    XCTAssertFalse(history.follow(rejected, snapshot: otherView))
                    assertVisit(history, route.d, view)
                    XCTAssertTrue(history.back())
                    assertVisit(history, route.s, view)
                    XCTAssertTrue(history.back())
                    assertVisit(history, route.h, view)
                    XCTAssertFalse(history.canGoBack)
                }
            }
        }
    }

    func testSuccessiveVisitsCaptureIndependentValues() {
        let route = Route(.left)
        let original = Snapshot(selectedRecordID: "LeftHypothalamus", context: .surroundings(0.2))
        var view = original
        var history = History(root: route.h, snapshot: view)
        view.position.x += 1
        view.orientation.z -= 5
        view.zoom = 2.25
        view.cut = 0.6
        view.layerOpacities[1] = 0.7
        view.context = .surroundings(0)
        let intermediate = view
        XCTAssertTrue(history.follow(route.s, snapshot: view))
        view.layerOpacities[0] = 0.9
        view.zoom = 3
        XCTAssertTrue(history.follow(route.h, snapshot: view))
        assertVisit(history, route.h, view)
        XCTAssertTrue(history.back())
        assertVisit(history, route.s, intermediate)
        XCTAssertTrue(history.back())
        assertVisit(history, route.h, original)
    }

    func testLegacyIsolationRemainsDistinctFromZeroSurroundings() {
        let route = Route(.left)
        let legacy = Snapshot(selectedRecordID: "LeftHypothalamus", context: .legacyIsolation)
        let zero = Snapshot(selectedRecordID: "LeftHypothalamus", context: .surroundings(0))
        var history = History(root: route.h, snapshot: legacy)
        XCTAssertTrue(history.follow(route.s, snapshot: zero))
        assertVisit(history, route.s, zero)
        XCTAssertTrue(history.back())
        assertVisit(history, route.h, legacy)
    }
}
