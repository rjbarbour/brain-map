import RealityKit
import XCTest
import simd
@testable import BrainMap

final class AtlasPickerTests: XCTestCase {
    func testParallelRayOnBoxBoundaryAndMisses() {
        let bounds = BoundingBox(min: .init(repeating: -1), max: .init(repeating: 1))
        let ray = AtlasRay(origin: .init(1, 0, 2), direction: .init(0, 0, -1))
        XCTAssertTrue(ray.intersects(bounds))
        XCTAssertFalse(AtlasRay(origin: .init(1.1, 0, 2), direction: ray.direction).intersects(bounds))
        XCTAssertFalse(AtlasRay(origin: ray.origin, direction: -ray.direction).intersects(bounds))
    }

    func testSmallTriangleBothWindingsAndAllClipDirections() {
        let ray = AtlasRay(origin: .init(0, 0, 1), direction: .init(0, 0, -1))
        let a = SIMD3<Float>(-0.0001, -0.0001, 0)
        let b = SIMD3<Float>(0.0001, -0.0001, 0)
        let c = SIMD3<Float>(0, 0.0001, 0)
        XCTAssertEqual(ray.intersection(a, b, c, clip: .zero), 1)
        XCTAssertEqual(ray.intersection(a, c, b, clip: .zero), 1)
        XCTAssertNil(ray.intersection(a, b, b, clip: .zero))
        let away = AtlasRay(origin: ray.origin, direction: -ray.direction)
        XCTAssertNil(away.intersection(a, b, c, clip: .zero))
        XCTAssertNil(AtlasRay(origin: .zero, direction: ray.direction).intersection(a, b, c, clip: .zero))
        let miss = AtlasRay(origin: .init(0.00009, 0.00009, 1), direction: ray.direction)
        XCTAssertNil(miss.intersection(a, b, c, clip: .zero))

        for axis in 0..<3 {
            for mode in 1...2 {
                var clip = SIMD4<Float>(0, 0, 0, Float(mode << (2 * axis)))
                XCTAssertEqual(ray.intersection(a, b, c, clip: clip), 1)
                clip[axis] = mode == 1 ? -0.001 : 0.001
                XCTAssertNil(ray.intersection(a, b, c, clip: clip))
            }
        }
    }

    func testIndexedAndUnindexedTrianglesContinueBeyondClippedFace() {
        let ray = AtlasRay(origin: .init(0, 0, 2), direction: .init(0, 0, -1))
        let positions = MeshBuffers.Positions([
            SIMD3<Float>(-1, -1, 1), .init(1, -1, 1), .init(0, 1, 1),
            .init(-1, -1, -1), .init(1, -1, -1), .init(0, 1, -1)
        ])
        let backFirst = MeshBuffers.TriangleIndices([3, 4, 5, 0, 1, 2])
        var clip = ClipPlaneState()
        clip.coronal.isEnabled = true
        for indices in [nil, backFirst] {
            XCTAssertEqual(ray.nearestHit(positions: positions, indices: indices,
                                          before: .infinity, clip: .zero), 1)
            XCTAssertEqual(ray.nearestHit(positions: positions, indices: indices,
                                          before: .infinity, clip: clip.shaderUniform), 3)
            XCTAssertNil(ray.nearestHit(positions: positions, indices: indices,
                                        before: 3, clip: clip.shaderUniform))
        }
    }

    @MainActor
    func testTransformedNestedMeshesRespectVisibilityAndCuts() async throws {
        let manifest = try AtlasManifest.decode(from: Data("""
        {
          "schemaVersion":"1.0.0",
          "dataset":{"name":"Test","doi":"test","license":"CC0-1.0","archiveSha256":"fixture"},
          "boundsMniMm":{"min":[-50,-50,-50],"max":[50,50,50]},
          "totalTriangles":24,
          "structures":[
            {"id":"Shell","entityName":"Shell","displayName":"Shell","tier":"cortex",
             "hemisphere":"left","triangleCount":12,"colorHex":"#FFFFFF","license":"CC0-1.0"},
            {"id":"Inner","entityName":"Inner","displayName":"Inner","tier":"deep_forebrain",
             "hemisphere":"left","triangleCount":12,"colorHex":"#FFFFFF","license":"CC0-1.0"}
          ]
        }
        """.utf8))
        checkNestedMeshes(manifest: manifest, shellID: "Shell", innerID: "Inner")
    }

    @MainActor
    func testFixtureDistinguishesRecordIDsFromEntityNames() async throws {
        checkNestedMeshes(manifest: try fixture(), shellID: "outer", innerID: "hip-L")
    }

