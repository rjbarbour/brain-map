import Foundation
import XCTest
@testable import BrainMap

final class AtlasHierarchyTests: XCTestCase {
    private func decode(_ json: String) throws -> AtlasHierarchy {
        try AtlasHierarchy.decode(from: Data(json.utf8))
    }

    func testLegacyManifestHasNoInferredHierarchy() throws {
        let hierarchy = try decode("""
        {
          "schemaVersion":"1.0.0",
          "dataset":{"name":"Fixture","doi":"test","license":"CC0-1.0","archiveSha256":"fixture"},
          "boundsMniMm":{"min":[-50,-50,-50],"max":[50,50,50]},
          "totalTriangles":12,
          "structures":[
            {"id":"hip-L","entityName":"LeftHippocampus","displayName":"Left Hippocampal formation",
             "tier":"deep_forebrain","hemisphere":"left","triangleCount":12,"colorHex":"#6EBC93","license":"CC0-1.0"}
          ]
        }
        """)
        XCTAssertTrue(hierarchy.groupsByID.isEmpty)
        XCTAssertTrue(hierarchy.anatomyByStructureID.isEmpty)
    }

    // Focus the remaining fixtures on the extension. The caller validates the base fields.
    func testBilateralAndMidlineLinksSurviveDisplayNameChanges() throws {
        let json = """
        {
          "schemaVersion":"1.1.0",
          "anatomicalGroups":[
            {"id":"pair","displayName":"Pair","parentId":"all"},
            {"id":"all","displayName":"Everything"}
          ],
          "structures":[
            {"id":"hip-L","entityName":"LeftHippocampus","displayName":"Left sample","hemisphere":"left",
             "anatomy":{"parentId":"pair"}},
            {"id":"hip-R","entityName":"RightHippocampus","hemisphere":"right","anatomy":{"parentId":"pair"}},
            {"id":"fiction-A","hemisphere":"midline","anatomy":{"parentId":"all","kind":"nucleus","cranialNerves":[9,10]}},
            {"id":"fiction-B","anatomy":{"cranialNerves":[7,9,10]}}
          ]
        }
        """
        let renamed = json.replacingOccurrences(of: "Pair", with: "Renamed group")
            .replacingOccurrences(of: "Left sample", with: "Renamed structure")
        let sharedTitle = json.replacingOccurrences(of: "Pair", with: "Everything")
        for (input, title) in [(json, "Pair"), (renamed, "Renamed group"), (sharedTitle, "Everything")] {
            let hierarchy = try decode(input)
            let groups = hierarchy.groupsByID
            XCTAssertEqual(groups.count, 2)
            XCTAssertEqual(groups["pair"]?.id, "pair")
            XCTAssertEqual(groups["pair"]?.displayName, title)
            XCTAssertEqual(groups["pair"]?.parentId, "all")
            XCTAssertEqual(groups["all"]?.displayName, "Everything")
            XCTAssertNil(try XCTUnwrap(groups["all"]).parentId)
            let anatomy = hierarchy.anatomyByStructureID
            XCTAssertEqual(anatomy.count, 4)
            XCTAssertNil(anatomy["LeftHippocampus"])
            XCTAssertEqual(anatomy["hip-L"]?.parentId, "pair")
            XCTAssertEqual(anatomy["hip-R"]?.parentId, "pair")
            XCTAssertEqual(anatomy["fiction-A"]?.parentId, "all")
            XCTAssertEqual(anatomy["fiction-A"]?.kind?.rawValue, "nucleus")
            XCTAssertEqual(anatomy["fiction-A"]?.cranialNerves, [9, 10])
            XCTAssertEqual(anatomy["fiction-B"]?.cranialNerves, [7, 9, 10])
        }
    }

    func testMidlineKindAndSharedFictionalNervesWithoutGroups() throws {
        let hierarchy = try decode("""
        {"schemaVersion":"1.1.0","structures":[
          {"id":"central","hemisphere":"midline","anatomy":{"kind":"cavity"}},
          {"id":"fiction-A","anatomy":{"cranialNerves":[9,10]}},
          {"id":"fiction-B","anatomy":{"cranialNerves":[7,9,10]}}
        ]}
        """)
        XCTAssertTrue(hierarchy.groupsByID.isEmpty)
        let anatomy = hierarchy.anatomyByStructureID
        XCTAssertEqual(anatomy["central"]?.kind?.rawValue, "cavity")
        XCTAssertNil(anatomy["central"]?.parentId)
        XCTAssertNil(anatomy["central"]?.cranialNerves)
        XCTAssertEqual(anatomy["fiction-A"]?.cranialNerves, [9, 10])
        XCTAssertEqual(anatomy["fiction-B"]?.cranialNerves, [7, 9, 10])
        for id in ["fiction-A", "fiction-B"] {
            XCTAssertNil(anatomy[id]?.kind)
            XCTAssertNil(anatomy[id]?.parentId)
        }
    }

    func testAbsentAndEmptyAnatomyDoNotInferFromNamesOrTiers() throws {
        let hierarchy = try decode("""
        {"anatomicalGroups":[],"structures":[
          {"id":"absent","tier":"cn_root","displayName":"Fiction CN VII"},
          {"id":"unknown","tier":"brainstem_nucleus","displayName":"Fiction CN IX","anatomy":{}}
        ]}
        """)
        XCTAssertNil(hierarchy.anatomyByStructureID["absent"])
        let unknown = try XCTUnwrap(hierarchy.anatomyByStructureID["unknown"])
        XCTAssertNil(unknown.parentId)
        XCTAssertNil(unknown.kind)
        XCTAssertNil(unknown.cranialNerves)
    }

