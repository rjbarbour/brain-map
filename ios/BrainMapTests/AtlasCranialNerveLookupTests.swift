import XCTest
@testable import BrainMap

final class AtlasCranialNerveLookupTests: XCTestCase {
    private let associations = [
        "shared-R": [7, 9, 10],
        "double-L": [9, 10],
        "shared-L": [7, 9, 10],
        "single": [10]
    ]

    func testSharedAssociationsReturnOriginalRecordsInManifestOrder() throws {
        let atlas = try fixture()
        try assertMatches(in: atlas)
    }

    func testRenamingCaptionsAndChangingTiersPreservesMatches() throws {
        let atlas = try fixture(renamed: true)
        try assertMatches(in: atlas)
    }

    private func assertMatches(in atlas: AtlasManifest) throws {
        let expected: [(number: Int, ids: [String])] = [
            (7, ["shared-R", "shared-L"]),
            (8, []),
            (9, ["shared-R", "double-L", "shared-L"]),
            (10, ["shared-R", "double-L", "shared-L", "single"])
        ]
        for (number, ids) in expected {
            let matches = atlas.structures(forCranialNerve: number, associationsByID: associations)
            XCTAssertEqual(matches.map(\.id), ids, "CN \(number)")
            let originals = try ids.map { id in
                try XCTUnwrap(atlas.structures.first { $0.id == id })
            }
            XCTAssertEqual(matches, originals, "CN \(number)")
        }
    }

    func testEmptyMapLeavesLegacyCatalogueAndTextSearchIntact() throws {
        let atlas = try fixture()
        let original = atlas.structures
        XCTAssertTrue(atlas.structures(forCranialNerve: 9, associationsByID: [:]).isEmpty)
        XCTAssertEqual(atlas.structures, original)
        XCTAssertEqual(atlas.structures.filter { $0.matches("CN IX") }.map(\.id), ["unassigned"])
        XCTAssertEqual(atlas.structures.filter { $0.matches("") }.map(\.id),
                       ["shared-R", "unassigned", "double-L", "shared-L", "single"])
    }

    private func fixture(renamed: Bool = false) throws -> AtlasManifest {
        typealias Row = (id: String, mesh: String, caption: String, side: String, tier: String)
        let rows: [Row] = [
            ("shared-R", "MeshA", "Repeated", "right", "alpha"),
            // A mesh-key join or a caption fallback would incorrectly include this record.
            ("unassigned", "shared-R", "CN IX", "left", "beta"),
            ("double-L", "MeshB", "Pair", "left", "beta"),
            ("shared-L", "MeshC", "Repeated", "left", "alpha"),
            ("single", "MeshD", "Single", "right", "gamma")
        ]
        let structures: [[String: Any]] = rows.map { row in
            [
                "id": row.id, "entityName": row.mesh, "hemisphere": row.side,
                "displayName": renamed ? "Updated \(row.mesh)" : row.caption,
                "tier": renamed ? "other_layer" : row.tier,
                "triangleCount": 12, "colorHex": "#DDDDDD", "license": "CC0-1.0"
            ]
        }
        let manifest: [String: Any] = [
            "schemaVersion": "1.0.0",
            "dataset": ["name": "Fixture", "doi": "test", "license": "CC0-1.0", "archiveSha256": "fixture"],
            "boundsMniMm": ["min": [-50, -50, -50], "max": [50, 50, 50]],
            "totalTriangles": 12 * rows.count, "structures": structures
        ]
        return try AtlasManifest.decode(from: JSONSerialization.data(withJSONObject: manifest))
    }
}
