import XCTest
@testable import BrainMap

final class AtlasSearchTests: XCTestCase {
    // Keep the legacy wire format shared with the picker tests. No centroid is required.
    private typealias Row = (id: String, entity: String, name: String, tier: String, side: String)

    private let inspection: [Row] = [
        ("outer", "Shell", "Shell", "cortex", "left"),
        ("hip-L", "LeftHippocampus", "Left Hippocampal formation", "deep_forebrain", "left")
    ]

    private let brainstem: [Row] = [
        ("red-R", "RightRed", "Red nucleus", "brainstem_nucleus", "right"),
        ("pag", "MidlineGray", "Periaqueductal gray (PAG)", "brainstem_nucleus", "midline"),
        ("shell", "BrainstemShell", "Brainstem", "brainstem_shell", "midline"),
        ("cst-L", "LeftCST", "Corticospinal tract", "brainstem_tract", "left"),
        ("plural", "MidlineGroup", "Synthetic Nuclei (group)", "brainstem_nucleus", "midline"),
        ("cst-R", "RightCST", "Corticospinal tract", "brainstem_tract", "right"),
        ("entity", "LeftNucleus", "Synthetic region", "brainstem_nucleus", "left"),
        ("red-L", "LeftRed", "Red nucleus", "brainstem_nucleus", "left"),
        ("ml-L", "LeftML", "Medial lemniscus", "brainstem_tract", "left"),
        ("nucleus", "RightGroup", "Subnucleus (subnuclei)", "brainstem_nucleus", "right")
    ]

    private func decode(_ rows: [Row]) throws -> AtlasManifest {
        let structures: [[String: Any]] = rows.map { row in
            [
                "id": row.id, "entityName": row.entity, "displayName": row.name,
                "tier": row.tier, "hemisphere": row.side, "triangleCount": 12,
                "colorHex": row.id == "outer" ? "#DDDDDD" : "#6EBC93", "license": "CC0-1.0"
            ]
        }
        let fixture: [String: Any] = [
            "schemaVersion": "1.0.0",
            "dataset": ["name": "Fixture", "doi": "test", "license": "CC0-1.0", "archiveSha256": "fixture"],
            "boundsMniMm": ["min": [-50, -50, -50], "max": [50, 50, 50]],
            "totalTriangles": 12 * rows.count, "structures": structures
        ]
        return try AtlasManifest.decode(from: JSONSerialization.data(withJSONObject: fixture))
    }

    func testTermsMatchAcrossFieldsInManifestOrder() throws {
        let atlas = try decode(inspection + [
            ("hip-R", "RightHippocampus", "Right Hippocampal formation", "deep_forebrain", "right"),
            ("snc-R", "RightROI352", "Substantia nigra, pars compacta (SNc)", "brainstem_nucleus", "right"),
            ("caud-L", "LeftCaudate", "Caudate nucleus", "deep_forebrain", "left")
        ])
        func ids(_ query: String) -> [String] {
            atlas.structures.filter { $0.matches(query) }.map(\.id)
        }

        XCTAssertEqual(ids(" hippocampus LEFT "), ["hip-L"])
        XCTAssertEqual(ids("lEfT\tHIPPOCAMPUS"), ["hip-L"])
        XCTAssertEqual(ids("right hippocampus"), ["hip-R"])
        XCTAssertEqual(ids(" FOREbrain   formation "), ["hip-L", "hip-R"])
        XCTAssertEqual(ids("RIGHT snc"), ["snc-R"])
        XCTAssertEqual(ids("brainstem structures roi352"), ["snc-R"])
        XCTAssertEqual(ids("basal ganglia"), ["caud-L"])
        XCTAssertEqual(ids(""), atlas.structures.map(\.id))
        XCTAssertEqual(ids("  \n\t"), atlas.structures.map(\.id))
        XCTAssertTrue(ids("left snc").isEmpty)
        XCTAssertTrue(ids("unknown").isEmpty)
    }

    func testNucleiMatchOnlyWholeWordsInDisplayNames() throws {
        let atlas = try decode(brainstem + [
            ("caud-L", "LeftCaudate", "Caudate nucleus", "deep_forebrain", "left")
        ])
        func ids(_ query: String) -> [String] {
            atlas.structures.filter { $0.matches(query) }.map(\.id)
        }

        let named = ["red-R", "plural", "red-L"]
        XCTAssertEqual(ids("brainstem nuclei"), named)
        XCTAssertEqual(ids("brainstem nucleus"), named)
        XCTAssertEqual(ids("NuClEi, LEFT brainstem"), ["red-L"])
        XCTAssertEqual(ids("nuclei"), named + ["caud-L"])
        XCTAssertEqual(ids("brainstem structures"), ["red-R", "pag", "plural", "entity", "red-L", "nucleus"])
        XCTAssertEqual(ids("PAG"), ["pag"])
    }

