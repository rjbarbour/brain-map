/// Joins authored reading links to offline cards and sided history destinations.
enum RelatedAreaResolver {
    struct Option: Equatable {
        let destination: RelatedAreaDestination
        let content: AnatomyCardPresentation.Resolved
        let evidence: AnatomyRelationshipLookup.Match
    }

    static func options(from current: RelatedAreaDestination) -> [Option] {
        guard let source = AnatomyContentV1.entries.first(where: { $0.id == current.conceptID }),
              resolve(source, side: current.side)?.destination == current else { return [] }

        var seen = Set<String>()
        return AnatomyRelationshipLookup.matches(
            from: current.conceptID, entries: AnatomyContentV1.entries, citations: AnatomyContentV1.citations
        ).compactMap { evidence in
            guard let resolved = resolve(evidence.target, side: current.side),
                  seen.insert(resolved.destination.recordID).inserted else { return nil }
            return Option(destination: resolved.destination, content: resolved.content, evidence: evidence)
        }
    }

    private static func resolve(
        _ entry: AnatomyContentV1.Entry, side: RelatedAreaDestination.Side
    ) -> (destination: RelatedAreaDestination, content: AnatomyCardPresentation.Resolved)? {
        let cardSide: AnatomyCardPresentation.Side = side == .left ? .left : .right
        let directID = side == .left ? entry.leftRecordID : entry.rightRecordID
        let card: AnatomyCardPresentation?
        let recordID: String
        let role: RelatedAreaDestination.Role
        if let directID {
            recordID = directID
            role = .direct
            card = AnatomyCardAdapter.selected(recordID: directID, isPreview: false)
            guard card?.target == .selected(recordID: directID) else { return nil }
        } else {
            let catalogueSide: AnatomyContentV1.Side = side == .left ? .left : .right
            guard let parentID = AnatomyContentV1.containingRecordID(for: entry.id, side: catalogueSide)
            else { return nil }
            recordID = parentID
            role = .containing
            card = AnatomyCardAdapter.grouped(conceptID: entry.id, side: cardSide, isPreview: false)
            guard case .containingRegionOnly(let targetID, _)? = card?.target,
                  targetID == parentID else { return nil }
        }
        guard let card, card.side == cardSide, card.content.conceptID == entry.id else { return nil }
        return (.init(conceptID: entry.id, side: side, recordID: recordID, role: role), card.content)
    }
}
