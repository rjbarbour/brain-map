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

    private func records(
        _ rows: [Row], size: CGSize = CGSize(width: 120, height: 36), primaryOnly: Bool = false
    ) -> [Record] {
        rows.map { row in
            let points = primaryOnly ? [row.primary] : [row.primary, row.alternate]
            return Record(id: row.id, size: size, samples: points.map {
                Sample(point: $0, enabled: true, retained: true, inIsolationScope: true,
                       visibleSurfaceID: row.id, pickerID: row.id)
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
}
