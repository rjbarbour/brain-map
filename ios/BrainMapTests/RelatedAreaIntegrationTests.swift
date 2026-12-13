import RealityKit
import XCTest
@testable import BrainMap

@MainActor
final class RelatedAreaIntegrationTests: XCTestCase {
    private struct InspectionSnapshot: Equatable {
        let camera: BrainCameraState
        let clip: ClipPlaneState
        let layers: AtlasLayers
        let selectionID: String?
        let surroundings: Float
        let position: ViewportPosition
        let isolated: Bool
    }

    // Frozen from the authored #144 entries and #113 RD-03 before integration wiring.
    private let authoredLinks: [(source: String, target: String, reason: String, keys: [String])] = [
        ("H", "S", "The suprachiasmatic nucleus (SCN) sits near the front of the hypothalamus.", ["Human", "SCNref"]),
        ("H", "D", "The dorsomedial hypothalamic nucleus (DMH) is another nucleus within this region.", ["Human"]),
        ("S", "H", "The atlas groups the SCN with the rest of the hypothalamus on each side.", ["AtlasH", "Human"]),
        ("D", "H", "The atlas includes the DMH in the hypothalamus group on each side.", ["AtlasH", "Human"]),
        ("D", "L", "Researchers propose that in rats the DMH may act as a relay between the SCN and the locus coeruleus.", ["AJ"]),
        ("L", "D", "In rats, the dorsomedial hypothalamic nucleus (DMH) may relay the influence of the brain’s clock (SCN) on LC activity.", ["AJ"])
    ]

    private func makeScene(omittingMesh omittedID: String? = nil) -> AtlasScene {
        let specs: [(String, String, String, String)] = [
            ("LeftHypothalamus", "Hypothalamus", "left", "deep_forebrain"),
            ("RightHypothalamus", "Hypothalamus", "right", "deep_forebrain"),
            ("LeftROI589", "Locus coeruleus", "left", "brainstem_nucleus"),
            ("RightROI589", "Locus coeruleus", "right", "brainstem_nucleus")
        ]
        let records = specs.map { id, displayName, side, tier in
            AtlasStructureRecord(id: id, entityName: id, displayName: displayName, tier: tier,
                                 hemisphere: side, triangleCount: 12, colorHex: "#6EBC93",
                                 centroidMniMm: [0, 0, 0], license: "CC0-1.0", sourceLabelIds: [160])
        }
        let manifest = AtlasManifest(
            schemaVersion: "1.0.0",
            dataset: .init(name: "Related journey fixture", doi: "test", license: "CC0-1.0", archiveSha256: "fixture"),
            boundsMniMm: AtlasBoundsMniMm(min: [-50, -50, -50], max: [50, 50, 50]),
            totalTriangles: records.count * 12, structures: records
        )
        let root = Entity()
        for record in records where record.id != omittedID {
            let mesh = ModelEntity(mesh: .generateBox(size: 0.01), materials: [SimpleMaterial()])
            mesh.name = record.entityName
            root.addChild(mesh)
        }
        return AtlasScene(result: .loaded(root: root, manifest: manifest), clip: ClipPlaneState())
    }

    private func selectedInspection(_ side: RelatedAreaDestination.Side, in scene: AtlasScene) throws -> InspectionState {
        let id = side == .left ? "LeftHypothalamus" : "RightHypothalamus"
        var inspection = InspectionState()
        inspection.select(scene.selectableRecord(id: id), in: scene)
        inspection.camera.apply(.left)
        inspection.camera.scale = 1.65
        inspection.camera.magnifyScale = 1.2
        inspection.position.moveDown()
        inspection.position.moveDown()
        inspection.clip.coronal = ClipAxisState(isEnabled: true, positionMm: 12, flipDirection: true)
        inspection.clip.axial = ClipAxisState(isEnabled: true, positionMm: -8)
        inspection.layers.setOpacity(0.35, for: "cortex")
        inspection.layers.setOpacity(0.7, for: "brainstem_nucleus")
        inspection.surroundings = 0.2
        return inspection
    }

    private func snapshot(_ inspection: InspectionState) -> InspectionSnapshot {
        InspectionSnapshot(camera: inspection.camera, clip: inspection.clip, layers: inspection.layers,
                           selectionID: inspection.selection?.id, surroundings: inspection.surroundings,
                           position: inspection.position, isolated: inspection.isolated)
    }

