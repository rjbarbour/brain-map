import XCTest
@testable import BrainMap

final class NetworkKeyTests: XCTestCase {
    @MainActor
    func testForwardProjectionAndRouteKeepDirectionWhenReadingOrderChanges() {
        let rows = NetworkKey(examples: [
            .init(first: "A", second: "B", kind: .direct, direction: .forward),
            .init(first: "A", second: "B", kind: .indirect(relay: "R"), direction: .forward)
        ]).rows
        let direct = "Direct projection from A to B."
        let indirect = "Indirect route from A via R to B."
        XCTAssertEqual(rows.map(\.kind), [.direct, .indirect(relay: "R")])
        XCTAssertEqual(rows.map(\.mark), [.solid, .brokenWithRelay])
        XCTAssertEqual(rows.map(\.direction), [.forward, .forward])
        XCTAssertEqual(rows.map(\.text), [direct, indirect])
        XCTAssertEqual(rows.map(\.accessibilityLabel), [direct, indirect])

        let reordered = NetworkKey(examples: [
            .init(first: "A", second: "B", kind: .indirect(relay: "R"), direction: .forward),
            .init(first: "A", second: "B", kind: .direct, direction: .forward)
        ]).rows
        XCTAssertEqual(reordered.map(\.kind), [.indirect(relay: "R"), .direct])
        XCTAssertEqual(reordered.map(\.mark), [.brokenWithRelay, .solid])
        XCTAssertEqual(reordered.map(\.direction), [.forward, .forward])
        XCTAssertEqual(reordered.map(\.text), [indirect, direct])
        XCTAssertEqual(reordered.map(\.accessibilityLabel), [indirect, direct])
    }

    @MainActor
    func testExplicitReverseDirectionSwapsSourceAndDestination() {
        let rows = NetworkKey(examples: [
            .init(first: "A", second: "B", kind: .direct, direction: .reverse),
            .init(first: "A", second: "B", kind: .indirect(relay: "R"), direction: .reverse)
        ]).rows
        let expected = ["Direct projection from B to A.", "Indirect route from B via R to A."]
        XCTAssertEqual(rows.map(\.kind), [.direct, .indirect(relay: "R")])
        XCTAssertEqual(rows.map(\.mark), [.solid, .brokenWithRelay])
        XCTAssertEqual(rows.map(\.direction), [.reverse, .reverse])
        XCTAssertEqual(rows.map(\.text), expected)
        XCTAssertEqual(rows.map(\.accessibilityLabel), expected)
    }

    @MainActor
    func testUnspecifiedDirectionLeavesBothSamplesWithoutArrows() {
        let rows = NetworkKey(examples: [
            .init(first: "A", second: "B", kind: .direct),
            .init(first: "A", second: "B", kind: .indirect(relay: "R"))
        ]).rows
        let expected = [
            "Direct projection between A and B. Direction unspecified.",
            "Indirect route between A and B via R. Direction unspecified."
        ]
        XCTAssertEqual(rows.map(\.kind), [.direct, .indirect(relay: "R")])
        XCTAssertEqual(rows.map(\.mark), [.solid, .brokenWithRelay])
        XCTAssertEqual(rows.map(\.direction), [nil, nil])
        XCTAssertEqual(rows.map(\.text), expected)
        XCTAssertEqual(rows.map(\.accessibilityLabel), expected)
    }

    @MainActor
    func testAssociationAndContainmentIgnoreDirectionAndOmitUnsupportedRows() {
        let rows = NetworkKey(examples: [
            .init(first: "A", second: "B", kind: .association, direction: .forward),
            .init(first: "C", second: "D", kind: .unsupported, direction: .forward),
            .init(first: "A", second: "B", kind: .containment, direction: .reverse)
        ]).rows
        let expected = ["Functional association between A and B.", "A is within B."]
        XCTAssertEqual(rows.map(\.kind), [.association, .containment])
        XCTAssertEqual(rows.map(\.mark), [.dotted, .enclosure])
        XCTAssertEqual(rows.map(\.direction), [nil, nil])
        XCTAssertEqual(rows.map(\.text), expected)
        XCTAssertEqual(rows.map(\.accessibilityLabel), expected)
    }

    @MainActor
    func testEmptyAndUnsupportedOnlyInputProduceNoRows() {
        XCTAssertTrue(NetworkKey(examples: []).rows.isEmpty)
        XCTAssertTrue(NetworkKey(examples: [
            .init(first: "A", second: "B", kind: .unsupported)
        ]).rows.isEmpty)
    }
}
