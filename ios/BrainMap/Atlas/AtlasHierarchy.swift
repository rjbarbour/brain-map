import Foundation

/// Optional metadata keyed by stable IDs. The caller validates the base manifest separately.
struct AtlasHierarchy: Equatable, Sendable {
    struct Group: Equatable, Sendable {
        let id: String
        let displayName: String
        let parentId: String?
    }

    enum Kind: String, Sendable {
        case nucleus, tract, root, region, cavity
    }

    struct Anatomy: Equatable, Sendable {
        let parentId: String?
        let kind: Kind?
        let cranialNerves: [Int]?
    }

    struct ValidationError: Error, Equatable {
        let field: String
    }

    let groupsByID: [String: Group]
    let anatomyByStructureID: [String: Anatomy]

    private typealias Object = [String: Any]

    static func decode(from data: Data) throws -> AtlasHierarchy {
        guard let manifest = try JSONSerialization.jsonObject(with: data) as? Object else {
            throw ValidationError(field: "$")
        }
        guard let structures = manifest["structures"] as? [Object] else {
            throw ValidationError(field: "structures")
        }
        let ids = try structures.enumerated().map { index, structure in
            try nonblank(structure["id"], field: "structures[\(index)].id")
        }
        let groups = try decodeGroups(manifest["anatomicalGroups"], structureIDs: Set(ids))
        var anatomy: [String: Anatomy] = [:]
        for (index, structure) in structures.enumerated() {
            guard let raw = structure["anatomy"] else { continue }
            let field = "structures[\(index)].anatomy"
            guard let object = raw as? Object else { throw ValidationError(field: field) }
            let parent = try object["parentId"].map { try nonblank($0, field: "\(field).parentId") }
            if let parent, groups[parent] == nil {
                throw ValidationError(field: "\(field).parentId")
            }
            let kind = try object["kind"].map { value -> Kind in
                guard let string = value as? String, let kind = Kind(rawValue: string) else {
                    throw ValidationError(field: "\(field).kind")
                }
                return kind
            }
            let nerves = try object["cranialNerves"].map {
                try decodeNerves($0, field: "\(field).cranialNerves")
            }
            anatomy[ids[index]] = Anatomy(parentId: parent, kind: kind, cranialNerves: nerves)
        }
        return AtlasHierarchy(groupsByID: groups, anatomyByStructureID: anatomy)
    }

    private static func nonblank(_ value: Any?, field: String) throws -> String {
        guard let text = value as? String,
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw ValidationError(field: field)
        }
        return text
    }

    private static func decodeGroups(_ raw: Any?, structureIDs: Set<String>) throws -> [String: Group] {
        guard let raw else { return [:] }
        guard let values = raw as? [Any] else { throw ValidationError(field: "anatomicalGroups") }
        var groups: [Group] = []
        var indices: [String: Int] = [:]
        let groupFields: Set<String> = ["id", "displayName", "parentId"]
        for (index, value) in values.enumerated() {
            let field = "anatomicalGroups[\(index)]"
            guard let object = value as? Object else { throw ValidationError(field: field) }
            if let unexpected = object.keys.filter({ !groupFields.contains($0) }).min() {
                throw ValidationError(field: "\(field).\(unexpected)")
            }
            let id = try nonblank(object["id"], field: "\(field).id")
            guard indices[id] == nil, !structureIDs.contains(id) else {
                throw ValidationError(field: "\(field).id")
            }
            let name = try nonblank(object["displayName"], field: "\(field).displayName")
            let parent = try object["parentId"].map { try nonblank($0, field: "\(field).parentId") }
            groups.append(Group(id: id, displayName: name, parentId: parent))
            indices[id] = index
        }

        // Follow forward references in input order, reporting the edge that closes a cycle.
        var resolved = Set<Int>()
        for start in groups.indices where !resolved.contains(start) {
            var path: Set<Int> = [start]
            var current = start
            while let parent = groups[current].parentId {
                guard let next = indices[parent], !path.contains(next) else {
                    throw ValidationError(field: "anatomicalGroups[\(current)].parentId")
                }
                if resolved.contains(next) { break }
                path.insert(next)
                current = next
            }
            resolved.formUnion(path)
        }
        return indices.mapValues { groups[$0] }
    }

    private static func decodeNerves(_ raw: Any, field: String) throws -> [Int] {
        guard let values = raw as? [Any], !values.isEmpty else {
            throw ValidationError(field: field)
        }
        var nerves: [Int] = []
        for (index, value) in values.enumerated() {
            // Check the JSON number's storage before bridging to Int, which can
            // otherwise accept booleans and integral floating-point values.
            guard let number = value as? NSNumber,
                  ["s", "i", "l", "q", "S", "I", "L", "Q"].contains(String(cString: number.objCType)),
                  let nerve = Int(exactly: number), (1...12).contains(nerve),
                  nerve > (nerves.last ?? 0) else {
                throw ValidationError(field: "\(field)[\(index)]")
            }
            nerves.append(nerve)
        }
        return nerves
    }
}
