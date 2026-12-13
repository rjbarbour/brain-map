import RealityKit
import XCTest
@testable import BrainMap

@MainActor
final class NetworkIntegrationTests: XCTestCase {
    private typealias Evidence = CircadianEvidenceV1

    // Frozen from #114 comment 7661075435 before integration assertions.
    private let supportedIDs = ["N1", "N2", "N3", "N4", "C1", "C2", "R1", "R2", "R3", "F1", "F2", "A1"]
    private let withheldIDs = [
        "C3", "C4", "R4", "R5", "R6", "R7", "P1", "P2", "P3", "P4", "P5",
        "A2", "A3", "A4", "A5", "A6", "A7", "G1", "G2"
    ]

    private struct Snapshot: Equatable {
        let camera: BrainCameraState
        let clip: ClipPlaneState
        let layers: AtlasLayers
        let selectionID: String?
        let surroundings: Float
        let position: ViewportPosition
        let isolated: Bool
    }

    private func snapshot(_ inspection: InspectionState) -> Snapshot {
        Snapshot(camera: inspection.camera, clip: inspection.clip, layers: inspection.layers,
                 selectionID: inspection.selection?.id, surroundings: inspection.surroundings,
                 position: inspection.position, isolated: inspection.isolated)
    }

    private func makeScene() -> AtlasScene {
        let records = [
            AtlasStructureRecord(id: "LeftHypothalamus", entityName: "LeftHypothalamus", displayName: "Hypothalamus", tier: "deep_forebrain", hemisphere: "left", triangleCount: 12, colorHex: "#6EBC93", centroidMniMm: [0, 0, 0], license: "CC0-1.0", sourceLabelIds: [160, 229]),
            AtlasStructureRecord(id: "RightHypothalamus", entityName: "RightHypothalamus", displayName: "Hypothalamus", tier: "deep_forebrain", hemisphere: "right", triangleCount: 12, colorHex: "#6EBC93", centroidMniMm: [0, 0, 0], license: "CC0-1.0", sourceLabelIds: [160, 229]),
            AtlasStructureRecord(id: "LeftROI589", entityName: "LeftROI589", displayName: "Locus coeruleus", tier: "brainstem_nucleus", hemisphere: "left", triangleCount: 12, colorHex: "#6EBC93", centroidMniMm: [0, 0, 0], license: "CC0-1.0", sourceLabelIds: [589]),
            AtlasStructureRecord(id: "RightROI589", entityName: "RightROI589", displayName: "Locus coeruleus", tier: "brainstem_nucleus", hemisphere: "right", triangleCount: 12, colorHex: "#6EBC93", centroidMniMm: [0, 0, 0], license: "CC0-1.0", sourceLabelIds: [589]),
            AtlasStructureRecord(id: "Unrelated", entityName: "Unrelated", displayName: "Unrelated structure", tier: "cortex", hemisphere: "left", triangleCount: 12, colorHex: "#6EBC93", centroidMniMm: [0, 0, 0], license: "CC0-1.0")
        ]
        let manifest = AtlasManifest(
            schemaVersion: "1.0.0",
            dataset: .init(name: "Network integration fixture", doi: "test", license: "CC0-1.0", archiveSha256: "fixture"),
            boundsMniMm: AtlasBoundsMniMm(min: [-100, -100, -100], max: [100, 100, 100]),
            totalTriangles: 60, structures: records
        )
        let root = Entity()
        let positions: [SIMD3<Float>] = [[-0.08, 0, 0], [-0.04, 0, 0], [0, 0, 0], [0.04, 0, 0], [0.08, 0, 0]]
        for (record, position) in zip(records, positions) {
            let mesh = ModelEntity(mesh: .generateBox(size: 0.02), materials: [SimpleMaterial()])
            mesh.name = record.entityName
            mesh.position = position
            root.addChild(mesh)
        }
        return AtlasScene(result: .loaded(root: root, manifest: manifest), clip: ClipPlaneState())
    }

    private func render(_ inspection: InspectionState, visit: NetworkVisit, in scene: AtlasScene) {
        scene.update(camera: inspection.camera, clip: inspection.clip, layers: inspection.layers,
                     selected: inspection.selection, isolated: inspection.isolated,
                     surroundings: inspection.surroundings,
                     network: AtlasNetworkVisibility(participantIDs: visit.participantIDs,
                                                     surroundings: visit.surroundings))
    }

