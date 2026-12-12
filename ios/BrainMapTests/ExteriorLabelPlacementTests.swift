import XCTest
@testable import BrainMap

final class ExteriorLabelPlacementTests: XCTestCase {
    private typealias Record = ExteriorLabelPlacement.Record
    private typealias Sample = ExteriorLabelPlacement.Sample
    private typealias Placement = ExteriorLabelPlacement.Placement
    private typealias Row = (id: String, primary: CGPoint, alternate: CGPoint)

    // #107, comment 7660511450. Expected origins are literals, independent of centring logic.
    private let base: [Row] = [
        ("L", CGPoint(x: 260, y: 135), CGPoint(x: 330, y: 210)),
        ("R", CGPoint(x: 170, y: 135), CGPoint(x: 100, y: 210)),
        ("C", CGPoint(x: 170, y: 300), CGPoint(x: 125, y: 295)),
        ("S", CGPoint(x: 215, y: 360), CGPoint(x: 285, y: 385))
    ]
    private let left = Placement(id: "L", sampleIndex: 0, rect: CGRect(x: 200, y: 117, width: 120, height: 36))
    private let leftAlt = Placement(id: "L", sampleIndex: 1, rect: CGRect(x: 270, y: 192, width: 120, height: 36))
    private let right = Placement(id: "R", sampleIndex: 0, rect: CGRect(x: 110, y: 117, width: 120, height: 36))
    private let rightAlt = Placement(id: "R", sampleIndex: 1, rect: CGRect(x: 40, y: 192, width: 120, height: 36))
    private let cerebellum = Placement(id: "C", sampleIndex: 0, rect: CGRect(x: 110, y: 282, width: 120, height: 36))
    private let cerebellumAlt = Placement(id: "C", sampleIndex: 1, rect: CGRect(x: 65, y: 277, width: 120, height: 36))
    private let stem = Placement(id: "S", sampleIndex: 0, rect: CGRect(x: 155, y: 342, width: 120, height: 36))

    private struct Evidence {
        var enabled = true
        var retained = true
        var inIsolationScope = true
        var visibleSurfaceID: String?
        var pickerID: String?
    }

    private func records(
        _ rows: [Row], size: CGSize = CGSize(width: 120, height: 36), primaryOnly: Bool = false,
        alter: (String, Int, inout Evidence) -> Void = { _, _, _ in }
    ) -> [Record] {
        rows.map { row in
            let points = primaryOnly ? [row.primary] : [row.primary, row.alternate]
            return Record(id: row.id, size: size, samples: points.enumerated().map { index, point in
                var evidence = Evidence(visibleSurfaceID: row.id, pickerID: row.id)
                alter(row.id, index, &evidence)
                return Sample(point: point, enabled: evidence.enabled, retained: evidence.retained,
                              inIsolationScope: evidence.inIsolationScope,
                              visibleSurfaceID: evidence.visibleSurfaceID, pickerID: evidence.pickerID)
            })
        }
    }

    private func resolve(
        _ records: [Record], cap: Int = 4, selected: String? = nil,
        workspace: CGRect = CGRect(x: 0, y: 0, width: 430, height: 700),
        exclusions: [CGRect] = [], enabled: Bool = true, manifestPresent: Bool = true
    ) -> [Placement] {
        ExteriorLabelPlacement.resolve(
            workspace: workspace, exclusions: exclusions, maximumCount: cap, selectedID: selected,
            enabled: enabled, manifestPresent: manifestPresent, records: records
        )
    }

    func testBaseCapacityAndSelectionBeforeCollision() {
        let primary = records(base, primaryOnly: true)
        XCTAssertEqual(resolve(primary, cap: 2), [left, cerebellum])
        XCTAssertEqual(resolve(primary), [left, cerebellum, stem])
        let both = records(base)
        XCTAssertEqual(resolve(both, cap: 2), [left, rightAlt])
        XCTAssertEqual(resolve(both), [left, rightAlt, cerebellum, stem])
        XCTAssertEqual(resolve(both, selected: "R"), [right, leftAlt, cerebellum, stem])
        XCTAssertEqual(resolve(both, cap: 2, selected: "S"), [stem, left])
    }

