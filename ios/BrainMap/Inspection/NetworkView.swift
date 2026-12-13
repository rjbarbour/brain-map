import SwiftUI

/// Displays the reading route and sends deliberate actions to the atlas.
struct NetworkView: View {
    let presentation: NetworkPresentation
    let conceptID: String
    let side: AnatomyCardPresentation.Side?
    let currentEvidence: CircadianEvidenceV1.Record?
    let availability: String
    let availableSides: [AnatomyCardPresentation.Side]
    @Binding var surroundings: Float
    let onSelect: (String) -> Void
    let onStep: (Bool) -> Void
    let onShow: (AnatomyCardPresentation.Side) -> Void

    @State private var isChoosingSide = false
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    init(
        presentation: NetworkPresentation,
        conceptID: String,
        side: AnatomyCardPresentation.Side?,
        currentEvidence: CircadianEvidenceV1.Record?,
        availability: String,
        availableSides: [AnatomyCardPresentation.Side],
        surroundings: Binding<Float>,
        onSelect: @escaping (String) -> Void,
        onStep: @escaping (Bool) -> Void,
        onShow: @escaping (AnatomyCardPresentation.Side) -> Void
    ) {
        self.presentation = presentation
        self.conceptID = conceptID
        self.side = side
        self.currentEvidence = currentEvidence
        self.availability = availability
        self.availableSides = availableSides
        self._surroundings = surroundings
        self.onSelect = onSelect
        self.onStep = onStep
        self.onShow = onShow
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text(presentation.title)
                .font(.title2.weight(.semibold))
                .accessibilityAddTraits(.isHeader)

            if let current = presentation.node(id: conceptID) {
                currentNode(current)
            }

            let stepLayout = dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                : AnyLayout(HStackLayout(spacing: 8))
            if presentation.route.contains(conceptID) {
                stepLayout {
                    stepButton("Previous area", forward: false)
                    stepButton("Next area", forward: true)
                }
            }

            if let currentEvidence {
                evidence(currentEvidence)
                    .accessibilityIdentifier("network.stepEvidence")
            }

            diagram
            fadeControl
            diagramKey

            if let indirect = presentation.records.first(where: { record in
                if case .proposedInfluence = record.kind { return true }
                return false
            }) {
                evidence(indirect)
            }

            nodeEvidence
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onChange(of: conceptID) { _, _ in isChoosingSide = false }
        .onChange(of: side) { _, _ in isChoosingSide = false }
    }

