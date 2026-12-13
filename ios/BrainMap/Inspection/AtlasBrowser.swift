import SwiftUI

extension AtlasStructureRecord {
    var swatch: Color {
        Color(uiColor: UIColor.brainMapColor(hex: colorHex) ?? .systemGray)
    }
}

struct AtlasBrowser: View {
    private enum Destination: Hashable { case explanation }
    private let manifest: AtlasManifest
    private let selected: AtlasStructureRecord?
    private let choose: (AtlasStructureRecord) -> Void
    private let searchText: Binding<String>?
    private let explanation: Binding<AnatomyCardPresentation?>?
    private let focusShowOnAppear: Binding<Bool>
    private let directExplanation: (AtlasStructureRecord) -> AnatomyCardPresentation?
    private let availableSides: (AnatomyCardPresentation) -> [AnatomyCardPresentation.Side]
    private let show: (AnatomyCardPresentation, AnatomyCardPresentation.Side?) -> Void

    @State private var localQuery = ""
    @AccessibilityFocusState private var focusedExplanation: String?
    @Environment(\.dismiss) private var dismiss

    init(manifest: AtlasManifest, selected: AtlasStructureRecord?,
         searchText: Binding<String>? = nil, explanation: Binding<AnatomyCardPresentation?>? = nil,
         focusShowOnAppear: Binding<Bool> = .constant(false),
         directExplanation: @escaping (AtlasStructureRecord) -> AnatomyCardPresentation? = { _ in nil },
         availableSides: @escaping (AnatomyCardPresentation) -> [AnatomyCardPresentation.Side] = { _ in [] },
         show: @escaping (AnatomyCardPresentation, AnatomyCardPresentation.Side?) -> Void = { _, _ in },
         choose: @escaping (AtlasStructureRecord) -> Void) {
        self.manifest = manifest
        self.selected = selected
        self.choose = choose
        self.searchText = searchText
        self.explanation = explanation
        self.focusShowOnAppear = focusShowOnAppear
        self.directExplanation = directExplanation
        self.availableSides = availableSides
        self.show = show
    }

    func isSelected(_ record: AtlasStructureRecord) -> Bool {
        selected?.id == record.id
    }

    func select(_ record: AtlasStructureRecord) {
        choose(record)
    }

    var body: some View {
        let queryBinding = searchText ?? $localQuery
        let query = queryBinding.wrappedValue
        let results = manifest.structures.filter { $0.matches(query) }
        let explanations = explanation == nil ? [] : AnatomyCardAdapter.grouped(query: query, isPreview: false)
        NavigationStack(path: explanationPath) {
            List {
                ForEach(results) { record in
                    HStack(spacing: 8) {
                        recordButton(record)
                        if let card = directExplanation(record) {
                            Button {
                                explanation?.wrappedValue = card
                            } label: {
                                Image(systemName: "book")
                                    .frame(minWidth: 44, minHeight: 44)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("Anatomy explanation for \(record.displayName), \(record.side)")
                            .accessibilityFocused($focusedExplanation, equals: record.id)
                        }
                    }
                }
                if !explanations.isEmpty {
                    Section("Anatomy explanations") {
                        ForEach(explanations, id: \.content.conceptID) { card in
                            Button {
                                explanation?.wrappedValue = card
                            } label: {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(explanationTitle(card))
                                    Text("Shown within hypothalamus")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                .frame(minHeight: 44)
                            }
                            .accessibilityElement(children: .combine)
                            .accessibilityFocused($focusedExplanation, equals: card.content.conceptID)
                        }
                    }
                }
            }
            .overlay {
                if results.isEmpty && explanations.isEmpty {
                    ContentUnavailableView.search(text: query)
                }
            }
            .navigationTitle("Structures")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: queryBinding, placement: .navigationBarDrawer(displayMode: .always),
                        prompt: "Name, layer or side")
            .autocorrectionDisabled()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", systemImage: "xmark") { dismiss() }
                }
            }
            .navigationDestination(for: Destination.self) { _ in
                if let card = explanation?.wrappedValue {
                    let sides = availableSides(card)
                    AnatomyCardView(presentation: card, canShowContainingRegion: !sides.isEmpty,
                                    availableSides: sides, focusShowOnAppear: focusShowOnAppear.wrappedValue) {
                        show(card, $0)
                    }
                }
            }
        }
    }

    private var explanationPath: Binding<[Destination]> {
        Binding(
            get: { explanation?.wrappedValue == nil ? [] : [.explanation] },
            set: { path in
                guard path.isEmpty, let card = explanation?.wrappedValue else { return }
                explanation?.wrappedValue = nil
                focusShowOnAppear.wrappedValue = false
                if case let .selected(id)? = card.target {
                    focusedExplanation = id
                } else {
                    focusedExplanation = card.content.conceptID
                }
            }
        )
    }

    private func recordButton(_ record: AtlasStructureRecord) -> some View {
        Button {
            select(record)
            dismiss()
        } label: {
            HStack(spacing: 12) {
                Circle().fill(record.swatch).frame(width: 12, height: 12)
                VStack(alignment: .leading, spacing: 3) {
                    Text(record.displayName).font(.body.weight(.medium))
                    Text("\(record.layerName) · \(record.side)")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if isSelected(record) {
                    Image(systemName: "checkmark").foregroundStyle(.tint)
                }
            }
            .foregroundStyle(.primary)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(record.displayName), \(record.side), \(record.layerName)")
        .accessibilityAddTraits(isSelected(record) ? .isSelected : [])
    }

    private func explanationTitle(_ card: AnatomyCardPresentation) -> String {
        switch card.side {
        case .left: "\(card.content.name) · Left"
        case .right: "\(card.content.name) · Right"
        case nil: card.content.name
        }
    }
}
