import Foundation
import simd

enum AtlasManifestError: Error, Equatable {
    case unsupportedSchema(String)
    case unsupportedLicense(String)
    case emptyStructures
    case invalidBounds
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
            && min[0] <= max[0] && min[1] <= max[1] && min[2] <= max[2]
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
    let license: String
}

struct AtlasManifest: Codable, Equatable, Sendable {
    static let requiredLicense = "CC0-1.0"

    let schemaVersion: String
    let dataset: AtlasDatasetInfo
    let boundsMniMm: AtlasBoundsMniMm
    let totalTriangles: Int
    let structures: [AtlasStructureRecord]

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
        guard manifest.schemaVersion.hasPrefix("1.") else {
            throw AtlasManifestError.unsupportedSchema(manifest.schemaVersion)
        }
        guard manifest.dataset.license == requiredLicense else {
            throw AtlasManifestError.unsupportedLicense(manifest.dataset.license)
        }
        guard !manifest.structures.isEmpty else {
            throw AtlasManifestError.emptyStructures
        }
        for structure in manifest.structures {
            guard structure.license == requiredLicense else {
                throw AtlasManifestError.unsupportedLicense(structure.license)
            }
        }
        guard manifest.boundsMniMm.isValid else {
            throw AtlasManifestError.invalidBounds
        }
        return manifest
    }
}
