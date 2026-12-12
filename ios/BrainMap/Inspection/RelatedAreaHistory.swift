/// A resolved reading destination. Grouped concepts share a containing record.
struct RelatedAreaDestination: Equatable {
    enum Side: Equatable {
        case left, right
    }

    enum Role: Equatable {
        case direct, containing
    }

    let conceptID: String
    let side: Side
    let recordID: String
    let role: Role
}

/// One journey. Supply value snapshots so earlier visits retain their scene state.
struct RelatedAreaHistory<Snapshot> {
    struct Visit {
        let destination: RelatedAreaDestination
        let snapshot: Snapshot
    }

    private var visits: VisitHistory<Visit>
    var current: Visit { visits.current }

    init(root: RelatedAreaDestination, snapshot: Snapshot) {
        visits = VisitHistory(current: Visit(destination: root, snapshot: snapshot))
    }

    var canGoBack: Bool { visits.canGoBack }

    @discardableResult
    mutating func follow(_ destination: RelatedAreaDestination?, snapshot: Snapshot) -> Bool {
        guard let destination, destination.side == current.destination.side else {
            return false
        }
        visits.push(Visit(destination: destination, snapshot: snapshot))
        return true
    }

    @discardableResult
    mutating func back() -> Bool {
        visits.back()
    }
}

/// An offline reading journey with caller-supplied value snapshots.
struct UnsidedAreaHistory<Snapshot> {
    struct Visit {
        let conceptID: String
        let snapshot: Snapshot
    }

    private var visits: VisitHistory<Visit>
    var current: Visit { visits.current }

    init?(rootConceptID: String, snapshot: Snapshot) {
        let entries = AnatomyContentV1.entries
        guard !rootConceptID.allSatisfy(\.isWhitespace),
              entries.filter({ $0.id == rootConceptID }).count == 1 else { return nil }
        visits = VisitHistory(current: Visit(conceptID: rootConceptID, snapshot: snapshot))
    }

    var canGoBack: Bool { visits.canGoBack }

    @discardableResult
    mutating func follow(_ conceptID: String, snapshot: Snapshot) -> Bool {
        let matches = AnatomyRelationshipLookup.matches(
            from: current.conceptID,
            entries: AnatomyContentV1.entries,
            citations: AnatomyContentV1.citations
        )
        guard matches.contains(where: { $0.target.id == conceptID }) || AnatomyContentV1.entries.contains(where: { $0.id == conceptID }) else { return false }
        visits.push(Visit(conceptID: conceptID, snapshot: snapshot))
        return true
    }

    @discardableResult
    mutating func back() -> Bool {
        visits.back()
    }
}

private struct VisitHistory<Visit> {
    private var previous: [Visit] = []
    private(set) var current: Visit

    init(current: Visit) {
        self.current = current
    }

    var canGoBack: Bool { !previous.isEmpty }

    mutating func push(_ visit: Visit) {
        previous.append(current)
        current = visit
    }

    mutating func back() -> Bool {
        guard let visit = previous.popLast() else { return false }
        current = visit
        return true
    }
}
