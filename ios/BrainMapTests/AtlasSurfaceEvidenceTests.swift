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

        func assertHit(
            opacity: [String: Float] = [:], clip: ClipPlaneState = .init(),
            frontmost: String, t: Float, picked: String,
            file: StaticString = #filePath, line: UInt = #line
        ) throws {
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
        }
    }
}
