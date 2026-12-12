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

        do {
            let manifestData = try Data(contentsOf: manifestURL)
            let manifest = try AtlasManifest.decode(from: manifestData)
            let atlasContent = try await Entity(contentsOf: usdzURL)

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
}
