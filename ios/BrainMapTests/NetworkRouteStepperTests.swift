import XCTest
@testable import BrainMap

final class NetworkRouteStepperTests: XCTestCase {
    // All concepts, meshes and evidence tokens are synthetic.
    private struct Node: Equatable {
        let conceptID: String
        let mesh: String?
    }

    private struct Relationship: Equatable {
        let id: String
        let direction: String?
        let evidenceKey: String
        let species: String
        let uncertainty: String
    }

    private typealias Route = NetworkRouteStepper<Node, Relationship>

    private let a = Node(conceptID: "A", mesh: "P")
    private let b = Node(conceptID: "B", mesh: "P")
    private let c = Node(conceptID: "C", mesh: "Q")
    private let r1 = Relationship(
        id: "r1", direction: "A → B", evidenceKey: "e1", species: "s1", uncertainty: "t1"
    )
    private let r2 = Relationship(
        id: "r2", direction: "C → B", evidenceKey: "e2", species: "s2", uncertainty: "t2"
    )

    private let x = Node(conceptID: "X", mesh: "R")
    private let y = Node(conceptID: "Y", mesh: nil)
    private let z = Node(conceptID: "Z", mesh: "S")
    private let u = Relationship(
        id: "u", direction: nil, evidenceKey: "e3", species: "s3", uncertainty: "t3"
    )
    private let v = Relationship(
        id: "v", direction: "Y → Z", evidenceKey: "e4", species: "s4", uncertainty: "t4"
    )

    func testSharedMeshAndAuthoredDirectionFromBothEnds() throws {
        var forward = try XCTUnwrap(Route(nodes: [a, b, c], relationships: [r1, r2], startingIndex: 0))
        assertState(forward, a, 0, canAdvance: true, canRetreat: false)
        assertMove(forward.advance(), b, r1)
        assertState(forward, b, 1, canAdvance: true, canRetreat: true)
        assertMove(forward.advance(), c, r2)
        assertState(forward, c, 2, canAdvance: false, canRetreat: true)

        var backward = try XCTUnwrap(Route(nodes: [a, b, c], relationships: [r1, r2], startingIndex: 2))
        assertState(backward, c, 2, canAdvance: false, canRetreat: true)
        assertMove(backward.retreat(), b, r2)
        assertState(backward, b, 1, canAdvance: true, canRetreat: true)
        assertMove(backward.retreat(), a, r1)
        assertState(backward, a, 0, canAdvance: true, canRetreat: false)

        for _ in 0..<2 {
            XCTAssertNil(forward.advance())
            assertState(forward, c, 2, canAdvance: false, canRetreat: true)
            XCTAssertNil(backward.retreat())
            assertState(backward, a, 0, canAdvance: true, canRetreat: false)
        }
    }

    func testImmediateReversalAtBCrossesTheSameSpan() throws {
        var route = try XCTUnwrap(Route(nodes: [a, b, c], relationships: [r1, r2], startingIndex: 2))
        assertState(route, c, 2, canAdvance: false, canRetreat: true)
        assertMove(route.retreat(), b, r2)
        assertState(route, b, 1, canAdvance: true, canRetreat: true)
        assertMove(route.advance(), c, r2)
        assertState(route, c, 2, canAdvance: false, canRetreat: true)
    }

    func testMissingMeshAndUndirectedAssociationSurviveRoundTrip() throws {
        var first = try XCTUnwrap(Route(nodes: [a, b, c], relationships: [r1, r2], startingIndex: 1))
        assertState(first, b, 1, canAdvance: true, canRetreat: true)
        var second = try XCTUnwrap(Route(nodes: [x, y, z], relationships: [u, v], startingIndex: 2))
        assertState(second, z, 2, canAdvance: false, canRetreat: true)
        assertMove(second.retreat(), y, v)
        assertState(second, y, 1, canAdvance: true, canRetreat: true)
        assertMove(second.retreat(), x, u)
        assertState(second, x, 0, canAdvance: true, canRetreat: false)
        assertMove(second.advance(), y, u)
        assertState(second, y, 1, canAdvance: true, canRetreat: true)
        assertMove(second.advance(), z, v)
        assertState(second, z, 2, canAdvance: false, canRetreat: true)

        assertState(first, b, 1, canAdvance: true, canRetreat: true)
        assertMove(first.advance(), c, r2)
        assertState(first, c, 2, canAdvance: false, canRetreat: true)
    }

    func testInteriorStartAndIndependentCopies() throws {
        var left = try XCTUnwrap(Route(nodes: [a, b, c], relationships: [r1, r2], startingIndex: 1))
        assertState(left, b, 1, canAdvance: true, canRetreat: true)
        var right = left
        assertMove(left.retreat(), a, r1)
        assertState(left, a, 0, canAdvance: true, canRetreat: false)
        assertState(right, b, 1, canAdvance: true, canRetreat: true)
        assertMove(right.advance(), c, r2)
        assertState(right, c, 2, canAdvance: false, canRetreat: true)
        assertState(left, a, 0, canAdvance: true, canRetreat: false)
    }

    func testSingletonHasNoMoves() throws {
        var route = try XCTUnwrap(Route(nodes: [a], relationships: [], startingIndex: 0))
        assertState(route, a, 0, canAdvance: false, canRetreat: false)
        for _ in 0..<2 {
            XCTAssertNil(route.advance())
            assertState(route, a, 0, canAdvance: false, canRetreat: false)
            XCTAssertNil(route.retreat())
            assertState(route, a, 0, canAdvance: false, canRetreat: false)
        }
    }

    func testRejectsMalformedRoutesAndInvalidStartingIndices() {
        XCTAssertNil(Route(nodes: [], relationships: [], startingIndex: 0))
        XCTAssertNil(Route(nodes: [a, b, c], relationships: [r1], startingIndex: 0))
        XCTAssertNil(Route(nodes: [a, b], relationships: [r1, r2], startingIndex: 0))
        for index in [Int.min, -1, 3, Int.max] {
            XCTAssertNil(Route(nodes: [a, b, c], relationships: [r1, r2], startingIndex: index))
        }
    }

    private func assertMove(
        _ move: (destination: Node, relationship: Relationship)?,
        _ destination: Node, _ relationship: Relationship,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        XCTAssertEqual(move?.destination, destination, file: file, line: line)
        XCTAssertEqual(move?.relationship, relationship, file: file, line: line)
    }

    private func assertState(
        _ route: Route, _ node: Node, _ index: Int, canAdvance: Bool, canRetreat: Bool,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        XCTAssertEqual(route.current, node, file: file, line: line)
        XCTAssertEqual(route.index, index, file: file, line: line)
        XCTAssertEqual(route.canAdvance, canAdvance, file: file, line: line)
        XCTAssertEqual(route.canRetreat, canRetreat, file: file, line: line)
    }
}