    private func assertLink(_ option: RelatedAreaJourney.Option, source: String, target: String,
                            side: RelatedAreaDestination.Side, file: StaticString = #filePath, line: UInt = #line) {
        let expected = authoredLinks.first { $0.source == source && $0.target == target }
        XCTAssertNotNil(expected, file: file, line: line)
        XCTAssertEqual(option.evidence.relationship.reason, expected?.reason, file: file, line: line)
        XCTAssertEqual(option.evidence.citations.map(\.key), expected?.keys, file: file, line: line)
        XCTAssertEqual(option.evidence.target.id, target, file: file, line: line)
        XCTAssertEqual(option.card.content.conceptID, target, file: file, line: line)
        XCTAssertEqual(option.card.side, side == .left ? .left : .right, file: file, line: line)
        let grouped = target == "S" || target == "D"
        XCTAssertEqual(option.card.target, grouped
                       ? .containingRegionOnly(recordID: side == .left ? "LeftHypothalamus" : "RightHypothalamus",
                                               title: "Show hypothalamus")
                       : .selected(recordID: target == "H"
                                  ? (side == .left ? "LeftHypothalamus" : "RightHypothalamus")
                                  : (side == .left ? "LeftROI589" : "RightROI589")),
                       file: file, line: line)
    }

    func testSidedHypothalamusRoutesKeepAuthoredLinksAndRestoreExactVisits() async throws {
        let scene = makeScene()
        for side in [RelatedAreaDestination.Side.left, .right] {
            var inspection = try selectedInspection(side, in: scene)
            if side == .right { inspection.surroundings = 0 }
            let initial = snapshot(inspection)
            let root = try XCTUnwrap(inspection.selectedCard(in: scene))
            XCTAssertEqual(root.content.conceptID, "H")
            var journey = try XCTUnwrap(RelatedAreaJourney(root: root, inspection: inspection, scene: scene))

            let hToS = try XCTUnwrap(journey.options.first { $0.evidence.target.id == "S" })
            assertLink(hToS, source: "H", target: "S", side: side)
            XCTAssertTrue(journey.follow("S", inspection: &inspection, scene: scene))
            XCTAssertEqual(journey.card, hToS.card)
            XCTAssertNil(journey.currentFocus)
            XCTAssertEqual(snapshot(inspection), initial, "Reading must leave scene inspection untouched")

            let sToH = try XCTUnwrap(journey.options.first { $0.evidence.target.id == "H" })
            assertLink(sToH, source: "S", target: "H", side: side)
            XCTAssertTrue(journey.follow("H", inspection: &inspection, scene: scene))
            XCTAssertEqual(journey.card, sToH.card)
            XCTAssertNil(journey.currentFocus)
            XCTAssertTrue(journey.canGoBack)

            XCTAssertTrue(journey.back(inspection: &inspection, scene: scene))
            XCTAssertEqual(journey.card, hToS.card)
            XCTAssertEqual(journey.currentFocus, "H")
            XCTAssertTrue(journey.back(inspection: &inspection, scene: scene))
            XCTAssertEqual(journey.card, root)
            XCTAssertEqual(journey.currentFocus, "S")
            XCTAssertFalse(journey.canGoBack)
            XCTAssertEqual(snapshot(inspection), initial)

            let hToD = try XCTUnwrap(journey.options.first { $0.evidence.target.id == "D" })
            assertLink(hToD, source: "H", target: "D", side: side)
            XCTAssertTrue(journey.follow("D", inspection: &inspection, scene: scene))
            let dToH = try XCTUnwrap(journey.options.first { $0.evidence.target.id == "H" })
            assertLink(dToH, source: "D", target: "H", side: side)
            let dToL = try XCTUnwrap(journey.options.first { $0.evidence.target.id == "L" })
            assertLink(dToL, source: "D", target: "L", side: side)
            XCTAssertTrue(journey.follow("L", inspection: &inspection, scene: scene))
            XCTAssertEqual(journey.card, dToL.card)
            XCTAssertNil(journey.currentFocus)
            let lToD = try XCTUnwrap(journey.options.first { $0.evidence.target.id == "D" })
            assertLink(lToD, source: "L", target: "D", side: side)
            XCTAssertTrue(journey.back(inspection: &inspection, scene: scene))
            XCTAssertEqual(journey.card, hToD.card)
            XCTAssertEqual(journey.currentFocus, "L")
            XCTAssertTrue(journey.back(inspection: &inspection, scene: scene))
            XCTAssertEqual(journey.card, root)
            XCTAssertEqual(journey.currentFocus, "D")
            XCTAssertEqual(snapshot(inspection), initial)
        }
    }