    func testLargerTextDisplacesStemToAlternate() {
        XCTAssertEqual(resolve(records(base, size: CGSize(width: 176, height: 64))), [
            Placement(id: "L", sampleIndex: 0, rect: CGRect(x: 172, y: 103, width: 176, height: 64)),
            Placement(id: "R", sampleIndex: 1, rect: CGRect(x: 12, y: 178, width: 176, height: 64)),
            Placement(id: "C", sampleIndex: 0, rect: CGRect(x: 82, y: 268, width: 176, height: 64)),
            Placement(id: "S", sampleIndex: 1, rect: CGRect(x: 197, y: 353, width: 176, height: 64))
        ])
    }

    func testBottomPanelBlocksSelectedStemWithoutConsumingCapacity() {
        let panel = CGRect(x: 0, y: 340, width: 430, height: 360)
        let both = records(base)
        XCTAssertEqual(resolve(both, selected: "S", exclusions: [panel]), [left, rightAlt, cerebellum])
        XCTAssertEqual(resolve(both, cap: 1, selected: "S", exclusions: [panel]), [left])
    }

    func testSelectedStemRequiresVisibleSurfaceEvenWhenPickerMatches() {
        // A solid S hit behind a nearer ghost C cannot establish that S is visible.
        for surface: String? in ["C", nil] {
            let covered = records(base) { id, _, evidence in
                if id == "S" { evidence.visibleSurfaceID = surface }
            }
            XCTAssertEqual(resolve(covered, selected: "S"), [left, rightAlt, cerebellum])
        }
    }

    func testNearerCoversBothStemSamplesThenMovesAway() {
        let both = records(base)
        let covered = records(base) { id, _, evidence in
            if id == "S" {
                evidence.visibleSurfaceID = "C"
                evidence.pickerID = "C"
            }
        }
        let expected = [stem, left, rightAlt, cerebellum]
        XCTAssertEqual(resolve(both, selected: "S"), expected)
        XCTAssertEqual(resolve(covered, selected: "S"), [left, rightAlt, cerebellum])
        XCTAssertEqual(resolve(both, selected: "S"), expected)
        XCTAssertEqual(resolve(both, selected: "S"), expected)
    }

    func testPickerMismatchAloneUsesOriginalAlternateIndex() {
        let mismatch = records(base) { id, index, evidence in
            if id == "L" && index == 0 { evidence.pickerID = "R" }
        }
        XCTAssertEqual(resolve(mismatch), [leftAlt, right, cerebellum, stem])
    }

    func testClipPrimaryThenBothThenRestore() {
        let clippedPrimary = records(base) { id, index, evidence in
            if id == "C" && index == 0 { evidence.retained = false }
        }
        let clippedBoth = records(base) { id, _, evidence in
            if id == "C" { evidence.retained = false }
        }
        XCTAssertEqual(resolve(clippedPrimary), [left, rightAlt, cerebellumAlt, stem])
        XCTAssertEqual(resolve(clippedPrimary, selected: "C"), [cerebellumAlt, left, rightAlt, stem])
        XCTAssertEqual(resolve(clippedBoth), [left, rightAlt, stem])
        XCTAssertEqual(resolve(clippedBoth, selected: "C"), [left, rightAlt, stem])
        XCTAssertEqual(resolve(records(base), selected: "C"), [cerebellum, left, rightAlt, stem])
    }

    func testHiddenCortexAndIsolationOverrideSelectionAndMatchingHits() {
        let hidden = records(base) { id, _, evidence in
            if id == "L" || id == "R" { evidence.enabled = false }
        }
        XCTAssertEqual(resolve(hidden, selected: "L"), [cerebellum, stem])
        let isolated = records(base) { id, _, evidence in
            evidence.inIsolationScope = id == "S"
        }
        XCTAssertEqual(resolve(isolated, selected: "R"), [stem])
    }

    func testStaleSelectionAndGlobalGates() {
        let both = records(base)
        XCTAssertEqual(resolve(both, selected: "absent"), [left, rightAlt, cerebellum, stem])
        XCTAssertEqual(resolve(both, selected: "R", enabled: false), [])
        XCTAssertEqual(resolve(both, selected: "R", manifestPresent: false), [])
        XCTAssertEqual(resolve(both, cap: 0, selected: "R"), [])
    }

