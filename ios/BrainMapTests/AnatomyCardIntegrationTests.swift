import Foundation
import RealityKit
import XCTest
@testable import BrainMap

@MainActor
final class AnatomyCardIntegrationTests: XCTestCase {
    private typealias Card = AnatomyCardPresentation
    private typealias Placement = ExteriorLabelPlacement.Placement
    private typealias LabelRecord = ExteriorLabelPlacement.Record
    private typealias LabelSample = ExteriorLabelPlacement.Sample

    private let bounds = AtlasBoundsMniMm(min: [-50, -50, -50], max: [50, 50, 50])

    private func structure(_ id: String, _ name: String, tier: String = "deep_forebrain",
                           side: String = "left") -> AtlasStructureRecord {
        AtlasStructureRecord(id: id, entityName: name, displayName: name, tier: tier,
                             hemisphere: side, triangleCount: 12, colorHex: "#6EBC93",
                             centroidMniMm: [0, 0, 0], license: "CC0-1.0", sourceLabelIds: [160])
    }

    private func scene(includeRightParent: Bool = true, omitRightMesh: Bool = false) -> AtlasScene {
        var records = [
            structure("LeftHypothalamus", "LeftHypothalamus"),
            structure("LeftROI589", "LeftROI589", tier: "brainstem_nucleus"),
            structure("RightROI589", "RightROI589", tier: "brainstem_nucleus", side: "right"),
            structure("LeftSCN", "LeftSCN"), structure("RightSCN", "RightSCN", side: "right"),
            structure("LeftDMH", "LeftDMH"), structure("RightDMH", "RightDMH", side: "right")
        ]
        if includeRightParent { records.append(structure("RightHypothalamus", "RightHypothalamus", side: "right")) }
        let manifest = AtlasManifest(
            schemaVersion: "1.0.0",
            dataset: .init(name: "Integration fixture", doi: "test", license: "CC0-1.0", archiveSha256: "fixture"),
            boundsMniMm: bounds, totalTriangles: records.count * 12, structures: records
        )
        let root = Entity()
        for record in records where !(omitRightMesh && record.id == "RightROI589") {
            let mesh = ModelEntity(mesh: .generateBox(size: 0.01), materials: [SimpleMaterial()])
            mesh.name = record.entityName
            root.addChild(mesh)
        }
        return AtlasScene(result: .loaded(root: root, manifest: manifest), clip: ClipPlaneState())
    }

    private func selectedState(_ scene: AtlasScene, id: String = "RightROI589") -> InspectionState {
        var state = InspectionState()
        state.select(scene.selectableRecord(id: id), in: scene)
        state.camera.apply(.left)
        state.camera.scale = 1.7
        state.camera.magnifyScale = 1.25
        state.position.moveDown()
        state.position.moveDown()
        state.clip.coronal = ClipAxisState(isEnabled: true, positionMm: 12, flipDirection: true)
        state.clip.axial = ClipAxisState(isEnabled: true, positionMm: -8)
        state.layers.setOpacity(0.35, for: "cortex")
        state.layers.setOpacity(0.7, for: "brainstem_nucleus")
        state.surroundings = 0.2
        return state
    }

    func testSelectedCardUsesCurrentExactRecordAndReadingPreservesInspection() async throws {
        let scene = scene()
        let state = selectedState(scene)
        let camera = state.camera
        let clip = state.clip
        let layers = state.layers
        let position = state.position
        let selection = state.selection
        let card = try XCTUnwrap(state.selectedCard(in: scene))

        XCTAssertEqual(card, AnatomyCardAdapter.selected(recordID: "RightROI589", isPreview: false))
        XCTAssertEqual(card.content.conceptID, "L")
        XCTAssertEqual(card.content.name, "Locus coeruleus")
        XCTAssertEqual(card.side, .right)
        XCTAssertEqual(card.target, .selected(recordID: "RightROI589"))
        XCTAssertEqual(card.content.location, "In the brainstem.")
        XCTAssertEqual(card.content.description,
                       "The LC contains nerve cells that use the chemical messenger noradrenaline.")
        XCTAssertEqual(card.content.references.map(\.key), ["AtlasL", "AJ", "Cl"])
        let leftCard = try XCTUnwrap(AnatomyCardAdapter.selected(recordID: "LeftROI589", isPreview: false))
        XCTAssertEqual(leftCard.content.conceptID, "L")
        XCTAssertEqual(leftCard.side, .left)
        XCTAssertEqual(leftCard.target, .selected(recordID: "LeftROI589"))
        XCTAssertEqual(state.camera, camera)
        XCTAssertEqual(state.clip, clip)
        XCTAssertEqual(state.layers, layers)
        XCTAssertEqual(state.position, position)
        XCTAssertEqual(state.selection, selection)
        XCTAssertEqual(state.surroundings, 0.2)
    }

