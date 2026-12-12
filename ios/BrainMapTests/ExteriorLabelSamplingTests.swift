import RealityKit
import XCTest
@testable import BrainMap

final class ExteriorLabelSamplingTests: XCTestCase {
    private typealias Placement = ExteriorLabelPlacement.Placement
    private typealias Sample = ExteriorLabelPlacement.Sample

    @MainActor
    func testCandidatePolygonTracksCommittedCutAndFlip() async {
        let triangle: [SIMD3<Float>] = [[-1, 0, 0], [1, 0, 0], [-1, 1, 0]]
        XCTAssertEqual(ExteriorLabelSampling.retainedPolygon(triangle, clip: .zero), triangle)
        XCTAssertEqual(ExteriorLabelSampling.retainedPolygon(triangle, clip: [0, 0, 0, 1]),
                       [[-1, 0, 0], [0, 0, 0], [0, 0.5, 0], [-1, 1, 0]])
        XCTAssertEqual(ExteriorLabelSampling.retainedPolygon(triangle, clip: [0, 0, 0, 2]),
                       [[0, 0, 0], [1, 0, 0], [0, 0.5, 0]])
    }

    @MainActor
    func testWorkspaceProjectionInvertsShiftedTapMapping() async throws {
        for moveUp in [true, false] {
            var position = ViewportPosition()
            if moveUp { position.moveUp() } else { position.moveDown() }
            let geometry = ViewportGeometry(size: CGSize(width: 431, height: 389), position: position)
            let workspace = CGPoint(x: 115, y: 143)
            let result = geometry.workspacePoint(try XCTUnwrap(geometry.localPoint(workspace)))
            XCTAssertEqual(result.x, workspace.x, accuracy: 1e-6)
            XCTAssertEqual(result.y, workspace.y, accuracy: 1e-6)
        }
    }

    @MainActor
    func testSceneLabelsFollowSameTierFadeSelectionAndDisplayedCuts() async throws {
        let records = [
            AtlasStructureRecord(id: "left", entityName: "LeftHemisphere", displayName: "Left cerebral hemisphere",
                                 tier: "cortex", hemisphere: "left", triangleCount: 12,
                                 colorHex: "#FFFFFF", centroidMniMm: nil, license: "CC0-1.0"),
            AtlasStructureRecord(id: "right", entityName: "RightHemisphere", displayName: "Right cerebral hemisphere",
                                 tier: "cortex", hemisphere: "right", triangleCount: 12,
                                 colorHex: "#FFFFFF", centroidMniMm: nil, license: "CC0-1.0")
        ]
        let manifest = AtlasManifest(
            schemaVersion: "1.0.0",
            dataset: AtlasDatasetInfo(name: "Fixture", doi: "fixture", license: "CC0-1.0", archiveSha256: "fixture"),
            boundsMniMm: .init(min: [-100, -100, -100], max: [100, 100, 100]),
            totalTriangles: 24, structures: records
        )
        let root = Entity()
        for (index, record) in records.enumerated() {
            let box = ModelEntity(mesh: .generateBox(size: 0.04), materials: [PhysicallyBasedMaterial()])
            box.name = record.entityName
            box.position.x = index == 0 ? 0.05 : -0.05
            root.addChild(box)
        }
        let scene = AtlasScene(result: .loaded(root: root, manifest: manifest), clip: ClipPlaneState())
        let viewport = CGRect(x: 0, y: 0, width: 340, height: 300)
        var layers = AtlasLayers()
        layers.setOpacity(0.5, for: "cortex")
        var clip = ClipPlaneState()

        func placements(selected: Int, surroundings: Float) -> [String] {
            let id = records[selected].id
            scene.update(camera: BrainCameraState(preset: .front), clip: clip, layers: layers,
                         selected: records[selected], viewport: viewport.size, surroundings: surroundings)
            let evidence = scene.exteriorLabelSamples(in: viewport) { point in
                CGPoint(x: 170 + CGFloat(point.x) * 2000, y: 150 - CGFloat(point.y) * 2000)
            } ray: { point in
                AtlasRay(origin: [Float((point.x - 170) / 2000), Float((150 - point.y) / 2000), 0.3],
                         direction: [0, 0, -1])
            }
            let candidates = records.map {
                ExteriorLabelPlacement.Record(id: $0.id, size: CGSize(width: 60, height: 25),
                                              samples: evidence[$0.id] ?? [])
            }
            return ExteriorLabelPlacement.resolve(workspace: viewport, exclusions: [], maximumCount: 4,
                                                  selectedID: id, enabled: true, manifestPresent: true,
                                                  records: candidates).map(\.id)
        }

        XCTAssertEqual(placements(selected: 0, surroundings: 1), ["left", "right"])
        XCTAssertEqual(placements(selected: 1, surroundings: 0.2), ["right", "left"])
        XCTAssertEqual(scene.effectiveOpacity(for: records[0]), 0.1, accuracy: 1e-6)
        XCTAssertEqual(placements(selected: 1, surroundings: 0), ["right"])
        XCTAssertEqual(placements(selected: 0, surroundings: 0.2), ["left", "right"])
        XCTAssertEqual(scene.effectiveOpacity(for: records[1]), 0.1, accuracy: 1e-6)
        clip.coronal = ClipAxisState(isEnabled: true, positionMm: 0)
        XCTAssertEqual(placements(selected: 0, surroundings: 0), ["left"])
        if scene.canClip {
            let back = try XCTUnwrap(scene.surfaceEvidence(origin: [0.053, 0.003, 0.3], direction: [0, 0, -1]))
            XCTAssertEqual(back.t, 0.32, accuracy: 1e-6)
        }
        clip.coronal.positionMm = -25
        XCTAssertEqual(placements(selected: 0, surroundings: 0), scene.canClip ? [] : ["left"])
        clip.coronal.flipDirection = true
        XCTAssertEqual(placements(selected: 0, surroundings: 0), ["left"])
        clip.reset()
        XCTAssertEqual(placements(selected: 0, surroundings: 1), ["left", "right"])
    }

