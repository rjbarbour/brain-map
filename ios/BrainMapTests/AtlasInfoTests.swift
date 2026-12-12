import Foundation
import RealityKit
import XCTest
@testable import BrainMap

final class AtlasInfoTests: XCTestCase {
    func testNextBrainAttributionAndLimitsWithoutCentroids() throws {
        let manifest = try makeManifest(doi: "10.5522/04/24243835")
        let content = AtlasInfoContent(manifest: manifest)

        let dataset = try XCTUnwrap(content.dataset)
        XCTAssertEqual(dataset.name, "NextBrain CC0 Surface")
        XCTAssertEqual(dataset.doi, "10.5522/04/24243835")
        XCTAssertEqual(dataset.license, "CC0-1.0")
        XCTAssertTrue(content.description.lowercased().contains("mirrored"))
        XCTAssertTrue(content.description.lowercased().contains("simplified"))
        assertVersionAndWarning(content)
    }

    func testExpandedNextBrainDisclosesMirroringAndSimplification() throws {
        let manifest = try makeManifest(doi: "10.5522/04/24243835", name: "NextBrain")
        let content = AtlasInfoContent(manifest: manifest)

        XCTAssertEqual(content.dataset?.name, "NextBrain")
        XCTAssertTrue(content.description.lowercased().contains("mirrored"))
        XCTAssertTrue(content.description.lowercased().contains("simplified"))
        assertVersionAndWarning(content)
    }

    func testDOIFollowsTheLoadedManifest() throws {
        let doi = "10.1234/stub.42"
        let content = AtlasInfoContent(manifest: try makeManifest(doi: doi))

        XCTAssertEqual(content.dataset?.doi, doi)
    }

    func testOtherDatasetDoesNotInheritNextBrainMirroringClaim() throws {
        let manifest = try makeManifest(doi: "10.1234/other", name: "Other surface")
        let content = AtlasInfoContent(manifest: manifest)

        XCTAssertEqual(content.dataset?.name, "Other surface")
        XCTAssertFalse(content.description.lowercased().contains("mirror"))
    }

    func testProceduralPreviewOmitsAtlasAttribution() {
        let content = AtlasInfoContent(manifest: nil)

        XCTAssertNil(content.dataset)
        let description = content.description.lowercased()
        XCTAssertTrue(description.contains("illustrative"))
        XCTAssertTrue(description.contains("procedural"))
        XCTAssertFalse(description.contains("nextbrain"))
        XCTAssertFalse(description.contains("10.5522/04/24243835"))
        XCTAssertFalse(description.contains("cc0"))
        assertVersionAndWarning(content)
    }

    @MainActor
    func testHeaderAvailabilityFromLoadingToAtlas() async throws {
        var inspection = InspectionState()
        var scene: AtlasScene? = nil
        let loading = ContentView.headerAvailability(for: scene)
        XCTAssertFalse(loading.about)
        XCTAssertFalse(loading.search)

        let manifest = try makeManifest(doi: "10.1234/stub.42")
        scene = inspection.load(.loaded(root: Entity(), manifest: manifest))
        let content = AtlasInfoContent(manifest: scene?.manifest)
        XCTAssertEqual(content.dataset?.doi, "10.1234/stub.42")
        XCTAssertEqual(content.dataset?.license, "CC0-1.0")
        XCTAssertTrue(content.description.lowercased().contains("mirrored"))
        XCTAssertFalse(content.description.lowercased().contains("illustrative"))
        let resolved = ContentView.headerAvailability(for: scene)
        XCTAssertTrue(resolved.about)
        XCTAssertTrue(resolved.search)
    }

    @MainActor
    func testHeaderAvailabilityFromLoadingToPreview() async throws {
        var inspection = InspectionState()
        var scene: AtlasScene? = nil
        let loading = ContentView.headerAvailability(for: scene)
        XCTAssertFalse(loading.about)
        XCTAssertFalse(loading.search)

        scene = inspection.load(.fallbackProcedural(root: Entity(), reason: "Test"))
        let preview = try XCTUnwrap(scene)
        XCTAssertNil(preview.manifest)
        let content = AtlasInfoContent(manifest: preview.manifest)
        XCTAssertNil(content.dataset)
        XCTAssertTrue(content.description.lowercased().contains("illustrative"))
        let resolved = ContentView.headerAvailability(for: preview)
        XCTAssertTrue(resolved.about)
        XCTAssertFalse(resolved.search)
    }

    private func assertVersionAndWarning(_ content: AtlasInfoContent, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(content.versionLabel, BrainMapScene.versionLabel, file: file, line: line)
        let warning = content.warning.lowercased()
        XCTAssertTrue(warning.contains("do not use"), file: file, line: line)
        XCTAssertTrue(warning.contains("diagnosis"), file: file, line: line)
        XCTAssertTrue(warning.contains("treatment"), file: file, line: line)
        XCTAssertTrue(warning.contains("surgical planning"), file: file, line: line)
    }

    private func makeManifest(doi: String, name: String = "NextBrain CC0 Surface") throws -> AtlasManifest {
        let json = """
        {
          "schemaVersion": "1.0.0",
          "dataset": {
            "name": "\(name)",
            "doi": "\(doi)",
            "license": "CC0-1.0",
            "archiveSha256": "stub"
          },
          "boundsMniMm": {"min": [0, 0, 0], "max": [1, 1, 1]},
          "totalTriangles": 1,
          "structures": [{
            "id": "surface", "entityName": "Surface", "displayName": "Surface",
            "tier": "core", "hemisphere": "left", "triangleCount": 1,
            "colorHex": "#FFFFFF", "license": "CC0-1.0"
          }]
        }
        """
        return try AtlasManifest.decode(from: Data(json.utf8))
    }
}
