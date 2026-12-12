import RealityKit
import XCTest
import simd
@testable import BrainMap

final class AtlasSurfaceEvidenceTests: XCTestCase {
    @MainActor
    func testNearerGhostStillCountsAfterFindingSolid() async throws {
        let boxes = try Boxes(innerFirst: true)
        try boxes.assertHit(opacity: ["cortex": 0.2], frontmost: "outer", t: 0.13, picked: "inner")
    }

    @MainActor
    func testNestedBoxesRespectOpacityAndEnabledState() async throws {
        let boxes = try Boxes()
        try boxes.assertHit(frontmost: "outer", t: 0.13, picked: "outer")
        try boxes.assertHit(opacity: ["cortex": 0.2], frontmost: "outer", t: 0.13, picked: "inner")
        try boxes.assertHit(opacity: ["cortex": 0.2, "deep_forebrain": 0.6],
                            frontmost: "outer", t: 0.13, picked: "outer")
        try boxes.assertHit(opacity: ["cortex": 0], frontmost: "inner", t: 0.14, picked: "inner")
        boxes.outer.isEnabled = false
        try boxes.assertHit(frontmost: "inner", t: 0.14, picked: "inner")
    }

    @MainActor
    func testCoronalCutChangesDepthEvenWhenRecordDoesNotChange() async throws {
        let boxes = try Boxes()
        var clip = ClipPlaneState()
        clip.coronal = ClipAxisState(isEnabled: true, positionMm: 0, flipDirection: false)
        try boxes.assertHit(clip: clip, frontmost: "inner", t: 0.16, picked: "inner")

        boxes.inner.isEnabled = false
        let front = try boxes.assertHit(frontmost: "outer", t: 0.13, picked: "outer")
        let back = try boxes.assertHit(clip: clip, frontmost: "outer", t: 0.17, picked: "outer")
        let restored = try boxes.assertHit(frontmost: "outer", t: 0.13, picked: "outer")
        XCTAssertEqual(front.z, 0.04, accuracy: 1e-5)
        XCTAssertEqual(back.z, -0.04, accuracy: 1e-5)
        XCTAssertEqual(restored.z, 0.04, accuracy: 1e-5)
    }

    @MainActor
    func testCoincidentBoxesBreakGeometricTiesByManifestOrderAcrossOpacityClasses() async throws {
        let outerFirst = try Boxes(innerSize: 0.08)
        let innerFirst = try Boxes(innerFirst: true, innerSize: 0.08)
        try outerFirst.assertHit(frontmost: "outer", t: 0.13, picked: "outer")
        try innerFirst.assertHit(frontmost: "inner", t: 0.13, picked: "inner")
        let ghosts: [String: Float] = ["cortex": 0.2, "deep_forebrain": 0.6]
        try outerFirst.assertHit(opacity: ghosts, frontmost: "outer", t: 0.13, picked: "outer")
        try innerFirst.assertHit(opacity: ghosts, frontmost: "inner", t: 0.13, picked: "inner")
        try outerFirst.assertHit(opacity: ["cortex": 0.2], frontmost: "outer", t: 0.13, picked: "inner")
        try innerFirst.assertHit(opacity: ["cortex": 0.2], frontmost: "inner", t: 0.13, picked: "inner")
    }

    @MainActor
    func testTransformingBothRayEndpointsPreservesParameter() async throws {
        var boxes = try Boxes(innerFirst: true)
        boxes.root.position = .init(0.2, -0.1, -0.4)
        boxes.root.scale = .init(repeating: 1.5)
        boxes.root.orientation = simd_quatf(angle: 0.6, axis: .init(0, 1, 0))
        let end = boxes.root.convert(position: boxes.origin + boxes.direction, to: nil)
        boxes.origin = boxes.root.convert(position: boxes.origin, to: nil)
        boxes.direction = end - boxes.origin
        try boxes.assertHit(frontmost: "outer", t: 0.13, picked: "outer")
        try boxes.assertHit(opacity: ["cortex": 0.2], frontmost: "outer", t: 0.13, picked: "inner")
        try boxes.assertHit(opacity: ["cortex": 0.2, "deep_forebrain": 0.6],
                            frontmost: "outer", t: 0.13, picked: "outer")
    }

