import Foundation
import simd

enum AtlasManifestError: Error, Equatable {
    case unsupportedSchema(String)
    case unsupportedLicense(String)
    case emptyStructures
    case invalidBounds
    case invalidStructure(String)
}

struct AtlasDatasetInfo: Codable, Equatable, Sendable {
    let name: String
    let doi: String
    let license: String
    let archiveSha256: String
}

struct AtlasBoundsMniMm: Codable, Equatable, Sendable {
    let min: [Float]
    let max: [Float]

    var isValid: Bool {
        min.count == 3 && max.count == 3
            && min.indices.allSatisfy { min[$0].isFinite && max[$0].isFinite && min[$0] < max[$0] }
    }

    func contains(_ point: [Float]) -> Bool {
        isValid && point.count == 3 && point.indices.allSatisfy {
            point[$0].isFinite && (min[$0]...max[$0]).contains(point[$0])
        }
    }

    var centerMniMm: SIMD3<Float> {
        guard isValid else { return .zero }
        return SIMD3<Float>(
            (min[0] + max[0]) * 0.5,
            (min[1] + max[1]) * 0.5,
            (min[2] + max[2]) * 0.5
        )
    }

    var visualCenterRealityKitMeters: SIMD3<Float> {
        AtlasManifest.mniMmToRealityKitMeters(centerMniMm)
    }
}

struct AtlasStructureRecord: Codable, Equatable, Identifiable, Sendable {
    let id: String
    let entityName: String
    let displayName: String
    let tier: String
    let hemisphere: String
    let triangleCount: Int
    let colorHex: String
    let centroidMniMm: [Float]?
    let license: String
    var sourceLabelIds: [Int]? = nil
}

struct AtlasManifest: Codable, Equatable, Sendable {
    static let requiredLicense = "CC0-1.0"
    static let outerTiers = ["cortex", "cerebellum", "brainstem_shell"]
    private static let innerTiers: Set<String> = [
        "deep_forebrain", "ventricles", "brainstem_nucleus", "brainstem_tract", "cn_root"
    ]

    let schemaVersion: String
    let dataset: AtlasDatasetInfo
    let boundsMniMm: AtlasBoundsMniMm
    let totalTriangles: Int
    let structures: [AtlasStructureRecord]

    var hasInterior: Bool {
        structures.contains { Self.innerTiers.contains($0.tier) }
    }

    /// Orientation-preserving (det = +1) transform from MNI152 RAS+ (mm)
    /// to RealityKit right-handed Y-up (meters):
    /// RK.x = -MNI.x * 0.001 (Right -> -X, viewer left when facing anterior)
    /// RK.y = +MNI.z * 0.001 (Superior -> +Y)
    /// RK.z = +MNI.y * 0.001 (Anterior -> +Z, facing camera)
    static func mniMmToRealityKitMeters(_ mni: SIMD3<Float>) -> SIMD3<Float> {
        SIMD3<Float>(-mni.x * 0.001, mni.z * 0.001, mni.y * 0.001)
    }

    static func decode(from data: Data) throws -> AtlasManifest {
        let manifest = try JSONDecoder().decode(AtlasManifest.self, from: data)
        guard manifest.schemaVersion.wholeMatch(of: #/1\.[0-9]+\.[0-9]+/#) != nil else {
            throw AtlasManifestError.unsupportedSchema(manifest.schemaVersion)
        }
        guard manifest.dataset.license == requiredLicense else {
            throw AtlasManifestError.unsupportedLicense(manifest.dataset.license)
        }
        guard !manifest.structures.isEmpty else {
            throw AtlasManifestError.emptyStructures
        }
        guard manifest.boundsMniMm.isValid else {
            throw AtlasManifestError.invalidBounds
        }
        var ids = Set<String>()
        var names = Set<String>()
        for structure in manifest.structures {
            let fields = [structure.id, structure.entityName, structure.displayName, structure.tier, structure.hemisphere]
            guard fields.allSatisfy({ !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }),
                  structure.triangleCount > 0,
                  ids.insert(structure.id).inserted, names.insert(structure.entityName).inserted,
                  structure.centroidMniMm.map(manifest.boundsMniMm.contains) ?? true else {
                throw AtlasManifestError.invalidStructure(structure.id)
            }
            guard structure.license == requiredLicense else {
                throw AtlasManifestError.unsupportedLicense(structure.license)
            }
        }
        return manifest
    }

    /// Legacy catalogues omit centroids. A staged expanded pair must carry them
    /// for every mesh and identify the source labels of each inner structure.
    func validateForStaging() throws {
        let expanded = hasInterior
        var remaining = totalTriangles
        var exterior = Set<String>()
        for record in structures {
            guard record.triangleCount <= remaining else {
                throw AtlasManifestError.invalidStructure(record.id)
            }
            remaining -= record.triangleCount
            if expanded && record.centroidMniMm == nil {
                throw AtlasManifestError.invalidStructure(record.id)
            }
            if Self.outerTiers.contains(record.tier) {
                let key = "\(record.tier):\(record.hemisphere)"
                guard exterior.insert(key).inserted else { throw AtlasManifestError.invalidStructure(key) }
            } else {
                guard Self.innerTiers.contains(record.tier),
                      ["left", "right", "midline"].contains(record.hemisphere),
                      let ids = record.sourceLabelIds, !ids.isEmpty,
                      ids.allSatisfy({ $0 > 0 }), Set(ids).count == ids.count else {
                    throw AtlasManifestError.invalidStructure(record.id)
                }
            }
        }
        guard remaining == 0 else { throw AtlasManifestError.invalidStructure("totalTriangles") }
        guard exterior == ["cortex:left", "cortex:right", "cerebellum:midline", "brainstem_shell:midline"] else {
            throw AtlasManifestError.invalidStructure("exterior")
        }
    }
}