    func testUnsidedSCNIsReadOnlyUntilExplicitSideThenReturnRestoresWholeInspection() async throws {
        let scene = scene()
        var state = selectedState(scene)
        let original = try XCTUnwrap(state.selectedCard(in: scene))
        let camera = state.camera
        let clip = state.clip
        let layers = state.layers
        let position = state.position
        let selection = state.selection
        let grouped = try XCTUnwrap(AnatomyCardAdapter.grouped(query: "SCN", isPreview: false).first)

        XCTAssertEqual(grouped.content.conceptID, "S")
        XCTAssertNil(grouped.side)
        XCTAssertNil(grouped.target)
        XCTAssertEqual(AnatomyCardAdapter.grouped(query: "Suprachiasmatic nucleus", isPreview: false).first, grouped)
        XCTAssertFalse(state.showContainingRegion(for: grouped, side: nil, in: scene))
        XCTAssertEqual(state.camera, camera)
        XCTAssertEqual(state.clip, clip)
        XCTAssertEqual(state.layers, layers)
        XCTAssertEqual(state.position, position)
        XCTAssertEqual(state.selection, selection)
        XCTAssertEqual(state.surroundings, 0.2)

        XCTAssertTrue(state.showContainingRegion(for: grouped, side: .left, in: scene))
        XCTAssertEqual(state.selection?.id, "LeftHypothalamus")
        XCTAssertEqual(state.camera, BrainCameraState())
        var resetClip = clip
        resetClip.reset()
        XCTAssertEqual(state.clip, resetClip)
        XCTAssertEqual(state.surroundings, 0)
        scene.update(camera: state.camera, clip: state.clip, layers: state.layers,
                     selected: state.selection, surroundings: state.surroundings)
        for record in try XCTUnwrap(scene.manifest?.structures) {
            XCTAssertEqual(scene.effectiveOpacity(for: record), record.id == "LeftHypothalamus" ? 1 : 0)
        }
        XCTAssertEqual(state.layers.opacity["deep_forebrain"], 1)
        let returned = try XCTUnwrap(state.returnFromContainingRegion(in: scene))
        XCTAssertEqual(returned, grouped)
        XCTAssertEqual(state.selection, selection)
        XCTAssertEqual(state.camera, camera)
        XCTAssertEqual(state.clip, clip)
        XCTAssertEqual(state.layers, layers)
        XCTAssertEqual(state.position, position)
        XCTAssertEqual(state.surroundings, 0.2)
        XCTAssertEqual(state.selectedCard(in: scene), original)
    }

    func testExplicitLeftSCNAndRightDMHResolveOnlyTheirNamedContainingRegion() async throws {
        let scene = scene()
        var leftState = InspectionState()
        let leftSCN = try XCTUnwrap(AnatomyCardAdapter.grouped(conceptID: "S", side: .left, isPreview: false))
        XCTAssertEqual(leftSCN.side, .left)
        XCTAssertTrue(leftState.showContainingRegion(for: leftSCN, side: nil, in: scene))
        XCTAssertEqual(leftState.selection?.id, "LeftHypothalamus")
        XCTAssertEqual(leftState.returnFromContainingRegion(in: scene), leftSCN)

        var rightState = InspectionState()
        let rightDMH = try XCTUnwrap(AnatomyCardAdapter.grouped(query: "right DMH", isPreview: false).first)
        XCTAssertEqual(rightDMH.content.conceptID, "D")
        XCTAssertEqual(rightDMH.side, .right)
        XCTAssertTrue(rightState.showContainingRegion(for: rightDMH, side: nil, in: scene))
        XCTAssertEqual(rightState.selection?.id, "RightHypothalamus")
        XCTAssertEqual(rightState.returnFromContainingRegion(in: scene), rightDMH)
    }

