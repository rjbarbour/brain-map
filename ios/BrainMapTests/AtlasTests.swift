import Foundation
import Metal
import RealityKit
import XCTest
import simd
@testable import BrainMap

final class AtlasTests: XCTestCase {
    private let fixture = """
    {
      "schemaVersion": "1.0.0",
      "dataset": {"name":"Fixture","doi":"test","license":"CC0-1.0","archiveSha256":"fixture"},
      "boundsMniMm": {"min":[-50,-50,-50],"max":[50,50,50]},
      "totalTriangles": 24,
      "structures": [
        {"id":"outer","entityName":"Shell","displayName":"Shell","tier":"cortex","hemisphere":"left","triangleCount":12,"colorHex":"#DDDDDD","license":"CC0-1.0"},
        {"id":"hip-L","entityName":"LeftHippocampus","displayName":"Left Hippocampal formation","tier":"deep_forebrain","hemisphere":"left","triangleCount":12,"colorHex":"#6EBC93","license":"CC0-1.0"}
      ]
    }
    """

    private func catalogue(expanded: Bool) throws -> AtlasManifest {
        let sample = try AtlasManifest.decode(from: Data(fixture.utf8))
        let parts = [
            ("outer", "Shell", "cortex", "left"),
            ("right", "RightShell", "cortex", "right"),
            ("cb", "Cerebellum", "cerebellum", "midline"),
            ("stem", "BrainstemShell", "brainstem_shell", "midline")
        ]
        var records = parts.map { id, name, tier, side in
            AtlasStructureRecord(id: id, entityName: name, displayName: name, tier: tier,
                                 hemisphere: side, triangleCount: 12, colorHex: "#DDDDDD",
                                 centroidMniMm: expanded ? [0, 0, 0] : nil, license: "CC0-1.0")
        }
        if expanded {
            let hip = sample.structures[1]
            records.append(AtlasStructureRecord(
                id: hip.id, entityName: hip.entityName, displayName: hip.displayName, tier: hip.tier,
                hemisphere: hip.hemisphere, triangleCount: 12, colorHex: hip.colorHex,
                centroidMniMm: [-10, -8, -18], license: hip.license, sourceLabelIds: [326]
            ))
        }
        return AtlasManifest(schemaVersion: sample.schemaVersion, dataset: sample.dataset,
                             boundsMniMm: sample.boundsMniMm, totalTriangles: records.count * 12,
                             structures: records)
    }

    @MainActor
    private func boxes(_ names: [String]) -> Entity {
        let root = Entity()
        let mesh = MeshResource.generateBox(size: 0.01)
        for name in names {
            let model = ModelEntity(mesh: mesh, materials: [SimpleMaterial()])
            model.name = name
            root.addChild(model)
        }
        return root
    }

    func testCatalogueIdentityAndCoordinates() throws {
        let sample = try AtlasManifest.decode(from: Data(fixture.utf8))
        let hip = try XCTUnwrap(sample.structures.first { $0.id == "hip-L" })
        XCTAssertEqual(hip.entityName, "LeftHippocampus")
        XCTAssertNil(hip.centroidMniMm)
        let point = AtlasManifest.mniMmToRealityKitMeters([-10, -8, -18])
        XCTAssertEqual(point.x, 0.010, accuracy: 1e-6)
        XCTAssertEqual(point.y, -0.018, accuracy: 1e-6)
        XCTAssertEqual(point.z, -0.008, accuracy: 1e-6)
    }

