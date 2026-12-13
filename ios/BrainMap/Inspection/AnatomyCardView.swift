import SwiftUI

/// Presents bundled anatomy content without owning navigation or dismissal.
struct AnatomyCardView: View {
    let presentation: AnatomyCardPresentation
    let canShowContainingRegion: Bool
    let onShow: (AnatomyCardPresentation.Side?) -> Void
    private let availableSides: [AnatomyCardPresentation.Side]
    private let focusShowOnAppear: Bool
    private let related: [RelatedAreaJourney.Option]
    private let returnFocus: String?
    private let onFollow: (String) -> Void
    private let onNetwork: (() -> Void)?
    private let focusNetworkOnAppear: Bool

    @State private var isChoosingSide = false
    @AccessibilityFocusState private var headingIsFocused: Bool
    @AccessibilityFocusState private var showIsFocused: Bool
    @AccessibilityFocusState private var focusedLink: String?
    @AccessibilityFocusState private var networkIsFocused: Bool

    init(
        presentation: AnatomyCardPresentation,
        canShowContainingRegion: Bool,
        availableSides: [AnatomyCardPresentation.Side] = [.left, .right],
        focusShowOnAppear: Bool = false,
        related: [RelatedAreaJourney.Option] = [],
        returnFocus: String? = nil,
        onFollow: @escaping (String) -> Void = { _ in },
        onNetwork: (() -> Void)? = nil,
        focusNetworkOnAppear: Bool = false,
        onShow: @escaping (AnatomyCardPresentation.Side?) -> Void
    ) {
        self.presentation = presentation
        self.canShowContainingRegion = canShowContainingRegion
        self.availableSides = availableSides
        self.focusShowOnAppear = focusShowOnAppear
        self.related = related
        self.returnFocus = returnFocus
        self.onFollow = onFollow
        self.onNetwork = onNetwork
        self.focusNetworkOnAppear = focusNetworkOnAppear
        self.onShow = onShow
    }

    var body: some View {
        ScrollViewReader { scroll in
            cardBody
                .onAppear {
                    if focusNetworkOnAppear, onNetwork != nil {
                        networkIsFocused = true
                    } else if focusShowOnAppear, canShowContainingRegion {
                        showIsFocused = true
                    } else if let returnFocus, related.contains(where: { $0.card.content.conceptID == returnFocus }) {
                        scroll.scrollTo(returnFocus, anchor: .center)
                        focusedLink = returnFocus
                    } else {
                        headingIsFocused = true
                    }
                }
        }
        .confirmationDialog(
            "Choose a side",
            isPresented: $isChoosingSide,
            titleVisibility: .visible
        ) {
            ForEach(availableSides.indices, id: \.self) { index in
                let side = availableSides[index]
                Button(side == .left ? "Left" : "Right") { onShow(side) }
            }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text(isGroupedPresentation ? "Choose which hypothalamus to show."
                 : "Choose which side to show.")
        }
    }

    private var cardBody: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(presentation.content.name)
                        .font(.largeTitle.weight(.semibold))
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityFocused($headingIsFocused)

                    Text(sideLabel)
                        .font(.title3)
                        .foregroundStyle(.secondary)

                    if isGroupedPresentation {
                        Text("Shown within hypothalamus")
                            .font(.body)
                            .foregroundStyle(.secondary)
                    }
                }

                if canShowContainingRegion {
                    Button(showTitle) {
                        if let side = presentation.side {
                            onShow(side)
                        } else if !availableSides.isEmpty {
                            isChoosingSide = true
                        }
                    }
                    .font(.body.weight(.semibold))
                    .accessibilityHint(isGroupedPresentation
                        ? "Shows the containing hypothalamus in the chosen hemisphere."
                        : "Shows this structure in the chosen hemisphere.")
                    .accessibilityFocused($showIsFocused)
                    .disabled(presentation.side == nil && availableSides.isEmpty)
                }

                if let onNetwork, NetworkPresentation.circadian.node(id: presentation.content.conceptID) != nil {
                    Button("Explore \(NetworkPresentation.circadian.title)", systemImage: "point.3.connected.trianglepath.dotted",
                           action: onNetwork)
                        .font(.body.weight(.semibold))
                        .frame(minHeight: 44, alignment: .leading)
                        .accessibilityFocused($networkIsFocused)
                }

                Group {
                    detailSection("Location", text: presentation.content.location)
                    detailSection("Description", text: presentation.content.description)
                    detailSection("Role", text: presentation.content.function)
                }

                if !related.isEmpty {
                    relatedSection
                }

                if !presentation.content.references.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Sources")
                            .font(.title2.weight(.semibold))
                            .accessibilityAddTraits(.isHeader)

                        ForEach(presentation.content.references.indices, id: \.self) { index in
                            let reference = presentation.content.references[index]
                            VStack(alignment: .leading, spacing: 4) {
                                Text("\(index + 1). \(reference.bibliography)")
                                    .font(.headline)
                                Text(reference.identifier)
                                    .font(.body.monospaced())
                                    .textSelection(.enabled)
                                Text(reference.locator)
                                    .font(.body)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, 4)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
        }
    }

    private var relatedSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Related areas")
                .font(.title2.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
            ForEach(related, id: \.card.content.conceptID) { option in
                let id = option.card.content.conceptID
                VStack(alignment: .leading, spacing: 6) {
                    Button { onFollow(id) } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            Label(option.card.content.name, systemImage: "arrow.turn.down.right")
                                .font(.headline)
                            Text(relationshipLabel(option))
                                .font(.subheadline.weight(.semibold))
                            Text(option.evidence.relationship.reason)
                                .font(.body)
                        }
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityElement(children: .combine)
                    .accessibilityFocused($focusedLink, equals: id)
                    ForEach(option.evidence.citations, id: \.key) { citation in
                        Text("\(citation.bibliography) · \(citation.identifier) · \(citation.locator)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .id(id)
            }
        }
    }

    private var isGroupedPresentation: Bool {
        AnatomyCardAdapter.isGrouped(conceptID: presentation.content.conceptID)
    }

    private func relationshipLabel(_ option: RelatedAreaJourney.Option) -> String {
        if option.evidence.target.parentID == presentation.content.conceptID { return "Contains" }
        let source = AnatomyContentV1.entries.first { $0.id == presentation.content.conceptID }
        if source?.parentID == option.card.content.conceptID { return "Part of" }
        return "Works with"
    }

    private var showTitle: String {
        if case let .containingRegionOnly(_, title) = presentation.target { return title }
        return isGroupedPresentation ? "Show hypothalamus" : "Show \(presentation.content.name)"
    }

    private var sideLabel: String {
        switch presentation.side {
        case .left: "Left"
        case .right: "Right"
        case nil: "Side unspecified"
        }
    }

    @ViewBuilder
    private func detailSection(_ title: String, text: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.title2.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
            Text(text)
                .font(.body)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
