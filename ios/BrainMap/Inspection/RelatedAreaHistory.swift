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

    private var previous: [Visit] = []
    private(set) var current: Visit

    init(root: RelatedAreaDestination, snapshot: Snapshot) {
        current = Visit(destination: root, snapshot: snapshot)
    }

    var canGoBack: Bool { !previous.isEmpty }

    @discardableResult
    mutating func follow(_ destination: RelatedAreaDestination?, snapshot: Snapshot) -> Bool {
        guard let destination, destination.side == current.destination.side else {
            return false
        }
        previous.append(current)
        current = Visit(destination: destination, snapshot: snapshot)
        return true
    }

    @discardableResult
    mutating func back() -> Bool {
        guard let visit = previous.popLast() else { return false }
        current = visit
        return true
    }
}