    func testUncoveredStaleAndPreviewSelectionsHaveNoCardOrContainingTarget() async throws {
        let scene = scene(omitRightMesh: true)
        var state = InspectionState()
        let stale = structure("RightROI589", "Old display caption", tier: "brainstem_nucleus", side: "right")
        state.select(stale, in: scene)
        XCTAssertNil(state.selection)
        XCTAssertNil(state.selectedCard(in: scene))

        let rightDMH = try XCTUnwrap(AnatomyCardAdapter.grouped(query: "right DMH", isPreview: false).first)
        XCTAssertFalse(state.showContainingRegion(for: rightDMH, side: nil,
                                                   in: self.scene(includeRightParent: false)))
        let current = self.scene()
        XCTAssertTrue(state.showContainingRegion(for: rightDMH, side: nil, in: current))
        let replacement = self.scene()
        XCTAssertNil(state.returnFromContainingRegion(in: replacement))
        XCTAssertFalse(state.canReturnFromContainingRegion)
        let preview = state.load(.fallbackProcedural(root: Entity(), reason: "Fixture"))
        XCTAssertNil(state.selectedCard(in: preview))
        XCTAssertFalse(state.showContainingRegion(for: rightDMH, side: nil, in: preview))
        XCTAssertNil(AnatomyCardAdapter.selected(recordID: "UncoveredRecord", isPreview: false))
        XCTAssertNil(AnatomyCardAdapter.selected(recordID: "RightROI589", isPreview: true))
        XCTAssertEqual(AnatomyCardAdapter.grouped(query: "SCN", isPreview: true), [])
    }

    private func labelRecord(
        _ id: String, _ points: [CGPoint], retained: Bool = true,
        frontmost: String? = nil, picked: String? = nil
    ) -> LabelRecord {
        LabelRecord(id: id, size: CGSize(width: 70, height: 28), samples: points.map { point in
            LabelSample(point: point, enabled: true, retained: retained, inIsolationScope: true,
                        visibleSurfaceID: frontmost ?? id, pickerID: picked ?? id)
        })
    }

    private func resolveLabels(_ records: [LabelRecord], innerID: String? = "RightROI589",
                               current: UInt64 = 7, sampled: UInt64 = 7,
                               enabled: Bool = true, exclusions: [CGRect] = []) -> [Placement] {
        ExteriorLabelOverlay.resolve(
            workspace: CGRect(x: 0, y: 0, width: 430, height: 700), exclusions: exclusions, selectedID: innerID,
            enabled: enabled, manifestPresent: true, currentRevision: current, sampleRevision: sampled,
            records: records, exteriorIDs: ["LeftHemisphere", "RightHemisphere", "Cerebellum", "BrainstemShell"],
            selectedInnerID: innerID
        )
    }

    func testSelectedEligibleInnerLabelWinsFirstWithinFourLabelCap() async throws {
        let scene = scene()
        let selected = try XCTUnwrap(scene.selectableRecord(id: "RightROI589"))
        XCTAssertEqual(scene.selectedInnerLabelRecord(selected)?.id, "RightROI589")
        XCTAssertNil(scene.selectedInnerLabelRecord(scene.selectableRecord(id: "LeftSCN")))
        // A stale caller record cannot change the current catalogue's eligibility.
        XCTAssertEqual(scene.selectedInnerLabelRecord(scene.selectableRecord(id: "RightROI589").map {
            structure($0.id, $0.entityName, tier: "cortex", side: "right")
        })?.tier, "brainstem_nucleus")

        let records = [
            labelRecord("LeftHemisphere", [.init(x: 220, y: 120)]),
            labelRecord("RightHemisphere", [.init(x: 120, y: 220)]),
            labelRecord("Cerebellum", [.init(x: 220, y: 320)]),
            labelRecord("BrainstemShell", [.init(x: 220, y: 420)]),
            labelRecord("RightROI589", [.init(x: 320, y: 520)])
        ]
        let placements = resolveLabels(records, innerID: "RightROI589")
        XCTAssertEqual(placements.map(\.id), ["RightROI589", "LeftHemisphere", "RightHemisphere", "Cerebellum"])
        XCTAssertEqual(placements.count, 4)
    }

