/// Resolves one step in authored reading order, without inferring reverse links.
enum AnatomyRelationshipLookup {
    struct Match: Equatable {
        let target: AnatomyContentV1.Entry
        let relationship: AnatomyContentV1.Related
        let citations: [AnatomyContentV1.Citation]
    }

    static func matches(
        from conceptID: String,
        entries: [AnatomyContentV1.Entry],
        citations: [AnatomyContentV1.Citation]
    ) -> [Match] {
        let entriesByID = Dictionary(grouping: entries, by: \.id)
        guard !conceptID.allSatisfy(\.isWhitespace),
              let sources = entriesByID[conceptID], sources.count == 1,
              let source = sources.first else { return [] }

        // Count before validation so even a malformed repeat makes its target ambiguous.
        let linksByTarget = Dictionary(grouping: source.related, by: \.id)
        let bibliography = Dictionary(grouping: citations.filter { source.citationKeys.contains($0.key) }, by: \.key)

        return source.related.compactMap { link in
            guard !link.id.allSatisfy(\.isWhitespace), link.id != conceptID,
                  linksByTarget[link.id]?.count == 1,
                  let targets = entriesByID[link.id], targets.count == 1,
                  let target = targets.first,
                  !link.reason.allSatisfy(\.isWhitespace),
                  !link.citationKeys.isEmpty else { return nil }

            var seen = Set<String>()
            var references: [AnatomyContentV1.Citation] = []
            for key in link.citationKeys {
                guard !key.allSatisfy(\.isWhitespace), seen.insert(key).inserted,
                      let candidates = bibliography[key], candidates.count == 1,
                      let citation = candidates.first else { return nil }
                references.append(citation)
            }
            return Match(target: target, relationship: link, citations: references)
        }
    }
}