    @MainActor
    func testSameRecordCutInvalidatesFrontPointAndRestoresIt() async throws {
        let scene = Scene()
        scene.core.isEnabled = false
        let front = try scene.hit()
        XCTAssertEqual(front.t, 0.13, accuracy: 1e-5)
        let expected = Placement(id: "cb", sampleIndex: 0,
                                 rect: CGRect(x: 110, y: 282, width: 120, height: 36))
        XCTAssertEqual(resolve([scene.sample(front)]), [expected])

        var clip = ClipPlaneState()
        clip.coronal = ClipAxisState(isEnabled: true, positionMm: 0, flipDirection: false)
        let back = try scene.hit(clip: clip)
        XCTAssertEqual(back.t, 0.17, accuracy: 1e-5)
        XCTAssertEqual(back.frontmost.id, front.frontmost.id)
        XCTAssertEqual(back.picked.id, front.picked.id)
        XCTAssertEqual(resolve([scene.sample(back)]), [])
        XCTAssertEqual(resolve([scene.sample(back, z: -0.04)]), [expected])
        clip.coronal.flipDirection = true
        let flipped = try scene.hit(clip: clip)
        XCTAssertEqual(resolve([scene.sample(flipped, z: -0.04)]), [])
        XCTAssertEqual(resolve([scene.sample(flipped)]), [expected])
        XCTAssertEqual(resolve([scene.sample(try scene.hit())]), [expected])
    }

    @MainActor
    func testWorldPointAgreementIncludesLateralError() async throws {
        let scene = Scene()
        let hit = try scene.hit()
        XCTAssertEqual(resolve([scene.sample(hit, xOffset: 0.0000005)]).map(\.id), ["cb"])
        XCTAssertEqual(resolve([scene.sample(hit, xOffset: 0.000002)]), [])
        XCTAssertEqual(resolve([scene.sample(hit, z: .nan)]), [])
    }

    @MainActor
    func testGhostAndSolidCannotBorrowEachOthersEvidence() async throws {
        let scene = Scene()
        let ghost = try scene.hit(opacity: ["cerebellum": 0.2])
        XCTAssertEqual(ghost.frontmost.id, "cb")
        XCTAssertEqual(ghost.picked.id, "stem")
        let candidate = scene.sample(ghost, opacity: 0.2)
        XCTAssertEqual(resolve([candidate]), [])
        XCTAssertEqual(resolve([candidate], id: "stem"), [])

        let exposed = try scene.hit(opacity: ["cerebellum": 0])
        XCTAssertEqual(exposed.frontmost.id, "stem")
        XCTAssertTrue(exposed.picked.matches("brainstem"))
        let surface = scene.sample(exposed, z: 0.02)
        XCTAssertEqual(resolve([surface]), [])
        XCTAssertEqual(resolve([surface], id: "stem").map(\.id), ["stem"])
    }

    @MainActor
    func testMatchingHitStillRequiresCurrentVisibilityAndEffectiveRecordOpacity() async throws {
        let scene = Scene()
        let hit = try scene.hit()
        XCTAssertEqual(resolve([scene.sample(nil)]), [])
        XCTAssertEqual(resolve([scene.sample(hit, visible: false)]), [])
        XCTAssertEqual(resolve([scene.sample(hit, retained: false)]), [])
        XCTAssertEqual(resolve([scene.sample(hit, inScope: false)]), [])
        // Inject the effective value for this ID, independently of the tier-only picker.
        for opacity: Float in [1, 0.1, 0, 1] {
            let result = resolve([scene.sample(hit, opacity: opacity)])
            XCTAssertEqual(result.map(\.id), opacity == 0 ? [] : ["cb"])
        }
    }