    func testMalformedRecordsAndBoundsAreRejected() {
        for (old, new) in [
            ("1.0.0", "1.invalid"), ("1.0.0", "1..0"),
            ("hip-L", "outer"), ("LeftHippocampus", "Shell"),
            ("deep_forebrain", " "), ("[50,50,50]", "[-50,50,50]"),
            ("[-50,-50,-50]", "[60,-50,-50]"),
            (#""id":"hip-L""#, #""id":"hip-L","centroidMniMm":[1,2]"#),
            (#""id":"hip-L""#, #""id":"hip-L","centroidMniMm":[0,51,0]"#),
            (##""#6EBC93","license":"CC0-1.0""##, ##""#6EBC93","license":"CC-BY-4.0""##)
        ] {
            let invalid = fixture.replacingOccurrences(of: old, with: new)
            XCTAssertThrowsError(try AtlasManifest.decode(from: Data(invalid.utf8)), new)
        }
    }

    @MainActor
    func testLegacyFourPartsRemainVisibleWithoutInterior() async throws {
        let manifest = try catalogue(expanded: false)
        let result = await AtlasLoader.load(manifestData: { try JSONEncoder().encode(manifest) }) {
            self.boxes(manifest.structures.map(\.entityName))
        }
        let scene = AtlasScene(result: result, clip: ClipPlaneState())
        let loaded = try XCTUnwrap(scene.manifest)
        XCTAssertFalse(loaded.hasInterior)
        XCTAssertTrue(loaded.structures.allSatisfy { $0.centroidMniMm == nil })
        var layers = AtlasLayers()
        layers.toggleExterior()
        scene.update(camera: BrainCameraState(), clip: ClipPlaneState(), layers: layers)
        XCTAssertEqual(scene.nodes.count, 4)
        XCTAssertTrue(scene.nodes.values.allSatisfy { $0.isEnabled })
    }

    @MainActor
    func testMismatchedAtlasUsesProceduralFallback() async throws {
        let manifest = try catalogue(expanded: true)
        let names = manifest.structures.map(\.entityName)
        for invalid in [Array(names.dropLast()), names + ["Extra"], names + ["Shell"]] {
            let result = await AtlasLoader.load(manifestData: { try JSONEncoder().encode(manifest) }) {
                self.boxes(invalid)
            }
            let scene = AtlasScene(result: result, clip: ClipPlaneState())
            XCTAssertFalse(result.isRealAtlas)
            XCTAssertTrue(scene.nodes.isEmpty)
            XCTAssertNil(scene.manifest)
            XCTAssertNotNil(scene.root.findEntity(named: "Brainstem"))
        }
    }

    @MainActor
    func testNamedContainerCannotSubstituteForMesh() async throws {
        let manifest = try catalogue(expanded: true)
        let content = boxes(manifest.structures.dropLast().map(\.entityName))
        let empty = Entity()
        empty.name = "LeftHippocampus"
        content.addChild(empty)
        let result = await AtlasLoader.load(manifestData: { try JSONEncoder().encode(manifest) }) { content }
        XCTAssertFalse(result.isRealAtlas)
    }

    @MainActor
    func testInvalidStagedCatalogueFallsBackBeforeLoadingGeometry() async throws {
        let data = try JSONEncoder().encode(catalogue(expanded: true))
        let json = String(decoding: data, as: UTF8.self)
        for (field, replacement) in [
            ("centroidMniMm", "missing"), ("sourceLabelIds", "missing"), ("totalTriangles", "missing"),
            ("deep_forebrain", "unknown"), ("left", "unknown"), ("[326]", "[0]"), ("[326]", "[326,326]")
        ] {
            let invalid = json.replacingOccurrences(of: field, with: replacement)
            XCTAssertNotEqual(json, invalid)
            let result = await AtlasLoader.load(manifestData: { Data(invalid.utf8) }) {
                XCTFail("Invalid \(field) should prevent geometry loading")
                return Entity()
            }
            XCTAssertFalse(result.isRealAtlas)
        }
    }

    @MainActor
    func testHideShowInPlaceWithCombinedCutsAndZoom() async throws {
        let manifest = try catalogue(expanded: true)
        let content = boxes(manifest.structures.map(\.entityName))
        let result = await AtlasLoader.load(manifestData: { try JSONEncoder().encode(manifest) }) { content }
        let scene = AtlasScene(result: result, clip: ClipPlaneState())
        XCTAssertEqual(scene.manifest, manifest)
        let hip = try XCTUnwrap(scene.nodes["LeftHippocampus"])
        XCTAssertNil(scene.nodes["hip-L"])
        var camera = BrainCameraState(preset: .left)
        camera.updateMagnification(1.5)
        var clip = ClipPlaneState()
        clip.sagittal = ClipAxisState(isEnabled: true, positionMm: -10, flipDirection: true)
        clip.coronal = ClipAxisState(isEnabled: true, positionMm: -8)
        clip.axial = ClipAxisState(isEnabled: true, positionMm: -18)
        var layers = AtlasLayers()
        layers.setOpacity(0.6, for: "deep_forebrain")
        for hidden in [true, false] {
            layers.toggleExterior()
            scene.update(camera: camera, clip: clip, layers: layers)
            for record in manifest.structures.prefix(4) {
                XCTAssertEqual(scene.nodes[record.entityName]?.isEnabled, !hidden)
            }
            XCTAssertTrue(hip.isEnabled)
            XCTAssertTrue(scene.root.findEntity(named: "LeftHippocampus") === hip)
            XCTAssertEqual(hip.components[OpacityComponent.self]?.opacity, 0.6)
            XCTAssertEqual(scene.root.scale.x, 1.5, accuracy: 1e-5)
            XCTAssertEqual(scene.root.orientation.act([1, 0, 0]).z, 1, accuracy: 1e-5)
            if MTLCreateSystemDefaultDevice() != nil {
                for (name, node) in scene.nodes {
                    let material = try XCTUnwrap(
                        node.components[ModelComponent.self]?.materials.first as? CustomMaterial, name
                    )
                    XCTAssertEqual(material.custom.value, clip.shaderUniform, name)
                }
            }
            // Change the uniform while the exterior is hidden, then show it again.
            if hidden {
                clip.sagittal.flipDirection.toggle()
                scene.update(camera: camera, clip: clip, layers: layers)
            }
        }
    }

    func testLeftViewTurnsAnatomicalLeftTowardCamera() {
        let left = AtlasManifest.mniMmToRealityKitMeters([-10, 0, 0])
        let rotated = BrainCameraState(preset: .left).rotation.act(left)
        XCTAssertGreaterThan(rotated.z, 0)
    }

    func testHideExteriorPreservesInteriorAndRestoresAllShells() {
        var layers = AtlasLayers()
        layers.setOpacity(0.6, for: "ventricles")
        layers.toggleExterior()
        XCTAssertTrue(layers.exteriorHidden)
        for tier in ["cortex", "cerebellum", "brainstem_shell"] {
            XCTAssertEqual(layers.opacity[tier], 0)
        }
        XCTAssertEqual(layers.opacity["ventricles"], 0.6)
        XCTAssertNil(layers.opacity["brainstem_nucleus"])
        layers.toggleExterior()
        XCTAssertFalse(layers.exteriorHidden)
        XCTAssertEqual(layers.opacity["cortex"], 1)
        XCTAssertEqual(layers.opacity["ventricles"], 0.6)
    }

    @MainActor
    func testBundledSceneMatchesManifestAndVisibility() async throws {
        let staged = AtlasLoader.locateResource(named: "manifest", withExtension: "json", in: .main)
        let result = await AtlasLoader.load()
        if staged == nil {
            XCTAssertFalse(result.isRealAtlas)
            return
        }
        guard case let .loaded(_, manifest) = result else {
            return XCTFail("Staged USDZ and manifest must load together")
        }
        let scene = AtlasScene(result: result, clip: ClipPlaneState())
        XCTAssertEqual(scene.nodes.count, manifest.structures.count)
        var layers = AtlasLayers()
        layers.toggleExterior()
        scene.update(camera: BrainCameraState(), clip: ClipPlaneState(), layers: layers)
        for record in manifest.structures {
            let node = try XCTUnwrap(scene.nodes[record.entityName])
            XCTAssertEqual(node.isEnabled, !manifest.hasInterior || !AtlasLayers.outerTiers.contains(record.tier))
            let model = try XCTUnwrap(node.components[ModelComponent.self], record.entityName)
            XCTAssertTrue(model.materials.first is CustomMaterial, record.entityName)
            if manifest.hasInterior {
                XCTAssertEqual(record.centroidMniMm?.count, 3)
            }
        }
    }
}