    private func currentNode(_ node: NetworkPresentation.Node) -> some View {
        let target = node.containingRegionName ?? node.name

        return VStack(alignment: .leading, spacing: 6) {
            Text(node.name)
                .font(.title3.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("network.currentConcept")

            Text(side.map(sideName) ?? "Side unspecified")
                .foregroundStyle(.secondary)

            if let region = node.containingRegionName {
                Text("Shown within \(region) in the atlas.")
            }

            if let summary = node.summary {
                Text(summary)
            }

            if !availability.isEmpty {
                Text(availability)
                    .foregroundStyle(.secondary)
            }

            if node.leftRecordID != nil || node.rightRecordID != nil {
                Button(side.map { "Show \(sideName($0).lowercased()) \(target)" } ?? "Show \(target)") {
                    if let side {
                        onShow(side)
                    } else {
                        isChoosingSide = true
                    }
                }
                .buttonStyle(.bordered)
                .disabled(side.map { !availableSides.contains($0) } ?? availableSides.isEmpty)
                .accessibilityIdentifier("network.show")
                .confirmationDialog("Choose a side", isPresented: $isChoosingSide, titleVisibility: .visible) {
                    ForEach(availableSides.indices, id: \.self) { index in
                        let side = availableSides[index]
                        Button("\(sideName(side)) \(target)") { onShow(side) }
                    }
                    Button("Cancel", role: .cancel) { }
                } message: {
                    Text("Choose which side to show in the atlas.")
                }
            }
        }
    }

    private func sideName(_ side: AnatomyCardPresentation.Side) -> String {
        side == .left ? "Left" : "Right"
    }

    private func stepButton(_ title: String, forward: Bool) -> some View {
        let step = presentation.step(from: conceptID, forward: forward)
        let destination = step.flatMap { presentation.node(id: $0.destination)?.name }
        return Button(title) { onStep(forward) }
            .buttonStyle(.bordered)
            .disabled(step == nil)
            .accessibilityHint(destination.map { Text("Read about \($0)") } ?? Text(""))
            .accessibilityIdentifier(forward ? "network.next" : "network.previous")
    }

    private var diagram: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Network diagram")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            Text("Arrows show regional projections from rat tracing studies.")
                .foregroundStyle(.secondary)

            ForEach(presentation.nodes.filter { presentation.containerID(for: $0.id) == nil }) { node in
                let members = presentation.nodes.filter { presentation.containerID(for: $0.id) == node.id }
                diagramMark(before: node)
                if members.isEmpty {
                    nodeButton(node)
                } else {
                    VStack(alignment: .leading, spacing: 8) {
                        nodeButton(node)
                        ForEach(members) { member in
                            diagramMark(before: member)
                            nodeButton(member)
                        }
                        .padding(.leading, 10)
                    }
                    .padding(8)
                    .overlay {
                        RoundedRectangle(cornerRadius: 12)
                            .strokeBorder(.secondary, lineWidth: 1)
                            .accessibilityHidden(true)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func diagramMark(before node: NetworkPresentation.Node) -> some View {
        if let projection = presentation.spans.compactMap(presentation.projection(for:))
            .first(where: { $0.destination == node.id }) {
            VStack(alignment: .leading, spacing: 4) {
                Label(projection.explanation, systemImage: "arrow.down")
                    .font(.subheadline)
                    .fixedSize(horizontal: false, vertical: true)
                if projection.kind == .dendriticField {
                    Label("Dendritic field · regional endpoint", systemImage: "circle.dashed")
                        .font(.caption.weight(.semibold))
                }
            }
            .padding(.leading, 12)
            .accessibilityElement(children: .combine)
        }
    }

    private func nodeButton(_ node: NetworkPresentation.Node) -> some View {
        let isCurrent = conceptID == node.id
        return Button { onSelect(node.id) } label: {
            HStack(spacing: 8) {
                Image(systemName: isCurrent ? "checkmark.circle.fill" : "circle")
                    .accessibilityHidden(true)
                Text(node.name)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .padding(.horizontal, 8)
            .contentShape(Rectangle())
            .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
        .accessibilityHint(node.containingRegionName.map { Text("Within \($0)") } ?? Text(""))
        .accessibilityIdentifier("network.node.\(node.id)")
    }

    private var fadeControl: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Surroundings \(surroundings.formatted(.percent.precision(.fractionLength(0))))")
                .font(.headline)
                .accessibilityHidden(true)
            Slider(value: $surroundings, in: 0...1, step: 0.01) { Text("Surroundings") }
                .accessibilityValue(Text(surroundings.formatted(.percent.precision(.fractionLength(0)))))
                .accessibilityIdentifier("network.surroundings")
        }
    }

    private var diagramKey: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Diagram key")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            NetworkKey(examples: [
                .init(first: "a source region", second: "a target region", kind: .direct, direction: .forward),
                .init(first: "a first region", second: "a second region", kind: .indirect(relay: "an intermediate region")),
                .init(first: "rat LC firing", second: "daily phase", kind: .association),
                .init(first: "SCN", second: "the hypothalamus", kind: .containment)
            ])
            Text("Lines are schematic. Daily timing and task-related activity are shown as observations.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
    }

    private var nodeEvidence: some View {
        VStack(alignment: .leading, spacing: 16) {
            ForEach(presentation.records.filter(isActivity), id: \.id) { record in
                evidence(record)
            }
            let locations = presentation.records.filter(isLocation)
            if !locations.isEmpty {
                DisclosureGroup("Identity and location") {
                    ForEach(locations, id: \.id) { record in
                        evidence(record)
                            .padding(.vertical, 8)
                    }
                }
            }
        }
    }

    private func isActivity(_ record: CircadianEvidenceV1.Record) -> Bool {
        switch record.kind {
        case let .phaseAssociation(concept), let .taskAssociation(concept):
            concept.rawValue == conceptID
        case let .perturbation(region, activity):
            region.rawValue == conceptID || activity.rawValue == conceptID
        default:
            false
        }
    }

    private func isLocation(_ record: CircadianEvidenceV1.Record) -> Bool {
        switch record.kind {
        case let .identity(concept, _):
            concept.rawValue == conceptID
        case let .containment(concept, parent):
            concept.rawValue == conceptID || parent.rawValue == conceptID
        default:
            false
        }
    }

    private func evidence(_ record: CircadianEvidenceV1.Record) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(evidenceHeading(record))
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            Text("\(populationLabel(record.population)) · \(methodLabel(record.method)) · \(confidenceLabel(record.confidence))")
                .font(.subheadline.weight(.semibold))
            Text(record.qualifications)
            ForEach(record.citations.keys.sorted(), id: \.self) { source in
                Text("\(CircadianEvidenceV1.sources[source] ?? source) · \(record.citations[source] ?? "")")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func evidenceHeading(_ record: CircadianEvidenceV1.Record) -> String {
        if let projection = presentation.projection(for: record) {
            return projection.explanation
        }
        switch record.kind {
        case let .identity(concept, _):
            return presentation.name(for: concept)
        case let .containment(concept, parent):
            return "\(presentation.name(for: concept)) within \(presentation.name(for: parent))"
        case let .proposedInfluence(from, relay, activity):
            return "Possible indirect influence of \(presentation.name(for: from)) on daily "
                + "\(presentation.name(for: activity)) firing, with \(presentation.name(for: relay)) as a possible relay"
        case let .phaseAssociation(concept):
            return "Daily \(evidenceName(concept)) firing · active and inactive phases"
        case let .perturbation(region, activity):
            return "Daily \(evidenceName(activity)) firing · \(evidenceName(region)) lesion comparison"
        case let .taskAssociation(concept):
            return "Brief \(evidenceName(concept)) activity before a task response"
        case .regionalProjection, .dendriticFieldProjection:
            return "Regional projection"
        }
    }

    private func evidenceName(_ concept: CircadianEvidenceV1.Concept) -> String {
        switch concept {
        case .H: presentation.name(for: concept)
        case .S: "SCN"
        case .D: "DMH"
        case .L: "LC"
        }
    }

    private func populationLabel(_ population: CircadianEvidenceV1.Population) -> String {
        switch population {
        case .catalogue: "Atlas catalogue"
        case .human: "Human"
        case .rat: "Rat"
        case .rhesusMonkey: "Rhesus monkey"
        }
    }

    private func confidenceLabel(_ confidence: CircadianEvidenceV1.Confidence) -> String {
        switch confidence {
        case .moderate: "Moderate confidence"
        case .moderateToHigh: "Moderate to high confidence"
        case .high: "High confidence"
        case .highWithinStudy: "High confidence within this study"
        case .highWithinTask: "High confidence within this task"
        }
    }

    private func methodLabel(_ method: CircadianEvidenceV1.Method) -> String {
        switch method {
        case .atlasIdentity: "Atlas identity"
        case .sectionsAndMRI: "Sections and MRI"
        case .tracing: "Tracing"
        case .tracingAndLesions: "Tracing and lesions"
        case .unitRecordings: "Unit recordings"
        case .groupComparison: "Group comparison"
        case .taskRecordings: "Task recordings"
        }
    }
}