    func testInnerLabelRequiresAValidVisibleRetainedCurrentAnchorAndRoom() async {
        let exterior = labelRecord("LeftHemisphere", [.init(x: 215, y: 140)])
        let inner = labelRecord("RightROI589", [.init(x: 215, y: 240)])
        XCTAssertEqual(resolveLabels([exterior, inner]).map(\.id), ["RightROI589", "LeftHemisphere"])
        XCTAssertEqual(resolveLabels([exterior, labelRecord("RightROI589", [.init(x: 215, y: 240)], retained: false)]).map(\.id),
                       ["LeftHemisphere"])
        let obscured = labelRecord("RightROI589", [.init(x: 215, y: 240)], frontmost: "LeftHemisphere")
        XCTAssertEqual(resolveLabels([exterior, obscured]).map(\.id), ["LeftHemisphere"])
        let wrongPick = labelRecord("RightROI589", [.init(x: 215, y: 240)], picked: "LeftROI589")
        XCTAssertEqual(resolveLabels([exterior, wrongPick]).map(\.id), ["LeftHemisphere"])
        XCTAssertEqual(resolveLabels([exterior, inner], current: 8, sampled: 7), [])
        XCTAssertEqual(resolveLabels([exterior, inner], enabled: false), [])
        XCTAssertEqual(resolveLabels([exterior, inner], innerID: nil).map(\.id), ["LeftHemisphere"])

        XCTAssertEqual(resolveLabels([exterior, inner], exclusions: [CGRect(x: 180, y: 220, width: 70, height: 28)]),
                       [Placement(id: "LeftHemisphere", sampleIndex: 0,
                                  rect: CGRect(x: 180, y: 126, width: 70, height: 28))])
        let offscreen = [exterior, labelRecord("RightROI589", [.init(x: -5, y: 240)])]
        XCTAssertEqual(resolveLabels(offscreen).map(\.id), ["LeftHemisphere"])
    }

    func testSelectedInnerSamplesFollowDisplayedCutFlipAndShiftWhileFaded() async throws {
        let scene = scene()
        let selected = try XCTUnwrap(scene.selectableRecord(id: "RightROI589"))
        for (name, node) in scene.nodes where name != selected.entityName {
            node.position.x = 0.3
        }
        let viewport = CGRect(x: 0, y: 0, width: 430, height: 700)
        var position = ViewportPosition()
        position.moveDown()
        let geometry = ViewportGeometry(size: viewport.size, position: position)
        let viewportOrigin = CGPoint(x: 215, y: 350)
        var clip = ClipPlaneState()
        func labels(fade: Float) -> [Placement] {
            scene.update(camera: BrainCameraState(preset: .front), clip: clip, layers: AtlasLayers(),
                         selected: selected, viewport: viewport.size, surroundings: fade)
            let samples = scene.exteriorLabelSamples(in: viewport, selectedInner: selected) { world in
                geometry.workspacePoint(CGPoint(x: viewportOrigin.x + CGFloat(world.x) * 2000,
                                                y: viewportOrigin.y - CGFloat(world.y) * 2000))
            } ray: { point in
                guard let local = geometry.localPoint(point) else { return nil }
                return AtlasRay(
                    origin: [Float((local.x - viewportOrigin.x) / 2000),
                             Float((viewportOrigin.y - local.y) / 2000), 0.3],
                    direction: [0, 0, -1]
                )
            }
            return resolveLabels([LabelRecord(id: selected.id, size: CGSize(width: 70, height: 44),
                                              samples: samples[selected.id] ?? [])])
        }
        let faded = labels(fade: 0.2)
        XCTAssertEqual(faded.map(\.id), [selected.id])
        XCTAssertEqual(labels(fade: 0), faded)
        clip.coronal = ClipAxisState(isEnabled: true, positionMm: -10)
        XCTAssertEqual(labels(fade: 0), scene.canClip ? [] : faded)
        clip.coronal.flipDirection = true
        XCTAssertEqual(labels(fade: 0).map(\.id), [selected.id])
    }
}
