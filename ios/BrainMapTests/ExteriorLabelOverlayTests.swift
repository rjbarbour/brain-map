import XCTest
@testable import BrainMap

final class ExteriorLabelOverlayTests: XCTestCase {
    private typealias Placement = ExteriorLabelPlacement.Placement
    private typealias Record = ExteriorLabelPlacement.Record
    private typealias Sample = ExteriorLabelPlacement.Sample

    // #107, comment 7660511450. Expected origins are literal workspace coordinates.
    private let left = Placement(id: "LeftHemisphere", sampleIndex: 0,
                                 rect: CGRect(x: 200, y: 117, width: 120, height: 36))
    private let rightAlt = Placement(id: "RightHemisphere", sampleIndex: 1,
                                     rect: CGRect(x: 40, y: 192, width: 120, height: 36))
    private let cerebellum = Placement(id: "Cerebellum", sampleIndex: 0,
                                       rect: CGRect(x: 110, y: 282, width: 120, height: 36))
    private let stem = Placement(id: "BrainstemShell", sampleIndex: 0,
                                 rect: CGRect(x: 155, y: 342, width: 120, height: 36))

    private func record(
        _ id: String, _ points: [CGPoint], size: CGSize = CGSize(width: 120, height: 36),
        clipped: Int = 0
    ) -> Record {
        Record(id: id, size: size, samples: points.enumerated().map { index, point in
            Sample(point: point, enabled: true, retained: index >= clipped, inIsolationScope: true,
                   visibleSurfaceID: id, pickerID: id)
        })
    }

    private func records(size: CGSize = CGSize(width: 120, height: 36), clipped: Int = 0) -> [Record] {
        [
            record("LeftHemisphere", [.init(x: 260, y: 135), .init(x: 330, y: 210)], size: size),
            record("RightHemisphere", [.init(x: 170, y: 135), .init(x: 100, y: 210)], size: size),
            record("Cerebellum", [.init(x: 170, y: 300), .init(x: 125, y: 295)], size: size, clipped: clipped),
            record("BrainstemShell", [.init(x: 215, y: 360), .init(x: 285, y: 385)], size: size)
        ]
    }

    @MainActor
    private func resolve(
        _ records: [Record], selected: String? = nil,
        workspace: CGRect = CGRect(x: 0, y: 0, width: 430, height: 700), exclusions: [CGRect] = [],
        enabled: Bool = true, manifestPresent: Bool = true, current: UInt64 = 1, sampled: UInt64 = 1
    ) -> [Placement] {
        ExteriorLabelOverlay.resolve(
            workspace: workspace, exclusions: exclusions, selectedID: selected,
            enabled: enabled, manifestPresent: manifestPresent, currentRevision: current,
            sampleRevision: sampled, records: records
        )
    }

    @MainActor
    func testSelectedHemisphereWinsCollisionAndPanelSuppressesSelectedStem() async {
        XCTAssertEqual(resolve(records(), selected: "RightHemisphere"), [
            Placement(id: "RightHemisphere", sampleIndex: 0, rect: CGRect(x: 110, y: 117, width: 120, height: 36)),
            Placement(id: "LeftHemisphere", sampleIndex: 1, rect: CGRect(x: 270, y: 192, width: 120, height: 36)),
            cerebellum, stem
        ])
        let panel = CGRect(x: 0, y: 340, width: 430, height: 360)
        XCTAssertEqual(resolve(records(), selected: "BrainstemShell", exclusions: [panel]),
                       [left, rightAlt, cerebellum])
    }

    @MainActor
    func testSelectedCerebellumUsesAlternateThenDisappearsAndReturns() async {
        let expected = [cerebellum, left, rightAlt, stem]
        XCTAssertEqual(resolve(records(), selected: "Cerebellum"), expected)
        XCTAssertEqual(resolve(records(clipped: 1), selected: "Cerebellum"), [
            Placement(id: "Cerebellum", sampleIndex: 1, rect: CGRect(x: 65, y: 277, width: 120, height: 36)),
            left, rightAlt, stem
        ])
        XCTAssertEqual(resolve(records(clipped: 2), selected: "Cerebellum"), [left, rightAlt, stem])
        XCTAssertEqual(resolve(records(), selected: "Cerebellum"), expected)
    }