    func testCircadianPresentationKeepsFrozenEvidenceAndDistinctSharedRegionNodes() async throws {
        let presentation = NetworkPresentation.circadian
        XCTAssertEqual(presentation.records.map(\.id), supportedIDs)
        XCTAssertEqual(presentation.route, ["S", "D", "L"])
        XCTAssertEqual(presentation.spans.map(\.id), ["R1", "R2"])
        for id in withheldIDs {
            XCTAssertNil(presentation.records.first { $0.id == id }, id)
            XCTAssertNil(presentation.spans.first { $0.id == id }, id)
        }

        XCTAssertEqual(presentation.node(id: "S")?.recordID(for: .left), "LeftHypothalamus")
        XCTAssertEqual(presentation.node(id: "D")?.recordID(for: .left), "LeftHypothalamus")
        XCTAssertEqual(presentation.node(id: "S")?.recordID(for: .right), "RightHypothalamus")
        XCTAssertEqual(presentation.node(id: "D")?.recordID(for: .right), "RightHypothalamus")
        XCTAssertEqual(presentation.node(id: "L")?.recordID(for: .left), "LeftROI589")
        XCTAssertEqual(presentation.node(id: "L")?.recordID(for: .right), "RightROI589")
        XCTAssertNotEqual(presentation.node(id: "S")?.id, presentation.node(id: "D")?.id)
        XCTAssertEqual(presentation.node(id: "S")?.containingRegionName, "Hypothalamus")
        XCTAssertEqual(presentation.node(id: "D")?.containingRegionName, "Hypothalamus")
        XCTAssertEqual(presentation.containerID(for: "S"), "H")
        XCTAssertEqual(presentation.containerID(for: "D"), "H")
        XCTAssertEqual(presentation.conceptID(for: "LeftHypothalamus"), "H")
        XCTAssertEqual(presentation.conceptID(for: "RightHypothalamus"), "H")

        let forward = try XCTUnwrap(presentation.step(from: "S", forward: true))
        XCTAssertEqual(forward.destination, "D")
        XCTAssertEqual(forward.relationship, Evidence.record(id: "R1"))
        let reverse = try XCTUnwrap(presentation.step(from: "D", forward: false))
        XCTAssertEqual(reverse.destination, "S")
        XCTAssertEqual(reverse.relationship, forward.relationship, "Reading order must not reverse the biological relationship")
        XCTAssertEqual(try XCTUnwrap(presentation.step(from: "D", forward: true)).relationship, Evidence.record(id: "R2"))
        XCTAssertEqual(try XCTUnwrap(presentation.step(from: "L", forward: false)).relationship, Evidence.record(id: "R2"))
        XCTAssertNil(presentation.step(from: "L", forward: true))
        XCTAssertNil(presentation.step(from: "unknown", forward: true))

        let r1 = try XCTUnwrap(presentation.projection(for: XCTUnwrap(Evidence.record(id: "R1"))))
        XCTAssertEqual(r1.source, "Suprachiasmatic nucleus (SCN)")
        XCTAssertEqual(r1.destination, "D")
        let r2 = try XCTUnwrap(presentation.projection(for: XCTUnwrap(Evidence.record(id: "R2"))))
        XCTAssertEqual(r2.source, "caudal Dorsomedial hypothalamic nucleus (DMH)")
        XCTAssertEqual(r2.destination, "L")
        XCTAssertTrue(r2.destinationLabel.contains("dendritic field"))
        XCTAssertNil(presentation.projection(for: try XCTUnwrap(Evidence.record(id: "R3"))))
        for id in ["C1", "C2", "F1", "F2", "A1"] {
            XCTAssertNil(presentation.projection(for: try XCTUnwrap(Evidence.record(id: id))), id)
        }

        XCTAssertEqual(Evidence.record(id: "R3")?.kind, .proposedInfluence(from: .S, possibleRelay: .D, activity: .L))
        XCTAssertEqual(Evidence.record(id: "F1")?.kind, .phaseAssociation(.L))
        XCTAssertEqual(Evidence.record(id: "A1")?.kind, .taskAssociation(.L))
    }

