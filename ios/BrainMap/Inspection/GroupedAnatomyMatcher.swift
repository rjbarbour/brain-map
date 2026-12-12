enum GroupedAnatomyMatcher {
    enum Side: Equatable { case left, right }

    struct Candidate: Equatable {
        let id: String
        let preferredName: String
        let aliases: [String]
        let parentID: String?
        let hasDirectRecord: Bool
    }

    struct Match: Equatable {
        let conceptID: String
        let requestedSide: Side?
    }

    static func matches(_ query: String, in candidates: [Candidate]) -> [Match] {
        let words = query.lowercased().split(whereSeparator: \.isWhitespace)
        guard let first = words.first else { return [] }
        let requestedSide = side(first)
        let remainder = words.dropFirst(requestedSide == nil ? 0 : 1)
        guard let start = remainder.first, side(start) == nil else { return [] }
        let name = remainder.joined(separator: " ")

        func matchesName(_ term: String) -> Bool {
            term.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ").contains(name)
        }

        var seen = Set<String>()
        var results: [Match] = []
        for candidate in candidates {
            guard !candidate.hasDirectRecord,
                  candidate.id.contains(where: { !$0.isWhitespace }),
                  let parentID = candidate.parentID,
                  parentID.contains(where: { !$0.isWhitespace }),
                  matchesName(candidate.preferredName) || candidate.aliases.contains(where: matchesName),
                  seen.insert(candidate.id).inserted else { continue }
            results.append(Match(conceptID: candidate.id, requestedSide: requestedSide))
        }
        return results
    }

    private static func side(_ word: Substring) -> Side? {
        switch word {
        case "left": .left
        case "right": .right
        default: nil
        }
    }
}