    func testWideAndReflectedKeepOriginalIDsAtDifferentLocations() {
        let workspace = CGRect(x: 0, y: 0, width: 1210, height: 900)
        let panel = CGRect(x: 800, y: 0, width: 410, height: 900)
        let wide = records([
            ("L", CGPoint(x: 580, y: 185), CGPoint(x: 720, y: 260)),
            ("R", CGPoint(x: 400, y: 185), CGPoint(x: 260, y: 260)),
            ("C", CGPoint(x: 400, y: 350), CGPoint(x: 310, y: 345)),
            ("S", CGPoint(x: 490, y: 410), CGPoint(x: 630, y: 435))
        ])
        XCTAssertEqual(resolve(wide, workspace: workspace, exclusions: [panel]), [
            Placement(id: "L", sampleIndex: 0, rect: CGRect(x: 520, y: 167, width: 120, height: 36)),
            Placement(id: "R", sampleIndex: 0, rect: CGRect(x: 340, y: 167, width: 120, height: 36)),
            Placement(id: "C", sampleIndex: 0, rect: CGRect(x: 340, y: 332, width: 120, height: 36)),
            Placement(id: "S", sampleIndex: 0, rect: CGRect(x: 430, y: 392, width: 120, height: 36))
        ])
        let reflected = records([
            ("L", CGPoint(x: 220, y: 185), CGPoint(x: 80, y: 260)),
            ("R", CGPoint(x: 400, y: 185), CGPoint(x: 540, y: 260)),
            ("C", CGPoint(x: 400, y: 350), CGPoint(x: 490, y: 345)),
            ("S", CGPoint(x: 310, y: 410), CGPoint(x: 170, y: 435))
        ])
        XCTAssertEqual(resolve(reflected, workspace: workspace, exclusions: [panel]), [
            Placement(id: "L", sampleIndex: 0, rect: CGRect(x: 160, y: 167, width: 120, height: 36)),
            Placement(id: "R", sampleIndex: 0, rect: CGRect(x: 340, y: 167, width: 120, height: 36)),
            Placement(id: "C", sampleIndex: 0, rect: CGRect(x: 340, y: 332, width: 120, height: 36)),
            Placement(id: "S", sampleIndex: 0, rect: CGRect(x: 250, y: 392, width: 120, height: 36))
        ])
    }

    func testWorkspaceAndControlAllowContactButRejectOnePointIntrusion() {
        let first = records([base[0]], primaryOnly: true)
        let bounds = CGRect(x: 200, y: 117, width: 120, height: 36)
        XCTAssertEqual(resolve(first, workspace: bounds), [left])
        XCTAssertEqual(resolve(first, workspace: bounds.offsetBy(dx: 1, dy: 0)), [])
        let control = CGRect(x: 200, y: 153, width: 120, height: 10)
        XCTAssertEqual(resolve(first, exclusions: [control]), [left])
        XCTAssertEqual(resolve(first, exclusions: [control.offsetBy(dx: 0, dy: -1)]), [])
    }

    func testLabelsAllowEdgeContactButRejectOnePointOverlap() {
        let touching: Row = ("R", CGPoint(x: 140, y: 135), .zero)
        let overlapping: Row = ("R", CGPoint(x: 141, y: 135), .zero)
        XCTAssertEqual(resolve(records([base[0], touching], primaryOnly: true)), [
            left, Placement(id: "R", sampleIndex: 0, rect: CGRect(x: 80, y: 117, width: 120, height: 36))
        ])
        XCTAssertEqual(resolve(records([base[0], overlapping], primaryOnly: true)), [left])
    }

    func testDuplicateIDAndAbsentSamplesDoNotSpendSlots() {
        let empty = Record(id: "empty", size: CGSize(width: 120, height: 36), samples: [])
        let duplicate: Row = ("L", CGPoint(x: 330, y: 210), .zero)
        let input = [empty] + records([base[0], duplicate, base[2]], primaryOnly: true)
        XCTAssertEqual(resolve(input, cap: 2), [left, cerebellum])
    }
}