    @MainActor
    func testLargerMeasuredTextDisplacesStemWithoutShrinking() async {
        XCTAssertEqual(resolve(records(size: CGSize(width: 176, height: 64))), [
            Placement(id: "LeftHemisphere", sampleIndex: 0, rect: CGRect(x: 172, y: 103, width: 176, height: 64)),
            Placement(id: "RightHemisphere", sampleIndex: 1, rect: CGRect(x: 12, y: 178, width: 176, height: 64)),
            Placement(id: "Cerebellum", sampleIndex: 0, rect: CGRect(x: 82, y: 268, width: 176, height: 64)),
            Placement(id: "BrainstemShell", sampleIndex: 1, rect: CGRect(x: 197, y: 353, width: 176, height: 64))
        ])
    }

    @MainActor
    func testReflectedViewPreservesOriginalSidesAndManifestOrder() async {
        let reflected = [
            record("RightHemisphere", [.init(x: 400, y: 185)]),
            record("LeftHemisphere", [.init(x: 220, y: 185)]),
            record("Cerebellum", [.init(x: 400, y: 350)]),
            record("BrainstemShell", [.init(x: 310, y: 410)])
        ]
        let workspace = CGRect(x: 0, y: 0, width: 1210, height: 900)
        let panel = CGRect(x: 800, y: 0, width: 410, height: 900)
        XCTAssertEqual(resolve(reflected, workspace: workspace, exclusions: [panel]), [
            Placement(id: "RightHemisphere", sampleIndex: 0, rect: CGRect(x: 340, y: 167, width: 120, height: 36)),
            Placement(id: "LeftHemisphere", sampleIndex: 0, rect: CGRect(x: 160, y: 167, width: 120, height: 36)),
            Placement(id: "Cerebellum", sampleIndex: 0, rect: CGRect(x: 340, y: 332, width: 120, height: 36)),
            Placement(id: "BrainstemShell", sampleIndex: 0, rect: CGRect(x: 250, y: 392, width: 120, height: 36))
        ])
    }

    @MainActor
    func testOnlyVerifiedExteriorIDsOnceAndNoThirdAnchor() async {
        let inner = record("LeftHippocampus", [.init(x: 210, y: 510)])
        let duplicate = record("LeftHemisphere", [.init(x: 210, y: 600)])
        XCTAssertEqual(resolve([inner] + records() + [duplicate], selected: inner.id),
                       [left, rightAlt, cerebellum, stem])
        XCTAssertEqual(resolve([records()[0], duplicate]), [left])
        let third = record("Cerebellum", [.zero, .zero, .init(x: 170, y: 300)], clipped: 2)
        XCTAssertEqual(resolve([third], selected: third.id), [])
    }

    @MainActor
    func testManifestIdentityAndPerLabelMeasurementsInShiftedWorkspace() async {
        let records = [
            record("left-id", [.init(x: 260, y: 135)], size: CGSize(width: 162, height: 52)),
            record("right-id", [.init(x: 160, y: 230)], size: .zero),
            record("stem-id", [.init(x: 120, y: 330)]),
            record("Cerebellum", [.init(x: 210, y: 410)])
        ]
        let result = ExteriorLabelOverlay.resolve(
            workspace: CGRect(x: 80, y: 100, width: 350, height: 400), exclusions: [],
            selectedID: "right-id", enabled: true, manifestPresent: true,
            currentRevision: 4, sampleRevision: 4, records: records,
            exteriorIDs: ["left-id", "right-id", "stem-id"]
        )
        // Unmeasured right, stem outside the left edge, and an ID absent from this atlas.
        XCTAssertEqual(result, [
            Placement(id: "left-id", sampleIndex: 0, rect: CGRect(x: 179, y: 109, width: 162, height: 52))
        ])
    }

    @MainActor
    func testOffPreviewAndStaleFramesProduceNoPlacements() async {
        let full = records()
        XCTAssertEqual(resolve(full), [left, rightAlt, cerebellum, stem])
        XCTAssertEqual(resolve(full, enabled: false), [])
        XCTAssertEqual(resolve(full, manifestPresent: false), [])
        XCTAssertEqual(resolve(full, current: 2, sampled: 1), [])
        XCTAssertEqual(resolve(full, current: 2, sampled: 2), [left, rightAlt, cerebellum, stem])
        XCTAssertEqual(resolve(full, current: 3, sampled: 2), [])
    }
}