    func testSecondSyntheticNetworkSupportsMeshlessNodeAndUndirectedRelationship() async throws {
        let containment = Evidence.Record(id: "fixture-containment", kind: .containment(.S, within: .H),
                                          population: .human, method: .sectionsAndMRI, confidence: .high,
                                          qualifications: "Synthetic undirected containment fixture.", citations: [:])
        let projection = Evidence.Record(id: "fixture-projection", kind: .regionalProjection(from: .D, to: .L),
                                        population: .rat, method: .tracing, confidence: .moderate,
                                        qualifications: "Synthetic directed fixture.", citations: [:])
        let fixture = NetworkPresentation(
            title: "Synthetic route",
            nodes: [
                .init(id: "A", name: "Start", leftRecordID: "LeftHypothalamus"),
                .init(id: "B", name: "Meshless relay"),
                .init(id: "C", name: "End", rightRecordID: "RightROI589")
            ],
            route: ["A", "B", "C"], spans: [containment, projection], records: [containment, projection]
        )

        XCTAssertNil(fixture.node(id: "B")?.recordID(for: .left))
        let toMeshless = try XCTUnwrap(fixture.step(from: "A", forward: true))
        XCTAssertEqual(toMeshless.destination, "B")
        XCTAssertEqual(toMeshless.relationship, containment)
        let backwards = try XCTUnwrap(fixture.step(from: "B", forward: false))
        XCTAssertEqual(backwards.destination, "A")
        XCTAssertEqual(backwards.relationship, containment, "Undirected containment stays undirected when read backwards")
        XCTAssertEqual(try XCTUnwrap(fixture.step(from: "B", forward: true)).relationship, projection)
        XCTAssertEqual(try XCTUnwrap(fixture.step(from: "C", forward: false)).relationship, projection)
    }

    func testVisitKeepsCurrentConceptAcrossDiagramAndSceneAndRestoresExactInspection() async throws {
        let scene = makeScene()
        for initialSurroundings: Float in [0, 0.2] {
            for side: AnatomyCardPresentation.Side in [.left, .right] {
                var inspection = InspectionState()
                let selected = side == .left ? "LeftHypothalamus" : "RightHypothalamus"
                inspection.select(scene.selectableRecord(id: selected), in: scene)
                inspection.camera.apply(.left)
                inspection.camera.scale = 1.6
                inspection.position.moveDown()
                inspection.clip.coronal = ClipAxisState(isEnabled: true, positionMm: 12, flipDirection: true)
                inspection.layers.setOpacity(0.35, for: "cortex")
                inspection.layers.setOpacity(0.6, for: "deep_forebrain")
                inspection.surroundings = initialSurroundings
                let original = snapshot(inspection)
                var visit = try XCTUnwrap(NetworkVisit(presentation: .circadian, conceptID: "S", side: side,
                                                      inspection: inspection, scene: scene))

                let ambiguousParentHit = try XCTUnwrap(scene.selectableRecord(id: selected))
                XCTAssertTrue(visit.tap(ambiguousParentHit, in: scene))
                XCTAssertEqual(visit.conceptID, "H", "A hit on shared parent geometry identifies H")
                XCTAssertEqual(visit.side, side)
                XCTAssertTrue(visit.select("S"))
                visit.select("D")
                XCTAssertEqual(visit.conceptID, "D")
                XCTAssertEqual(visit.side, side)
                XCTAssertFalse(visit.select("unknown"))
                XCTAssertEqual(visit.conceptID, "D")
                XCTAssertEqual(snapshot(inspection), original, "Diagram reading does not mutate scene inspection")
                visit.step(forward: true)
                XCTAssertEqual(visit.conceptID, "L")
                XCTAssertEqual(visit.currentEvidence, Evidence.record(id: "R2"))
                visit.step(forward: false)
                XCTAssertEqual(visit.conceptID, "D")
                XCTAssertEqual(visit.currentEvidence, Evidence.record(id: "R2"))

                var rayInspection = inspection
                rayInspection.camera.apply(.front)
                rayInspection.clip.reset()
                render(rayInspection, visit: visit, in: scene)
                let sceneHit = try XCTUnwrap(scene.selectableRecord(id: side == .left ? "LeftROI589" : "RightROI589"))
                XCTAssertTrue(visit.tap(sceneHit, in: scene))
                XCTAssertEqual(visit.conceptID, "L")
                XCTAssertEqual(visit.side, side)
                XCTAssertEqual(snapshot(inspection), original)

                visit.surroundings = 0
                render(rayInspection, visit: visit, in: scene)
                for record in try XCTUnwrap(scene.manifest?.structures) {
                    let opacity = scene.effectiveOpacity(for: record)
                    XCTAssertEqual(opacity, visit.participantIDs.contains(record.id) ? (inspection.layers.opacity[record.tier] ?? 1) : 0,
                                   accuracy: 1e-5, record.id)
                    XCTAssertEqual(scene.nodes[record.entityName]?.isEnabled, opacity > 0, record.id)
                    let node = try XCTUnwrap(scene.nodes[record.entityName])
                    let center = node.convert(position: .zero, to: nil)
                    let ray = SIMD3<Float>(0, 0, -1)
                    XCTAssertEqual(scene.pick(origin: center + SIMD3<Float>(0, 0, 0.3), direction: ray)?.id,
                                   visit.participantIDs.contains(record.id) ? record.id : nil, record.id)
                }
                visit.surroundings = 0.2
                render(rayInspection, visit: visit, in: scene)
                for record in try XCTUnwrap(scene.manifest?.structures) where !visit.participantIDs.contains(record.id) {
                    XCTAssertEqual(scene.effectiveOpacity(for: record), (inspection.layers.opacity[record.tier] ?? 1) * 0.2,
                                   accuracy: 1e-5, record.id)
                }
                let unrelated = try XCTUnwrap(scene.nodes["Unrelated"])
                let unrelatedOrigin = unrelated.convert(position: .zero, to: nil) + SIMD3<Float>(0, 0, 0.3)
                XCTAssertEqual(scene.pick(origin: unrelatedOrigin, direction: [0, 0, -1])?.id, "Unrelated",
                               "A 20% ghost remains pickable with its rendered opacity")
                XCTAssertEqual(snapshot(inspection), original, "Network filtering leaves the captured inspection value intact")
                inspection.camera.apply(.top)
                inspection.camera.scale = 1.8
                inspection.position.moveUp()
                inspection.clip.reset()
                inspection.layers.setOpacity(0.9, for: "cortex")
                XCTAssertTrue(visit.restore(inspection: &inspection, in: scene))
                XCTAssertEqual(snapshot(inspection), original)
                scene.update(camera: inspection.camera, clip: inspection.clip, layers: inspection.layers,
                             selected: inspection.selection, isolated: inspection.isolated,
                             surroundings: inspection.surroundings, network: nil)
            }
        }
    }

