import XCTest
@testable import BrainMap

final class RelatedAreaResolverTests: XCTestCase {
    private typealias Destination = RelatedAreaDestination
    private typealias Resolver = RelatedAreaResolver
    private typealias Option = Resolver.Option

    private struct ExpectedLink {
        let source: String
        let target: String
        let role: Destination.Role
        let reason: String
        let keys: [String]
    }

    // Frozen from #170 RD-03 and the authored #144 records before inspecting the resolver.
    private let expected: [ExpectedLink] = [
        .init(source: "H", target: "S", role: .containing,
              reason: "The suprachiasmatic nucleus (SCN) sits near the front of the hypothalamus.",
              keys: ["Human", "SCNref"]),
        .init(source: "H", target: "D", role: .containing,
              reason: "The dorsomedial hypothalamic nucleus (DMH) is another nucleus within this region.",
              keys: ["Human"]),
        .init(source: "S", target: "H", role: .direct,
              reason: "The atlas groups the SCN with the rest of the hypothalamus on each side.",
              keys: ["AtlasH", "Human"]),
        .init(source: "D", target: "H", role: .direct,
              reason: "The atlas includes the DMH in the hypothalamus group on each side.",
              keys: ["AtlasH", "Human"]),
        .init(source: "D", target: "L", role: .direct,
              reason: "Researchers propose that in rats the DMH may act as a relay between the SCN and the locus coeruleus.",
              keys: ["AJ"]),
        .init(source: "L", target: "D", role: .containing,
              reason: "In rats, the dorsomedial hypothalamic nucleus (DMH) may relay the influence of the brain’s clock (SCN) on LC activity.",
              keys: ["AJ"])
    ]

    private func record(_ concept: String, _ side: Destination.Side) -> String {
        let prefix = side == .left ? "Left" : "Right"
        switch concept {
        case "H": return prefix + "Hypothalamus"
        case "L": return prefix + "ROI589"
        default: return prefix + "Hypothalamus"
        }
    }

    private func destination(_ concept: String, _ side: Destination.Side) -> Destination {
        let isGrouped = concept == "S" || concept == "D"
        return Destination(conceptID: concept, side: side, recordID: record(concept, side),
                           role: isGrouped ? .containing : .direct)
    }

    private func expectedDestination(_ link: ExpectedLink, _ side: Destination.Side) -> Destination {
        let recordID: String
        if link.role == .containing {
            recordID = record("H", side)
        } else {
            recordID = record(link.target, side)
        }
        return Destination(conceptID: link.target, side: side, recordID: recordID, role: link.role)
    }

    private func links(from source: String) -> [ExpectedLink] {
        expected.filter { $0.source == source }
    }

    func testFrozenOrderedDestinationsReasonsAndEvidenceOnBothSides() throws {
        for side in [Destination.Side.left, .right] {
            for source in ["H", "S", "D", "L"] {
                let actual = Resolver.options(from: destination(source, side))
                let expectedLinks = links(from: source)
                XCTAssertEqual(actual.map(\.destination), expectedLinks.map { expectedDestination($0, side) }, "\(source), \(side)")
                XCTAssertEqual(actual.map { $0.evidence.relationship.reason }, expectedLinks.map(\.reason), "\(source), \(side)")
                XCTAssertEqual(actual.map { $0.evidence.relationship.citationKeys }, expectedLinks.map(\.keys), "\(source), \(side)")

                for (option, link) in zip(actual, expectedLinks) {
                    XCTAssertEqual(option.evidence.target.id, link.target)
                    XCTAssertEqual(option.evidence.relationship.id, link.target)
                    XCTAssertEqual(option.evidence.citations.map(\.key), link.keys)
                    let card = link.role == .direct
                        ? AnatomyCardAdapter.selected(recordID: option.destination.recordID, isPreview: false)
                        : AnatomyCardAdapter.grouped(conceptID: link.target, side: side == .left ? .left : .right, isPreview: false)
                    XCTAssertEqual(option.content, card?.content)
                    XCTAssertEqual(option.content.conceptID, link.target)
                    XCTAssertEqual(option.content.references.map(\.key), link.target == "L"
                                   ? ["AtlasL", "AJ", "Cl"]
                                   : link.target == "H" ? ["AtlasH", "Human", "SCNref"]
                                   : link.target == "D" ? ["AtlasH", "Human", "AJ"]
                                   : ["AtlasH", "Human", "SCNref"])

                    if source == "D" && link.target == "H" {
                        let atlasH = try XCTUnwrap(option.evidence.citations.first { $0.key == "AtlasH" })
                        XCTAssertEqual(atlasH.identifier, "10.5522/04/24243835")
                        XCTAssertEqual(atlasH.locator,
                                       "Brain Map #57, forebrain audit (7660121428). Hypothalamus group, 28 labels including 160 and 229.")
                    }
                    if link.target == "L" {
                        let atlasL = try XCTUnwrap(option.content.references.first { $0.key == "AtlasL" })
                        XCTAssertEqual(atlasL.identifier, "10.5522/04/24243835")
                        XCTAssertEqual(atlasL.locator,
                                       "Brain Map #57, brainstem audit (7660131302). Row 589, paired records.")
                        let aj = try XCTUnwrap(option.evidence.citations.first { $0.key == "AJ" })
                        XCTAssertEqual(aj.identifier, "11426230")
                        XCTAssertEqual(aj.locator,
                                       "Abstract and Figs. 3–8, especially Fig. 8 for daily phase in rats.")
                    }
                }
            }
        }
        XCTAssertFalse(links(from: "S").contains { $0.target == "D" || $0.target == "L" })
        XCTAssertEqual(record("S", .left), record("D", .left))
        XCTAssertEqual(record("S", .right), record("D", .right))
        XCTAssertNotEqual(record("H", .left), record("H", .right))
    }

