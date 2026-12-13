/// Immutable diagram and reading route. Each span keeps its authored meaning
/// when read from either endpoint.
struct NetworkPresentation {
    struct Node: Identifiable {
        let id: String
        let name: String
        let leftRecordID: String?
        let rightRecordID: String?
        let containingRegionName: String?
        let summary: String?

        init(
            id: String,
            name: String,
            leftRecordID: String? = nil,
            rightRecordID: String? = nil,
            containingRegionName: String? = nil,
            summary: String? = nil
        ) {
            self.id = id
            self.name = name
            self.leftRecordID = leftRecordID
            self.rightRecordID = rightRecordID
            self.containingRegionName = containingRegionName
            self.summary = summary
        }

        func recordID(for side: AnatomyCardPresentation.Side) -> String? {
            switch side {
            case .left: leftRecordID
            case .right: rightRecordID
            }
        }
    }

    struct Projection {
        enum Kind: Equatable { case regional, dendriticField }

        let kind: Kind
        let source: String
        let destination: String
        let destinationLabel: String

        var explanation: String { "Projection from \(source) to \(destinationLabel)" }
    }

    let title: String
    let nodes: [Node]
    let route: [String]
    let spans: [CircadianEvidenceV1.Record]
    let records: [CircadianEvidenceV1.Record]

    static let circadian: Self = {
        let records = CircadianEvidenceV1.records
        let names: [CircadianEvidenceV1.Concept: String] = [
            .H: "Hypothalamus",
            .S: "Suprachiasmatic nucleus (SCN)",
            .D: "Dorsomedial hypothalamic nucleus (DMH)",
            .L: "Locus coeruleus (LC)"
        ]
        let identities = records.compactMap { record -> (CircadianEvidenceV1.Concept, CircadianEvidenceV1.Geometry)? in
            guard case let .identity(concept, geometry) = record.kind else { return nil }
            return (concept, geometry)
        }
        let geometry = Dictionary(uniqueKeysWithValues: identities)

        func recordIDs(for concept: CircadianEvidenceV1.Concept) -> (String, String)? {
            switch geometry[concept] {
            case let .grouped(_, left, right)?, let .paired(_, left, right)?: (left, right)
            case .member?, nil: nil
            }
        }

        let nodes = CircadianEvidenceV1.Concept.allCases.map { concept in
            let containing: CircadianEvidenceV1.Concept?
            if case let .member(_, parent)? = geometry[concept] {
                containing = parent
            } else {
                containing = nil
            }
            let ids = recordIDs(for: containing ?? concept)
            return Node(
                id: concept.rawValue,
                name: names[concept, default: concept.rawValue],
                leftRecordID: ids?.0,
                rightRecordID: ids?.1,
                containingRegionName: containing.flatMap { names[$0] },
                summary: concept == .L ? "In rats, average LC firing varied with daily phase." : nil
            )
        }
        return Self(
            title: "Circadian timing and arousal",
            nodes: nodes,
            route: ["S", "D", "L"],
            spans: ["R1", "R2"].compactMap(CircadianEvidenceV1.record(id:)),
            records: records
        )
    }()

    func node(id: String) -> Node? {
        nodes.first { $0.id == id }
    }

    func conceptID(for recordID: String) -> String? {
        nodes.first {
            $0.containingRegionName == nil && ($0.leftRecordID == recordID || $0.rightRecordID == recordID)
        }?.id
    }

    func step(from id: String, forward: Bool) -> (destination: String, relationship: CircadianEvidenceV1.Record)? {
        guard let index = route.firstIndex(of: id),
              var stepper = NetworkRouteStepper(nodes: route, relationships: spans, startingIndex: index)
        else { return nil }
        return forward ? stepper.advance() : stepper.retreat()
    }

    func canStep(from id: String, forward: Bool) -> Bool {
        step(from: id, forward: forward) != nil
    }

    func containerID(for id: String) -> String? {
        records.compactMap { record -> String? in
            guard case let .containment(child, parent) = record.kind, child.rawValue == id else { return nil }
            return parent.rawValue
        }.first
    }

    func projection(for record: CircadianEvidenceV1.Record) -> Projection? {
        switch record.kind {
        case let .regionalProjection(from, to):
            return Projection(kind: .regional, source: name(for: from),
                              destination: to.rawValue, destinationLabel: name(for: to))
        case let .dendriticFieldProjection(caudal, landmark):
            return Projection(kind: .dendriticField, source: "caudal \(name(for: caudal))",
                              destination: landmark.rawValue,
                              destinationLabel: "the dendritic field near \(name(for: landmark))")
        default:
            return nil
        }
    }

    func name(for concept: CircadianEvidenceV1.Concept) -> String {
        node(id: concept.rawValue)?.name ?? concept.rawValue
    }
}
