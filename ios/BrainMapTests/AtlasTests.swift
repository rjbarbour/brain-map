import Foundation
import Metal
import RealityKit
import UIKit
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
        var edited = AtlasLayers()
        edited.setOpacity(0.4, for: "cortex")
        scene.update(camera: BrainCameraState(), clip: ClipPlaneState(), layers: edited)
        XCTAssertEqual(scene.nodes["Shell"]?.components[OpacityComponent.self]?.opacity, 0.4)
        XCTAssertNil(scene.nodes["Cerebellum"]?.components[OpacityComponent.self])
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
    private func inspectionBoxes() throws -> AtlasLoadResult {
        // The inspection fixture is a consumer contract, not a staged atlas.
        let manifest = try AtlasManifest.decode(from: Data(fixture.utf8))
        let root = Entity()
        for record in manifest.structures {
            let size: Float = record.id == "outer" ? 0.08 : 0.04
            let node = ModelEntity(mesh: .generateBox(size: size), materials: [PhysicallyBasedMaterial()])
            node.name = record.entityName
            root.addChild(node)
        }
        return .loaded(root: root, manifest: manifest)
    }

    @MainActor
    private func render(_ state: InspectionState, in scene: AtlasScene) {
        scene.update(camera: state.camera, clip: state.clip, layers: state.layers,
                     selected: state.selection, isolated: state.isolated)
    }

    @MainActor
    private func tint(_ node: Entity) throws -> UIColor {
        let material = try XCTUnwrap(node.components[ModelComponent.self]?.materials.first)
        if let clipped = material as? CustomMaterial { return clipped.baseColor.tint }
        return try XCTUnwrap(material as? PhysicallyBasedMaterial).baseColor.tint
    }

    @MainActor
    func testTapAndBrowserResolveTheSameMeshAndRestoreItsTintOnMiss() async throws {
        var state = InspectionState()
        let scene = state.load(try inspectionBoxes())
        let manifest = try XCTUnwrap(scene.manifest)
        let shell = try XCTUnwrap(scene.nodes["Shell"])
        let hip = try XCTUnwrap(scene.nodes["LeftHippocampus"])
        let shellTint = try tint(shell)
        let hipTint = try tint(hip)
        state.camera.apply(.left)
        state.camera.scale = 1.5
        state.clip.coronal.isEnabled = true
        state.layers.setOpacity(0.2, for: "cortex")
        state.layers.setOpacity(-1, for: "cerebellum")
        let camera = state.camera, clip = state.clip, layers = state.layers
        render(state, in: scene)
        let origin = scene.root.convert(position: [0.002, 0, 0.3], to: nil)
        let direction = scene.root.convert(direction: [0, 0, -1], to: nil)
        let hit = try XCTUnwrap(scene.pick(origin: origin, direction: direction))
        state.select(hit, in: scene)
        render(state, in: scene)
        XCTAssertEqual(state.selection?.id, "hip-L")
        XCTAssertNil(state.selection?.centroidMniMm)
        XCTAssertEqual(state.camera, camera)
        XCTAssertEqual(state.clip, clip)
        XCTAssertEqual(state.layers, layers)
        XCTAssertEqual(try tint(shell), shellTint)
        let highlight = try tint(hip)
        XCTAssertNotEqual(highlight, hipTint)
        if scene.canClip {
            let material = try XCTUnwrap(hip.components[ModelComponent.self]?.materials.first as? CustomMaterial)
            XCTAssertEqual(material.custom.value, clip.shaderUniform)
        }

        state.select(scene.pick(origin: origin, direction: -direction), in: scene)
        render(state, in: scene)
        XCTAssertNil(state.selection)
        XCTAssertEqual(try tint(hip), hipTint)
        state.layers.setOpacity(0, for: "deep_forebrain")
        render(state, in: scene)
        let shellHit = try XCTUnwrap(scene.pick(origin: origin, direction: direction))
        XCTAssertEqual(shellHit.id, "outer")
        state.select(shellHit, in: scene)
        render(state, in: scene)
        XCTAssertNotEqual(try tint(shell), shellTint)
        let matches = manifest.structures.filter { $0.matches("hippocampus LEFT") }
        XCTAssertEqual(matches, [hit])
        var choices: [AtlasStructureRecord] = []
        let browser = AtlasBrowser(manifest: manifest, selected: nil) { choice in
            choices.append(choice)
            state.select(choice, in: scene, reveal: true)
        }
        browser.select(try XCTUnwrap(matches.first))
        render(state, in: scene)
        XCTAssertEqual(choices, [hit])
        XCTAssertEqual(state.selection, hit)
        XCTAssertTrue(hip.isEnabled)
        XCTAssertEqual(try tint(hip), highlight)
        XCTAssertEqual(try tint(shell), shellTint)
        XCTAssertFalse(state.clip.hasActiveClip)
        XCTAssertEqual(state.camera, BrainCameraState())
        XCTAssertEqual(state.layers.opacity["deep_forebrain"], 1)
        XCTAssertEqual(state.layers.opacity["cortex"], 0.14)
        XCTAssertEqual(state.layers.opacity["cerebellum"], 0)
        XCTAssertEqual(state.layers.opacity["brainstem_shell"], 0.14)
    }

    @MainActor
    func testPickerUsesOnlyRenderedCutsAndLayers() async throws {
        var state = InspectionState()
        let scene = state.load(try inspectionBoxes())
        state.camera.apply(.front)
        let origin = SIMD3<Float>(0.002, 0, 0.3), direction = SIMD3<Float>(0, 0, -1)
        render(state, in: scene)
        XCTAssertEqual(scene.pick(origin: origin, direction: direction)?.id, "outer")
        state.layers.setOpacity(0.2, for: "cortex")
        render(state, in: scene)
        XCTAssertEqual(scene.pick(origin: origin, direction: direction)?.id, "hip-L")
        state.layers.setOpacity(1, for: "cortex")
        state.clip.coronal.isEnabled = true
        render(state, in: scene)
        // Cutting away both front faces makes the inner back wall nearest.
        XCTAssertEqual(scene.pick(origin: origin, direction: direction)?.id, scene.canClip ? "hip-L" : "outer")
        state.clip.axial = ClipAxisState(isEnabled: true, positionMm: -10)
        render(state, in: scene)
        XCTAssertEqual(scene.pick(origin: origin, direction: direction)?.id, scene.canClip ? nil : "outer")
        state.clip.reset()
        state.layers.setOpacity(0, for: "cortex")
        state.layers.setOpacity(0, for: "deep_forebrain")
        render(state, in: scene)
        XCTAssertNil(scene.pick(origin: origin, direction: direction))
    }

    @MainActor
    func testBrainstemNucleiAndTractsCanBeHiddenAndPickedIndependently() async throws {
        let sample = try AtlasManifest.decode(from: Data(fixture.utf8))
        func record(_ name: String, tier: String) -> AtlasStructureRecord {
            AtlasStructureRecord(id: tier, entityName: name, displayName: name, tier: tier,
                                 hemisphere: "left", triangleCount: 12, colorHex: "#6EBC93",
                                 centroidMniMm: nil, license: sample.dataset.license)
        }
        let manifest = AtlasManifest(schemaVersion: sample.schemaVersion, dataset: sample.dataset,
                                     boundsMniMm: sample.boundsMniMm, totalTriangles: 24, structures: [
                                        record("Nucleus", tier: "brainstem_nucleus"),
                                        record("Tract", tier: "brainstem_tract")
                                     ])
        let root = boxes(manifest.structures.map(\.entityName))
        let nucleus = try XCTUnwrap(root.findEntity(named: "Nucleus"))
        let tract = try XCTUnwrap(root.findEntity(named: "Tract"))
        nucleus.position.z = 0.02
        let scene = AtlasScene(result: .loaded(root: root, manifest: manifest), clip: ClipPlaneState())
        var layers = AtlasLayers()
        let camera = BrainCameraState(preset: .front)
        let origin = SIMD3<Float>(0.001, 0, 0.3)
        let direction = SIMD3<Float>(0, 0, -1)
        layers.setOpacity(0.3, for: "brainstem_nucleus")
        scene.update(camera: camera, clip: ClipPlaneState(), layers: layers)
        XCTAssertEqual(nucleus.components[OpacityComponent.self]?.opacity, 0.3)
        XCTAssertNil(tract.components[OpacityComponent.self])
        XCTAssertEqual(scene.pick(origin: origin, direction: direction)?.entityName, "Tract")
        layers.setOpacity(0, for: "brainstem_tract")
        scene.update(camera: camera, clip: ClipPlaneState(), layers: layers)
        XCTAssertFalse(tract.isEnabled)
        XCTAssertEqual(nucleus.components[OpacityComponent.self]?.opacity, 0.3)
        XCTAssertEqual(scene.pick(origin: origin, direction: direction)?.entityName, "Nucleus")
        layers.setOpacity(0, for: "brainstem_nucleus")
        layers.setOpacity(1, for: "brainstem_tract")
        scene.update(camera: camera, clip: ClipPlaneState(), layers: layers)
        XCTAssertFalse(nucleus.isEnabled)
        XCTAssertTrue(tract.isEnabled)
        XCTAssertEqual(scene.pick(origin: origin, direction: direction)?.entityName, "Tract")
    }

    @MainActor
    func testIsolationRestoresContextAndResetClearsInspection() async throws {
        var state = InspectionState()
        let scene = state.load(try inspectionBoxes())
        let target = try XCTUnwrap(scene.manifest?.structures.first { $0.id == "hip-L" })
        let node = try XCTUnwrap(scene.nodes[target.entityName])
        node.position = [0.009, -0.006, 0.002]
        state.camera.apply(.left)
        state.camera.scale = 1.5
        state.layers.setOpacity(0.25, for: "cortex")
        state.layers.setOpacity(0.6, for: target.tier)
        state.clip.sagittal.isEnabled = true
        let camera = state.camera, layers = state.layers, clip = state.clip
        state.select(target, in: scene)
        render(state, in: scene)
        state.setIsolation(true, in: scene)
        state.camera.apply(.front)
        render(state, in: scene)
        XCTAssertTrue(state.isolated)
        XCTAssertEqual(scene.nodes.values.filter(\.isEnabled).map(\.name), [target.entityName])
        XCTAssertNil(node.components[OpacityComponent.self])
        let bounds = node.visualBounds(relativeTo: nil)
        XCTAssertEqual(bounds.extents.max(), 0.14, accuracy: 0.001)
        XCTAssertLessThan(simd_length(bounds.center), 0.001)
        state.setIsolation(false, in: scene)
        render(state, in: scene)
        XCTAssertEqual(state.selection, target)
        XCTAssertEqual(state.camera, camera)
        XCTAssertEqual(state.layers, layers)
        XCTAssertEqual(state.clip, clip)
        XCTAssertEqual(scene.root.position, .zero)
        XCTAssertEqual(scene.root.scale.x, 1.5, accuracy: 0.001)
        XCTAssertEqual(node.components[OpacityComponent.self]?.opacity, 0.6)
        XCTAssertEqual(scene.nodes["Shell"]?.components[OpacityComponent.self]?.opacity, 0.25)
        XCTAssertTrue(scene.nodes.values.allSatisfy { $0.isEnabled })
        state.setIsolation(true, in: scene)
        state.reset()
        render(state, in: scene)
        XCTAssertFalse(state.isolated)
        XCTAssertNil(state.selection)
        XCTAssertEqual(state.camera, BrainCameraState())
        XCTAssertEqual(state.layers, AtlasLayers())
        XCTAssertFalse(state.clip.hasActiveClip)
        XCTAssertEqual(state.clip.boundsMniMm, scene.manifest?.boundsMniMm)
        XCTAssertTrue(scene.nodes.values.allSatisfy { $0.isEnabled })
    }

    @MainActor
    func testControlsAndReplacementDismissStaleInspection() async throws {
        var state = InspectionState()
        let scene = state.load(try inspectionBoxes())
        let target = try XCTUnwrap(scene.manifest?.structures.first { $0.id == "hip-L" })
        state.select(target, in: scene)
        state.setIsolation(true, in: scene)
        state.togglePanel(.layers)
        XCTAssertFalse(state.isolated)
        XCTAssertNil(state.selection)
        XCTAssertEqual(state.panel, .layers)
        state.togglePanel(.slice)
        XCTAssertEqual(state.panel, .slice)
        state.select(target, in: scene)
        XCTAssertNil(state.panel)
        state.toggleExterior()
        XCTAssertNil(state.selection)
        XCTAssertTrue(state.layers.exteriorHidden)
        let expanded = try catalogue(expanded: true)
        state.select(try XCTUnwrap(expanded.structures.last), in: scene)
        XCTAssertEqual(state.selection, target, "Use current metadata even when IDs match")
        state.select(try XCTUnwrap(expanded.structures.first { $0.id == "cb" }), in: scene, reveal: true)
        XCTAssertNil(state.selection)
        state.select(target, in: scene)
        state.setIsolation(true, in: scene)
        let preview = state.load(.fallbackProcedural(root: BrainMapScene.makeBrainEntity(), reason: "Test"))
        XCTAssertNil(state.selection)
        XCTAssertFalse(state.isolated)
        XCTAssertNil(preview.manifest)
        XCTAssertNil(preview.pick(origin: [0, 0, 0.6], direction: [0, 0, -1]))
        state.select(target, in: preview, reveal: true)
        XCTAssertNil(state.selection)
        XCTAssertGreaterThan(try XCTUnwrap(preview.root.findEntity(named: "LeftHemisphere"))
            .visualBounds(relativeTo: preview.root).min.x, 0)
        XCTAssertLessThan(try XCTUnwrap(preview.root.findEntity(named: "RightHemisphere"))
            .visualBounds(relativeTo: preview.root).max.x, 0)
    }

    @MainActor
    private func projectedProbe(in mesh: MeshResource) throws -> SIMD3<Float> {
        // Pick a point well inside a projected face without using the picker.
        var largest: Float = 0
        var centre: SIMD3<Float>?
        func consider(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ c: SIMD3<Float>) {
            let twiceArea = abs(simd_cross(b - a, c - a).z)
            if twiceArea.isFinite && twiceArea > largest {
                largest = twiceArea
                centre = (a + b + c) / 3
            }
        }
        for model in mesh.contents.models {
            for part in model.parts {
                if let indices = part.triangleIndices {
                    let vertices = part.positions.elements
                    indices.forEach { i, j, k in
                        consider(vertices[Int(i)], vertices[Int(j)], vertices[Int(k)])
                    }
                } else {
                    part.positions.forEach(consider)
                }
            }
        }
        return try XCTUnwrap(centre, "Mesh has no nondegenerate XY projection")
    }

    @MainActor
    private func checkCorticalRays(in scene: AtlasScene, modelSpace: Entity) throws {
        let manifest = try XCTUnwrap(scene.manifest)
        var cortexOnly = AtlasLayers()
        for record in manifest.structures where record.tier != "cortex" {
            cortexOnly.setOpacity(0, for: record.tier)
        }
        scene.update(camera: BrainCameraState(preset: .front), clip: ClipPlaneState(), layers: cortexOnly)
        for record in manifest.structures where record.tier == "cortex" {
            let node = try XCTUnwrap(scene.nodes[record.entityName])
            let mesh = try XCTUnwrap(node.components[ModelComponent.self]?.mesh)
            let point = try projectedProbe(in: mesh)
            let x = node.convert(position: point, to: modelSpace).x
            XCTAssertGreaterThan(record.hemisphere == "left" ? x : -x, 0, record.entityName)
            let origin = node.convert(position: [point.x, point.y, mesh.bounds.max.z + 0.1], to: nil)
            let ray = node.convert(direction: [0, 0, -1], to: nil)
            XCTAssertEqual(scene.pick(origin: origin, direction: ray), record, record.entityName)
        }
        // The loader recentres the atlas. Probe in the exported mesh frame.
        let direction = modelSpace.convert(direction: [0, 0, -1], to: nil)
        for x: Float in [-0.0003, 0, 0.0003] {
            let origin = modelSpace.convert(position: [x, 0, 0.3], to: nil)
            XCTAssertNil(scene.pick(origin: origin, direction: direction), "Cortex at model X = \(x) m")
        }
        let controls: [(Float, String)] = [(0.035, "left"), (-0.035, "right")]
        for (x, side) in controls {
            let origin = modelSpace.convert(position: [x, 0, 0.3], to: nil)
            let hit = try XCTUnwrap(scene.pick(origin: origin, direction: direction), "Model X = \(x) m")
            XCTAssertEqual(hit.tier, "cortex")
            XCTAssertEqual(hit.hemisphere, side)
        }
    }

    @MainActor
    func testCorticalRaysUseTheAtlasFrameAfterRecentering() async throws {
        let manifest = try catalogue(expanded: true)
        let root = Entity()
        let atlas = boxes(manifest.structures.map(\.entityName))
        atlas.position = [0.012, -0.008, 0.021]
        root.addChild(atlas)
        for record in manifest.structures where record.tier == "cortex" {
            let node = try XCTUnwrap(atlas.findEntity(named: record.entityName))
            node.position.x = record.hemisphere == "left" ? 0.035 : -0.035
            node.scale.x = 6.88 // Each 10 mm box stops 0.6 mm from the midline.
        }
        let scene = AtlasScene(result: .loaded(root: root, manifest: manifest), clip: ClipPlaneState())
        try checkCorticalRays(in: scene, modelSpace: atlas)
    }

    @MainActor
    func testStagedExpandedAtlasRayAndIsolation() async throws {
        let catalogueURL = AtlasLoader.locateResource(named: AtlasLoader.manifestResourceName,
                                                      withExtension: "json", in: .main)
        let meshURL = AtlasLoader.locateResource(named: AtlasLoader.usdzResourceName,
                                                withExtension: "usdz", in: .main)
        if catalogueURL == nil && meshURL == nil {
            throw XCTSkip("No staged assets. The opt-in atlas workflow requires a non-skipped result.")
        }
        let result = await AtlasLoader.load()
        guard catalogueURL != nil, meshURL != nil, case let .loaded(_, manifest) = result,
              manifest.hasInterior else {
            return XCTFail("The staged ray check requires the expanded atlas and catalogue")
        }
        let scene = AtlasScene(result: result, clip: ClipPlaneState())
        let cortex = try XCTUnwrap(scene.nodes["LeftHemisphere"])
        try checkCorticalRays(in: scene, modelSpace: cortex)
        let hip = try XCTUnwrap(manifest.structures.first { $0.entityName == "LeftHippocampus" })
        XCTAssertEqual(hip.hemisphere, "left")
        XCTAssertEqual(hip.tier, "deep_forebrain")
        XCTAssertTrue(hip.matches("hippocampus LEFT"))
        try checkIsolation(of: hip, in: scene)

        // A fitted box alone does not demonstrate a hit on the isolated mesh.
        let node = try XCTUnwrap(scene.nodes[hip.entityName])
        let mesh = try XCTUnwrap(node.components[ModelComponent.self]?.mesh)
        let point = try projectedProbe(in: mesh)
        let origin = node.convert(position: [point.x, point.y, mesh.bounds.max.z + 0.1], to: nil)
        let ray = node.convert(direction: [0, 0, -1], to: nil)
        XCTAssertEqual(scene.pick(origin: origin, direction: ray), hip)
    }

    @MainActor
    private func checkIsolation(of target: AtlasStructureRecord, in scene: AtlasScene) throws {
        let camera = BrainCameraState(preset: .front)
        var ghosted = AtlasLayers()
        ghosted.setOpacity(0.05, for: target.tier)
        scene.update(camera: camera, clip: ClipPlaneState(), layers: ghosted, selected: target)
        let targetNode = try XCTUnwrap(scene.nodes[target.entityName])
        XCTAssertNotNil(targetNode.components[OpacityComponent.self])
        scene.update(camera: camera, clip: ClipPlaneState(), layers: ghosted, selected: target, isolated: true)
        XCTAssertNil(targetNode.components[OpacityComponent.self])
        XCTAssertEqual(scene.nodes.values.filter(\.isEnabled).map(\.name), [target.entityName])
        let bounds = targetNode.visualBounds(relativeTo: nil)
        XCTAssertEqual(bounds.extents.max(), 0.14, accuracy: 0.001)
        XCTAssertLessThan(simd_length(bounds.center), 0.001)
    }

    @MainActor
    func testBundledSceneMatchesManifestAndVisibility() async throws {
        let staged = AtlasLoader.locateResource(named: AtlasLoader.manifestResourceName, withExtension: "json", in: .main)
        let mesh = AtlasLoader.locateResource(named: AtlasLoader.usdzResourceName, withExtension: "usdz", in: .main)
        let result = await AtlasLoader.load()
        if staged == nil && mesh == nil {
            XCTAssertFalse(result.isRealAtlas)
            return
        }
        guard staged != nil, mesh != nil, case let .loaded(_, manifest) = result else {
            return XCTFail("Staged USDZ and manifest must load together")
        }
        let scene = AtlasScene(result: result, clip: ClipPlaneState())
        XCTAssertEqual(scene.nodes.count, manifest.structures.count)
        let camera = BrainCameraState(preset: .front)
        scene.update(camera: camera, clip: ClipPlaneState(), layers: AtlasLayers())
        let hit = try XCTUnwrap(scene.pick(origin: [0.035, 0, 0.6], direction: [0, 0, -1]))
        XCTAssertEqual(hit.entityName, "LeftHemisphere")
        if !manifest.hasInterior {
            try checkIsolation(of: hit, in: scene)
        }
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