    func testInvalidSourceIdentityAndRoleReturnNoOptions() {
        let bad: [Destination] = [
            Destination(conceptID: "H", side: .left, recordID: "RightHypothalamus", role: .direct),
            Destination(conceptID: "H", side: .left, recordID: "LeftHypothalamus", role: .containing),
            Destination(conceptID: "S", side: .left, recordID: "LeftROI160", role: .direct),
            Destination(conceptID: "S", side: .left, recordID: "LeftHypothalamus", role: .direct),
            Destination(conceptID: "H", side: .right, recordID: "RightROI589", role: .direct),
            Destination(conceptID: "unknown", side: .left, recordID: "LeftHypothalamus", role: .direct),
            Destination(conceptID: "LeftHypothalamus", side: .left, recordID: "LeftHypothalamus", role: .direct)
        ]
        for source in bad { XCTAssertEqual(Resolver.options(from: source), [], "\(source)") }
    }

    func testEqualParentRecordsDoNotCollapseDistinctConceptOptions() {
        for side in [Destination.Side.left, .right] {
            let options = Resolver.options(from: destination("H", side))
            XCTAssertEqual(options.map(\.destination.conceptID), ["S", "D"])
            XCTAssertEqual(Set(options.map(\.destination.recordID)).count, 1)
            XCTAssertEqual(options.map(\.destination.recordID), [record("H", side), record("H", side)])
        }
    }

    private enum SceneContext: Equatable { case surroundings(Double) }
    private struct Snapshot: Equatable {
        let selectedRecordID: String
        var camera: SIMD3<Double>
        var zoom: Double
        var cut: Double
        var layers: [Double]
        var selection: String
        var context: SceneContext
    }

    private func scene(_ recordID: String, offset: Double, surroundings: Double) -> Snapshot {
        Snapshot(selectedRecordID: recordID, camera: SIMD3(offset, offset + 1, offset + 2),
                 zoom: 1 + offset, cut: 0.25 + offset, layers: [0.1 + offset, 0.5, 0.9],
                 selection: "selection-\(offset)", context: .surroundings(surroundings))
    }

    func testRealOptionsFeedHistoryAndRestoreEveryOriginalSnapshotValue() throws {
        for side in [Destination.Side.left, .right] {
            let h = destination("H", side)
            let hScene = scene(h.recordID, offset: 0.1, surroundings: 0.2)
            let sScene = scene(h.recordID, offset: 0.4, surroundings: 0.0)
            var history = RelatedAreaHistory(root: h, snapshot: hScene)
            let hToS = try XCTUnwrap(Resolver.options(from: h).first { $0.destination.conceptID == "S" })
            XCTAssertTrue(history.follow(hToS.destination, snapshot: sScene))
            let sToH = try XCTUnwrap(Resolver.options(from: hToS.destination).first { $0.destination.conceptID == "H" })
            XCTAssertTrue(history.follow(sToH.destination, snapshot: scene(h.recordID, offset: 0.7, surroundings: 0.6)))
            XCTAssertTrue(history.back())
            XCTAssertEqual(history.current.destination, hToS.destination)
            XCTAssertEqual(history.current.snapshot, sScene)
            XCTAssertTrue(history.back())
            XCTAssertEqual(history.current.destination, h)
            XCTAssertEqual(history.current.snapshot, hScene)
            XCTAssertFalse(history.canGoBack)

            let dOption = try XCTUnwrap(Resolver.options(from: h).first { $0.destination.conceptID == "D" })
            let lOption = try XCTUnwrap(Resolver.options(from: dOption.destination).first { $0.destination.conceptID == "L" })
            var indirect = RelatedAreaHistory(root: h, snapshot: hScene)
            XCTAssertTrue(indirect.follow(dOption.destination, snapshot: scene(h.recordID, offset: 1, surroundings: 0.3)))
            XCTAssertTrue(indirect.follow(lOption.destination, snapshot: scene(h.recordID, offset: 2, surroundings: 0.8)))
            XCTAssertEqual(indirect.current.destination, lOption.destination)
            XCTAssertEqual(indirect.current.snapshot.selectedRecordID, h.recordID)
            XCTAssertEqual(indirect.current.snapshot.context, .surroundings(0.8))
            XCTAssertTrue(indirect.back())
            XCTAssertEqual(indirect.current.destination, dOption.destination)
            XCTAssertTrue(indirect.back())
            XCTAssertEqual(indirect.current.destination, h)
            XCTAssertEqual(indirect.current.snapshot, hScene)
        }
    }
}