    func testUnavailableDestinationsDoNotChangeJourneyOrNextBack() async throws {
        let scene = makeScene()
        var inspection = try selectedInspection(.right, in: scene)
        let root = try XCTUnwrap(inspection.selectedCard(in: scene))
        var journey = try XCTUnwrap(RelatedAreaJourney(root: root, inspection: inspection, scene: scene))
        XCTAssertTrue(journey.follow("S", inspection: &inspection, scene: scene))
        XCTAssertTrue(journey.follow("H", inspection: &inspection, scene: scene))
        let current = journey.card
        for unavailable in ["L", "SCN", "unknown", ""] {
            XCTAssertFalse(journey.follow(unavailable, inspection: &inspection, scene: scene), unavailable)
            XCTAssertEqual(journey.card, current)
            XCTAssertTrue(journey.canGoBack)
        }
        XCTAssertTrue(journey.back(inspection: &inspection, scene: scene))
        XCTAssertEqual(journey.card.content.conceptID, "S")
        XCTAssertTrue(journey.back(inspection: &inspection, scene: scene))
        XCTAssertEqual(journey.card, root)
        XCTAssertFalse(journey.canGoBack)
    }

    func testUnsidedJourneyKeepsBackgroundSelectionAndOnlyGroupsAuthoredConcepts() async throws {
        let scene = makeScene()
        for selectedID in ["RightROI589", "LeftROI589"] {
            var inspection = InspectionState()
            inspection.select(scene.selectableRecord(id: selectedID), in: scene)
            inspection.surroundings = 0.2
            let initial = snapshot(inspection)
            let unsidedSCN = try XCTUnwrap(AnatomyCardAdapter.grouped(query: "SCN", isPreview: false).first)
            XCTAssertNil(unsidedSCN.side)
            XCTAssertNil(unsidedSCN.target)
            var journey = try XCTUnwrap(RelatedAreaJourney(root: unsidedSCN, inspection: inspection, scene: scene))
            XCTAssertTrue(journey.follow("H", inspection: &inspection, scene: scene))
            XCTAssertEqual(journey.card.content.conceptID, "H")
            XCTAssertNil(journey.card.side)
            XCTAssertNil(journey.card.target, "A separately selectable concept remains read-only without an explicit side")
            XCTAssertNil(journey.currentFocus)
            XCTAssertEqual(snapshot(inspection), initial)
            XCTAssertTrue(journey.back(inspection: &inspection, scene: scene))
            XCTAssertEqual(journey.card, unsidedSCN)
            XCTAssertEqual(journey.currentFocus, "H")
            XCTAssertEqual(snapshot(inspection), initial)

            let unsidedLC = try XCTUnwrap(AnatomyCardAdapter.reading(conceptID: "L", side: nil))
            var lcJourney = try XCTUnwrap(RelatedAreaJourney(root: unsidedLC, inspection: inspection, scene: scene))
            XCTAssertTrue(lcJourney.follow("D", inspection: &inspection, scene: scene))
            XCTAssertEqual(lcJourney.card.content.conceptID, "D")
            XCTAssertNil(lcJourney.card.side)
            XCTAssertNil(lcJourney.card.target)
            XCTAssertEqual(snapshot(inspection), initial)
            XCTAssertTrue(lcJourney.follow("L", inspection: &inspection, scene: scene))
            XCTAssertEqual(lcJourney.card.content.conceptID, "L")
            XCTAssertNil(lcJourney.card.side)
            XCTAssertNil(lcJourney.card.target)
            XCTAssertNil(lcJourney.currentFocus)
            XCTAssertEqual(snapshot(inspection), initial)
            let locatorCard = lcJourney.card
            XCTAssertFalse(inspection.showCardTarget(for: locatorCard, side: nil, in: scene))
            XCTAssertEqual(snapshot(inspection), initial)
            XCTAssertTrue(inspection.showCardTarget(for: locatorCard, side: .left, in: scene))
            XCTAssertEqual(inspection.selection?.id, "LeftROI589")
            XCTAssertEqual(inspection.returnFromContainingRegion(in: scene), locatorCard)
            XCTAssertEqual(snapshot(inspection), initial)
            XCTAssertTrue(lcJourney.back(inspection: &inspection, scene: scene))
            XCTAssertEqual(lcJourney.currentFocus, "L")
            XCTAssertEqual(lcJourney.card.content.conceptID, "D")
            XCTAssertTrue(lcJourney.back(inspection: &inspection, scene: scene))
            XCTAssertEqual(lcJourney.currentFocus, "D")
            XCTAssertEqual(lcJourney.card.content.conceptID, "L")
        }
    }

