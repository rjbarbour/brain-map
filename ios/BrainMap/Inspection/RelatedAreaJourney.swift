/// Connects card hosts to the landed sided and unsided visit histories.
@MainActor
struct RelatedAreaJourney {
    struct Option {
        let card: AnatomyCardPresentation
        let evidence: AnatomyRelationshipLookup.Match
    }

    private struct Snapshot {
        let card: AnatomyCardPresentation
        let inspection: InspectionState
    }

    private enum History {
        case sided(RelatedAreaHistory<Snapshot>)
        case unsided(UnsidedAreaHistory<Snapshot>)
    }

    private weak var scene: AtlasScene?
    private var history: History
    let rootCard: AnatomyCardPresentation
    private(set) var currentFocus: String?
    private(set) var revision: UInt64 = 0

    init?(root: AnatomyCardPresentation, inspection: InspectionState, scene: AtlasScene) {
        guard scene.manifest != nil,
              AnatomyCardAdapter.reading(conceptID: root.content.conceptID, side: root.side) == root else { return nil }
        self.scene = scene
        rootCard = root
        let snapshot = Snapshot(card: root, inspection: inspection)
        if let side = root.side {
            let role: RelatedAreaDestination.Role
            let id: String
            switch root.target {
            case let .selected(recordID):
                id = recordID
                role = .direct
            case let .containingRegionOnly(recordID, _):
                id = recordID
                role = .containing
            case nil:
                return nil
            }
            let destination = RelatedAreaDestination(conceptID: root.content.conceptID,
                                                     side: side == .left ? .left : .right,
                                                     recordID: id, role: role)
            history = .sided(RelatedAreaHistory(root: destination, snapshot: snapshot))
        } else {
            guard let unsided = UnsidedAreaHistory(rootConceptID: root.content.conceptID,
                                                   snapshot: snapshot) else { return nil }
            history = .unsided(unsided)
        }
    }

    private var snapshot: Snapshot {
        switch history {
        case let .sided(history): history.current.snapshot
        case let .unsided(history): history.current.snapshot
        }
    }

    var card: AnatomyCardPresentation { snapshot.card }

    var canGoBack: Bool {
        switch history {
        case let .sided(history): history.canGoBack
        case let .unsided(history): history.canGoBack
        }
    }

    var options: [Option] {
        guard scene != nil else { return [] }
        switch history {
        case let .sided(history):
            return RelatedAreaResolver.options(from: history.current.destination).map(Self.cardOption)
        case let .unsided(history):
            return AnatomyRelationshipLookup.matches(
                from: history.current.conceptID, entries: AnatomyContentV1.entries,
                citations: AnatomyContentV1.citations
            ).compactMap { evidence in
                guard let card = AnatomyCardAdapter.reading(conceptID: evidence.target.id, side: nil) else { return nil }
                return Option(card: card, evidence: evidence)
            }
        }
    }

    func belongs(to scene: AtlasScene) -> Bool { self.scene === scene }

    @discardableResult
    mutating func follow(_ conceptID: String, inspection: inout InspectionState, scene: AtlasScene) -> Bool {
        guard belongs(to: scene) else { return false }
        switch history {
        case var .sided(history):
            guard let option = RelatedAreaResolver.options(from: history.current.destination)
                .first(where: { $0.destination.conceptID == conceptID }) else { return false }
            let next = Snapshot(card: Self.cardOption(option).card, inspection: inspection)
            guard history.follow(option.destination, snapshot: next) else { return false }
            self.history = .sided(history)
        case var .unsided(history):
            guard let card = AnatomyCardAdapter.reading(conceptID: conceptID, side: nil),
                  history.follow(conceptID, snapshot: Snapshot(card: card, inspection: inspection)) else { return false }
            self.history = .unsided(history)
        }
        currentFocus = nil
        revision &+= 1
        return true
    }

    @discardableResult
    mutating func back(inspection: inout InspectionState, scene: AtlasScene) -> Bool {
        guard belongs(to: scene) else { return false }
        let previousLink = card.content.conceptID
        switch history {
        case var .sided(history):
            guard history.back() else { return false }
            self.history = .sided(history)
        case var .unsided(history):
            guard history.back() else { return false }
            self.history = .unsided(history)
        }
        inspection = snapshot.inspection
        currentFocus = previousLink
        revision &+= 1
        return true
    }

    private static func cardOption(_ option: RelatedAreaResolver.Option) -> Option {
        let destination = option.destination
        let side: AnatomyCardPresentation.Side = destination.side == .left ? .left : .right
        let target: AnatomyCardPresentation.Target = destination.role == .direct
            ? .selected(recordID: destination.recordID)
            : .containingRegionOnly(recordID: destination.recordID, title: "Show hypothalamus")
        return Option(card: AnatomyCardPresentation(content: option.content, side: side, target: target),
                      evidence: option.evidence)
    }
}
