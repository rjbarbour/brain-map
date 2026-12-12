import Foundation
import XCTest
@testable import BrainMap

final class AtlasHierarchyIntegrationTests: XCTestCase {
    // Fictional source lists and associations from #81. Only singleton 901 and 902 match.
    private let catalogue = """
    {
      "schemaVersion":"1.1.0",
      "dataset":{"name":"Synthetic catalogue","doi":"fixture","license":"CC0-1.0","archiveSha256":"fixture"},
      "boundsMniMm":{"min":[-10,-10,-10],"max":[10,10,10]},
      "totalTriangles":72,
      "structures":[
        {
          "id":"shared-R","entityName":"RightMesh","displayName":"Shared",
          "tier":"brainstem_nucleus","hemisphere":"right","triangleCount":12,
          "colorHex":"#AAAAAA","centroidMniMm":[4,0,0],"license":"CC0-1.0",
          "sourceLabelIds":[901],"anatomy":{"cranialNerves":[7,9,10]}
        },
        {
          "id":"shell","entityName":"ShellMesh","displayName":"CN IX",
          "tier":"brainstem_shell","hemisphere":"midline","triangleCount":12,
          "colorHex":"#BBBBBB","centroidMniMm":[0,0,0],"license":"CC0-1.0"
        },
        {
          "id":"pair-L","entityName":"PairMesh","displayName":"Pair",
          "tier":"brainstem_tract","hemisphere":"left","triangleCount":12,
          "colorHex":"#CCCCCC","centroidMniMm":[-2,0,0],"license":"CC0-1.0",
          "sourceLabelIds":[902],"anatomy":{"cranialNerves":[9,10]}
        },
        {
          "id":"shared-L","entityName":"LeftMesh","displayName":"Shared",
          "tier":"brainstem_nucleus","hemisphere":"left","triangleCount":12,
          "colorHex":"#AAAAAA","centroidMniMm":[-4,0,0],"license":"CC0-1.0",
          "sourceLabelIds":[901],"anatomy":{"cranialNerves":[7,9,10]}
        },
        {
          "id":"group","entityName":"GroupMesh","displayName":"Group",
          "tier":"brainstem_tract","hemisphere":"midline","triangleCount":12,
          "colorHex":"#DDDDDD","centroidMniMm":[0,1,0],"license":"CC0-1.0",
          "sourceLabelIds":[901,902]
        },
        {
          "id":"unknown","entityName":"UnknownMesh","displayName":"Unknown",
          "tier":"brainstem_nucleus","hemisphere":"midline","triangleCount":12,
          "colorHex":"#EEEEEE","centroidMniMm":[0,2,0],"license":"CC0-1.0",
          "sourceLabelIds":[903]
        }
      ]
    }
    """

    private let orderedIDs = ["shared-R", "shell", "pair-L", "shared-L", "group", "unknown"]

    private func decode(_ data: Data) throws -> (AtlasManifest, [String: [Int]]) {
        let manifest = try AtlasManifest.decode(from: data)
        // The base model does not retain the optional anatomy extension.
        let hierarchy = try AtlasHierarchy.decode(from: JSONEncoder().encode(manifest))
        return (manifest, hierarchy.anatomyByStructureID.compactMapValues(\.cranialNerves))
    }

    func testOriginalBytesReturnExplicitMatchesInCatalogueOrder() throws {
        let (manifest, associations) = try decode(Data(catalogue.utf8))
        XCTAssertEqual(manifest.schemaVersion, "1.1.0")
        XCTAssertEqual(manifest.structures.map(\.id), orderedIDs)
        XCTAssertEqual(associations, ["shared-R": [7, 9, 10], "pair-L": [9, 10], "shared-L": [7, 9, 10]])

        let right = try XCTUnwrap(manifest.structures.first { $0.id == "shared-R" })
        let pair = try XCTUnwrap(manifest.structures.first { $0.id == "pair-L" })
        let left = try XCTUnwrap(manifest.structures.first { $0.id == "shared-L" })
        XCTAssertEqual(manifest.structures(forCranialNerve: 7, associationsByID: associations), [right, left])
        XCTAssertEqual(manifest.structures(forCranialNerve: 8, associationsByID: associations), [])
        for nerve in [9, 10] {
            XCTAssertEqual(manifest.structures(forCranialNerve: nerve, associationsByID: associations),
                           [right, pair, left], "CN \(nerve)")
        }
    }

    func testLegacyCatalogueKeepsAllRecordsWithoutExplicitMatches() throws {
        let legacy = catalogue
            .replacingOccurrences(of: "1.1.0", with: "1.0.0")
            .replacingOccurrences(of: #","anatomy":{"cranialNerves":[7,9,10]}"#, with: "")
            .replacingOccurrences(of: #","anatomy":{"cranialNerves":[9,10]}"#, with: "")
        let (manifest, associations) = try decode(Data(legacy.utf8))
        XCTAssertEqual(manifest.schemaVersion, "1.0.0")
        XCTAssertEqual(manifest.structures.map(\.id), orderedIDs)
        XCTAssertEqual(manifest.structures, try AtlasManifest.decode(from: Data(catalogue.utf8)).structures)
        XCTAssertTrue(associations.isEmpty)
        for nerve in [7, 8, 9, 10] {
            XCTAssertEqual(manifest.structures(forCranialNerve: nerve, associationsByID: associations),
                           [], "CN \(nerve)")
        }
    }

    func testDecimalNervePassesBaseDecodingButFailsHierarchyValidation() throws {
        var invalid = catalogue
        let range = try XCTUnwrap(invalid.range(of: "[7,9,10]"))
        invalid.replaceSubrange(range, with: "[7.0,9,10]")
        let data = Data(invalid.utf8)
        let manifest = try AtlasManifest.decode(from: data)
        XCTAssertEqual(manifest.structures.map(\.id), orderedIDs)
        XCTAssertThrowsError(try AtlasHierarchy.decode(from: data)) { error in
            XCTAssertEqual(error as? AtlasHierarchy.ValidationError,
                           AtlasHierarchy.ValidationError(field: "structures[0].anatomy.cranialNerves[0]"))
        }
    }

    func testDuplicateEntityNameFailsBaseValidation() {
        let invalid = catalogue.replacingOccurrences(of: "LeftMesh", with: "RightMesh")
        XCTAssertThrowsError(try AtlasManifest.decode(from: Data(invalid.utf8))) { error in
            XCTAssertEqual(error as? AtlasManifestError, .invalidStructure("shared-L"))
        }
    }
}