    @MainActor
    private func checkNestedMeshes(manifest: AtlasManifest, shellID: String, innerID: String) {
        let root = Entity()
        var nodes: [String: Entity] = [:]
        for record in manifest.structures {
            let model = ModelEntity(mesh: .generateBox(size: record.entityName == "Shell" ? 0.08 : 0.04))
            model.name = record.entityName
            root.addChild(model)
            nodes[record.entityName] = model
        }
        let picker = AtlasPicker(nodes: nodes, manifest: manifest)

        @MainActor
        func checkHits() {
            let origin = root.convert(position: .init(0.002, 0, 0.3), to: nil)
            let direction = root.convert(direction: .init(0, 0, -1), to: nil)
            var clip = ClipPlaneState()
            @MainActor
            func pick(_ opacity: [String: Float] = [:]) -> String? {
                picker.pick(origin: origin, direction: direction, clip: clip, opacity: opacity)?.id
            }

            XCTAssertEqual(pick(), shellID)
            XCTAssertEqual(pick(["cortex": 0.2]), innerID)
            XCTAssertEqual(pick(["cortex": 0]), innerID)
            XCTAssertEqual(pick(["cortex": 0.2, "deep_forebrain": 0]), shellID)
            XCTAssertEqual(pick(["cortex": 0.2, "deep_forebrain": 0.6]), shellID)
            XCTAssertNil(pick(["cortex": 0, "deep_forebrain": 0]))
            clip.coronal = ClipAxisState(isEnabled: true, positionMm: 0)
            XCTAssertEqual(pick(), innerID) // Both front faces clipped, nearest back face wins.
            clip.axial = ClipAxisState(isEnabled: true, positionMm: -10)
            XCTAssertNil(pick())
            clip.axial.flipDirection = true
            XCTAssertEqual(pick(), innerID)

            root.isEnabled = false
            XCTAssertNil(pick())
            root.isEnabled = true
        }

        checkHits()
        root.position = .init(0.2, -0.1, -0.4)
        root.scale = .init(repeating: 1.5)
        root.orientation = simd_quatf(angle: 0.6, axis: .init(0, 1, 0))
        checkHits()
    }

    @MainActor
    func testManifestOrderBreaksTiesAndDistanceSurvivesLocalScale() async throws {
        let manifest = try fixture()
        let mesh = MeshResource.generateBox(size: 0.08)
        let shell = ModelEntity(mesh: mesh)
        let inner = ModelEntity(mesh: mesh)
        let picker = AtlasPicker(nodes: ["LeftHippocampus": inner, "Shell": shell], manifest: manifest)
        @MainActor
        func hit() -> AtlasStructureRecord? {
            picker.pick(origin: .init(0.002, 0, 0.3), direction: .init(0, 0, -2),
                        clip: ClipPlaneState(), opacity: [:])
        }

        XCTAssertEqual(hit(), manifest.structures[0])
        // Inner surface at z = 0.07 is closer in scene space despite its smaller scale.
        inner.scale = .init(repeating: 0.5)
        inner.position.z = 0.05
        XCTAssertEqual(hit(), manifest.structures[1])
        inner.isEnabled = false
        XCTAssertEqual(hit(), manifest.structures[0])
    }

    @MainActor
    func testMissingModelsAndInvalidRaysMiss() async throws {
        let manifest = try fixture()
        let origin = SIMD3<Float>(0.002, 0, 0.3)
        let direction = SIMD3<Float>(0, 0, -1)
        let missing = AtlasPicker(nodes: ["Shell": Entity()], manifest: manifest)
        XCTAssertNil(missing.pick(origin: origin, direction: direction, clip: .init(), opacity: [:]))

        let mesh = ModelEntity(mesh: .generateBox(size: 0.08))
        let picker = AtlasPicker(nodes: ["Shell": mesh], manifest: manifest)
        XCTAssertEqual(picker.pick(origin: origin, direction: direction, clip: .init(), opacity: [:])?.id, "outer")
        for invalid in [SIMD3<Float>.zero, .init(.nan, 0, -1), .init(0, .infinity, -1), -direction] {
            XCTAssertNil(picker.pick(origin: origin, direction: invalid, clip: .init(), opacity: [:]))
        }
        XCTAssertNil(picker.pick(origin: .init(0, 0, .infinity), direction: direction, clip: .init(), opacity: [:]))
    }

    private func fixture() throws -> AtlasManifest {
        try AtlasManifest.decode(from: Data("""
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
        """.utf8))
    }
}
