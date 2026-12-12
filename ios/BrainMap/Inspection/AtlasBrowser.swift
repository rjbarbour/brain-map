import SwiftUI

extension AtlasStructureRecord {
    var swatch: Color {
        Color(uiColor: UIColor.brainMapColor(hex: colorHex) ?? .systemGray)
    }
}

struct AtlasBrowser: View {
    private let manifest: AtlasManifest
    private let selected: AtlasStructureRecord?
    private let choose: (AtlasStructureRecord) -> Void

    @State private var query = ""
    @Environment(\.dismiss) private var dismiss

    init(manifest: AtlasManifest, selected: AtlasStructureRecord?,
         choose: @escaping (AtlasStructureRecord) -> Void) {
        self.manifest = manifest
        self.selected = selected
        self.choose = choose
    }

    func isSelected(_ record: AtlasStructureRecord) -> Bool {
        selected?.id == record.id
    }

    func select(_ record: AtlasStructureRecord) {
        choose(record)
    }

    var body: some View {
        let results = manifest.structures.filter { $0.matches(query) }
        NavigationStack {
            List(results) { record in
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
            .overlay {
                if results.isEmpty {
                    ContentUnavailableView.search(text: query)
                }
            }
            .navigationTitle("Structures")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always),
                        prompt: "Name, layer or side")
            .autocorrectionDisabled()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", systemImage: "xmark") { dismiss() }
                }
            }
        }
    }
}