    @MainActor
    func testDisabledParentZeroOpacityMissingMeshesAndInvalidRaysMiss() async throws {
        let boxes = try Boxes()
        @MainActor
        func assertMiss(
            _ picker: AtlasPicker, origin: SIMD3<Float>, direction: SIMD3<Float>,
            opacity: [String: Float] = [:], file: StaticString = #filePath, line: UInt = #line
        ) {
            XCTAssertNil(picker.pick(origin: origin, direction: direction, clip: .init(), opacity: opacity),
                         file: file, line: line)
            XCTAssertNil(picker.surfaceEvidence(origin: origin, direction: direction, clip: .init(), opacity: opacity),
                         file: file, line: line)
        }

        let origin = boxes.origin, direction = boxes.direction
        for invalid in [SIMD3<Float>.zero, .init(.nan, 0, -2), .init(0, .infinity, -2), -direction] {
            assertMiss(boxes.picker, origin: origin, direction: invalid)
        }
        assertMiss(boxes.picker, origin: .init(0, 0, .infinity), direction: direction)
        assertMiss(boxes.picker, origin: origin, direction: direction, opacity: ["cortex": 0, "deep_forebrain": 0])
        boxes.root.isEnabled = false
        assertMiss(boxes.picker, origin: origin, direction: direction)
        let missing = AtlasPicker(nodes: ["Shell": Entity()], manifest: boxes.manifest)
        assertMiss(missing, origin: origin, direction: direction)
    }

    @MainActor
    private struct Boxes {
        let root = Entity()
        let outer = ModelEntity(mesh: .generateBox(size: 0.08))
        let inner: ModelEntity
        let manifest: AtlasManifest
        let picker: AtlasPicker
        var origin = SIMD3<Float>(0.002, 0, 0.30)
        var direction = SIMD3<Float>(0, 0, -2)

        init(innerFirst: Bool = false, innerSize: Float = 0.04) throws {
            let shell = """
            {"id":"outer","entityName":"Shell","displayName":"Shell","tier":"cortex",
             "hemisphere":"left","triangleCount":12,"colorHex":"#FFFFFF","license":"CC0-1.0"}
            """
            let core = """
            {"id":"inner","entityName":"Core","displayName":"Core","tier":"deep_forebrain",
             "hemisphere":"left","triangleCount":12,"colorHex":"#AAAAAA","license":"CC0-1.0"}
            """
            let records = innerFirst ? [core, shell] : [shell, core]
            manifest = try AtlasManifest.decode(from: Data("""
            {
              "schemaVersion":"1.0.0",
              "dataset":{"name":"Test","doi":"test","license":"CC0-1.0","archiveSha256":"fixture"},
              "boundsMniMm":{"min":[-50,-50,-50],"max":[50,50,50]},
              "totalTriangles":24,
              "structures":[\(records.joined(separator: ","))]
            }
            """.utf8))
            inner = ModelEntity(mesh: .generateBox(size: innerSize))
            outer.name = "Shell"
            inner.name = "Core"
            root.addChild(outer)
            root.addChild(inner)
            picker = AtlasPicker(nodes: ["Shell": outer, "Core": inner], manifest: manifest)
        }

        @discardableResult
        func assertHit(
            opacity: [String: Float] = [:], clip: ClipPlaneState = .init(),
            frontmost: String, t: Float, picked: String,
            file: StaticString = #filePath, line: UInt = #line
        ) throws -> SIMD3<Float> {
            let tap = picker.pick(origin: origin, direction: direction, clip: clip, opacity: opacity)
            XCTAssertEqual(tap?.id, picked, file: file, line: line)
            let hit = try XCTUnwrap(picker.surfaceEvidence(
                origin: origin, direction: direction, clip: clip, opacity: opacity
            ), file: file, line: line)
            XCTAssertEqual(hit.frontmost.id, frontmost, file: file, line: line)
            XCTAssertEqual(hit.t, t, accuracy: 1e-5, file: file, line: line)
            XCTAssertEqual(hit.picked.id, picked, file: file, line: line)
            XCTAssertEqual(hit.frontmost, manifest.structures.first { $0.id == frontmost }, file: file, line: line)
            XCTAssertEqual(hit.picked, manifest.structures.first { $0.id == picked }, file: file, line: line)
            return origin + direction * hit.t
        }
    }
}