    func testUnsidedShowRequiresExplicitSideAndReturnsOriginalCardAndInspection() async throws {
        let scene = makeScene()
        var inspection = try selectedInspection(.right, in: scene)
        let original = snapshot(inspection)
        let unsidedSCN = try XCTUnwrap(AnatomyCardAdapter.grouped(query: "SCN", isPreview: false).first)

        XCTAssertFalse(inspection.showCardTarget(for: unsidedSCN, side: nil, in: scene))
        XCTAssertEqual(snapshot(inspection), original)
        XCTAssertFalse(inspection.canReturnFromContainingRegion)

        XCTAssertTrue(inspection.showCardTarget(for: unsidedSCN, side: .left, in: scene))
        XCTAssertEqual(inspection.selection?.id, "LeftHypothalamus")
        XCTAssertEqual(inspection.surroundings, 0)
        XCTAssertTrue(inspection.canReturnFromContainingRegion)
        let returned = try XCTUnwrap(inspection.returnFromContainingRegion(in: scene))
        XCTAssertEqual(returned, unsidedSCN)
        XCTAssertEqual(snapshot(inspection), original)
        XCTAssertFalse(inspection.canReturnFromContainingRegion)
    }

    func testShowRejectsSideMismatchMissingMeshAndPreviewAndStaleReturn() async throws {
        let scene = makeScene()
        let wrongSide = try XCTUnwrap(AnatomyCardAdapter.grouped(conceptID: "S", side: .right, isPreview: false))
        var inspection = try selectedInspection(.left, in: scene)
        let original = snapshot(inspection)
        XCTAssertFalse(inspection.showCardTarget(for: wrongSide, side: .left, in: scene))
        XCTAssertEqual(snapshot(inspection), original)

        let previewScene = inspection.load(.fallbackProcedural(root: Entity(), reason: "Fixture"))
        XCTAssertFalse(inspection.showCardTarget(for: wrongSide, side: nil, in: previewScene))
        XCTAssertEqual(AnatomyCardAdapter.grouped(query: "SCN", isPreview: true), [])

        let missingMeshScene = makeScene(omittingMesh: "RightHypothalamus")
        let rightInspection = try selectedInspection(.right, in: missingMeshScene)
        var missingMeshInspection = rightInspection
        let beforeMissingMesh = snapshot(missingMeshInspection)
        XCTAssertFalse(missingMeshInspection.showCardTarget(for: wrongSide, side: nil, in: missingMeshScene))
        XCTAssertEqual(snapshot(missingMeshInspection), beforeMissingMesh)

        var staleInspection = try selectedInspection(.left, in: scene)
        XCTAssertTrue(staleInspection.showCardTarget(for: wrongSide, side: nil, in: scene))
        let replacementScene = makeScene()
        XCTAssertNil(staleInspection.returnFromContainingRegion(in: replacementScene))
        XCTAssertFalse(staleInspection.canReturnFromContainingRegion)
    }

    func testBackRejectsReplacementSceneAndMissingAuthoredLink() async throws {
        let scene = makeScene()
        let replacement = makeScene()
        var inspection = try selectedInspection(.left, in: scene)
        let root = try XCTUnwrap(inspection.selectedCard(in: scene))
        var journey = try XCTUnwrap(RelatedAreaJourney(root: root, inspection: inspection, scene: scene))
        XCTAssertTrue(journey.follow("S", inspection: &inspection, scene: scene))
        XCTAssertFalse(journey.back(inspection: &inspection, scene: replacement))
        XCTAssertEqual(journey.card.content.conceptID, "S")
        XCTAssertTrue(journey.back(inspection: &inspection, scene: scene))
        XCTAssertEqual(journey.card, root)
        XCTAssertTrue(journey.follow("S", inspection: &inspection, scene: scene))
        XCTAssertFalse(journey.follow("D", inspection: &inspection, scene: scene), "S has no authored D edge")
        XCTAssertEqual(journey.card.content.conceptID, "S")
    }

    func testDirectLShowRevealsItsRecordAndReturnsExactInspection() async throws {
        let scene = makeScene()
        var inspection = try selectedInspection(.right, in: scene)
        let context = snapshot(inspection)
        inspection.setIsolation(true, in: scene)
        XCTAssertTrue(inspection.isolated)
        let original = snapshot(inspection)
        let locusCard = try XCTUnwrap(AnatomyCardAdapter.reading(conceptID: "L", side: .right))
        XCTAssertEqual(locusCard.content.conceptID, "L")
        XCTAssertEqual(locusCard.content.name, "Locus coeruleus")

        XCTAssertTrue(inspection.showCardTarget(for: locusCard, side: nil, in: scene))
        XCTAssertEqual(inspection.selection?.id, "RightROI589")
        XCTAssertNotEqual(inspection.selection?.id, "RightHypothalamus")
        let returned = try XCTUnwrap(inspection.returnFromContainingRegion(in: scene))
        XCTAssertEqual(returned, locusCard)
        XCTAssertEqual(snapshot(inspection), original)
        inspection.setIsolation(false, in: scene)
        XCTAssertEqual(snapshot(inspection), context)
    }
}
