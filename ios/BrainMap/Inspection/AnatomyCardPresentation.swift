/// An offline explanation paired with the caller's resolved atlas identity.
/// The caller supplies references in reading order, including distinct locators
/// for entries that share a publication identifier.
struct AnatomyCardPresentation: Equatable {
    enum Side: Equatable {
        case left, right
    }

    struct Reference: Equatable {
        let key: String
        let bibliography: String
        let identifier: String
        let locator: String
    }

    struct Resolved: Equatable {
        let conceptID: String
        let name: String
        let location: String
        let description: String
        let function: String
        let references: [Reference]
    }

    enum Target: Equatable {
        case selected(recordID: String)
        case containingRegionOnly(recordID: String, title: String)
    }

    let content: Resolved
    let side: Side?
    let target: Target?

    static func make(
        resolved: Resolved?,
        selectedRecordID: String?,
        side: Side?,
        containingRecordID: String?,
        isPreview: Bool
    ) -> Self? {
        guard !isPreview, let resolved else { return nil }

        let target: Target?
        switch (selectedRecordID, containingRecordID, side) {
        case (let id?, nil, .some) where !id.isEmpty:
            target = .selected(recordID: id)
        case (nil, let id?, .some) where !id.isEmpty:
            target = .containingRegionOnly(recordID: id, title: "Show hypothalamus")
        case (nil, nil, nil):
            // A grouped concept can be read before the learner chooses a side.
            target = nil
        default:
            // Never guess which record to use for an ambiguous or incomplete target.
            return nil
        }
        return Self(content: resolved, side: side, target: target)
    }
}
