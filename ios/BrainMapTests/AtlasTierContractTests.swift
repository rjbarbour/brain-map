import Foundation
import XCTest
@testable import BrainMap

final class AtlasTierContractTests: XCTestCase {
    private let innerTiers = [
        "deep_forebrain", "ventricles", "brainstem_nucleus", "brainstem_tract", "cn_root"
    ]

    // Keep the wire fixtures independent of the model's tier lists and encoder.
    private func catalogue(innerTier: String? = nil, rightSide: String = "right") throws -> AtlasManifest {
        func record(_ name: String, _ tier: String, _ side: String) -> [String: Any] {
            var fields: [String: Any] = [
                "id": name, "entityName": name, "displayName": name, "tier": tier,
                "hemisphere": side, "triangleCount": 12, "colorHex": "#DDDDDD", "license": "CC0-1.0"
            ]
            if innerTier != nil { fields["centroidMniMm"] = [0, 0, 0] }
            return fields
        }

        var structures = [
            record("LeftShell", "cortex", "left"),
            record("RightShell", "cortex", rightSide),
            record("Cerebellum", "cerebellum", "midline"),
            record("Stem", "brainstem_shell", "midline")
        ]
        if let innerTier {
            var inner = record("Inner", innerTier, "left")
            inner["sourceLabelIds"] = [101]
            structures.append(inner)
        }
        let json: [String: Any] = [
            "schemaVersion": "1.0.0",
            "dataset": ["name": "Fixture", "doi": "test", "license": "CC0-1.0", "archiveSha256": "fixture"],
            "boundsMniMm": ["min": [-50, -50, -50], "max": [50, 50, 50]],
            "totalTriangles": structures.count * 12,
            "structures": structures
        ]
        return try AtlasManifest.decode(from: JSONSerialization.data(withJSONObject: json))
    }

    func testLegacyShellsStageWithoutCentroids() throws {
        let manifest = try catalogue()
        XCTAssertFalse(manifest.hasInterior)
        XCTAssertTrue(manifest.structures.allSatisfy { $0.centroidMniMm == nil })
        XCTAssertNoThrow(try manifest.validateForStaging())
    }

    func testEachInnerTierStagesIndependently() throws {
        for tier in innerTiers {
            let manifest = try catalogue(innerTier: tier)
            XCTAssertTrue(manifest.hasInterior, tier)
            XCTAssertNoThrow(try manifest.validateForStaging(), tier)
        }
    }

    func testTypoAndExtraCortexDecodeButFailStaging() throws {
        for tier in ["brainstem_tracts", "cortex"] {
            let manifest = try catalogue(innerTier: tier)
            XCTAssertEqual(manifest.structures.last?.tier, tier)
            XCTAssertThrowsError(try manifest.validateForStaging(), tier)
        }
    }

    func testDuplicateCortexSideFailsStaging() throws {
        let manifest = try catalogue(rightSide: "left")
        XCTAssertThrowsError(try manifest.validateForStaging())
    }

    func testToggleAffectsOnlyTheOrderedExteriorTiers() {
        let exterior = ["cortex", "cerebellum", "brainstem_shell"]
        XCTAssertEqual(AtlasLayers.outerTiers, exterior)
        var layers = AtlasLayers()
        for tier in innerTiers { layers.setOpacity(0.5, for: tier) }
        for hidden in [true, false] {
            layers.toggleExterior()
            XCTAssertEqual(layers.exteriorHidden, hidden)
            for tier in exterior { XCTAssertEqual(layers.opacity[tier], hidden ? 0 : 1, tier) }
            for tier in innerTiers { XCTAssertEqual(layers.opacity[tier], 0.5, tier) }
        }
    }
}