    func testPluralTractsRetainTierAndSideMatching() throws {
        let atlas = try decode(brainstem)
        func ids(_ query: String) -> [String] {
            atlas.structures.filter { $0.matches(query) }.map(\.id)
        }

        let left = ["cst-L", "ml-L"]
        XCTAssertEqual(ids("left brainstem tract"), left)
        XCTAssertEqual(ids("LEFT brainstem tracts"), left)
        XCTAssertEqual(ids("TrAcTs, Brainstem left"), left)
        XCTAssertEqual(ids("brainstem tracts"), ["cst-L", "cst-R", "ml-L"])
    }

    @MainActor
    func testPluralSearchSelectionForwardsOriginalRecordOnce() throws {
        let atlas = try decode(brainstem)
        let result = try XCTUnwrap(atlas.structures.first { $0.matches("left brainstem nuclei") })
        var chosen: [AtlasStructureRecord] = []
        let browser = AtlasBrowser(manifest: atlas, selected: nil) { chosen.append($0) }

        XCTAssertTrue(chosen.isEmpty)
        browser.select(result)
        XCTAssertEqual(chosen, [result])
        XCTAssertEqual(chosen.first?.id, "red-L")
        XCTAssertEqual(chosen.first?.entityName, "LeftRed")
    }

    func testCranialNerveNumeralsAreWholeTerms() throws {
        let atlas = try decode([
            ("7", "LeftROI666", "Facial nucleus (CN VII)", "brainstem_nucleus", "left"),
            ("8", "LeftROI689", "Ventral cochlear nucleus (CN VIII)", "brainstem_nucleus", "left"),
            ("nts", "LeftROI717", "Solitary nucleus (NTS, CN VII, IX, X)", "brainstem_nucleus", "left")
        ])
        func ids(_ query: String) -> [String] {
            atlas.structures.filter { $0.matches(query) }.map(\.id)
        }

        XCTAssertEqual(ids("cn vii"), ["7", "nts"])
        XCTAssertEqual(ids("CN VIII"), ["8"])
        XCTAssertEqual(ids("cn viii cochlear"), ["8"])
        XCTAssertEqual(ids("CN VII, IX, X"), ["nts"])
        XCTAssertEqual(ids("x CN"), ["nts"])
        XCTAssertTrue(ids("cn iii").isEmpty)
        XCTAssertTrue(ids("cn v").isEmpty)
    }

    func testLegacySurfaceSearchContainsOnlyAvailableParts() throws {
        let atlas = try decode([
            ("L", "LeftHemisphere", "Left Cerebral Hemisphere", "cortex", "left"),
            ("R", "RightHemisphere", "Right Cerebral Hemisphere", "cortex", "right"),
            ("C", "Cerebellum", "Cerebellum", "cerebellum", "midline"),
            ("B", "BrainstemShell", "Brainstem", "brainstem_shell", "midline")
        ])
        XCTAssertEqual(atlas.structures.filter { $0.matches("") }.map(\.id), ["L", "R", "C", "B"])
        XCTAssertEqual(atlas.structures.filter { $0.matches("midline shell") }.map(\.id), ["B"])
        XCTAssertFalse(atlas.structures.contains { $0.matches("hippocampus") })
    }

    @MainActor
    func testRowSelectionForwardsOriginalRecordOnce() throws {
        let atlas = try decode(inspection)
        let result = try XCTUnwrap(atlas.structures.first { $0.matches("hippocampus LEFT") })
        var chosen: [AtlasStructureRecord] = []
        let browser = AtlasBrowser(manifest: atlas, selected: nil) { chosen.append($0) }

        XCTAssertTrue(chosen.isEmpty)
        XCTAssertFalse(browser.isSelected(result))
        browser.select(result)
        XCTAssertEqual(chosen.map(\.id), ["hip-L"])
        XCTAssertEqual(chosen, [result])
        XCTAssertEqual(chosen.first?.entityName, "LeftHippocampus")
    }

    @MainActor
    func testCheckmarkUsesStableIdentityEvenWithDuplicateDisplayNames() throws {
        let atlas = try decode([
            ("a", "First", "Region", "other_layer", "left"),
            ("b", "Second", "Region", "other_layer", "right")
        ])
        let first = atlas.structures[0]
        let second = atlas.structures[1]
        let refreshed = try decode([("b", "Second", "Updated name", "other_layer", "right")])
        var chosen: [AtlasStructureRecord] = []
        let browser = AtlasBrowser(manifest: atlas, selected: refreshed.structures[0]) { chosen.append($0) }

        XCTAssertFalse(browser.isSelected(first))
        XCTAssertTrue(browser.isSelected(second))
        XCTAssertEqual(second.layerName, "Other Layer")
        XCTAssertEqual(second.side, "Right")
        browser.select(second)
        XCTAssertEqual(chosen, [second])
    }
}
