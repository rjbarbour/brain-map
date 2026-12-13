/// Resolves bundled explanations without reading or changing the inspection state.
enum AnatomyCardAdapter {
    static func isGrouped(conceptID: String) -> Bool {
        guard let entry = AnatomyContentV1.entries.first(where: { $0.id == conceptID }) else { return false }
        return entry.parentID != nil && entry.leftRecordID == nil && entry.rightRecordID == nil
    }

    /// Resolve a reading visit without deriving its side from a scene selection.
    static func reading(conceptID: String, side: AnatomyCardPresentation.Side?) -> AnatomyCardPresentation? {
        guard let entry = AnatomyContentV1.entries.first(where: { $0.id == conceptID }) else { return nil }
        if let side {
            if let id = side == .left ? entry.leftRecordID : entry.rightRecordID {
                return selected(recordID: id, isPreview: false)
            }
            return grouped(conceptID: conceptID, side: side, isPreview: false)
        }
        return AnatomyCardPresentation.make(resolved: resolve(entry), selectedRecordID: nil,
                                            side: nil, containingRecordID: nil, isPreview: false)
    }

    static func selected(recordID: String, isPreview: Bool) -> AnatomyCardPresentation? {
        guard !isPreview, let selection = AnatomyContentV1.entry(forRecordID: recordID) else {
            return nil
        }
        let side: AnatomyCardPresentation.Side = selection.entry.leftRecordID == recordID ? .left : .right
        return AnatomyCardPresentation.make(
            resolved: resolve(selection.entry), selectedRecordID: selection.recordID,
            side: side, containingRecordID: nil, isPreview: isPreview
        )
    }

    private static let candidates = AnatomyContentV1.entries.map { entry in
        GroupedAnatomyMatcher.Candidate(
            id: entry.id, preferredName: entry.preferredName, aliases: entry.aliases,
            parentID: entry.parentID,
            hasDirectRecord: entry.leftRecordID != nil || entry.rightRecordID != nil
        )
    }

    static func grouped(query: String, isPreview: Bool) -> [AnatomyCardPresentation] {
        guard !isPreview else { return [] }
        return GroupedAnatomyMatcher.matches(query, in: candidates).compactMap { match in
            let side: AnatomyCardPresentation.Side? = switch match.requestedSide {
            case .left: .left
            case .right: .right
            case nil: nil
            }
            return grouped(conceptID: match.conceptID, side: side, isPreview: isPreview)
        }
    }

    static func grouped(
        conceptID: String, side: AnatomyCardPresentation.Side?, isPreview: Bool
    ) -> AnatomyCardPresentation? {
        guard !isPreview,
              let entry = AnatomyContentV1.entries.first(where: { $0.id == conceptID }),
              entry.parentID != nil, entry.leftRecordID == nil, entry.rightRecordID == nil
        else { return nil }

        let parent = side.flatMap { requestedSide in
            AnatomyContentV1.containingRecordID(
                for: conceptID, side: requestedSide == .left ? .left : .right
            )
        }
        return AnatomyCardPresentation.make(
            resolved: resolve(entry), selectedRecordID: nil,
            side: side, containingRecordID: parent, isPreview: isPreview
        )
    }

    private static func resolve(_ entry: AnatomyContentV1.Entry) -> AnatomyCardPresentation.Resolved? {
        var references: [AnatomyCardPresentation.Reference] = []
        for key in entry.citationKeys {
            // A shared publication identifier can have different atlas locators.
            guard let row = AnatomyContentV1.citations.first(where: { $0.key == key }) else {
                return nil
            }
            references.append(.init(key: row.key, bibliography: row.bibliography,
                                    identifier: row.identifier, locator: row.locator))
        }
        return .init(conceptID: entry.id, name: entry.preferredName, location: entry.location,
                     description: entry.description, function: entry.function, references: references)
    }
}