    func testAllowedKindsAndInclusiveNerveLimits() throws {
        for kind in ["nucleus", "tract", "root", "region", "cavity"] {
            let hierarchy = try decode("""
            {"structures":[{"id":"fiction","anatomy":{"kind":"\(kind)","cranialNerves":[1,12]}}]}
            """)
            let anatomy = try XCTUnwrap(hierarchy.anatomyByStructureID["fiction"])
            XCTAssertEqual(anatomy.kind?.rawValue, kind)
            XCTAssertEqual(anatomy.cranialNerves, [1, 12])
        }
    }

    private func assertRejected(_ json: String, at field: String, line: UInt = #line) {
        XCTAssertThrowsError(try decode(json), json, line: line) { error in
            XCTAssertEqual((error as? AtlasHierarchy.ValidationError)?.field, field, "\(json) → \(error)", line: line)
        }
    }

    func testGroupShapeAndIdentityErrors() {
        for (groups, suffix) in [
            ("null", ""), ("{}", ""), ("[null]", "[0]"), ("[1]", "[0]"),
            (#"[{"displayName":"A"}]"#, "[0].id"),
            (#"[{"id":null,"displayName":"A"}]"#, "[0].id"),
            (#"[{"id":7,"displayName":"A"}]"#, "[0].id"),
            (#"[{"id":" \t","displayName":"A"}]"#, "[0].id"),
            (#"[{"id":"a"}]"#, "[0].displayName"),
            (#"[{"id":"a","displayName":null}]"#, "[0].displayName"),
            (#"[{"id":"a","displayName":false}]"#, "[0].displayName"),
            (#"[{"id":"a","displayName":"\n"}]"#, "[0].displayName"),
            (#"[{"id":"a","displayName":"A"},{"id":"a","displayName":"B"}]"#, "[1].id"),
            (#"[{"id":"hip-L","displayName":"Collision"}]"#, "[0].id"),
            (#"[{"id":"a","displayName":"A","meshPath":"fiction"}]"#, "[0].meshPath"),
            (#"[{"id":"a","displayName":"A","unknown":true}]"#, "[0].unknown"),
            (#"[{"id":"a","displayName":"A","triangleCount":12,"entityName":"Mesh"}]"#, "[0].entityName"),
            (#"[{"id":"a","displayName":"A","parentId":null}]"#, "[0].parentId"),
            (#"[{"id":"a","displayName":"A","parentId":1}]"#, "[0].parentId"),
            (#"[{"id":"a","displayName":"A","parentId":"hip-L"}]"#, "[0].parentId"),
            (#"[{"id":"a","displayName":"A","parentId":"missing"}]"#, "[0].parentId"),
            (#"[{"id":"a","displayName":"A","parentId":"a"}]"#, "[0].parentId")
        ] {
            let json = #"{"anatomicalGroups":\#(groups),"structures":[{"id":"hip-L"}]}"#
            assertRejected(json, at: "anatomicalGroups" + suffix)
        }
    }

    func testTwoGroupCycleReportsTheSameParentFieldEveryTime() {
        let json = """
        {"structures":[{"id":"hip-L"}],"anatomicalGroups":[
          {"id":"a","displayName":"A","parentId":"b"},
          {"id":"b","displayName":"B","parentId":"a"}
        ]}
        """
        var fields = Set<String>()
        for _ in 0..<10 {
            XCTAssertThrowsError(try decode(json)) { error in
                guard let failure = error as? AtlasHierarchy.ValidationError else {
                    return XCTFail("Unexpected error \(error)")
                }
                fields.insert(failure.field)
            }
        }
        XCTAssertEqual(fields.count, 1)
        XCTAssertTrue(fields.isSubset(of: ["anatomicalGroups[0].parentId", "anatomicalGroups[1].parentId"]))
    }

    func testInvalidAnatomyRejectsWholeHierarchyEvenAfterValidStructure() {
        for (anatomy, suffix) in [
            ("null", ""), ("[]", ""), ("true", ""),
            (#"{"parentId":null}"#, ".parentId"), (#"{"parentId":1}"#, ".parentId"),
            (#"{"parentId":"missing"}"#, ".parentId"), (#"{"parentId":"first"}"#, ".parentId"),
            (#"{"parentId":"bad"}"#, ".parentId"),
            (#"{"kind":"unknown"}"#, ".kind"), (#"{"kind":"Root"}"#, ".kind"),
            (#"{"kind":null}"#, ".kind"), (#"{"kind":7}"#, ".kind"),
            (#"{"cranialNerves":null}"#, ".cranialNerves"),
            (#"{"cranialNerves":7}"#, ".cranialNerves"),
            (#"{"cranialNerves":[]}"#, ".cranialNerves")
        ] {
            let json = """
            {"structures":[{"id":"first","anatomy":{"kind":"tract"}},{"id":"bad","anatomy":\(anatomy)}]}
            """
            assertRejected(json, at: "structures[1].anatomy" + suffix)
        }
    }

    func testCranialNervesRejectNonIntegerTokensAndInvalidOrderOrRange() {
        // Keep the exact JSON spellings. Re-encoding a number can erase its decimal or exponent.
        for (values, index) in [
            ("[null]", 0), ("[true]", 0), ("[false]", 0), (#"["7"]"#, 0),
            ("[7.0]", 0), ("[7e0]", 0), ("[7.5]", 0), ("[{}]", 0), ("[[]]", 0),
            ("[0]", 0), ("[13]", 0), ("[7,7]", 1), ("[10,9]", 1), ("[7,9,10.0]", 2)
        ] {
            let json = """
            {"structures":[{"id":"fiction","anatomy":{"cranialNerves":\(values)}}]}
            """
            assertRejected(json, at: "structures[0].anatomy.cranialNerves[\(index)]")
        }
    }
}