    func testShowRequiresExplicitSideAndStaleSceneCannotRestore() async throws {
        let scene = makeScene()
        var inspection = InspectionState()
        inspection.select(scene.selectableRecord(id: "LeftROI589"), in: scene)
        inspection.surroundings = 0.2
        let original = snapshot(inspection)
        var unsided = try XCTUnwrap(NetworkVisit(conceptID: "L", side: nil, inspection: inspection, scene: scene))
        XCTAssertFalse(unsided.show(side: nil, inspection: &inspection, in: scene), "A cancelled side prompt leaves the visit untouched")
        XCTAssertEqual(snapshot(inspection), original)
        XCTAssertTrue(unsided.show(side: .left, inspection: &inspection, in: scene))
        XCTAssertEqual(inspection.selection?.id, "LeftROI589")
        XCTAssertTrue(unsided.restore(inspection: &inspection, in: scene))
        XCTAssertEqual(snapshot(inspection), original)

        var stale = try XCTUnwrap(NetworkVisit(conceptID: "S", side: .left, inspection: inspection, scene: scene))
        let replacement = makeScene()
        XCTAssertFalse(stale.restore(inspection: &inspection, in: replacement))
    }

    func testAvailabilityDistinguishesVisibleHiddenClippedAndMissingTargets() async throws {
        let scene = makeScene()
        var layers = AtlasLayers()
        XCTAssertEqual(scene.networkAvailability(for: "LeftROI589", layers: layers, clip: ClipPlaneState()), .visible)
        XCTAssertEqual(scene.networkAvailability(for: "absent", layers: layers, clip: ClipPlaneState()), .missing)
        layers.setOpacity(0, for: "brainstem_nucleus")
        XCTAssertEqual(scene.networkAvailability(for: "LeftROI589", layers: layers, clip: ClipPlaneState()), .hidden)

        if scene.canClip {
            var clip = ClipPlaneState()
            clip.axial = ClipAxisState(isEnabled: true, positionMm: -100)
            XCTAssertEqual(scene.networkAvailability(for: "LeftROI589", layers: AtlasLayers(), clip: clip), .clipped)
        }
    }
}
