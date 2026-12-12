import Foundation
import XCTest
@testable import BrainMap

final class AtlasResourcePairTests: XCTestCase {
    private let files = FileManager.default

    private func temporaryRoot() throws -> URL {
        let root = files.temporaryDirectory.appendingPathComponent("\(UUID()).bundle", isDirectory: true)
        try files.createDirectory(at: root, withIntermediateDirectories: false)
        addTeardownBlock { try FileManager.default.removeItem(at: root) }
        return root
    }

    private func writeDummy(_ url: URL) throws {
        try files.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("invalid content".utf8).write(to: url)
    }

    private func temporaryBundle(containing paths: [String]) throws -> Bundle {
        let root = try temporaryRoot()
        let info = ["CFBundleIdentifier": "test.atlas.\(UUID())", "CFBundlePackageType": "BNDL"]
        try PropertyListEncoder().encode(info).write(to: root.appendingPathComponent("Info.plist"))
        for path in paths {
            try writeDummy(root.appending(path: path))
        }
        return try XCTUnwrap(Bundle(url: root))
    }

    func testAllSixteenPresenceCombinations() throws {
        for mask in 0..<16 {
            let root = try temporaryRoot()
            let staged = root.appendingPathComponent("StagedAtlas", isDirectory: true)
            let candidates = [
                root.appendingPathComponent("BrainSurface.usdz"), root.appendingPathComponent("manifest.json"),
                staged.appendingPathComponent("BrainSurface.usdz"), staged.appendingPathComponent("manifest.json")
            ]
            for (index, url) in candidates.enumerated() where mask & (1 << index) != 0 {
                try writeDummy(url)
            }

            let pair = AtlasLoader.resolveResourcePair(in: root)
            let context = "Presence mask \(String(mask, radix: 2))"
            switch mask {
            case 0b0011:
                XCTAssertEqual(pair?.usdz, candidates[0], context)
                XCTAssertEqual(pair?.manifest, candidates[1], context)
            case 0b1100:
                XCTAssertEqual(pair?.usdz, candidates[2], context)
                XCTAssertEqual(pair?.manifest, candidates[3], context)
            default:
                XCTAssertNil(pair, context)
            }
        }
    }

    func testRejectsDirectoryAndLinkedFileInPlaceOfRegularFile() throws {
        let root = try temporaryRoot()
        let manifest = root.appendingPathComponent("manifest.json")
        try writeDummy(root.appendingPathComponent("BrainSurface.usdz"))
        try files.createDirectory(at: manifest, withIntermediateDirectories: false)
        XCTAssertNil(AtlasLoader.resolveResourcePair(in: root))

        try files.removeItem(at: manifest)
        let target = root.appendingPathComponent("target")
        try writeDummy(target)
        try files.createSymbolicLink(at: manifest, withDestinationURL: target)
        XCTAssertNil(AtlasLoader.resolveResourcePair(in: root))
    }

    func testInvalidShadowsInvalidateCompletePair() throws {
        let root = try temporaryRoot()
        try writeDummy(root.appending(path: "StagedAtlas/BrainSurface.usdz"))
        try writeDummy(root.appending(path: "StagedAtlas/manifest.json"))
        let shadow = root.appendingPathComponent("BrainSurface.usdz")
        try files.createDirectory(at: shadow, withIntermediateDirectories: false)
        XCTAssertNil(AtlasLoader.resolveResourcePair(in: root))

        try files.removeItem(at: shadow)
        try files.createSymbolicLink(at: shadow, withDestinationURL: root.appendingPathComponent("missing"))
        XCTAssertNil(AtlasLoader.resolveResourcePair(in: root))
    }

    func testDoesNotSearchOtherDirectoriesOrFollowDirectoryLinks() throws {
        let root = try temporaryRoot()
        let other = root.appendingPathComponent("Other", isDirectory: true)
        try writeDummy(other.appendingPathComponent("BrainSurface.usdz"))
        try writeDummy(other.appendingPathComponent("manifest.json"))
        XCTAssertNil(AtlasLoader.resolveResourcePair(in: root))

        let staged = root.appendingPathComponent("StagedAtlas", isDirectory: true)
        try files.createSymbolicLink(at: staged, withDestinationURL: other)
        XCTAssertNil(AtlasLoader.resolveResourcePair(in: root))
        XCTAssertNil(AtlasLoader.resolveResourcePair(in: staged))
    }

    func testIndividualLookupsStillReportPartialBundles() throws {
        let meshOnly = try temporaryBundle(containing: ["BrainSurface.usdz"])
        XCTAssertNotNil(AtlasLoader.locateResource(named: "BrainSurface", withExtension: "usdz", in: meshOnly))
        XCTAssertNil(AtlasLoader.locateResource(named: "manifest", withExtension: "json", in: meshOnly))

        let manifestOnly = try temporaryBundle(containing: ["StagedAtlas/manifest.json"])
        XCTAssertNil(AtlasLoader.locateResource(named: "BrainSurface", withExtension: "usdz", in: manifestOnly))
        XCTAssertNotNil(AtlasLoader.locateResource(named: "manifest", withExtension: "json", in: manifestOnly))
    }

    @MainActor
    func testSplitBundleFallsBackBeforeManifestDecoding() async throws {
        let bundle = try temporaryBundle(containing: ["BrainSurface.usdz", "StagedAtlas/manifest.json"])
        // The previous independent lookups would pass this split pair to the decoder.
        XCTAssertNotNil(AtlasLoader.locateResource(named: "BrainSurface", withExtension: "usdz", in: bundle))
        XCTAssertNotNil(AtlasLoader.locateResource(named: "manifest", withExtension: "json", in: bundle))
        let result = await AtlasLoader.load(from: bundle)
        guard case let .fallbackProcedural(_, reason) = result else {
            return XCTFail("Expected split resources to use Procedural Preview")
        }
        XCTAssertEqual(result.sourceBadge, "Procedural Preview")
        // Decoding the dummy manifest would produce an "Atlas load failed" reason instead.
        XCTAssertEqual(reason, "Staged atlas not bundled")
    }

    @MainActor
    func testColocatedDummyPairsReachManifestDecoding() async throws {
        for prefix in ["", "StagedAtlas/"] {
            let bundle = try temporaryBundle(containing: [prefix + "BrainSurface.usdz", prefix + "manifest.json"])
            let result = await AtlasLoader.load(from: bundle)
            guard case let .fallbackProcedural(_, reason) = result else {
                return XCTFail("Expected an invalid manifest to fail decoding")
            }
            XCTAssertTrue(reason.hasPrefix("Atlas load failed:"), reason)
        }
    }
}
