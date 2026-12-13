import SwiftUI

/// Presents bundled anatomy content without owning navigation or dismissal.
struct AnatomyCardView: View {
    let presentation: AnatomyCardPresentation
    let canShowContainingRegion: Bool
    let onShow: (AnatomyCardPresentation.Side?) -> Void
    private let availableSides: [AnatomyCardPresentation.Side]
    private let focusShowOnAppear: Bool

    @State private var isChoosingSide = false
    @AccessibilityFocusState private var headingIsFocused: Bool
    @AccessibilityFocusState private var showIsFocused: Bool

    init(
        presentation: AnatomyCardPresentation,
        canShowContainingRegion: Bool,
        availableSides: [AnatomyCardPresentation.Side] = [.left, .right],
        focusShowOnAppear: Bool = false,
        onShow: @escaping (AnatomyCardPresentation.Side?) -> Void
    ) {
        self.presentation = presentation
        self.canShowContainingRegion = canShowContainingRegion
        self.availableSides = availableSides
        self.focusShowOnAppear = focusShowOnAppear
        self.onShow = onShow
    }

    var body: some View {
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
                    .accessibilityHint("Shows the containing hypothalamus in the selected hemisphere.")
                    .accessibilityFocused($showIsFocused)
                    .disabled(presentation.side == nil && availableSides.isEmpty)
                }

                Group {
                    detailSection("Location", text: presentation.content.location)
                    detailSection("Description", text: presentation.content.description)
                    detailSection("Role", text: presentation.content.function)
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
            Text("Choose which hypothalamus to show.")
        }
        .onAppear {
            if focusShowOnAppear, canShowContainingRegion,
               presentation.side != nil || !availableSides.isEmpty {
                showIsFocused = true
            } else {
                headingIsFocused = true
            }
        }
    }

    private var isGroupedPresentation: Bool {
        switch presentation.target {
        case .selected: false
        case .containingRegionOnly, nil: true
        }
    }

    private var showTitle: String {
        if case let .containingRegionOnly(_, title) = presentation.target { return title }
        return "Show hypothalamus"
    }

    private var sideLabel: String {
        switch presentation.side {
        case .left: "Left"
        case .right: "Right"
        case nil: "Grouped anatomy"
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
