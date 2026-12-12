import XCTest
@testable import BrainMap

final class UnsidedAreaHistoryTests: XCTestCase {
    private struct Snapshot: Equatable {
        let backgroundSelection: String?
        var focus: String
        var orientation = SIMD3<Double>(20, -15, 32)
        var position = SIMD3<Double>(3, -2, 6)
        var zoom = 1.75
        var cuts = [0.15, 0.35, 0.7]
        var layerOpacities = [0.25, 0.6, 0.9]
        let surroundings: Double
    }

    private typealias History = UnsidedAreaHistory<Snapshot>

    private func assertVisit(
        _ history: History, _ conceptID: String, _ snapshot: Snapshot,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        XCTAssertEqual(history.current.conceptID, conceptID, file: file, line: line)
        XCTAssertEqual(history.current.snapshot, snapshot, file: file, line: line)
    }

    func testFollowAndBackPreserveBackgroundSelectionAndExactContext() throws {
        let selections: [String?] = ["RightROI589", "LeftROI589", nil]
        for selection in selections {
            for opacity in [0.2, 0.0] {
                let root = Snapshot(backgroundSelection: selection, focus: "SCN title", surroundings: opacity)
                var destination = root
                destination.focus = "Hypothalamus title"
                destination.orientation.z = -12
                destination.position.y = 4
                destination.zoom = 2.5
                destination.cuts[1] = 0.8
                destination.layerOpacities[0] = 0.1

                var history = try XCTUnwrap(History(rootConceptID: "S", snapshot: root))
                XCTAssertFalse(history.canGoBack)
                XCTAssertTrue(history.follow("H", snapshot: destination))
                assertVisit(history, "H", destination)
                XCTAssertTrue(history.canGoBack)
                XCTAssertTrue(history.back())
                assertVisit(history, "S", root)
                XCTAssertFalse(history.canGoBack)
                XCTAssertFalse(history.back())
                assertVisit(history, "S", root)
            }
        }
    }

    func testRevisitRestoresDistinctFocusTokensOneVisitAtATime() throws {
        let first = Snapshot(backgroundSelection: "RightROI589", focus: "first S", surroundings: 0.2)
        var second = first
        second.focus = "H"
        var third = first
        third.focus = "second S"

        var history = try XCTUnwrap(History(rootConceptID: "S", snapshot: first))
        XCTAssertTrue(history.follow("H", snapshot: second))
        XCTAssertTrue(history.follow("S", snapshot: third))
        assertVisit(history, "S", third)
        XCTAssertTrue(history.back())
        assertVisit(history, "H", second)
        XCTAssertTrue(history.back())
        assertVisit(history, "S", first)
        XCTAssertFalse(history.canGoBack)
    }

    func testAuthoredRouteReachesSelectableConceptWithNoBackgroundSelection() throws {
        let root = Snapshot(backgroundSelection: nil, focus: "S", surroundings: 0)
        var history = try XCTUnwrap(History(rootConceptID: "S", snapshot: root))
        for conceptID in ["H", "D", "L"] {
            var snapshot = root
            snapshot.focus = conceptID
            XCTAssertTrue(history.follow(conceptID, snapshot: snapshot))
            assertVisit(history, conceptID, snapshot)
        }
        for conceptID in ["D", "H", "S"] {
            var snapshot = root
            snapshot.focus = conceptID
            XCTAssertTrue(history.back())
            assertVisit(history, conceptID, snapshot)
        }
        XCTAssertFalse(history.canGoBack)
    }

    func testRootRequiresExactKnownConceptID() {
        let snapshot = Snapshot(backgroundSelection: nil, focus: "root", surroundings: 0)
        for invalid in ["unknown", "", "SCN", "s", "LeftROI589"] {
            XCTAssertNil(History(rootConceptID: invalid, snapshot: snapshot), invalid)
        }
    }

    func testRejectedFollowPreservesCurrentVisitAndNextBack() throws {
        let root = Snapshot(backgroundSelection: "RightROI589", focus: "first S", surroundings: 0.2)
        var middle = root
        middle.focus = "H"
        var current = root
        current.focus = "second S"
        let rejected = Snapshot(backgroundSelection: "LeftROI589", focus: "rejected", surroundings: 0)
        var history = try XCTUnwrap(History(rootConceptID: "S", snapshot: root))
        XCTAssertTrue(history.follow("H", snapshot: middle))
        XCTAssertTrue(history.follow("S", snapshot: current))

        for invalid in ["D", "L", "Left Hypothalamus", "RightHypothalamus", "h", "unknown", ""] {
            XCTAssertFalse(history.follow(invalid, snapshot: rejected), invalid)
            assertVisit(history, "S", current)
            XCTAssertTrue(history.canGoBack)
        }
        XCTAssertTrue(history.back())
        assertVisit(history, "H", middle)
        XCTAssertTrue(history.back())
        assertVisit(history, "S", root)
        XCTAssertFalse(history.canGoBack)
    }
}