    @MainActor
    func testIndependentAlternateAndMeasuredBounds() async throws {
        let scene = Scene()
        let hit = try scene.hit()
        let primary = scene.sample(hit)
        let alternate = scene.sample(try scene.hit(ray: scene.alternate), alternate: true)
        let expected = Placement(id: "cb", sampleIndex: 1,
                                 rect: CGRect(x: 65, y: 277, width: 120, height: 36))
        XCTAssertEqual(resolve([scene.sample(hit, retained: false), alternate]), [expected])
        let panel = CGRect(x: 200, y: 260, width: 100, height: 80)
        XCTAssertEqual(resolve([primary, alternate], exclusions: [panel]), [expected])
        XCTAssertEqual(resolve([primary, alternate], exclusions: [panel],
                               size: CGSize(width: 176, height: 64)), [])
        XCTAssertEqual(resolve([alternate], size: CGSize(width: 176, height: 64)), [])
        XCTAssertEqual(resolve([primary, alternate], enabled: false), [])
        XCTAssertEqual(resolve([primary, alternate], manifestPresent: false), [])
    }

    private func resolve(
        _ samples: [Sample], id: String = "cb", exclusions: [CGRect] = [],
        size: CGSize = CGSize(width: 120, height: 36),
        enabled: Bool = true, manifestPresent: Bool = true
    ) -> [Placement] {
        ExteriorLabelPlacement.resolve(
            workspace: CGRect(x: 50, y: 100, width: 350, height: 400),
            exclusions: exclusions, maximumCount: 4, selectedID: id,
            enabled: enabled, manifestPresent: manifestPresent,
            records: [.init(id: id, size: size, samples: samples)]
        )
    }

    @MainActor
    private struct Scene {
        let core = ModelEntity(mesh: .generateBox(size: 0.04))
        let picker: AtlasPicker
        let primary = AtlasRay(origin: .init(0.002, 0, 0.30), direction: .init(0, 0, -2))
        let alternate = AtlasRay(origin: .init(-0.007, 0.001, 0.30), direction: .init(0, 0, -2))

        init() {
            let shell = ModelEntity(mesh: .generateBox(size: 0.08))
            let manifest = AtlasManifest(
                schemaVersion: "1.0.0",
                dataset: .init(name: "Test", doi: "test", license: "CC0-1.0", archiveSha256: "fixture"),
                boundsMniMm: .init(min: [-50, -50, -50], max: [50, 50, 50]),
                totalTriangles: 24,
                structures: [
                    .init(id: "cb", entityName: "Cerebellum", displayName: "Cerebellum",
                          tier: "cerebellum", hemisphere: "midline", triangleCount: 12,
                          colorHex: "#FFFFFF", centroidMniMm: nil, license: "CC0-1.0"),
                    .init(id: "stem", entityName: "BrainstemShell", displayName: "Brainstem",
                          tier: "brainstem_shell", hemisphere: "midline", triangleCount: 12,
                          colorHex: "#AAAAAA", centroidMniMm: nil, license: "CC0-1.0")
                ]
            )
            picker = AtlasPicker(nodes: ["Cerebellum": shell, "BrainstemShell": core],
                                 manifest: manifest)
        }

        func hit(
            ray: AtlasRay? = nil, clip: ClipPlaneState = .init(), opacity: [String: Float] = [:]
        ) throws -> AtlasPicker.SurfaceEvidence {
            let ray = ray ?? primary
            let evidence = try XCTUnwrap(picker.surfaceEvidence(
                origin: ray.origin, direction: ray.direction, clip: clip, opacity: opacity
            ))
            let tap = picker.pick(origin: ray.origin, direction: ray.direction, clip: clip, opacity: opacity)
            XCTAssertEqual(tap, evidence.picked)
            return evidence
        }

        func sample(
            _ evidence: AtlasPicker.SurfaceEvidence?, z: Float = 0.04, xOffset: Float = 0,
            alternate: Bool = false,
            opacity: Float = 1, visible: Bool = true, retained: Bool = true, inScope: Bool = true
        ) -> Sample {
            let ray = alternate ? self.alternate : primary
            return ExteriorLabelSampling.sample(
                point: alternate ? CGPoint(x: 125, y: 295) : CGPoint(x: 170, y: 300),
                worldPoint: .init(ray.origin.x + xOffset, ray.origin.y, z), ray: ray, evidence: evidence,
                effectiveOpacity: opacity, visible: visible, retained: retained, inIsolationScope: inScope
            )
        }
    }
}
