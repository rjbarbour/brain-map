import Foundation
import RealityKit
import simd

enum AtlasLoadResult {
    case loaded(root: Entity, manifest: AtlasManifest)
    case fallbackProcedural(root: Entity, reason: String)

    var rootEntity: Entity {
        switch self {
        case .loaded(let root, _), .fallbackProcedural(let root, _):
            return root
        }
    }

    var sourceBadge: String {
        switch self {
        case .loaded(_, let manifest):
            return "\(manifest.dataset.name) (\(manifest.dataset.license))"
        case .fallbackProcedural:
            return "Procedural Preview"
        }
    }

    var isRealAtlas: Bool {
        if case .loaded = self { return true }
        return false
    }
}

enum AtlasLoader {
    static let usdzResourceName = "BrainSurface"
    static let manifestResourceName = "manifest"
    static let stagedSubdirectory = "StagedAtlas"

    static func locateResource(named name: String, withExtension ext: String, in bundle: Bundle) -> URL? {
        if let direct = bundle.url(forResource: name, withExtension: ext) {
            return direct
        }
        return bundle.url(forResource: name, withExtension: ext, subdirectory: stagedSubdirectory)
    }

    /// Inspect each directory before its children so a link cannot redirect the lookup.
    static func resolveResourcePair(in root: URL) -> (usdz: URL, manifest: URL)? {
        guard root.isFileURL else { return nil }
        let staged = root.appendingPathComponent(stagedSubdirectory, isDirectory: true)
        var pair: (usdz: URL, manifest: URL)?
        do {
            for directory in [root, staged] {
                guard let type = try itemType(at: directory) else { continue }
                guard type == .typeDirectory else { return nil }

                let usdz = directory.appendingPathComponent("\(usdzResourceName).usdz", isDirectory: false)
                let manifest = directory.appendingPathComponent("\(manifestResourceName).json", isDirectory: false)
                let usdzType = try itemType(at: usdz)
                let manifestType = try itemType(at: manifest)
                if usdzType == nil && manifestType == nil { continue }
                guard pair == nil, usdzType == .typeRegular, manifestType == .typeRegular else { return nil }
                pair = (usdz, manifest)
            }
            return pair
        } catch {
            return nil
        }
    }

    /// Read the entry itself, including dangling links. Only absence counts as an empty slot.
    private static func itemType(at url: URL) throws -> FileAttributeType? {
        do {
            let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
            return attributes[.type] as? FileAttributeType ?? .typeUnknown
        } catch CocoaError.fileReadNoSuchFile, CocoaError.fileNoSuchFile {
            return nil
        }
    }

    @MainActor
    static func load(from bundle: Bundle = .main) async -> AtlasLoadResult {
        guard let usdzURL = locateResource(named: usdzResourceName, withExtension: "usdz", in: bundle),
              let manifestURL = locateResource(named: manifestResourceName, withExtension: "json", in: bundle)
        else {
            return .fallbackProcedural(
                root: BrainMapScene.makeBrainEntity(),
                reason: "Staged atlas not bundled"
            )
        }

        return await load(manifestData: { try Data(contentsOf: manifestURL) }) {
            try await Entity(contentsOf: usdzURL)
        }
    }

    @MainActor
    static func load(
        manifestData: () throws -> Data,
        content: @MainActor () async throws -> Entity
    ) async -> AtlasLoadResult {
        do {
            let manifest = try AtlasManifest.decode(from: manifestData())
            try manifest.validateForStaging()
            let atlasContent = try await content()
            guard let index = meshIndex(in: atlasContent),
                  Set(index.keys) == Set(manifest.structures.map(\.entityName)) else {
                throw AtlasManifestError.invalidStructure("USDZ mesh names")
            }

            let root = Entity()
            root.name = "BrainRoot"
            // Offset model so its geometric center sits at BrainRoot's origin for smooth orbiting
            // while preserving exact MNI152 model-local coordinates on the child meshes.
            atlasContent.position = -manifest.boundsMniMm.visualCenterRealityKitMeters
            root.addChild(atlasContent)
            return .loaded(root: root, manifest: manifest)
        } catch {
            return .fallbackProcedural(
                root: BrainMapScene.makeBrainEntity(),
                reason: "Atlas load failed: \(error.localizedDescription)"
            )
        }
    }

    /// Index model-bearing nodes only. A named container is not a renderable
    /// structure and a duplicate mesh name cannot be mapped unambiguously.
    @MainActor
    static func meshIndex(in root: Entity) -> [String: Entity]? {
        var pending = [root]
        var nodes = [String: Entity]()
        while let node = pending.popLast() {
            pending.append(contentsOf: node.children)
            guard node.components[ModelComponent.self] != nil else { continue }
            guard nodes.updateValue(node, forKey: node.name) == nil else { return nil }
        }
        return nodes
    }
}
